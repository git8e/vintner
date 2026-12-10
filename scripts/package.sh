#!/bin/bash
# Turn a staged Wine tree (/opt/local-like layout: bin/, lib/wine/, share/wine/)
# into a self-contained runtime that runs on machines without MacPorts.
#
# - copies every non-system dylib the Mach-O files depend on into wine/lib and
#   rewrites the load commands to @rpath
# - keeps /Library/Frameworks/GStreamer.framework references untouched: the app
#   installs that framework at runtime and patches winegstreamer.so itself
# - optionally bakes in DXMT's Windows DLLs + winemetal.so
# - ad-hoc signs every Mach-O file
#
# Usage: package.sh <stage-dir> <out-dir>
# Env:   FLAVOR, WINE_VERSION, DXMT_VERSION, DXMT_URL, DXMT_SHA256,
#        PATCH_EXTRAS, TAG, GSTREAMER, OVERLAY_SHA, RUNNER_LABEL,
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
GSTREAMER="${GSTREAMER:-false}"
OVERLAY_SHA="${OVERLAY_SHA:-unknown}"
RUNNER_LABEL="${RUNNER_LABEL:-unknown}"
PREFIX="${PREFIX:-/opt/local}"
PATCH_EXTRAS="$(normalize_patch_extras "${PATCH_EXTRAS:-}")"
PATCH_PROFILE="${PATCH_EXTRAS:-base}"
PATCH_SUFFIX="$(patch_extras_suffix "$PATCH_EXTRAS")"
WORK="${WORK:-$(mktemp -d)}"
mkdir -p "$WORK"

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

COPIED_LIST="$WORK/copied.txt"
: > "$COPIED_LIST"

is_copied() { grep -qxF "$1" "$COPIED_LIST"; }
mark_copied() { echo "$1" >> "$COPIED_LIST"; }

# Print the LC_RPATH entries of a Mach-O file, one per line.
rpaths_of() {
  otool -l "$1" 2>/dev/null | awk '/cmd LC_RPATH/ { getline; getline; sub(/^[ \t]+/, ""); print $2 }'
}

has_rpath() {
  rpaths_of "$1" | grep -qxF "$2"
}

# Rewrite every host-local dylib dependency of $1 to @rpath and copy the
# dependency (and its own dependencies) into wine/lib.
bundle_deps() {
  local file="$1" dep base deps
  file -b "$file" 2>/dev/null | grep -q "Mach-O" || return 0
  deps="$(otool -L "$file" | tail -n +2 | awk '{print $1}')"
  while IFS= read -r dep; do
    [ -n "$dep" ] || continue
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
  SRC="$WORK/dxmt/v$DXMT_VERSION"
  [ -d "$SRC" ] || SRC="$WORK/dxmt"
  for dll in d3d10core.dll d3d11.dll dxgi.dll nvngx.dll winemetal.dll; do
    test -f "$SRC/x86_64-windows/$dll" || { echo "DXMT $dll missing" >&2; exit 1; }
    cp "$SRC/x86_64-windows/$dll" "$WINE/lib/wine/x86_64-windows/$dll"
  done
  test -f "$SRC/x86_64-unix/winemetal.so" || { echo "DXMT winemetal.so missing" >&2; exit 1; }
  cp "$SRC/x86_64-unix/winemetal.so" "$WINE/lib/wine/x86_64-unix/winemetal.so"
  chmod u+w "$WINE/lib/wine/x86_64-unix/winemetal.so"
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

cat > "$WINE/share/wine/build-info.json" <<EOF
{
  "schema": 1,
  "flavor": "${FLAVOR}",
  "wine": "${WINE_VERSION}",
  "dxmt": "${DXMT_VERSION}",
  "patchProfile": "${PATCH_PROFILE}",
  "gstreamer": ${GSTREAMER},
  "overlay": "${OVERLAY_SHA}",
  "runner": "${RUNNER_LABEL}",
  "patches": [
${PATCH_JSON}
  ],
  "built_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
EOF
cp "$WINE/share/wine/build-info.json" "$OUT/build-info.json"

if [ -z "${TAG:-}" ]; then
  if [ "$FLAVOR" = "crossover" ]; then
    TAG="wine-${WINE_VERSION}-crossover-${CROSSOVER_VERSION:-unknown}"
  else
    TAG="wine-${WINE_VERSION}-${FLAVOR}${PATCH_SUFFIX}"
  fi
  if [ "$DXMT_VERSION" != "none" ]; then
    TAG="$TAG-dxmt-${DXMT_VERSION}"
  fi
fi

echo "== packing $TAG.tar.xz"
( cd "$OUT" && COPYFILE_DISABLE=1 tar --no-xattrs -cJf "$TAG.tar.xz" wine )
( cd "$OUT" && shasum -a 256 "$TAG.tar.xz" > "$TAG.tar.xz.sha256" )

# Ready-to-paste entry for a launcher's wine-runtimes.json manifest.
SHA256="$(awk '{print $1}' "$OUT/$TAG.tar.xz.sha256")"
REPO="${GITHUB_REPOSITORY:-OWNER/REPO}"
python3 - "$OUT/manifest-entry.json" "$REPO" "$TAG" "$SHA256" \
  "$WINE_VERSION" "$FLAVOR" "$DXMT_VERSION" "$PATCH_PROFILE" <<'PY'
import json
import sys

path, repo, tag, sha, wine, flavor, dxmt, profile = sys.argv[1:9]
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
    "revision": 1,
    "sha256": sha,
    "remoteURL": "https://github.com/%s/releases/download/%s/%s.tar.xz" % (repo, tag, tag),
    "archive": {"winePathInArchive": "wine"},
    # The base runtime is the sane default; optional groups are experiments.
    "recommended": profile == "base",
    "patchProfile": profile,
}
if dxmt != "none":
    entry["renderBackend"] = "dxmt"
    entry["bundledDXMT"] = True

with open(path, "w", encoding="utf-8") as fp:
    json.dump(entry, fp, ensure_ascii=False, indent=2)
    fp.write("\n")
PY

echo "== packaged"
ls -lh "$OUT"/"$TAG".tar.xz "$OUT"/"$TAG".tar.xz.sha256 "$OUT/manifest-entry.json"
du -sh "$WINE"
