#!/bin/bash
# Build Wine from CodeWeavers' published source drop (the tree CrossOver
# 26.3.0 ships), with MacPorts-provided dependencies.
#
# Usage: build-crossover.sh <work-dir> <stage-dir>
# Env:   CROSSOVER_VERSION (default 26.3.0)
#        CROSSOVER_SHA256 (optional; when empty the digest is printed)
set -euo pipefail

WORK="${1:?usage: build-crossover.sh <work-dir> <stage-dir>}"
STAGE="${2:?usage: build-crossover.sh <work-dir> <stage-dir>}"
VERSION="${CROSSOVER_VERSION:-26.3.0}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH_ROOT="$SCRIPT_DIR/../patches/base"

TARBALL="crossover-sources-${VERSION}.tar.gz"
URL="https://media.codeweavers.com/pub/crossover/source/${TARBALL}"

mkdir -p "$WORK"
cd "$WORK"

if [ ! -f "$TARBALL" ]; then
  echo "== downloading $URL"
  curl -fL --retry 3 -o "$TARBALL" "$URL"
fi
DIGEST="$(shasum -a 256 "$TARBALL" | awk '{print $1}')"
if [ -n "${CROSSOVER_SHA256:-}" ]; then
  if [ "$DIGEST" != "$CROSSOVER_SHA256" ]; then
    echo "crossover source checksum mismatch: expected $CROSSOVER_SHA256 got $DIGEST" >&2
    exit 1
  fi
fi
echo "crossover-sources $VERSION sha256=$DIGEST"

echo "== installing build dependencies through MacPorts"
sudo /opt/local/bin/port -q sync
sudo /opt/local/bin/port install \
  bison \
  flex \
  gettext \
  gettext-runtime \
  gnutls \
  freetype \
  libinotify \
  libpcap \
  libsdl2 \
  vulkan-loader \
  MoltenVK \
  llvm-mingw \
  mingw-w64-wine-gecko-2.47.4 \
  mingw-w64-wine-mono-11.3.0 \
  pkgconfig

echo "== extracting sources/wine"
rm -rf sources/wine
tar -xf "$TARBALL" sources/wine
SRC="$WORK/sources/wine"
test -x "$SRC/configure" || { echo "sources/wine/configure missing" >&2; exit 1; }

echo "== applying DXMT patches"
for p in 0014-winemac-DXMT-export.diff 0015-winemetal-new-stub.diff; do
  ( cd "$SRC" && patch -p1 < "$PATCH_ROOT/$p" )
done

export PATH="/opt/local/bin:/opt/local/sbin:$PATH"
export LDFLAGS="-Wl,-rpath,/opt/local/lib"
# Same workaround as the MacPorts Portfile: pipe2 makes Wine built with
# Xcode 27 crash on macOS 26 and earlier.
export ac_cv_func_pipe2=no

echo "== configure"
( cd "$SRC" && ./configure \
    INSTALL="$SRC/tools/install-sh" \
    --prefix=/opt/local \
    --enable-archs=i386,x86_64 \
    --enable-win64 \
    --without-alsa \
    --without-capi \
    --with-coreaudio \
    --with-cups \
    --without-dbus \
    --without-ffmpeg \
    --without-fontconfig \
    --with-freetype \
    --with-gettext \
    --without-gettextpo \
    --without-gphoto \
    --with-gnutls \
    --without-gssapi \
    --without-gstreamer \
    --with-inotify \
    --without-krb5 \
    --with-mingw=/opt/local/libexec/llvm-mingw/bin/clang \
    --without-netapi \
    --with-opencl \
    --without-opengl \
    --without-oss \
    --with-pcap \
    --with-pcsclite \
    --with-pthread \
    --without-pulse \
    --without-sane \
    --with-sdl \
    --without-udev \
    --without-usb \
    --without-v4l2 \
    --with-vulkan \
    --without-wayland \
    --without-x \
    --disable-tests \
    --disable-winebth_sys )

echo "== make -j$(sysctl -n hw.ncpu)"
( cd "$SRC" && make -j"$(sysctl -n hw.ncpu)" )

echo "== install"
rm -rf "$WORK/destroot"
( cd "$SRC" && make install DESTDIR="$WORK/destroot" )

rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -a "$WORK/destroot/opt/local/." "$STAGE/"

# wine-mono / wine-gecko are separate MacPorts ports that the WineHQ build
# installs into share/wine; the CodeWeavers tree does not ship them.
for bundle in mono gecko; do
  if [ -d "/opt/local/share/wine/$bundle" ]; then
    mkdir -p "$STAGE/share/wine"
    cp -a "/opt/local/share/wine/$bundle" "$STAGE/share/wine/"
  fi
done

test -x "$STAGE/bin/wine" || { echo "install failed: bin/wine missing" >&2; exit 1; }
