#!/bin/bash
# Clone the Gcenx MacPorts overlay at a pinned revision and add the two DXMT
# patches to the wine Portfile.
#
# Usage: prepare-overlay.sh <overlay-dir>
# Env:   FLAVOR=devel|staging|stable
#        OVERLAY_REPO=https://github.com/Gcenx/macports-wine.git
#        OVERLAY_REF=<commit or branch, empty = default branch>
set -euo pipefail

OVERLAY_DIR="${1:?usage: prepare-overlay.sh <overlay-dir>}"
FLAVOR="${FLAVOR:-devel}"
OVERLAY_REPO="${OVERLAY_REPO:-https://github.com/Gcenx/macports-wine.git}"
OVERLAY_REF="${OVERLAY_REF:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

case "$FLAVOR" in
  devel | staging)
    PORTFILE="$OVERLAY_DIR/emulators/wine-devel/Portfile"
    FILES_DIR="$OVERLAY_DIR/emulators/wine-devel/files"
    ;;
  stable)
    PORTFILE="$OVERLAY_DIR/emulators/wine-stable/Portfile"
    FILES_DIR="$OVERLAY_DIR/emulators/wine-stable/files"
    ;;
  *)
    echo "prepare-overlay.sh: flavor '$FLAVOR' does not use the overlay" >&2
    exit 1
    ;;
esac

rm -rf "$OVERLAY_DIR"
git clone "$OVERLAY_REPO" "$OVERLAY_DIR"
if [ -n "$OVERLAY_REF" ]; then
  git -C "$OVERLAY_DIR" fetch --depth 1 origin "$OVERLAY_REF"
  git -C "$OVERLAY_DIR" checkout --detach FETCH_HEAD
fi
echo "overlay at $(git -C "$OVERLAY_DIR" rev-parse HEAD)"

cp "$SCRIPT_DIR/patches/0014-winemac-DXMT-export.diff" "$FILES_DIR/0900-winemac-DXMT-export.diff"
cp "$SCRIPT_DIR/patches/0015-winemetal-new-stub.diff" "$FILES_DIR/0901-winemetal-new-stub.diff"

ANCHOR="0001-win32u-Enable-host-Vulkan-portability-enumeration.diff"
if ! grep -q "$ANCHOR" "$PORTFILE"; then
  echo "prepare-overlay.sh: patchfiles anchor not found in $PORTFILE" >&2
  exit 1
fi

if ! grep -q "0900-winemac-DXMT-export.diff" "$PORTFILE"; then
  python3 - "$PORTFILE" "$ANCHOR" <<'PY'
import sys

path, anchor = sys.argv[1], sys.argv[2]
with open(path, encoding="utf-8") as fp:
    lines = fp.read().splitlines()

out = []
inserted = False
for line in lines:
    if not inserted and anchor in line:
        indent = line[: len(line) - len(line.lstrip())]
        # The anchor is the last item of its patchfiles-append block, so it
        # needs a continuation backslash before more items can be appended.
        if line.rstrip().endswith("\\"):
            out.append(line)
        else:
            out.append(line + " \\")
        out.append(indent + "0900-winemac-DXMT-export.diff \\")
        out.append(indent + "0901-winemetal-new-stub.diff")
        inserted = True
    else:
        out.append(line)

if not inserted:
    sys.exit("anchor not found")

with open(path, "w", encoding="utf-8") as fp:
    fp.write("\n".join(out) + "\n")
PY
fi

echo "--- patchfiles block ---"
grep -n -A6 "patchfiles-append" "$PORTFILE" | head -20
