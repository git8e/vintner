#!/bin/bash
# Sanity-check a packaged runtime before it is uploaded or published.
#
# Usage: verify.sh <out-dir>
# Env:   DXMT_VERSION (none to skip the DXMT checks)
#        PATCH_EXTRAS (comma-separated optional groups; empty = base build)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=patch-groups.sh
source "$SCRIPT_DIR/patch-groups.sh"

OUT="${1:?usage: verify.sh <out-dir>}"
DXMT_VERSION="${DXMT_VERSION:-none}"
PATCH_EXTRAS="$(normalize_patch_extras "${PATCH_EXTRAS:-}")"
WINE="$OUT/wine"

fail() { echo "verify: $*" >&2; exit 1; }
has_group() { has_patch_group "$PATCH_EXTRAS" "$1"; }

# macOS `strings` only scans 7-bit text, so a WCHAR literal such as
# L"WINE_HOYO_STUB" is invisible to it. Search the raw PE/Mach-O bytes for the
# UTF-16LE encoding instead.
has_wide_string() {
  python3 - "$1" "$2" <<'PY'
import sys
path, needle = sys.argv[1], sys.argv[2]
with open(path, "rb") as fp:
    data = fp.read()
sys.exit(0 if needle.encode("utf-16le") in data else 1)
PY
}

# Print the LC_RPATH entries of a Mach-O file, one per line.
rpaths_of() {
  otool -l "$1" 2>/dev/null | awk '/cmd LC_RPATH/ { getline; getline; sub(/^[ \t]+/, ""); print $2 }'
}

has_rpath() {
  local rpaths
  rpaths="$(rpaths_of "$1")"
  grep -qxF "$2" <<< "$rpaths"
}

# Resolve an @rpath library name against the locations present in the runtime.
rpath_library_exists() {
  local base="$1"
  local candidate
  for candidate in \
    "$WINE/lib/$base" \
    "$WINE/lib/wine/x86_64-unix/$base" \
    "$WINE/lib/GStreamer.framework/Libraries/$base" \
    "$WINE/lib/GStreamer.framework/Versions/1.0/lib/$base"; do
    [ -f "$candidate" ] && return 0
  done
  return 1
}

# Look for a narrow C string in the raw file. Do not pipe a large binary into
# `strings | grep -q`: grep exits on the first match, strings then fails with
# EPIPE, and `pipefail` turns a successful match into a failed check.
has_ansi_string() {
  python3 - "$1" "$2" <<'PY'
import sys
path, needle = sys.argv[1], sys.argv[2]
with open(path, "rb") as fp:
    data = fp.read()
sys.exit(0 if needle.encode("ascii") in data else 1)
PY
}

echo "== layout"
[ -x "$WINE/bin/wine" ] || fail "bin/wine missing"
[ -x "$WINE/bin/vintner-gamemode" ] || fail "bin/vintner-gamemode missing"
[ -f "$WINE/bin/wineserver" ] || fail "bin/wineserver missing"
[ -d "$WINE/lib/wine/x86_64-unix" ] || fail "lib/wine/x86_64-unix missing"
[ -d "$WINE/lib/wine/x86_64-windows" ] || fail "lib/wine/x86_64-windows missing"
[ -f "$WINE/share/wine/build-info.json" ] || fail "build-info.json missing"
python3 - "$WINE/share/wine/build-info.json" "$PATCH_EXTRAS" <<'PY' \
  || fail "build-info.json patchProfile does not match PATCH_EXTRAS"
import json
import sys

info = json.load(open(sys.argv[1], encoding="utf-8"))
expected = sys.argv[2] or "base"
assert info.get("patchProfile") == expected, (info.get("patchProfile"), expected)
PY
GSTREAMER_INFO="$(python3 -c 'import json,sys; print("true" if json.load(open(sys.argv[1], encoding="utf-8")).get("gstreamer") else "false")' "$WINE/share/wine/build-info.json")"

echo "== macdrv_functions export"
MACDRV="$WINE/lib/wine/x86_64-unix/winemac.so"
[ -f "$MACDRV" ] || fail "winemac.so missing"
MACDRV_EXPORTS="$(dyld_info -exports "$MACDRV" 2>/dev/null || nm -gU "$MACDRV" 2>/dev/null || true)"
case "$MACDRV_EXPORTS" in
  *_macdrv_functions*) ;;
  *) fail "winemac.so does not export macdrv_functions (DXMT cannot work)" ;;
esac
echo "ok: winemac.so exports macdrv_functions"

echo "== native runtime features"
if [ "${FLAVOR:-devel}" = "crossover" ]; then
  echo "skip: the legacy CrossOver build applies only the DXMT patches"
else
  COREAUDIO="$WINE/lib/wine/x86_64-unix/winecoreaudio.so"
  [ -f "$COREAUDIO" ] || fail "winecoreaudio.so missing (0016 patch cannot be present)"
  has_ansi_string "$COREAUDIO" "failed to retarget stream" \
    || fail "winecoreaudio.so has no default-output follower (0016 patch not applied?)"
  has_ansi_string "$MACDRV" "WHISKY_DOCK_BOUNCE" \
    || fail "winemac.so has no native Dock startup handling (0017 patch not applied?)"
  has_ansi_string "$MACDRV" "WHISKY_DOCK_CLAIM" \
    || fail "winemac.so has no native Dock claim handling (0017 patch not applied?)"
  has_ansi_string "$MACDRV" "WHISKY_DOCK_GAME" \
    || fail "winemac.so has no per-game Dock tile handling (0020 patch not applied?)"
  has_ansi_string "$WINE/bin/wine" "WHISKY_DOCK_EARLY_OWNER" \
    || fail "wine loader has no early Dock tile handling (0023 patch not applied?)"
  echo "ok: native audio-follow and Dock icon patches compiled in"
fi

echo "== Game Mode bundle"
GM_FAKE="$OUT/.verify-gamemode"
rm -rf "$GM_FAKE"
mkdir -p \
  "$GM_FAKE/bin" \
  "$GM_FAKE/lib/wine/x86_64-unix" \
  "$GM_FAKE/lib/wine/x86_64-windows" \
  "$GM_FAKE/lib/wine/i386-windows" \
  "$GM_FAKE/share/wine/nls"
printf '#!/bin/sh\nexit 0\n' > "$GM_FAKE/lib/wine/x86_64-unix/wine"
chmod +x "$GM_FAKE/lib/wine/x86_64-unix/wine"
touch "$GM_FAKE/bin/helper" "$GM_FAKE/lib/libtest.dylib" \
  "$GM_FAKE/lib/wine/x86_64-windows/winemetal.dll" \
  "$GM_FAKE/share/wine/nls/normnfc.nls"
GM_LOADER="$("$WINE/bin/vintner-gamemode" \
  --exe 'C:\Game.exe' --name TestGame --key verifykey --root "$GM_FAKE")" \
  || fail "vintner-gamemode failed"
GM_APP="$GM_FAKE/GameMode/verifykey/TestGame.app"
[ "$GM_LOADER" = "$GM_APP/Contents/MacOS/wine" ] \
  || fail "vintner-gamemode returned unexpected loader: $GM_LOADER"
[ -x "$GM_LOADER" ] || fail "Game Mode bundle loader is not executable"
[ -f "$GM_APP/Contents/MacOS/../../share/wine/nls/normnfc.nls" ] \
  || fail "Game Mode bundle loader-relative share lookup is broken"
[ -f "$GM_APP/Contents/MacOS/../../lib/libtest.dylib" ] \
  || fail "Game Mode bundle loader-relative lib lookup is broken"
[ -f "$GM_APP/Contents/MacOS/x86_64-windows/winemetal.dll" ] \
  || fail "Game Mode bundle x86_64-windows lookup is broken"
[ -f "$GM_APP/Contents/bin/helper" ] || fail "Game Mode bundle Contents/bin lookup is broken"
[ -f "$GM_APP/lib/libtest.dylib" ] || fail "Game Mode bundle app-root lib lookup is broken"
rm -rf "$GM_FAKE"
echo "ok: Game Mode bundle relative links resolve from the nested layout"

echo "== winemetal module"
[ -f "$WINE/lib/wine/x86_64-windows/winemetal.dll" ] || fail "winemetal.dll missing (0015 patch not applied?)"

echo "== optional patch groups (${PATCH_EXTRAS:-base})"
WDFLDR="$WINE/lib/wine/x86_64-windows/wdfldr.sys"
WDF01000="$WINE/lib/wine/x86_64-windows/wdf01000.sys"
WPPRECORDER="$WINE/lib/wine/x86_64-windows/wpprecorder.sys"
WINE_INF="$WINE/share/wine/wine.inf"
if has_group anticheat; then
  [ -f "$WDFLDR" ] || fail "wdfldr.sys missing (anticheat selected but 1001 did not apply)"
  [ -f "$WDF01000" ] || fail "wdf01000.sys missing (anticheat selected but 1002 did not apply)"
  [ -f "$WPPRECORDER" ] || fail "wpprecorder.sys missing (anticheat selected but 1003 did not apply)"
  grep -q "Wdf01000" "$WINE_INF" \
    || fail "wine.inf has no Wdf01000 service (anticheat selected but 1002 did not apply)"
  echo "ok: wdfldr.sys + wdf01000.sys + wpprecorder.sys present, Wdf01000 service registered"
else
  [ ! -f "$WDFLDR" ] || fail "wdfldr.sys present in a base build (anticheat was not selected)"
  [ ! -f "$WDF01000" ] || fail "wdf01000.sys present in a base build (anticheat was not selected)"
  [ ! -f "$WPPRECORDER" ] || fail "wpprecorder.sys present in a base build (anticheat was not selected)"
  if grep -q "Wdf01000" "$WINE_INF"; then
    fail "wine.inf registers Wdf01000 in a base build (anticheat was not selected)"
  fi
  echo "ok: no KMDF driver modules in base build"
fi

NTDLL="$WINE/lib/wine/x86_64-unix/ntdll.so"
if has_group performance; then
  has_ansi_string "$NTDLL" "WINEMSYNC" \
    || fail "ntdll.so has no WINEMSYNC (performance selected but msync did not apply)"
  echo "ok: msync compiled in"
else
  if has_ansi_string "$NTDLL" "WINEMSYNC"; then
    fail "ntdll.so contains WINEMSYNC in a base build (performance was not selected)"
  fi
  echo "ok: no msync in base build"
fi

KERNELBASE="$WINE/lib/wine/x86_64-windows/kernelbase.dll"
KERNEL32="$WINE/lib/wine/x86_64-windows/kernel32.dll"
WS2_32="$WINE/lib/wine/x86_64-windows/ws2_32.dll"
WINTRUST="$WINE/lib/wine/x86_64-windows/wintrust.dll"
if has_group game; then
  has_wide_string "$KERNELBASE" "WINE_HOYO_STUB" \
    || fail "kernelbase.dll has no HoYoPlay routing (game selected but 1100 did not apply)"
  has_wide_string "$KERNELBASE" "WINE_HOYO_GENSHIN_ARGS" \
    || fail "kernelbase.dll has no Genshin argument routing (game selected but 1101 did not apply)"
  has_wide_string "$KERNELBASE" "--no-sandbox" \
    || fail "kernelbase.dll has no Steam CEF defaults (game selected but 1102 did not apply)"
  has_wide_string "$KERNELBASE" "HoYoProtect" \
    || fail "kernelbase.dll has no HoYoProtect stubs (game selected but 1005 did not apply)"
  has_ansi_string "$WS2_32" "WINE_ENABLE_TIMEOUT_FIX" \
    || fail "ws2_32.dll has no HoYo timeout gate (game selected but 1200 did not apply)"
  has_ansi_string "$WS2_32" "WINE_ENABLE_DISCONNECT" \
    || fail "ws2_32.dll has no HoYo disconnect gate (game selected but 1201 did not apply)"
  has_ansi_string "$WINTRUST" "WINE_DISABLE_CRYPTSTUB" \
    || fail "wintrust.dll has no Star Rail catalog stub (game selected but 1210 did not apply)"
  has_wide_string "$KERNEL32" "PROTON_ENABLE_INT3_HACK" \
    || fail "kernel32.dll has no dispatcher stub (game selected but 1220 did not apply)"
  grep -q "SystemStartOptions.*NOEXECUTE=OPTIN" "$WINE_INF" \
    || fail "wine.inf has no SystemStartOptions (game selected but 1230 did not apply)"
  echo "ok: per-program HoYo/Steam/Star Rail/Endfield/Hololive patches compiled in"
else
  if has_wide_string "$KERNELBASE" "WINE_HOYO_STUB"; then
    fail "kernelbase.dll contains HoYoPlay routing in a base build (game was not selected)"
  fi
  if has_wide_string "$KERNELBASE" "HoYoProtect"; then
    fail "kernelbase.dll contains HoYoProtect stubs in a base build (game was not selected)"
  fi
  echo "ok: no program-specific routing in base build"
fi

if [ "$DXMT_VERSION" != "none" ]; then
  echo "== DXMT $DXMT_VERSION"
  D3D11="$WINE/lib/wine/x86_64-windows/d3d11.dll"
  WM="$WINE/lib/wine/x86_64-windows/winemetal.dll"
  WMSO="$WINE/lib/wine/x86_64-unix/winemetal.so"
  [ -f "$D3D11" ] || fail "d3d11.dll missing"
  [ -f "$WINE/lib/wine/x86_64-windows/dxgi.dll" ] || fail "dxgi.dll missing"
  [ -f "$WMSO" ] || fail "winemetal.so missing"
  file -b "$WMSO" | grep -q "Mach-O" || fail "winemetal.so is not a Mach-O library"
  grep -aq "DXMT" "$D3D11" || fail "d3d11.dll does not look like DXMT"
  # The Wine stub is a few hundred bytes; DXMT's bridge is ~70 KB.
  SIZE="$(stat -f%z "$WM")"
  [ "$SIZE" -gt 40000 ] || fail "winemetal.dll still looks like the Wine stub ($SIZE bytes)"
  if [ "${DXMT_FPS:-false}" = "true" ]; then
    grep -aq "HK4E_FPS_UNLOCK" "$D3D11" \
      || fail "d3d11.dll lacks the in-process HK4e FPS worker"
    echo "ok: in-process HK4e FPS worker present"
  fi
  echo "ok: DXMT d3d11.dll + dxgi.dll + winemetal.dll/.so baked in"
fi

echo "== no host-local dylib or LC_RPATH references"
HOSTDEPS="$OUT/host-deps.txt"
: > "$HOSTDEPS"
while IFS= read -r f; do
  file -b "$f" 2>/dev/null | grep -q "Mach-O" || continue
  DEPS_HITS="$(otool -L "$f" | tail -n +2 | awk '{print $1}' \
    | grep -E '^(/opt/local|/usr/local|/Library/Frameworks/GStreamer\.framework)/' || true)"
  RPATH_HITS="$(rpaths_of "$f" \
    | grep -E '^(/opt/local|/usr/local)/|^/Library/Frameworks/GStreamer\.framework/' || true)"
  if [ -n "$DEPS_HITS$RPATH_HITS" ]; then
    printf '== %s\n%s\n%s\n' "$f" "$DEPS_HITS" "$RPATH_HITS" >> "$HOSTDEPS"
  fi
done < <(find "$WINE/bin" "$WINE/lib" -type f)
if [ -s "$HOSTDEPS" ]; then
  sort -u "$HOSTDEPS" >&2
  fail "runtime references host-only paths"
fi
echo "ok: no /opt/local, /usr/local or host GStreamer paths"

echo "== bundled @rpath dependencies for bin/"
MISSING_RPATHS="$OUT/missing-rpaths.txt"
: > "$MISSING_RPATHS"
while IFS= read -r bin; do
  file -b "$bin" 2>/dev/null | grep -q "Mach-O" || continue
  while IFS= read -r dep; do
    [ -n "$dep" ] || continue
    base="${dep#@rpath/}"
    rpath_library_exists "$base" || echo "$bin -> $dep" >> "$MISSING_RPATHS"
  done < <(otool -L "$bin" | tail -n +2 | awk '{print $1}' | grep '^@rpath/' || true)
done < <(find "$WINE/bin" -type f)
if [ -s "$MISSING_RPATHS" ]; then
  cat "$MISSING_RPATHS" >&2
  fail "binaries reference @rpath libraries missing from wine/lib"
fi
echo "ok: bin @rpath dependencies are bundled"

if [ "$GSTREAMER_INFO" = "true" ]; then
  echo "== bundled GStreamer"
  GST="$WINE/lib/GStreamer.framework"
  GST_RPATH="@loader_path/../../GStreamer.framework/Libraries"
  [ -d "$GST" ] || fail "build-info says gstreamer=true but lib/GStreamer.framework is missing"
  [ -f "$WINE/share/wine/licenses/GStreamer-LGPL-2.1.txt" ] \
    || fail "GStreamer license text is missing from the runtime"
  for relative in \
    Versions/1.0/lib/libgstreamer-1.0.0.dylib \
    Versions/1.0/lib/libgstvideo-1.0.0.dylib \
    Versions/1.0/lib/gstreamer-1.0/libgstcoreelements.dylib \
    Versions/1.0/lib/gstreamer-1.0/libgstlibav.dylib \
    Versions/1.0/libexec/gstreamer-1.0/gst-plugin-scanner; do
    [ -f "$GST/$relative" ] || fail "bundled GStreamer is missing $relative"
  done
  for module in winegstreamer.so winedmo.so; do
    M="$WINE/lib/wine/x86_64-unix/$module"
    [ -f "$M" ] || fail "$module missing while gstreamer=true"
    has_rpath "$M" "$GST_RPATH" \
      || fail "$module lacks the bundled GStreamer rpath"
    while IFS= read -r dep; do
      [ -n "$dep" ] || continue
      base="${dep#@rpath/}"
      rpath_library_exists "$base" || fail "$module cannot resolve $dep"
    done < <(otool -L "$M" | tail -n +2 | awk '{print $1}' | grep '^@rpath/' || true)
  done
  GST_INSPECT="$GST/Commands/gst-inspect-1.0"
  [ -x "$GST_INSPECT" ] || fail "gst-inspect-1.0 missing from bundled framework"
  GST_REGISTRY="$OUT/.verify-gst-registry"
  rm -f "$GST_REGISTRY"
  GST_OUT="$(env -u GST_PLUGIN_SYSTEM_PATH -u GST_PLUGIN_SYSTEM_PATH_1_0 \
    -u GST_PLUGIN_PATH -u GST_PLUGIN_PATH_1_0 -u GST_PLUGIN_SCANNER -u GST_PLUGIN_SCANNER_1_0 \
    -u DYLD_LIBRARY_PATH -u DYLD_FALLBACK_LIBRARY_PATH \
    GST_REGISTRY="$GST_REGISTRY" "$GST_INSPECT" playbin 2>&1)" \
    || fail "bundled GStreamer cannot inspect playbin: $GST_OUT"
  case "$GST_OUT" in
    *GstPlayBin*) ;;
    *) fail "bundled GStreamer did not load playbin: $GST_OUT" ;;
  esac
  rm -f "$GST_REGISTRY"
  echo "ok: GStreamer framework, plugins and scanner are self-contained"
fi

echo "== MoltenVK ICD"
ICD="$WINE/share/vulkan/icd.d/MoltenVK_icd.json"
[ -f "$ICD" ] || fail "MoltenVK_icd.json missing"
python3 - "$ICD" "$WINE/lib/libMoltenVK.dylib" <<'PY' || fail "MoltenVK ICD is not relocatable"
import json, os, sys
manifest, library = sys.argv[1:3]
data = json.load(open(manifest, encoding="utf-8"))
path = data["ICD"]["library_path"]
assert not os.path.isabs(path), path
resolved = os.path.normpath(os.path.join(os.path.dirname(manifest), path))
assert os.path.samefile(resolved, library), (resolved, library)
PY
echo "ok: MoltenVK ICD points inside the runtime"

echo "== wineserver"
SERVER_PREFIX="$OUT/.verify-server"
rm -rf "$SERVER_PREFIX"
mkdir -p "$SERVER_PREFIX"
WINEPREFIX="$SERVER_PREFIX" "$WINE/bin/wineserver" -p \
  || fail "wineserver failed to start (missing bundled dylib or rpath)"
WINEPREFIX="$SERVER_PREFIX" "$WINE/bin/wineserver" -k >/dev/null 2>&1 || true
rm -rf "$SERVER_PREFIX"
echo "ok: wineserver starts with bundled libraries"

echo "== no absolute symlinks"
BADLINKS="$(find "$WINE" -type l -exec sh -c 'for link do target=$(readlink "$link"); case "$target" in /opt/local/*|/usr/local/*) echo "$link -> $target";; esac; done' sh {} +)"
if [ -n "$BADLINKS" ]; then
  echo "$BADLINKS" >&2
  fail "runtime contains symlinks pointing at host paths"
fi
echo "ok: symlinks are relative"

echo "== wine --version"
PREFIX_DIR="$OUT/.verify-prefix"
rm -rf "$PREFIX_DIR"
VERSION_OUT="$(WINEPREFIX="$PREFIX_DIR" WINEDEBUG=-all "$WINE/bin/wine" --version 2>&1)" \
  || fail "wine --version failed: $VERSION_OUT"
rm -rf "$PREFIX_DIR"
echo "ok: $VERSION_OUT"
case "$VERSION_OUT" in
  wine-* | Wine\ version*) ;;
  *) fail "unexpected version output: $VERSION_OUT" ;;
esac
if [ "${WINE_VERSION:-unknown}" != "unknown" ]; then
  case "$VERSION_OUT" in
    *"$WINE_VERSION"*) ;;
    *) fail "expected Wine $WINE_VERSION, got: $VERSION_OUT" ;;
  esac
fi

echo "== archive"
ARCHIVE="$(ls "$OUT"/*.tar.xz 2>/dev/null | head -1)"
[ -n "$ARCHIVE" ] || fail "no .tar.xz produced"
[ -f "$ARCHIVE.sha256" ] || fail "sha256 sidecar missing"
( cd "$OUT" && shasum -a 256 -c "$(basename "$ARCHIVE").sha256" )
tar -tf "$ARCHIVE" | grep -qx "wine/bin/wine" || fail "archive does not contain wine/bin/wine"

echo "== manifest entry"
ENTRY="$OUT/manifest-entry.json"
[ -f "$ENTRY" ] || fail "manifest-entry.json missing"
python3 - "$ENTRY" "$(basename "$ARCHIVE")" <<'PY' || fail "manifest-entry.json is inconsistent"
import json
import sys

path, archive_name = sys.argv[1:3]
entry = json.load(open(path, encoding="utf-8"))
assert entry["sha256"], "sha256 must not be empty"
assert entry["remoteURL"].endswith("/" + archive_name), entry["remoteURL"]
assert entry["archive"]["winePathInArchive"] == "wine"
assert entry["id"] and entry["track"] and entry["version"]
PY
if [ -n "${RUNTIME_REVISION:-}" ]; then
  python3 - "$ENTRY" "$RUNTIME_REVISION" <<'PY' \
    || fail "manifest revision does not match RUNTIME_REVISION"
import json, sys
entry = json.load(open(sys.argv[1], encoding="utf-8"))
assert entry["revision"] == int(sys.argv[2]), (entry["revision"], sys.argv[2])
PY
fi
SIDECAR_SHA="$(awk '{print $1}' "$ARCHIVE.sha256")"
ENTRY_SHA="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1], encoding="utf-8"))["sha256"])' "$ENTRY")"
[ "$SIDECAR_SHA" = "$ENTRY_SHA" ] || fail "manifest sha256 does not match the archive"

echo "verify: all checks passed"
