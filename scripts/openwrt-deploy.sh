#!/usr/bin/env bash
set -euo pipefail

flake_ref="$1"
age_identity="$2"
host="$3"
action="$4"
target="${5:-}"
shift $(($# >= 5 ? 5 : 4))

case "${action}" in
  compile | diff | deploy) ;;
  *)
    printf 'openwrt only accepts compile, diff, or deploy as its action\n' >&2
    exit 2
    ;;
esac

system="$(nix eval --impure --raw --expr builtins.currentSystem)"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

nix build "${flake_ref}#legacyPackages.${system}.openwrt.${host}" \
  --extra-experimental-features 'nix-command flakes' \
  --out-link "${tmp}/deployer"

export AGE_IDENTITY="${age_identity/#\~/$HOME}"
if [ -n "${target}" ]; then
  exec "${tmp}/deployer/bin/openwrt-${host}" "${action}" "${target}" "$@"
fi
exec "${tmp}/deployer/bin/openwrt-${host}" "${action}" "$@"
