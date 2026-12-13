#!/bin/bash
# Build a DXMT release with Vintner's in-process FPS unlock patch.
#
# Usage: build-dxmt-fps.sh <dxmt-src> <output-dir> <version>
#
# Expects toolchains/wine and toolchains/llvm-darwin under <dxmt-src>, and
# x86_64-w64-mingw32-{gcc,g++,ar,strip,windres} on PATH.

set -euo pipefail

SRC="${1:?dxmt source directory required}"
OUT="${2:?output directory required}"
VERSION="${3:-0.81}"
PATCH="${PATCH_FILE:-patches/dxmt/0001-fps-unlock.diff}"

cd "$SRC"

if ! git apply --check "$PATCH" 2>/dev/null; then
  if git apply --reverse --check "$PATCH" 2>/dev/null; then
    echo "DXMT FPS patch already applied"
  else
    echo "DXMT FPS patch does not apply" >&2
    exit 1
  fi
else
  git apply "$PATCH"
fi

rm -rf build-dxmt "$OUT/install"
meson setup --cross-file build-win64.txt \
  -Denable_nvapi=true -Denable_nvngx=true \
  -Dnative_llvm_path=toolchains/llvm-darwin \
  -Dwine_install_path=toolchains/wine \
  build-dxmt --buildtype release --prefix "$OUT/install" --strip
meson compile -C build-dxmt
meson install -C build-dxmt

STAGE="$OUT/dxmt/v$VERSION"
rm -rf "$OUT/dxmt"
mkdir -p "$STAGE"
cp -R "$OUT/install/x86_64-windows" "$STAGE/"
cp -R "$OUT/install/x86_64-unix" "$STAGE/"

test -f "$STAGE/x86_64-windows/d3d11.dll"
test -f "$STAGE/x86_64-windows/dxgi.dll"
test -f "$STAGE/x86_64-windows/winemetal.dll"
test -f "$STAGE/x86_64-unix/winemetal.so"

TAG="dxmt-v${VERSION}-vintner-fps"
( cd "$OUT" && COPYFILE_DISABLE=1 tar --no-xattrs -czf "$TAG.tar.gz" dxmt )
( cd "$OUT" && shasum -a 256 "$TAG.tar.gz" > "$TAG.tar.gz.sha256" )
ls -lh "$OUT/$TAG.tar.gz" "$OUT/$TAG.tar.gz.sha256"
