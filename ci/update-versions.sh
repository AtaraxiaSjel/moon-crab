#!/usr/bin/env bash
# Refresh nix/versions.json from the latest GitHub releases, then print the
# diff. Every entry is pinned by tag + SRI hash; a changed tag without its
# hash would break the build, so both are fetched here, never by hand.
#
# Usage: ci/update-versions.sh [--check]
#   --check exits 1 when versions.json would change (for CI gating).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSIONS="$ROOT/nix/versions.json"

need() { command -v "$1" >/dev/null 2>&1 || { echo "missing: $1" >&2; exit 1; }; }
need jq
need nix

# Latest non-prerelease tag of owner/repo.
latest_tag() {
  local repo="$1" tag
  tag="$(gh api "repos/$repo/releases/latest" --jq .tag_name 2>/dev/null)" \
    || tag="$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" | jq -r .tag_name)"
  printf '%s' "$tag"
}

# SRI hash of a release asset URL (what fetchurl wants).
asset_hash() {
  nix store prefetch-file --json "$1" | jq -r .hash
}

# SRI hash of a GitHub repo at a rev (what fetchFromGitHub wants).
rev_hash() {
  nix store prefetch-file --unpack --json "https://github.com/$1/archive/$2.tar.gz" | jq -r .hash
}

# Rewrite one versions.json entry, keeping field order stable.
set_entry() {
  local key="$1" json="$2" tmp
  tmp="$(mktemp)"
  jq --argjson e "$json" --arg k "$key" '.[$k] = $e' "$VERSIONS" > "$tmp"
  mv "$tmp" "$VERSIONS"
}

# Commit rev of a repo at a ref (what fetchFromGitHub wants).
ref_rev() {
  gh api "repos/$1/commits/$2" --jq .sha 2>/dev/null \
    || curl -fsSL "https://api.github.com/repos/$1/commits/$2" | jq -r .sha
}

# Source build pinned by tag + rev + NAR hash (fetchFromGitHub). The pin may
# sit ahead of the latest release (HEAD fixes upstream has not released yet —
# e.g. lumen's steamrt64 peerauth fix), so this only moves forward when a
# newer release tag appears and never back down to the tag's rev.
pin_source() {
  local key="$1" repo="$2" tag cur_tag rev hash entry
  tag="$(latest_tag "$repo")"
  cur_tag="$(jq -r --arg k "$key" '.[$k].tag' "$VERSIONS")"
  if [ "$tag" = "$cur_tag" ]; then
    echo "$key: already at $tag (rev may be ahead of the release)"
    return 0
  fi
  rev="$(ref_rev "$repo" "$tag")"
  hash="$(rev_hash "$repo" "$rev")"
  entry="$(jq -n \
    --arg owner "${repo%%/*}" --arg repo "${repo##*/}" \
    --arg tag "$tag" --arg rev "$rev" --arg version "${tag#v}" \
    --arg hash "$hash" \
    '{owner:$owner,repo:$repo,tag:$tag,rev:$rev,version:$version,hash:$hash}')"
  set_entry "$key" "$entry"
  echo "$key: $tag $rev $hash"
}

pin_release() {
  local key="$1" repo="$2" asset="$3"
  local tag url hash version entry
  tag="$(latest_tag "$repo")"
  url="https://github.com/$repo/releases/download/$tag/$asset"
  hash="$(asset_hash "$url")"
  version="${tag#v}"
  entry="$(jq -n \
    --arg owner "${repo%%/*}" --arg repo "${repo##*/}" \
    --arg tag "$tag" --arg version "$version" \
    --arg asset "$asset" --arg hash "$hash" \
    '{owner:$owner,repo:$repo,tag:$tag,version:$version,asset:$asset,hash:$hash}')"
  set_entry "$key" "$entry"
  echo "$key: $tag $hash"
}

echo "== upstream =="
OLD="$(cat "$VERSIONS")"

# slssteam is a source build: pin the tag's commit rev + its NAR hash
# (fetchFromGitHub), not a release asset.
SLS_TAG="$(latest_tag AceSLS/SLSsteam)"
SLS_REV="$(ref_rev AceSLS/SLSsteam "$SLS_TAG")"
SLS_HASH="$(rev_hash AceSLS/SLSsteam "$SLS_REV")"
set_entry "slssteam" "$(jq -n \
  --arg tag "$SLS_TAG" --arg rev "$SLS_REV" --arg version "$SLS_TAG" --arg hash "$SLS_HASH" \
  '{owner:"AceSLS",repo:"SLSsteam",tag:$tag,rev:$rev,version:$version,hash:$hash}')"
echo "slssteam: $SLS_TAG $SLS_REV $SLS_HASH"

# lumen and luatools are source builds whose pins may sit ahead of the latest
# release (see pin_source): the steamrt64 fixes landed on main after v2.9.
pin_source "lumen" "swwayps/lumen"
pin_source "luatools" "swwayps/luatools-moon"
pin_source "cloudredirect-moon" "swwayps/cloudredirect-moon"
pin_release "assella" "niwia/ASSella" "ASSella.AppImage"
pin_source "artitux" "Lumice/artitux"

# artitux builds via rustPlatform.importCargoLock against the Cargo.lock copy
# in nix/packages/, so refresh that copy from the pinned source — checked
# against the hash pin_source just wrote, so the copy can never drift from
# the source the build actually uses.
ARTITUX_FETCH="$(nix store prefetch-file --unpack --json "https://github.com/Lumice/artitux/archive/$(jq -r '.artitux.rev' "$VERSIONS").tar.gz")"
if [ "$(jq -r .hash <<<"$ARTITUX_FETCH")" != "$(jq -r '.artitux.hash' "$VERSIONS")" ]; then
  echo "artitux: prefetched source does not match the pinned hash" >&2
  exit 1
fi
cp "$(jq -r .storePath <<<"$ARTITUX_FETCH")/Cargo.lock" "$ROOT/nix/packages/artitux-cargo.lock"
echo "artitux: Cargo.lock refreshed"

# slsteam-moon is a source build too: pin the tag's commit rev + its NAR
# hash (fetchFromGitHub), not the release zip.
MOON_TAG="$(latest_tag swwayps/slsteam-moon)"
MOON_VER="${MOON_TAG#v}"
MOON_REV="$(ref_rev swwayps/slsteam-moon "$MOON_TAG")"
MOON_HASH="$(rev_hash swwayps/slsteam-moon "$MOON_REV")"
set_entry "slsteam-moon" "$(jq -n \
  --arg tag "$MOON_TAG" --arg rev "$MOON_REV" --arg version "$MOON_VER" --arg hash "$MOON_HASH" \
  '{owner:"swwayps",repo:"slsteam-moon",tag:$tag,rev:$rev,version:$version,hash:$hash}')"
echo "slsteam-moon: $MOON_TAG $MOON_REV $MOON_HASH"

if [ "${1:-}" = "--check" ]; then
  old_tmp="$(mktemp)"
  new_tmp="$(mktemp)"
  printf '%s\n' "$OLD" > "$old_tmp"
  cat "$VERSIONS" > "$new_tmp"
  if ! diff "$old_tmp" "$new_tmp" >/dev/null; then
    echo "versions.json is stale — run ci/update-versions.sh" >&2
    rm -f "$old_tmp" "$new_tmp"
    exit 1
  fi
  rm -f "$old_tmp" "$new_tmp"
  echo "versions.json is current"
else
  old_tmp="$(mktemp)"
  new_tmp="$(mktemp)"
  printf '%s\n' "$OLD" > "$old_tmp"
  cat "$VERSIONS" > "$new_tmp"
  diff "$old_tmp" "$new_tmp" || true
  rm -f "$old_tmp" "$new_tmp"
fi
