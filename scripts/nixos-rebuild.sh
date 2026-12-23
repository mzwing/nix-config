#!/usr/bin/env bash
set -euo pipefail

flake_ref="$1"
action="${2:-switch}"
debug="${3:-}"
host="${4:-}"

case "${action}" in
  boot | switch | test) ;;
  *)
    printf 'nixos only accepts boot, switch, or test as its action\n' >&2
    exit 2
    ;;
esac

flags=()
case "${debug}" in
  '') ;;
  debug) flags=(--verbose --debug) ;;
  *)
    printf 'nixos only accepts "debug" as its debug argument\n' >&2
    exit 2
    ;;
esac

if ((EUID != 0)); then
  flags+=(--sudo)
fi

flake_target="${flake_ref}"
if [[ -n "${host}" ]]; then
  flake_target="${flake_ref}#${host}"
fi

nixos-rebuild \
  --flake "${flake_target}" \
  --show-trace \
  "${flags[@]}" \
  "${action}"
