#!/bin/bash
# Turn a staged Wine tree (/opt/local-like layout: bin/, lib/wine/, share/wine/)
# into a self-contained runtime that runs on machines without MacPorts.
#
# - copies every non-system dylib the Mach-O files depend on into wine/lib and
#   rewrites the load commands to @rpath
# - bundles GStreamer.framework and its plugins when GSTREAMER=true, then points
#   winegstreamer.so/winedmo.so at the copy inside the runtime
# - writes a relocatable MoltenVK ICD manifest for Wine's Vulkan loader
# - optionally bakes in DXMT's Windows DLLs + winemetal.so
# - removes host LC_RPATHs and ad-hoc signs every Mach-O file
#
# Usage: package.sh <stage-dir> <out-dir>
# Env:   FLAVOR, WINE_VERSION, DXMT_VERSION, DXMT_URL, DXMT_SHA256, DXMT_FPS,
#        PATCH_EXTRAS, TAG, RUNTIME_REVISION, GSTREAMER, OVERLAY_SHA,
#        RUNNER_LABEL, GSTREAMER_FRAMEWORK (optional source framework),
#        PREFIX (default /opt/local)
set -euo pipefail

STAGE="${1:?usage: package.sh <stage-dir> <out-dir>}"
OUT="${2:?usage: package.sh <stage-dir> <out-dir>}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH_ROOT="$SCRIPT_DIR/../patches"
# shellcheck source=patch-groups.sh
source "$SCRIPT_DIR/patch-groups.sh"

FLAVOR="${FLAVOR:-devel}"
WINE_VERSION="${WINE_VERSION:-unknown}"
DXMT_VERSION="${DXMT_VERSION:-none}"
DXMT_FPS="${DXMT_FPS:-false}"
RUNTIME_REVISION="${RUNTIME_REVISION:-1}"
case "$RUNTIME_REVISION" in
  '' | *[!0-9]*) echo "package.sh: RUNTIME_REVISION must be a positive integer" >&2; exit 1 ;;
esac
if [ "$RUNTIME_REVISION" -lt 1 ]; then
  echo "package.sh: RUNTIME_REVISION must be at least 1" >&2
  exit 1
fi
GSTREAMER="${GSTREAMER:-true}"
OVERLAY_SHA="${OVERLAY_SHA:-unknown}"
RUNNER_LABEL="${RUNNER_LABEL:-unknown}"
PREFIX="${PREFIX:-/opt/local}"
PATCH_EXTRAS="$(normalize_patch_extras "${PATCH_EXTRAS:-}")"
PATCH_PROFILE="${PATCH_EXTRAS:-base}"
PATCH_SUFFIX="$(patch_extras_suffix "$PATCH_EXTRAS")"
WORK="${WORK:-$(mktemp -d)}"
mkdir -p "$WORK"

gstreamer_enabled() {
  case "${GSTREAMER:-false}" in
    true|TRUE|1|yes|YES) return 0 ;;
    *) return 1 ;;
  esac
}

WINE="$OUT/wine"
rm -rf "$OUT"
mkdir -p "$OUT" "$WINE"
cp -a "$STAGE"/. "$WINE"/
mkdir -p "$WINE/lib" "$WINE/share/wine"
chmod -R u+w "$WINE"

# MacPorts sometimes installs absolute symlinks (bin/wine -> /opt/local/...).
# Rebase them onto the runtime so the archive stays relocatable.
python3 - "$WINE" <<'PY'
import os
import sys

root = os.path.abspath(sys.argv[1])
prefixes = ("/opt/local/", "/usr/local/")
rewritten = 0
for dirpath, dirnames, filenames in os.walk(root):
    for name in dirnames + filenames:
        path = os.path.join(dirpath, name)
        if not os.path.islink(path):
            continue
        target = os.readlink(path)
        for prefix in prefixes:
            if target.startswith(prefix):
                replacement = os.path.join(root, target[len(prefix):])
                relative = os.path.relpath(replacement, dirpath)
                os.remove(path)
                os.symlink(relative, path)
                rewritten += 1
                break
print("rewrote %d absolute symlinks" % rewritten)
PY

# GStreamer is a framework, not a normal dylib: copying only the libraries
# breaks plugin discovery and the scanner. Keep the whole framework together so
# GStreamer can resolve its own Versions/1.0/lib and gstreamer-1.0 paths.
if ! gstreamer_enabled; then
  rm -rf "$WINE/lib/GStreamer.framework"
fi
if gstreamer_enabled; then
  GST_FRAMEWORK_DEST="$WINE/lib/GStreamer.framework"
  GST_FRAMEWORK_SRC=""
  if [ ! -d "$GST_FRAMEWORK_DEST" ]; then
    for candidate in \
      "${GSTREAMER_FRAMEWORK:-}" \
      "$STAGE/lib/GStreamer.framework" \
      "/Library/Frameworks/GStreamer.framework" \
      "$PREFIX/Library/Frameworks/GStreamer.framework"; do
      [ -n "$candidate" ] || continue
      if [ -d "$candidate" ]; then
        GST_FRAMEWORK_SRC="$candidate"
        break
      fi
    done
    if [ -z "$GST_FRAMEWORK_SRC" ]; then
      echo "GSTREAMER=true but no GStreamer.framework was found" >&2
      echo "looked in the stage, /Library/Frameworks, and $PREFIX/Library/Frameworks" >&2
      exit 1
    fi
    echo "== bundling GStreamer.framework from $GST_FRAMEWORK_SRC"
    cp -a "$GST_FRAMEWORK_SRC" "$WINE/lib/"
    chmod -R u+w "$GST_FRAMEWORK_DEST"
  else
    echo "== using staged GStreamer.framework"
  fi
  mkdir -p "$WINE/share/wine/licenses"
  cp "$SCRIPT_DIR/../vendor/licenses/GStreamer-LGPL-2.1.txt" \
    "$WINE/share/wine/licenses/GStreamer-LGPL-2.1.txt"
fi

COPIED_LIST="$WORK/copied.txt"
: > "$COPIED_LIST"

is_copied() { grep -qxF "$1" "$COPIED_LIST"; }
mark_copied() { echo "$1" >> "$COPIED_LIST"; }

# Print the LC_RPATH entries of a Mach-O file, one per line.
rpaths_of() {
  otool -l "$1" 2>/dev/null | awk '/cmd LC_RPATH/ { getline; getline; sub(/^[ \t]+/, ""); print $2 }'
}

has_rpath() {
  local rpaths
  # Capture first: `otool -l | grep -q` lets grep exit early, otool gets
  # SIGPIPE, and `set -o pipefail` turns a successful match into failure.
  rpaths="$(rpaths_of "$1")"
  grep -qxF "$2" <<< "$rpaths"
}

# Remove every LC_RPATH that points into the build host. The dependency walk
# below rewrites all libraries to @rpath, and the explicit loader paths added
# later make the bundled copies resolvable. A GStreamer.framework LC_RPATH is
# also host-local: the framework is relocated into wine/lib.
remove_host_rpaths() {
  local file="$1" rp
  while IFS= read -r rp; do
    [ -n "$rp" ] || continue
    case "$rp" in
      "$PREFIX"/* | /usr/local/* | /Library/Frameworks/GStreamer.framework/*)
        install_name_tool -delete_rpath "$rp" "$file" >/dev/null
        ;;
    esac
  done < <(rpaths_of "$file" | sort -u)
}

# Rewrite every host-local dylib dependency of $1 to @rpath and copy the
# dependency (and its own dependencies) into wine/lib.
bundle_deps() {
  local file="$1" dep base deps
  file -b "$file" 2>/dev/null | grep -q "Mach-O" || return 0
  deps="$(otool -L "$file" | tail -n +2 | awk '{print $1}')"
  while IFS= read -r dep; do
    [ -n "$dep" ] || continue
    # A framework binary may still record the build-host framework path.
    # Rewrite it to the relative framework rpath added below.
    case "$dep" in
      /Library/Frameworks/GStreamer.framework/*)
        if gstreamer_enabled && [ -d "$WINE/lib/GStreamer.framework" ]; then
          install_name_tool -change "$dep" "@rpath/$(basename "$dep")" "$file"
        fi
        continue
        ;;
    esac
    case "$dep" in
      "$PREFIX"/* | /usr/local/*) ;;
      *) continue ;;
    esac
    # App-managed framework: leave the /Library/Frameworks path alone.
    case "$dep" in
      *.framework/*) continue ;;
    esac
    base="$(basename "$dep")"
    if ! is_copied "$base"; then
      mark_copied "$base"
      cp -L "$dep" "$WINE/lib/$base"
      chmod u+w "$WINE/lib/$base"
      install_name_tool -id "@rpath/$base" "$WINE/lib/$base"
      # Transitive @rpath references are resolved against the rpaths of the
      # image that declares them, so every bundled dylib needs @loader_path.
      has_rpath "$WINE/lib/$base" "@loader_path" \
        || install_name_tool -add_rpath "@loader_path" "$WINE/lib/$base"
      bundle_deps "$WINE/lib/$base"
    fi
    install_name_tool -change "$dep" "@rpath/$base" "$file"
  done <<< "$deps"
}

MACHO_LIST="$WORK/machos.txt"
: > "$MACHO_LIST"
while IFS= read -r f; do
  if file -b "$f" 2>/dev/null | grep -q "Mach-O"; then
    echo "$f" >> "$MACHO_LIST"
  fi
done < <(find "$WINE/bin" "$WINE/lib" -type f)

echo "== bundling dylibs referenced by $(wc -l < "$MACHO_LIST" | tr -d ' ') Mach-O files"
while IFS= read -r f; do
  bundle_deps "$f"
done < "$MACHO_LIST"

# Libraries Wine loads with dlopen("libfoo.dylib") are invisible to otool.
# dyld resolves those through the caller's LC_RPATH, so copying them into
# wine/lib is enough (win32u.so has @loader_path/../../).
for pattern in \
  'libfreetype*.dylib' \
  'libgnutls*.dylib' \
  'libSDL2*.dylib' \
  'libvulkan*.dylib' \
  'libMoltenVK*.dylib' \
  'libpcap*.dylib' \
  'libinotify*.dylib'; do
  for f in "$PREFIX"/lib/$pattern; do
    [ -e "$f" ] || continue
    base="$(basename "$f")"
    if is_copied "$base"; then continue; fi
    mark_copied "$base"
    cp -L "$f" "$WINE/lib/$base"
    chmod u+w "$WINE/lib/$base"
    install_name_tool -id "@rpath/$base" "$WINE/lib/$base"
    has_rpath "$WINE/lib/$base" "@loader_path" \
      || install_name_tool -add_rpath "@loader_path" "$WINE/lib/$base"
    bundle_deps "$WINE/lib/$base"
  done
done

# bundle_deps and the dlopen list above add files that were not in the original
# Mach-O list. Rebuild it so the host-rpath pass also covers those copies.
: > "$MACHO_LIST"
while IFS= read -r f; do
  if file -b "$f" 2>/dev/null | grep -q "Mach-O"; then
    echo "$f" >> "$MACHO_LIST"
  fi
done < <(find "$WINE/bin" "$WINE/lib" -type f)

# Drop build-host LC_RPATHs now that all dependencies live in the runtime.
# The original /opt/local/lib paths are harmless on the build machine but point
# at nothing on a clean Mac and make a "self-contained" claim misleading.
echo "== removing host LC_RPATHs"
while IFS= read -r f; do
  remove_host_rpaths "$f"
done < "$MACHO_LIST"

# Point the media modules at the framework inside the runtime. The modules live
# in lib/wine/x86_64-unix, so ../../ is lib/.
if gstreamer_enabled && [ -d "$WINE/lib/GStreamer.framework" ]; then
  GST_RPATH="@loader_path/../../GStreamer.framework/Libraries"
  for module in winegstreamer.so winedmo.so; do
    f="$WINE/lib/wine/x86_64-unix/$module"
    [ -f "$f" ] || continue
    has_rpath "$f" "$GST_RPATH" || install_name_tool -add_rpath "$GST_RPATH" "$f"
  done
fi

# Make sure the unix libraries can find wine/lib (bin/wine already carries
# @loader_path/../lib from Wine's own build).
while IFS= read -r bin; do
  file -b "$bin" 2>/dev/null | grep -q "Mach-O" || continue
  has_rpath "$bin" "@loader_path/../../" \
    || install_name_tool -add_rpath "@loader_path/../../" "$bin"
done < <(find "$WINE/lib/wine" -type f -path "*-unix/*" 2>/dev/null)

# Executables in bin/ also load bundled dylibs directly. wineserver links
# libinotify, and its original LC_RPATH is the host's /opt/local/lib. Seed the
# runtime-relative lib directory so the bundled copy is found after extraction.
while IFS= read -r bin; do
  file -b "$bin" 2>/dev/null | grep -q "Mach-O" || continue
  has_rpath "$bin" "@loader_path/../lib" \
    || install_name_tool -add_rpath "@loader_path/../lib" "$bin"
done < <(find "$WINE/bin" -type f 2>/dev/null)

if [ "$DXMT_VERSION" != "none" ]; then
  echo "== baking DXMT $DXMT_VERSION"
  : "${DXMT_URL:?DXMT_URL is required when DXMT_VERSION != none}"
  curl -fL --retry 3 -o "$WORK/dxmt.tar.gz" "$DXMT_URL"
  if [ -n "${DXMT_SHA256:-}" ]; then
    echo "$DXMT_SHA256  $WORK/dxmt.tar.gz" | shasum -a 256 -c -
  else
    echo "warning: DXMT_SHA256 not set; using downloaded bytes as-is" >&2
  fi
  rm -rf "$WORK/dxmt" && mkdir -p "$WORK/dxmt"
  tar -xf "$WORK/dxmt.tar.gz" -C "$WORK/dxmt"
  # Upstream DXMT tarballs unpack to vX.Y/ at the top level. Vintner's
  # patched DXMT tarball keeps the same layout under an extra dxmt/
  # directory. Accept both without coupling the runtime build to the
  # producer's archive prefix.
  SRC="$(find "$WORK/dxmt" -type d -name "v$DXMT_VERSION" -print -quit)"
  [ -n "$SRC" ] || SRC="$WORK/dxmt"
  for dll in d3d10core.dll d3d11.dll dxgi.dll nvngx.dll winemetal.dll; do
    test -f "$SRC/x86_64-windows/$dll" || { echo "DXMT $dll missing" >&2; exit 1; }
    cp "$SRC/x86_64-windows/$dll" "$WINE/lib/wine/x86_64-windows/$dll"
  done
  test -f "$SRC/x86_64-unix/winemetal.so" || { echo "DXMT winemetal.so missing" >&2; exit 1; }
  cp "$SRC/x86_64-unix/winemetal.so" "$WINE/lib/wine/x86_64-unix/winemetal.so"
  chmod u+w "$WINE/lib/wine/x86_64-unix/winemetal.so"
fi

# The Vulkan loader only understands absolute or home-relative ICD paths in
# its manifest. Use one relative to this file; the launcher can expose it via
# VK_ICD_FILENAMES, and tools that search wine/share/vulkan find it in place.
if [ -f "$WINE/lib/libMoltenVK.dylib" ]; then
  echo "== writing MoltenVK ICD manifest"
  mkdir -p "$WINE/share/vulkan/icd.d"
  cat > "$WINE/share/vulkan/icd.d/MoltenVK_icd.json" <<'EOF'
{
    "file_format_version" : "1.0.0",
    "ICD": {
        "library_path": "../../../lib/libMoltenVK.dylib",
        "api_version" : "1.4.0",
        "is_portability_driver" : true
    }
}
EOF
fi

echo "== ad-hoc signing"
while IFS= read -r f; do
  [ -L "$f" ] && continue
  file -b "$f" 2>/dev/null | grep -q "Mach-O" || continue
  codesign --force --sign - "$f" >/dev/null 2>&1 || true
done < <(find "$WINE/bin" "$WINE/lib" -type f)
xattr -cr "$WINE" 2>/dev/null || true

PATCHES=()
while IFS= read -r file; do
  PATCHES+=("$(basename "$file")")
done < <(patch_files_for_group "$PATCH_ROOT" base)
if [ -n "$PATCH_EXTRAS" ]; then
  for group in anticheat performance game; do
    case ",$PATCH_EXTRAS," in
      *",$group,"*) ;;
      *) continue ;;
    esac
    [ -d "$PATCH_ROOT/$group" ] \
      || { echo "package.sh: missing patch group directory: $group" >&2; exit 1; }
    while IFS= read -r file; do
      PATCHES+=("$(basename "$file")")
    done < <(patch_files_for_group "$PATCH_ROOT" "$group")
  done
fi
PATCH_JSON="$(printf '    "%s",\n' "${PATCHES[@]}" | sed '$ s/,$//')"
if gstreamer_enabled; then GSTREAMER_JSON=true; else GSTREAMER_JSON=false; fi
if [ "$DXMT_FPS" = "true" ]; then DXMT_FPS_JSON=true; else DXMT_FPS_JSON=false; fi

cat > "$WINE/share/wine/build-info.json" <<EOF
{
  "schema": 1,
  "flavor": "${FLAVOR}",
  "wine": "${WINE_VERSION}",
  "dxmt": "${DXMT_VERSION}",
  "inProcessFPS": ${DXMT_FPS_JSON},
  "nativeDockIcon": true,
  "nativeGameMode": true,
  "patchProfile": "${PATCH_PROFILE}",
  "gstreamer": ${GSTREAMER_JSON},
  "overlay": "${OVERLAY_SHA}",
  "runner": "${RUNNER_LABEL}",
  "patches": [
${PATCH_JSON}
  ],
  "built_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
EOF
cp "$WINE/share/wine/build-info.json" "$OUT/build-info.json"

# The per-game application-bundle helper is part of the runtime, so the
# launcher can select the bundle loader without shipping Wine-specific logic.
install -m 0755 "$SCRIPT_DIR/vintner-gamemode.sh" "$WINE/bin/vintner-gamemode"

if [ -z "${TAG:-}" ]; then
  if [ "$FLAVOR" = "crossover" ]; then
    TAG="wine-${WINE_VERSION}-crossover-${CROSSOVER_VERSION:-unknown}"
  else
    TAG="wine-${WINE_VERSION}-${FLAVOR}${PATCH_SUFFIX}"
  fi
  if [ "$DXMT_VERSION" != "none" ]; then
    TAG="$TAG-dxmt-${DXMT_VERSION}"
  fi
  if [ "$RUNTIME_REVISION" -gt 1 ]; then
    TAG="$TAG-r${RUNTIME_REVISION}"
  fi
fi

echo "== packing $TAG.tar.xz"
if command -v xz >/dev/null 2>&1; then
  # libarchive's -J is single-threaded. xz -T0 uses the runner's cores for the
  # 500 MB+ runtime archive; the result is ordinary .tar.xz and remains
  # compatible with every consumer.
  ( cd "$OUT" && COPYFILE_DISABLE=1 tar --no-xattrs -cf - wine | xz -T0 -6 -c > "$TAG.tar.xz" )
else
  ( cd "$OUT" && COPYFILE_DISABLE=1 tar --no-xattrs -cJf "$TAG.tar.xz" wine )
fi
( cd "$OUT" && shasum -a 256 "$TAG.tar.xz" > "$TAG.tar.xz.sha256" )

# Ready-to-paste entry for a launcher's wine-runtimes.json manifest.
SHA256="$(awk '{print $1}' "$OUT/$TAG.tar.xz.sha256")"
REPO="${GITHUB_REPOSITORY:-OWNER/REPO}"
python3 - "$OUT/manifest-entry.json" "$REPO" "$TAG" "$SHA256" \
  "$WINE_VERSION" "$FLAVOR" "$DXMT_VERSION" "$PATCH_PROFILE" \
  "$RUNTIME_REVISION" "$DXMT_FPS" <<'PY'
import json
import sys

path, repo, tag, sha, wine, flavor, dxmt, profile, revision, in_process_fps = sys.argv[1:11]
display = "Wine %s %s" % (wine, flavor)
if profile != "base":
    display += " (%s)" % profile
if dxmt != "none":
    display += " + DXMT %s" % dxmt
display += " (Vintner)"

entry = {
    "id": tag[len("wine-"):],
    "track": "vintner-%s" % flavor if profile == "base"
             else "vintner-%s-%s" % (flavor, profile.replace(",", "-")),
    "displayName": display,
    "version": wine,
    "revision": int(revision),
    "sha256": sha,
    "remoteURL": "https://github.com/%s/releases/download/%s/%s.tar.xz" % (repo, tag, tag),
    "archive": {"winePathInArchive": "wine"},
    # The base runtime is the sane default; optional groups are experiments.
    "recommended": profile == "base",
    "patchProfile": profile,
}
if flavor != "crossover":
    # The MacPorts overlay applies the native base patches. The legacy
    # CrossOver build script still applies only the DXMT pair.
    entry["nativeAudioFollow"] = True
    entry["nativeDockIcon"] = True
    entry["nativeGameMode"] = True
if dxmt != "none":
    entry["renderBackend"] = "dxmt"
    entry["bundledDXMT"] = True
if in_process_fps == "true":
    entry["inProcessFPS"] = True

with open(path, "w", encoding="utf-8") as fp:
    json.dump(entry, fp, ensure_ascii=False, indent=2)
    fp.write("\n")
PY

echo "== packaged"
ls -lh "$OUT"/"$TAG".tar.xz "$OUT"/"$TAG".tar.xz.sha256 "$OUT/manifest-entry.json"
du -sh "$WINE"
