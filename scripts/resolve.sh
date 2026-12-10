#!/bin/bash
# Resolve what to build, and decide whether it is already published.
#
# Env in:  FLAVOR, DXMT (auto|<version>|none), OVERLAY_REF, FORCE,
#          CROSSOVER_VERSION, PATCH_EXTRAS, GITHUB_REPOSITORY, GH_TOKEN
# Output:  wine_version, dxmt_version, dxmt_url, dxmt_sha256, tag,
#          patch_extras, should_build (via $GITHUB_OUTPUT or stdout)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=patch-groups.sh
source "$SCRIPT_DIR/patch-groups.sh"

FLAVOR="${FLAVOR:-devel}"
DXMT_INPUT="${DXMT:-auto}"
OVERLAY_REF="${OVERLAY_REF:-main}"
FORCE="${FORCE:-false}"
CROSSOVER_VERSION="${CROSSOVER_VERSION:-26.3.0}"
PATCH_EXTRAS_INPUT="${PATCH_EXTRAS:-}"
REPO="${GITHUB_REPOSITORY:-}"

emit() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    echo "$1=$2" >> "$GITHUB_OUTPUT"
  else
    echo "$1=$2"
  fi
}

case "$FLAVOR" in
  devel | staging) PORTDIR="wine-devel" ;;
  stable)          PORTDIR="wine-stable" ;;
  crossover)       PORTDIR="" ;;
  *) echo "unknown flavor: $FLAVOR" >&2; exit 1 ;;
esac

if [ "$FLAVOR" = "crossover" ]; then
  # CrossOver source drops are Wine 11.0 at the time of writing. The CrossOver
  # version is the thing that moves, so it is part of the tag.
  WINE_VERSION="11.0"
  PORTFILE_SHA="crossover-${CROSSOVER_VERSION}"
else
  URL="https://raw.githubusercontent.com/Gcenx/macports-wine/${OVERLAY_REF}/emulators/${PORTDIR}/Portfile"
  if ! PORTFILE_TEXT="$(curl -fsSL "$URL" 2>/dev/null)"; then
    # raw.githubusercontent.com can be rate-limited on shared runners; the
    # authenticated contents API is the fallback.
    PORTFILE_TEXT="$(gh api \
      "repos/Gcenx/macports-wine/contents/emulators/${PORTDIR}/Portfile?ref=${OVERLAY_REF}" \
      --jq '.content' | base64 -d)"
  fi
  WINE_VERSION="$(printf '%s\n' "$PORTFILE_TEXT" | awk '/^github.setup[[:space:]]+wine-mirror/ {print $4; exit}')"
  if [ -z "$WINE_VERSION" ]; then
    echo "resolve: could not read wine version from $URL" >&2
    exit 1
  fi
  # The Portfile revision (not just the Wine version) determines configure
  # flags and dependencies, so the build caches are keyed on it.
  PORTFILE_SHA="$(gh api \
    "repos/Gcenx/macports-wine/commits?path=emulators/${PORTDIR}/Portfile&per_page=1" \
    --jq '.[0].sha' 2>/dev/null || true)"
  if [ -z "$PORTFILE_SHA" ]; then
    PORTFILE_SHA="wine-${WINE_VERSION}"
    echo "resolve: could not read Portfile revision; falling back to $PORTFILE_SHA" >&2
  fi
fi

PATCH_EXTRAS="$(normalize_patch_extras "$PATCH_EXTRAS_INPUT")"
if [ -n "$PATCH_EXTRAS" ]; then
  # The optional groups exist only for the WineHQ 11.23 tree. Applying them to
  # staging (own patchset) or stable 11.0 would silently produce a broken or
  # mislabeled runtime, so refuse instead.
  if [ "$FLAVOR" != "devel" ] || [ "$WINE_VERSION" != "11.23" ]; then
    echo "resolve: optional patch groups require flavor=devel and Wine 11.23 (got $FLAVOR/$WINE_VERSION)" >&2
    exit 1
  fi
fi
PATCH_SUFFIX="$(patch_extras_suffix "$PATCH_EXTRAS")"

if [ "$DXMT_INPUT" = "none" ]; then
  DXMT_VERSION="none"
  DXMT_URL=""
  DXMT_SHA256=""
else
  if [ "$DXMT_INPUT" = "auto" ]; then
    RELEASE_URL="https://api.github.com/repos/3Shain/dxmt/releases/latest"
  else
    RELEASE_URL="https://api.github.com/repos/3Shain/dxmt/releases/tags/v${DXMT_INPUT}"
  fi
  if [ -n "${GH_TOKEN:-}" ]; then
    RELEASE_JSON="$(curl -fsSL -H "Authorization: Bearer ${GH_TOKEN}" \
      -H "Accept: application/vnd.github+json" "$RELEASE_URL")"
  else
    RELEASE_JSON="$(curl -fsSL "$RELEASE_URL")"
  fi
  PARSED="$(printf '%s' "$RELEASE_JSON" | python3 -c '
import json, sys
release = json.load(sys.stdin)
version = release["tag_name"].lstrip("v")
name = "dxmt-v%s.tar.gz" % version
asset = next((a for a in release["assets"] if a["name"] == name), None)
if asset is None:
    sys.exit("dxmt asset %s not found" % name)
print(version)
print(asset["browser_download_url"])
')"
  DXMT_VERSION="$(printf '%s\n' "$PARSED" | sed -n '1p')"
  DXMT_URL="$(printf '%s\n' "$PARSED" | sed -n '2p')"
  # Pin the exact bytes used by the build job.
  TMP_TARBALL="$(mktemp)"
  curl -fsSL -o "$TMP_TARBALL" "$DXMT_URL"
  if command -v sha256sum >/dev/null 2>&1; then
    DXMT_SHA256="$(sha256sum "$TMP_TARBALL" | awk '{print $1}')"
  else
    DXMT_SHA256="$(shasum -a 256 "$TMP_TARBALL" | awk '{print $1}')"
  fi
  rm -f "$TMP_TARBALL"
fi

if [ "$FLAVOR" = "crossover" ]; then
  TAG="wine-${WINE_VERSION}-crossover-${CROSSOVER_VERSION}"
else
  TAG="wine-${WINE_VERSION}-${FLAVOR}${PATCH_SUFFIX}"
fi
if [ "$DXMT_VERSION" != "none" ]; then
  TAG="${TAG}-dxmt-${DXMT_VERSION}"
fi

SHOULD_BUILD="true"
if [ "$FORCE" != "true" ] && [ -n "$REPO" ] && gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  SHOULD_BUILD="false"
fi

echo "flavor=$FLAVOR wine=$WINE_VERSION dxmt=$DXMT_VERSION extras=${PATCH_EXTRAS:-base} tag=$TAG build=$SHOULD_BUILD"
emit wine_version "$WINE_VERSION"
emit portfile_sha "$PORTFILE_SHA"
emit dxmt_version "$DXMT_VERSION"
emit dxmt_url "$DXMT_URL"
emit dxmt_sha256 "$DXMT_SHA256"
emit patch_extras "$PATCH_EXTRAS"
emit tag "$TAG"
emit should_build "$SHOULD_BUILD"
