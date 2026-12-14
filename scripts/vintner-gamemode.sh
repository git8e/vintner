#!/bin/bash
# Build the per-game macOS application bundle used by the Vintner runtime.
#
# The bundle gives the Wine process a real CFBundleExecutable, so LaunchServices
# can use the game name/icon and macOS can enable Game Mode when the game is
# fullscreen.  Wine keeps its own bin/wine binary; the launcher only selects
# this bundle's loader for game launches.
#
# Usage:
#   vintner-gamemode --exe <windows-exe> --name <name> --key <stable-key>
#                    [--icon <AppIcon.icns>] [--game-mode 0|1] [--root <wine-root>]
#
# Prints the bundle loader path on stdout.  The bundle is cached and rebuilt
# when the runtime loader, the name, the icon or the Game Mode flag changes.
set -euo pipefail

ROOT=""
EXE=""
NAME=""
KEY=""
ICON=""
GAME_MODE=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --exe) EXE="${2:-}"; shift 2 ;;
        --name) NAME="${2:-}"; shift 2 ;;
        --key) KEY="${2:-}"; shift 2 ;;
        --icon) ICON="${2:-}"; shift 2 ;;
        --game-mode) GAME_MODE="${2:-0}"; shift 2 ;;
        --root) ROOT="${2:-}"; shift 2 ;;
        *) echo "vintner-gamemode: unknown argument: $1" >&2; exit 2 ;;
    esac
done

if [ -z "$ROOT" ]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
fi

UNIX_DIR="$ROOT/lib/wine/x86_64-unix"
WIN64_DIR="$ROOT/lib/wine/x86_64-windows"
WIN32_DIR="$ROOT/lib/wine/i386-windows"
LOADER="$UNIX_DIR/wine"

[ -f "$LOADER" ] || { echo "vintner-gamemode: missing $LOADER" >&2; exit 1; }
[ -d "$WIN64_DIR" ] || { echo "vintner-gamemode: missing $WIN64_DIR" >&2; exit 1; }

if [ -z "$NAME" ]; then
    NAME="$(basename "${EXE:-Wine Game}")"
    NAME="${NAME%.*}"
fi
[ -n "$NAME" ] || NAME="Wine Game"

if [ -z "$KEY" ]; then
    KEY="$(printf '%s\n%s\n' "$EXE" "$NAME" | shasum -a 256 | awk '{print $1}' | cut -c1-16)"
fi
[ -n "$KEY" ] || { echo "vintner-gamemode: empty bundle key" >&2; exit 1; }

# The .app folder is user-visible in Finder but not in the Dock.  Keep the
# real display name in Info.plist; only remove path separators here.
SAFE_NAME="$(printf '%s' "$NAME" | tr '/:\\' '---' | tr -d '\r\n')"
[ -n "$SAFE_NAME" ] || SAFE_NAME="Wine Game"

GAME_DIR="$ROOT/GameMode"
APP="$GAME_DIR/$SAFE_NAME-$KEY.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
STAMP_DIR="$GAME_DIR/.stamps"
STAMP="$STAMP_DIR/$KEY"

if [ "$GAME_MODE" != "0" ] && [ "$GAME_MODE" != "1" ]; then
    echo "vintner-gamemode: --game-mode must be 0 or 1" >&2
    exit 2
fi

ICON_VALUE=""
if [ -n "$ICON" ] && [ -f "$ICON" ]; then
    ICON_VALUE="$(stat -f '%m:%z' "$ICON" 2>/dev/null || true)"
fi
LOADER_VALUE="$(stat -f '%m:%z' "$LOADER" 2>/dev/null || true)"
STAMP_VALUE="$(printf '%s\n%s\n%s\n%s\n%s\n%s\n%s\n' \
    "1" "$NAME" "$KEY" "$GAME_MODE" "$ICON_VALUE" "$LOADER_VALUE" "$APP" \
    | shasum -a 256 | awk '{print $1}')"

if [ -x "$MACOS/wine" ] && [ -f "$CONTENTS/Info.plist" ] \
   && [ -f "$STAMP" ] && [ "$(cat "$STAMP")" = "$STAMP_VALUE" ]; then
    printf '%s\n' "$MACOS/wine"
    exit 0
fi

rm -rf "$APP"
mkdir -p "$MACOS" "$RESOURCES" "$STAMP_DIR"

# Wine's unix loader resolves the unix modules next to itself and PE builtins
# through the real runtime lib tree.  Hard links keep the executable path
# inside the bundle while still sharing the runtime files (and allow the loader
# to re-exec itself without leaving the bundle).
while IFS= read -r -d '' entry; do
    base="$(basename "$entry")"
    if [ -L "$entry" ]; then
        ln -s "$(readlink "$entry")" "$MACOS/$base"
    else
        ln -f "$entry" "$MACOS/$base" 2>/dev/null || cp -p "$entry" "$MACOS/$base"
    fi
done < <(find "$UNIX_DIR" -maxdepth 1 \( -type f -o -type l \) -print0)

ln -sfn . "$MACOS/x86_64-unix"
ln -sfn ../../../../lib/wine/x86_64-windows "$MACOS/x86_64-windows"
if [ -d "$WIN32_DIR" ]; then
    ln -sfn ../../../../lib/wine/i386-windows "$MACOS/i386-windows"
fi

# These links cover Wine's bin/lib/share lookups from the loader location.
ln -sfn ../../../lib "$CONTENTS/lib"
ln -sfn ../../../bin "$CONTENTS/bin"
ln -sfn ../../../share "$CONTENTS/share"
ln -sfn ../../bin "$APP/bin"
ln -sfn ../../lib "$APP/lib"
ln -sfn ../../share "$APP/share"

# The unix modules carry an rpath of @loader_path/../../.  From Contents/MacOS
# that is the .app root, so the runtime dylibs (FreeType and its dependencies,
# GStreamer, ...) must be reachable there as well as through Contents/lib.
for entry in "$ROOT"/lib/*; do
    base="$(basename "$entry")"
    [ "$base" = "wine" ] && continue
    ln -sfn "../../lib/$base" "$APP/$base"
done

if [ -n "$ICON" ] && [ -f "$ICON" ]; then
    cp -p "$ICON" "$RESOURCES/AppIcon.icns"
fi

PLIST="$CONTENTS/Info.plist"
plutil -create xml1 "$PLIST"
plutil -insert CFBundleName -string "$NAME" "$PLIST"
plutil -insert CFBundleDisplayName -string "$NAME" "$PLIST"
plutil -insert CFBundleIdentifier -string "com.github.git8e.whisky-yaagl.gamemode.$KEY" "$PLIST"
plutil -insert CFBundleExecutable -string "wine" "$PLIST"
plutil -insert CFBundlePackageType -string "APPL" "$PLIST"
plutil -insert CFBundleVersion -string "1" "$PLIST"
plutil -insert CFBundleShortVersionString -string "1.0" "$PLIST"
plutil -insert NSHighResolutionCapable -bool true "$PLIST"
# LSUIElement keeps the helper processes (cmd, wineboot, steam) from each
# claiming a Dock tile.  winemac.drv changes the policy to Regular only in the
# process whose executable is the game, then bounces that one tile until its
# first window is visible.
plutil -insert LSUIElement -bool true "$PLIST"
if [ -f "$RESOURCES/AppIcon.icns" ]; then
    plutil -insert CFBundleIconFile -string "AppIcon" "$PLIST"
fi
if [ "$GAME_MODE" = "1" ]; then
    plutil -insert LSApplicationCategoryType -string "public.app-category.games" "$PLIST"
    plutil -insert LSSupportsGameMode -bool true "$PLIST"
    plutil -insert GCSupportsGameMode -bool true "$PLIST"
fi

printf '%s' "$STAMP_VALUE" > "$STAMP"

# LaunchServices registration is not needed to start the process; the bundle's
# Info.plist is read directly from the executable path.  Register in the
# background so a busy LaunchServices database can never stall game startup.
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [ -x "$LSREGISTER" ]; then
    ("$LSREGISTER" -f "$APP" >/dev/null 2>&1 &) || true
fi

printf '%s\n' "$MACOS/wine"
