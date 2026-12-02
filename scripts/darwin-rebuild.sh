#!/usr/bin/env bash
set -euo pipefail

host="$1"
debug="${2:-}"
flags=()
case "${debug}" in
  '') ;;
  debug) flags=(--show-trace --verbose) ;;
  *)
    printf 'darwin only accepts "debug" as its second argument\n' >&2
    exit 2
    ;;
esac

nix build ".#darwinConfigurations.${host}.system" \
  --extra-experimental-features 'nix-command flakes' "${flags[@]}"
sudo -E ./result/sw/bin/darwin-rebuild switch --flake ".#${host}" "${flags[@]}"
