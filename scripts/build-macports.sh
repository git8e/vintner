#!/bin/bash
# Install a Wine port through MacPorts, then stage only the files that make up
# the runtime (bin/, lib/wine/, share/wine/).
#
# Usage: build-macports.sh <port-name> <stage-dir>
# Env:   GSTREAMER=true|false (default true)
#        GSTREAMER_FRAMEWORK (default: MacPorts prefix or system /Library)
#        VINTNER_CCACHE=1 (select the +ccache variant; default off)
set -euo pipefail

PORT="${1:?usage: build-macports.sh <port-name> <stage-dir>}"
STAGE="${2:?usage: build-macports.sh <port-name> <stage-dir>}"
PORT_BIN="${PORT_BIN:-/opt/local/bin/port}"
GSTREAMER="${GSTREAMER:-true}"
CCACHE_ENABLED="${VINTNER_CCACHE:-0}"
CCACHE_DIR="${VINTNER_CCACHE_DIR:-${TMPDIR:-/tmp}/vintner-ccache}"
# MacPorts' own ccache support prefixes CC/CXX/OBJC with "ccache"; make sure
# the binary is on PATH. prepare-overlay.sh adds the +ccache variant, and this
# script selects it only when VINTNER_CCACHE=1.
SUDO=(sudo env PATH="/opt/local/bin:/opt/local/sbin:$PATH")

if [ "$CCACHE_ENABLED" = "1" ]; then
  echo "== compiler cache: $CCACHE_DIR"
  mkdir -p "$CCACHE_DIR"
  # A restored cache is owned by the runner, but MacPorts drops privileges to
  # macportsuser for the build. Allow that user to update the restored files.
  sudo chmod -R a+rwX "$CCACHE_DIR" || true
  conf=/opt/local/etc/macports/macports.conf
  if [ -w "$conf" ] || sudo test -w "$conf"; then
    # macports.conf is read when the port process starts, before the
    # Portfile's configure.ccache setting creates and initializes the cache.
    sudo sed -i '' \
      -e '/^[[:space:]]*ccache_dir[[:space:]]/d' \
      -e '/^[[:space:]]*ccache_size[[:space:]]/d' "$conf"
    printf '\nccache_dir %s\nccache_size 4G\n' "$CCACHE_DIR" | sudo tee -a "$conf" >/dev/null
  else
    echo "warning: $conf not writable; ccache_dir may fall back to the MacPorts default" >&2
  fi
fi

dump_build_log() {
  local log
  log="$(ls -t /opt/local/var/macports/logs/*/"$PORT"/main.log 2>/dev/null | head -1 || true)"
  if [ -n "$log" ]; then
    echo "== $PORT build failed; last 300 lines of $log" >&2
    tail -n 300 "$log" >&2 || true
  else
    echo "== $PORT build failed; no MacPorts main.log found" >&2
  fi
}

install_port() {
  if ! "${SUDO[@]}" "$PORT_BIN" install "$@"; then
    dump_build_log
    return 1
  fi
}

VARIANTS=()
if [ "$GSTREAMER" = "true" ]; then
  VARIANTS+=(+gstreamer)
fi
if [ "$CCACHE_ENABLED" = "1" ]; then
  VARIANTS+=(+ccache)
fi

echo "== installing $PORT${VARIANTS[*]:+ ${VARIANTS[*]}}"
# wine-stable / wine-staging / wine-devel conflict with each other.
sudo "$PORT_BIN" -q uninstall wine-stable wine-staging wine-devel 2>/dev/null || true
if [ ${#VARIANTS[@]} -gt 0 ]; then
  install_port "$PORT" "${VARIANTS[@]}"
else
  install_port "$PORT"
fi

echo "== staging runtime files"
rm -rf "$STAGE"
mkdir -p "$STAGE/bin" "$STAGE/lib" "$STAGE/share"

# `port contents` prints a "Port <name> contains:" header and indents every
# path with two spaces; strip both before matching.
CONTENTS="$("$PORT_BIN" -q contents "$PORT" | sed -e 's/^[[:space:]]*//' -e '/^\/opt\/local\//!d')"
COUNT=0
while IFS= read -r file; do
  [ -n "$file" ] || continue
  case "$file" in
    /opt/local/bin/* | /opt/local/lib/wine/* | /opt/local/share/wine/*) ;;
    *) continue ;;
  esac
  rel="${file#/opt/local/}"
  mkdir -p "$STAGE/$(dirname "$rel")"
  cp -a "$file" "$STAGE/$rel"
  COUNT=$((COUNT + 1))
done <<< "$CONTENTS"
echo "staged $COUNT files"

# wine-mono / wine-gecko are separate MacPorts ports (the Portfile depends on
# them with port:) so they are not part of `port contents wine-*`.
for bundle in mono gecko; do
  if [ -d "/opt/local/share/wine/$bundle" ]; then
    mkdir -p "$STAGE/share/wine"
    cp -a "/opt/local/share/wine/$bundle" "$STAGE/share/wine/"
  fi
done

# Keep the framework in the stage, not in /Library/Frameworks: layer-2 cache
# hits restore only this tree, and package.sh must be able to bundle GStreamer
# without running MacPorts again.
if [ "$GSTREAMER" = "true" ]; then
  FRAMEWORK="${GSTREAMER_FRAMEWORK:-}"
  if [ -z "$FRAMEWORK" ]; then
    for candidate in \
      "/opt/local/Library/Frameworks/GStreamer.framework" \
      "/Library/Frameworks/GStreamer.framework"; do
      if [ -d "$candidate" ]; then
        FRAMEWORK="$candidate"
        break
      fi
    done
  fi
  if [ -z "$FRAMEWORK" ] || [ ! -d "$FRAMEWORK" ]; then
    echo "staging failed: GStreamer.framework is missing (needed for GSTREAMER=true)" >&2
    echo "looked in /opt/local/Library/Frameworks and /Library/Frameworks" >&2
    exit 1
  fi
  rm -rf "$STAGE/lib/GStreamer.framework"
  cp -a "$FRAMEWORK" "$STAGE/lib/GStreamer.framework"
  echo "staged $(du -sh "$STAGE/lib/GStreamer.framework" | awk '{print $1}') GStreamer.framework from $FRAMEWORK"
fi

test -x "$STAGE/bin/wine" || { echo "staging failed: bin/wine missing" >&2; exit 1; }
test -d "$STAGE/lib/wine" || { echo "staging failed: lib/wine missing" >&2; exit 1; }

if [ "$CCACHE_ENABLED" = "1" ]; then
  # The cache action runs as the runner user; make the build-owned files
  # readable without leaving the restored tree writable by everyone.
  sudo chmod -R a+rX,go-w "$CCACHE_DIR" || true
  if [ -x /opt/local/bin/ccache ]; then
    CCACHE_DIR="$CCACHE_DIR" /opt/local/bin/ccache -s || true
  fi
fi
