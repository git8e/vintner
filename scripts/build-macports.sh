#!/bin/bash
# Install a Wine port through MacPorts, then stage only the files that make up
# the runtime (bin/, lib/wine/, share/wine/).
#
# Usage: build-macports.sh <port-name> <stage-dir>
# Env:   GSTREAMER=true|false (default true)
#        GSTREAMER_FRAMEWORK (default: MacPorts prefix or system /Library)
set -euo pipefail

PORT="${1:?usage: build-macports.sh <port-name> <stage-dir>}"
STAGE="${2:?usage: build-macports.sh <port-name> <stage-dir>}"
PORT_BIN="${PORT_BIN:-/opt/local/bin/port}"
GSTREAMER="${GSTREAMER:-true}"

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
  if ! sudo "$PORT_BIN" install "$@"; then
    dump_build_log
    return 1
  fi
}

if [ "$GSTREAMER" = "true" ]; then
  echo "== installing $PORT +gstreamer"
  # wine-stable / wine-staging / wine-devel conflict with each other.
  sudo "$PORT_BIN" -q uninstall wine-stable wine-staging wine-devel 2>/dev/null || true
  install_port "$PORT" +gstreamer
else
  echo "== installing $PORT"
  sudo "$PORT_BIN" -q uninstall wine-stable wine-staging wine-devel 2>/dev/null || true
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
