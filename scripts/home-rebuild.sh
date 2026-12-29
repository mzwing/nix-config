#!/usr/bin/env bash
set -euo pipefail

flake_ref="$1"
action="${2:-switch}"
debug="${3:-}"
host="${4:-$(hostname -s)}"

case "${action}" in
  build | switch) ;;
  *)
    printf 'home only accepts build or switch as its action\n' >&2
    exit 2
    ;;
esac

flags=()
case "${debug}" in
  '') ;;
  debug) flags=(--verbose --debug) ;;
  *)
    printf 'home only accepts "debug" as its debug argument\n' >&2
    exit 2
    ;;
esac

if [[ ! "${host}" =~ ^[A-Za-z0-9._-]+$ ]]; then
  printf 'invalid home host name: %s\n' "${host}" >&2
  exit 2
fi

tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

nix build --show-trace --out-link "${tmp_dir}/result" ${flags[@]+"${flags[@]}"} "${flake_ref}#homeConfigurations.${host}.activationPackage"

if [[ "${action}" == "switch" ]]; then
  HOME_MANAGER_BACKUP_EXT=bak "${tmp_dir}/result/activate"
fi
