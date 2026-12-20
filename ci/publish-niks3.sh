#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "usage: $0 <packages-json>" >&2
  exit 1
}

if [ "$#" -ne 1 ]; then
  usage
fi

packages_json="$1"

if [ -z "${NIKS3_SERVER_URL:-}" ]; then
  echo "::error::NIKS3_SERVER_URL is not set" >&2
  exit 1
fi

if [ -z "${NIKS3_API_TOKEN:-}" ]; then
  echo "::error::NIKS3_API_TOKEN is not set or empty" >&2
  exit 1
fi

system="${SYSTEM:-$(nix eval --raw --impure --expr 'builtins.currentSystem')}"

token_file="$(mktemp "${RUNNER_TEMP:-/tmp}/niks3-auth-token.XXXXXX")"
chmod 600 "$token_file"
cleanup() {
  rm -f "$token_file"
}
trap cleanup EXIT

printf '%s' "$NIKS3_API_TOKEN" > "$token_file"
export NIKS3_AUTH_TOKEN_FILE="$token_file"

config="$(curl -fsS --max-time 30 "$NIKS3_SERVER_URL/api/cache-config")"
substituter="$(printf '%s' "$config" | jq -r '.substituter_url // empty')"
public_keys="$(printf '%s' "$config" | jq -r '(.public_keys // []) | join(" ")')"

if [ -z "$substituter" ]; then
  echo "::error::niks3 cache config has no substituter_url" >&2
  exit 1
fi

if [ -z "$public_keys" ]; then
  echo "::error::niks3 cache config has no public_keys" >&2
  exit 1
fi

if ! jq -e 'type == "array" and length > 0' >/dev/null <<< "$packages_json"; then
  echo "::error::Packages argument must be a non-empty JSON array" >&2
  exit 1
fi

mapfile -t packages < <(printf '%s' "$packages_json" | jq -r '.[]')
if [ "${#packages[@]}" -eq 0 ]; then
  echo "::error::No packages supplied" >&2
  exit 1
fi

outs=()
for pkg in "${packages[@]}"; do
  out="$(nix eval --raw ".#packages.${system}.${pkg}.outPath")"
  if [ -z "$out" ]; then
    echo "::error::Empty outPath for package ${pkg}" >&2
    exit 1
  fi
  outs+=("$out")
done

niks3 push --server-url "$NIKS3_SERVER_URL" --retry-timeout 30m \
  --max-concurrent-uploads 4 --verify-s3-integrity "${outs[@]}"

all_paths=()
for out in "${outs[@]}"; do
  closure="$(nix path-info -r --store "$substituter" "$out")"
  while IFS= read -r path; do
    if [ -n "$path" ]; then
      all_paths+=("$path")
    fi
  done <<< "$closure"
done

if [ "${#all_paths[@]}" -eq 0 ]; then
  echo "::error::No closure paths found in substituter ${substituter}" >&2
  exit 1
fi

printf '%s\n' "${all_paths[@]}" | sort -u | nix store verify --stdin \
  --store "$substituter" --trusted-public-keys "$public_keys"

echo "Published and verified ${#outs[@]} package output(s) to ${NIKS3_SERVER_URL}"
