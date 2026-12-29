#!/usr/bin/env bash
set -euo pipefail

flake_ref="$1"
host="$2"
target="$3"
action="${4:-switch}"
debug="${5:-}"

case "${action}" in
  build | switch) ;;
  *)
    printf 'home-remote only accepts build or switch as its action\n' >&2
    exit 2
    ;;
esac

flags=()
case "${debug}" in
  '') ;;
  debug) flags=(--verbose --debug) ;;
  *)
    printf 'home-remote only accepts "debug" as its debug argument\n' >&2
    exit 2
    ;;
esac

if [[ ! "${host}" =~ ^[A-Za-z0-9._-]+$ ]]; then
  printf 'invalid home host name: %s\n' "${host}" >&2
  exit 2
fi

if [[ -z "${target}" || "${target}" == -* || "${target}" =~ [[:space:]?#] ]]; then
  printf 'invalid remote target: %s\n' "${target}" >&2
  exit 2
fi

ssh_opts=()
if [[ -n "${NIX_SSHOPTS:-}" ]]; then
  read -r -a ssh_opts <<<"${NIX_SSHOPTS}"
fi

drv_path="$(nix eval --raw --show-trace ${flags[@]+"${flags[@]}"} "${flake_ref}#homeConfigurations.${host}.activationPackage.drvPath")"
nix copy --derivation --substitute-on-destination \
  --to "ssh-ng://${target}?remote-program=/nix/var/nix/profiles/default/bin/nix-daemon" \
  "${drv_path}"
# Pass script via stdin to /usr/bin/env bash so remote login shells like fish work without quoting issues
ssh ${ssh_opts[@]+"${ssh_opts[@]}"} -o ServerAliveInterval=15 -o ServerAliveCountMax=4 "${target}" \
  /usr/bin/env TERM=dumb bash -s -- "${drv_path}" "${action}" ${flags[@]+"${flags[@]}"} <<'EOF'
set -euo pipefail
drv_path="$1"
action="$2"
shift 2
export PATH="/nix/var/nix/profiles/default/bin:${HOME}/.nix-profile/bin:${PATH}"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT
nix build --show-trace --out-link "${tmp_dir}/result" "$@" "${drv_path}^*"
if [[ "${action}" == "switch" ]]; then
  HOME_MANAGER_BACKUP_EXT=bak "${tmp_dir}/result/activate"
fi
EOF
