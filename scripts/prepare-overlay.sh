#!/bin/bash
# Copy the vendored Gcenx MacPorts overlay, or clone a requested upstream
# revision, and add the DXMT patches plus any selected optional patch groups.
#
# Usage: prepare-overlay.sh <overlay-dir>
# Env:   FLAVOR=devel|staging|stable
#        WINE_VERSION=<resolved version, e.g. 11.23>
#        PATCH_EXTRAS=<comma-separated groups: anticheat,performance,game>
#        OVERLAY_REPO=https://github.com/Gcenx/macports-wine.git
#        OVERLAY_REF=<commit or branch, empty = use vendor/macports-wine>
#
# The optional groups exist only for the WineHQ 11.23 `devel` tree. Staging
# layers its own patchset over the same files and has not been validated yet,
# so requesting a group there fails instead of producing a mislabeled build.
set -euo pipefail

OVERLAY_DIR="${1:?usage: prepare-overlay.sh <overlay-dir>}"
FLAVOR="${FLAVOR:-devel}"
OVERLAY_REPO="${OVERLAY_REPO:-https://github.com/Gcenx/macports-wine.git}"
OVERLAY_REF="${OVERLAY_REF:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH_ROOT="$SCRIPT_DIR/../patches"
VENDOR_OVERLAY="$SCRIPT_DIR/../vendor/macports-wine"
# shellcheck source=patch-groups.sh
source "$SCRIPT_DIR/patch-groups.sh"
PATCH_EXTRAS="$(normalize_patch_extras "${PATCH_EXTRAS:-}")"

if [ -n "$PATCH_EXTRAS" ] && { [ "$FLAVOR" != "devel" ] || [ "${WINE_VERSION:-}" != "11.23" ]; }; then
  echo "prepare-overlay.sh: optional patch groups require devel + Wine 11.23" >&2
  exit 1
fi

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
if [ -n "$OVERLAY_REF" ]; then
  git clone "$OVERLAY_REPO" "$OVERLAY_DIR"
  git -C "$OVERLAY_DIR" fetch --depth 1 origin "$OVERLAY_REF"
  git -C "$OVERLAY_DIR" checkout --detach FETCH_HEAD
  git -C "$OVERLAY_DIR" rev-parse HEAD > "$OVERLAY_DIR/COMMIT"
else
  [ -d "$VENDOR_OVERLAY" ] || {
    echo "prepare-overlay.sh: vendored overlay missing: $VENDOR_OVERLAY" >&2
    exit 1
  }
  [ -f "$VENDOR_OVERLAY/COMMIT" ] || {
    echo "prepare-overlay.sh: vendored overlay has no COMMIT file" >&2
    exit 1
  }
  cp -a "$VENDOR_OVERLAY" "$OVERLAY_DIR"
fi
echo "overlay at $(cat "$OVERLAY_DIR/COMMIT")"

cp "$PATCH_ROOT/base/0014-winemac-DXMT-export.diff" "$FILES_DIR/0900-winemac-DXMT-export.diff"
cp "$PATCH_ROOT/base/0015-winemetal-new-stub.diff" "$FILES_DIR/0901-winemetal-new-stub.diff"
cp "$PATCH_ROOT/base/0016-winecoreaudio-follow-default-output.diff" \
  "$FILES_DIR/0902-winecoreaudio-follow-default-output.diff"
cp "$PATCH_ROOT/base/0017-winemac-native-app-icon.diff" \
  "$FILES_DIR/0903-winemac-native-app-icon.diff"
cp "$PATCH_ROOT/base/0018-imm32-ime-caret-position.diff" \
  "$FILES_DIR/0904-imm32-ime-caret-position.diff"
cp "$PATCH_ROOT/base/0021-winemac-ime-fallback.diff" \
  "$FILES_DIR/0905-winemac-ime-fallback.diff"
cp "$PATCH_ROOT/base/0020-winemac-launch-bounce.diff" \
  "$FILES_DIR/0906-winemac-launch-bounce.diff"
cp "$PATCH_ROOT/base/0022-winecoreaudio-default-output-poll.diff" \
  "$FILES_DIR/0907-winecoreaudio-default-output-poll.diff"
cp "$PATCH_ROOT/base/0023-loader-early-dock-tile.diff" \
  "$FILES_DIR/0908-loader-early-dock-tile.diff"
cp "$PATCH_ROOT/base/0024-winemac-program-controlled-titlebar.diff" \
  "$FILES_DIR/0909-winemac-program-controlled-titlebar.diff"

EXTRA_NAMES=""
if [ -n "$PATCH_EXTRAS" ]; then
  # Fixed order keeps 1006 (configure) before 1007, and the game group last;
  # the group names in the tag are sorted separately.
  for group in anticheat performance game; do
    case ",$PATCH_EXTRAS," in
      *",$group,"*) ;;
      *) continue ;;
    esac
    [ -d "$PATCH_ROOT/$group" ] \
      || { echo "prepare-overlay.sh: missing patch group directory: $group" >&2; exit 1; }
    while IFS= read -r file; do
      name="$(basename "$file")"
      cp "$file" "$FILES_DIR/$name"
      EXTRA_NAMES="${EXTRA_NAMES}${EXTRA_NAMES:+ }$name"
    done < <(patch_files_for_group "$PATCH_ROOT" "$group")
  done
fi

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
        out.append(indent + "0901-winemetal-new-stub.diff \\")
        out.append(indent + "0902-winecoreaudio-follow-default-output.diff \\")
        out.append(indent + "0903-winemac-native-app-icon.diff \\")
        out.append(indent + "0904-imm32-ime-caret-position.diff \\")
        out.append(indent + "0905-winemac-ime-fallback.diff \\")
        out.append(indent + "0906-winemac-launch-bounce.diff \\")
        out.append(indent + "0907-winecoreaudio-default-output-poll.diff \\")
        out.append(indent + "0908-loader-early-dock-tile.diff \\")
        out.append(indent + "0909-winemac-program-controlled-titlebar.diff")
        inserted = True
    else:
        out.append(line)

if not inserted:
    sys.exit("anchor not found")

with open(path, "w", encoding="utf-8") as fp:
    fp.write("\n".join(out) + "\n")
PY
fi

FIRST_EXTRA="${EXTRA_NAMES%% *}"
if [ -n "$EXTRA_NAMES" ] && ! grep -q "$FIRST_EXTRA" "$PORTFILE"; then
  python3 - "$PORTFILE" $EXTRA_NAMES <<'PY'
import sys

path, extras = sys.argv[1], sys.argv[2:]
with open(path, encoding="utf-8") as fp:
    lines = fp.read().splitlines()

index = next(
    (i for i, line in enumerate(lines) if "0909-winemac-program-controlled-titlebar.diff" in line),
    None,
)
if index is None:
    sys.exit("0909 patch anchor not found")

anchor = lines[index]
indent = anchor[: len(anchor) - len(anchor.lstrip())]
if not anchor.rstrip().endswith("\\"):
    lines[index] = anchor.rstrip() + " \\"

for offset, name in enumerate(extras):
    suffix = " \\" if offset != len(extras) - 1 else ""
    lines.insert(index + 1 + offset, indent + name + suffix)

with open(path, "w", encoding="utf-8") as fp:
    fp.write("\n".join(lines) + "\n")
PY
fi

# Optional compiler cache. Keep it as a MacPorts variant so dependency
# resolution sees it in the index; a Portfile conditional on an environment
# variable is not reliable here because portindex and the install phase do not
# necessarily evaluate the Portfile with the same environment.
#
# MacPorts' configure.ccache covers the host CC/CXX/OBJC. Wine's PE side is
# built by winegcc with the llvm-mingw clang from --with-mingw, so wrap that
# compiler too. The wrapper's name must end in "clang": Wine's configure only
# treats --with-mingw as a clang-compatible compiler in that case.
if ! grep -q "variant ccache" "$PORTFILE"; then
  mkdir -p "$FILES_DIR/ccache-bin"
  cat > "$FILES_DIR/ccache-bin/clang" <<'EOF'
#!/bin/sh
exec /opt/local/bin/ccache /opt/local/libexec/llvm-mingw/bin/clang "$@"
EOF
  chmod +x "$FILES_DIR/ccache-bin/clang"

  # The wrapper is rewritten for each build, so its mtime changes. Hash its
  # contents instead; otherwise every PE object would miss the cache.
  ccache_env=""
  if [ -n "${VINTNER_CCACHE_DIR:-}" ]; then
    ccache_env="    configure.env-append    CCACHE_DIR=${VINTNER_CCACHE_DIR}
    build.env-append        CCACHE_DIR=${VINTNER_CCACHE_DIR}
"
  fi
  cat >> "$PORTFILE" <<EOF

# Vintner CI/development opt-in. scripts/build-macports.sh selects this
# variant only when VINTNER_CCACHE=1; a normal MacPorts install is unaffected.
variant ccache description "Use ccache for host and PE compilation" {
    depends_build-append    port:ccache
    configure.ccache        yes
    configure.args-append   --with-mingw=\${filespath}/ccache-bin/clang
    configure.env-append    CCACHE_COMPRESS=1
    configure.env-append    CCACHE_COMPILERCHECK=content
    build.env-append        CCACHE_COMPRESS=1
    build.env-append        CCACHE_COMPILERCHECK=content
${ccache_env}}
EOF
fi

echo "--- patchfiles block ---"
grep -n -A10 "patchfiles-append" "$PORTFILE" | head -24
echo "--- ccache variant ---"
grep -n -A8 "variant ccache" "$PORTFILE"
