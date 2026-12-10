#!/bin/bash
# Shared helpers for the optional patch groups.
#
# A group is a directory under patches/:
#   base/         required platform and DXMT integration
#   anticheat/    anti-cheat and kernel-driver compatibility
#   performance/  general performance features (msync)
#   game/         program-specific launcher/game patches, stored per program
#
# Select groups at build time with the comma-separated PATCH_EXTRAS
# environment variable (for example "anticheat,game"). An empty value builds
# the base runtime, which contains no optional patch.

PATCH_GROUP_NAMES="anticheat performance game"

# Print a normalized, sorted, comma-separated group list.
normalize_patch_extras() {
    local raw="${1:-}" item result="" old_ifs

    raw="$(printf '%s' "$raw" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
    if [ -z "$raw" ]; then
        printf '\n'
        return 0
    fi

    old_ifs="$IFS"
    IFS=','
    set -- $raw
    IFS="$old_ifs"

    for item in "$@"; do
        [ -n "$item" ] || continue
        case " $PATCH_GROUP_NAMES " in
            *" $item "*) ;;
            *) echo "unknown patch group: $item (valid: $PATCH_GROUP_NAMES)" >&2; return 1 ;;
        esac
        case ",$result," in
            *",$item,"*) ;;
            *) result="${result:+$result,}$item" ;;
        esac
    done

    printf '%s\n' "$result" | tr ',' '\n' | LC_ALL=C sort | awk 'NF' | paste -sd, -
}

# Print the tag suffix for a normalized group list: "" or "-anticheat-game".
patch_extras_suffix() {
    local extras="$1"
    if [ -z "$extras" ]; then
        printf '\n'
    else
        printf -- '-%s\n' "$(printf '%s' "$extras" | tr ',' '-')"
    fi
}

# Cache-safe group slug: "base" or "anticheat-game" (commas are rejected in
# GitHub Actions cache keys).
patch_extras_slug() {
    local extras="$1"
    if [ -z "$extras" ]; then
        printf 'base\n'
    else
        printf '%s\n' "$(printf '%s' "$extras" | tr ',' '-')"
    fi
}

# Print the patch files of one group, in apply order. A group may provide a
# manifest file listing relative paths; otherwise its top-level files are
# sorted. Nested program directories under game/ are ordered by that manifest.
patch_files_for_group() {
    local root="$1" group="$2" dir

    dir="$root/$group"
    if [ ! -d "$dir" ]; then
        echo "missing patch group directory: $dir" >&2
        return 1
    fi
    if [ -f "$dir/manifest" ]; then
        while IFS= read -r rel; do
            case "$rel" in
                ''|'#'*) continue ;;
            esac
            [ -f "$dir/$rel" ] || {
                echo "missing patch listed in $dir/manifest: $rel" >&2
                return 1
            }
            printf '%s/%s\n' "$dir" "$rel"
        done < "$dir/manifest"
    else
        find "$dir" -maxdepth 1 -type f \( -name '*.patch' -o -name '*.diff' \) | LC_ALL=C sort
    fi
}

# has_patch_group <normalized-extras> <group>
has_patch_group() {
    case ",$1," in
        *",$2,"*) return 0 ;;
        *) return 1 ;;
    esac
}
