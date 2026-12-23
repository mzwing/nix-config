#!/usr/bin/env bash
set -euo pipefail

flake_ref="$1"
host="$2"
target="$3"
action="${4:-switch}"
debug="${5:-}"

case "${action}" in
  boot | switch | test) ;;
  *)
    printf 'nixos-remote only accepts boot, switch, or test as its action\n' >&2
    exit 2
    ;;
esac

flags=()
case "${debug}" in
  '') ;;
  debug) flags=(--verbose --debug) ;;
  *)
    printf 'nixos-remote only accepts "debug" as its debug argument\n' >&2
    exit 2
    ;;
esac

ssh_opts=()
if [[ -n "${NIX_SSHOPTS:-}" ]]; then
  read -r -a ssh_opts <<<"${NIX_SSHOPTS}"
fi

flake_path="$(nix flake prefetch --json "${flake_ref}" | jq -r .storePath)"
nix copy --to "ssh-ng://${target}" "$flake_path"
# No --accept-flake-config: flake.nix's China-first bootstrap list would replace the host's own substituters
# -t so Ctrl-C or a dropped connection also stops the rebuild on the host; TERM=dumb keeps nix from asking about the flake's nixConfig on that terminal
ssh "${ssh_opts[@]}" -t -o ServerAliveInterval=15 -o ServerAliveCountMax=4 "${target}" TERM=dumb nixos-rebuild \
  --flake "path:$flake_path#${host}" \
  --show-trace \
  "${flags[@]}" \
  "${action}"
