#!/bin/bash
# Build Wine from CodeWeavers' published source drop (the tree CrossOver
# 26.3.0 ships), with MacPorts-provided dependencies.
#
# Usage: build-crossover.sh <work-dir> <stage-dir>
# Env:   CROSSOVER_VERSION (default 26.3.0)
#        CROSSOVER_SHA256 (optional; when empty the digest is printed)
#        GSTREAMER=true|false (default true)
#        GSTREAMER_FRAMEWORK (default: MacPorts prefix or system /Library)
set -euo pipefail

WORK="${1:?usage: build-crossover.sh <work-dir> <stage-dir>}"
STAGE="${2:?usage: build-crossover.sh <work-dir> <stage-dir>}"
VERSION="${CROSSOVER_VERSION:-26.3.0}"
GSTREAMER="${GSTREAMER:-true}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH_ROOT="$SCRIPT_DIR/../patches/base"

resolve_gstreamer_framework() {
  if [ -n "${GSTREAMER_FRAMEWORK:-}" ]; then
    printf '%s\n' "$GSTREAMER_FRAMEWORK"
    return 0
  fi
  for candidate in \
    "/opt/local/Library/Frameworks/GStreamer.framework" \
    "/Library/Frameworks/GStreamer.framework"; do
    if [ -d "$candidate" ]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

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

GSTREAMER_ARGS=(--without-ffmpeg --without-gstreamer)
if [ "$GSTREAMER" = "true" ]; then
  FRAMEWORK="$(resolve_gstreamer_framework || true)"
  if [ -z "$FRAMEWORK" ] || [ ! -d "$FRAMEWORK" ]; then
    echo "== installing GStreamer framework through MacPorts"
    sudo /opt/local/bin/port install gstreamer.framework
    FRAMEWORK="$(resolve_gstreamer_framework || true)"
  fi
  if [ -z "$FRAMEWORK" ] || [ ! -x "$FRAMEWORK/Commands/pkg-config" ]; then
    echo "GStreamer pkg-config missing at $FRAMEWORK/Commands/pkg-config" >&2
    exit 1
  fi
  export FFMPEG_CFLAGS="$("$FRAMEWORK/Commands/pkg-config" --cflags libavutil libavformat libavcodec)"
  export FFMPEG_LIBS="$("$FRAMEWORK/Commands/pkg-config" --libs libavutil libavformat libavcodec)"
  export GSTREAMER_CFLAGS="$("$FRAMEWORK/Commands/pkg-config" --cflags gstreamer-1.0 gstreamer-video-1.0 gstreamer-audio-1.0 gstreamer-tag-1.0)"
  export GSTREAMER_LIBS="$("$FRAMEWORK/Commands/pkg-config" --libs gstreamer-1.0 gstreamer-video-1.0 gstreamer-audio-1.0 gstreamer-tag-1.0)"
  GSTREAMER_ARGS=(--with-ffmpeg --with-gstreamer)
fi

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
    "${GSTREAMER_ARGS[@]}" \
    --without-fontconfig \
    --with-freetype \
    --with-gettext \
    --without-gettextpo \
    --without-gphoto \
    --with-gnutls \
    --without-gssapi \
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

if [ "$GSTREAMER" = "true" ]; then
  FRAMEWORK="$(resolve_gstreamer_framework || true)"
  [ -n "$FRAMEWORK" ] && [ -d "$FRAMEWORK" ] \
    || { echo "GStreamer.framework missing" >&2; exit 1; }
  rm -rf "$STAGE/lib/GStreamer.framework"
  cp -a "$FRAMEWORK" "$STAGE/lib/GStreamer.framework"
  echo "staged $(du -sh "$STAGE/lib/GStreamer.framework" | awk '{print $1}') GStreamer.framework from $FRAMEWORK"
fi

test -x "$STAGE/bin/wine" || { echo "install failed: bin/wine missing" >&2; exit 1; }
