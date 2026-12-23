#!/usr/bin/env bash
set -euo pipefail

flake_ref="$1"
action="${2:-switch}"
debug="${3:-}"
sandbox="${4:-}"
host="mzwing-instabox"
ssh_target="mzwing-instabox-nspawn"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

case "${action}" in
  boot | switch | test) ;;
  *)
    printf 'instabox only accepts boot, switch, or test as its action\n' >&2
    exit 2
    ;;
esac

case "${debug}" in
  '' | debug) ;;
  *)
    printf 'instabox only accepts "debug" as its debug argument\n' >&2
    exit 2
    ;;
esac

if [[ -z "${sandbox}" ]]; then
  live_json="$(instabox --quiet ls --json | jq -c '[.[] | select(.state != "deleting" and .state != "deleted" and .state != "error")]')"
  count="$(jq 'length' <<<"${live_json}")"
  if ((count == 0)); then
    printf 'no live instabox sandbox found\n' >&2
    exit 1
  fi
  if ((count > 1)); then
    names="$(jq -r 'map(.name) | join(", ")' <<<"${live_json}")"
    printf 'multiple live instabox sandboxes found (%s); pass one explicitly\n' "${names}" >&2
    exit 1
  fi
  machine_json="$(jq -c '.[0]' <<<"${live_json}")"
else
  machine_json="$(instabox --quiet get "${sandbox}" --json)"
fi

sandbox_id="$(jq -r '.id' <<<"${machine_json}")"
sandbox_name="$(jq -r '.name' <<<"${machine_json}")"
state="$(jq -r '.state' <<<"${machine_json}")"

was_suspended=0
case "${state}" in
  suspended | suspending) was_suspended=1 ;;
esac

deadline=$((SECONDS + 90))
while true; do
  case "${state}" in
    creating | starting | resuming | suspending | stopping)
      if ((SECONDS >= deadline)); then
        printf 'sandbox %s (%s) stayed in state %s for 90s\n' "${sandbox_name}" "${sandbox_id}" "${state}" >&2
        exit 1
      fi
      sleep 2
      state="$(instabox --quiet get "${sandbox_id}" --json | jq -r '.state')"
      ;;
    *) break ;;
  esac
done

case "${state}" in
  running) ;;
  suspended)
    printf 'Resuming %s (%s)\n' "${sandbox_name}" "${sandbox_id}" >&2
    instabox --quiet resume "${sandbox_id}" >/dev/null
    ;;
  stopped)
    printf 'Starting %s (%s)\n' "${sandbox_name}" "${sandbox_id}" >&2
    instabox --quiet start "${sandbox_id}" >/dev/null
    ;;
  *)
    printf 'sandbox %s (%s) is in unexpected state: %s\n' "${sandbox_name}" "${sandbox_id}" "${state}" >&2
    exit 1
    ;;
esac

umask 077
# Space-free path so NIX_SSHOPTS="-F ${ssh_config}" splits cleanly
tmp_dir="$(mktemp -d /tmp/instabox-rebuild.XXXXXX)"
ssh_config="${tmp_dir}/ssh_config"

close_ssh() {
  if [[ -f "${ssh_config}" ]]; then
    ssh -F "${ssh_config}" -O exit "${ssh_target}" 2>/dev/null || true
  fi
}
trap 'close_ssh; rm -rf "${tmp_dir}"' EXIT

ssh_json="$(instabox --quiet ssh-config "${sandbox_id}" --json)"
cert_error="$(jq -r '.certificateError // empty' <<<"${ssh_json}")"
if [[ -n "${cert_error}" ]]; then
  printf 'instabox ssh-config failed for %s (%s): %s\n' "${sandbox_name}" "${sandbox_id}" "${cert_error}" >&2
  exit 1
fi

jump_host="$(jq -r '.host' <<<"${ssh_json}")"
jump_config="$(jq -r '.config' <<<"${ssh_json}")"

# Host * before Include prevents OpenSSH from scoping ~/.ssh/config inside the preceding jump host block
cat >"${ssh_config}" <<EOF
Host ${ssh_target}
  HostName 127.0.0.1
  Port 2222
  User root
  ProxyJump ${jump_host}
  StrictHostKeyChecking accept-new
  ControlMaster auto
  ControlPath ${tmp_dir}/cm-%C
  ControlPersist 5m

${jump_config}
  IdentityAgent none

Host *
  Include ~/.ssh/config
EOF

printf 'Waiting for SSH to %s to stabilize\n' "${host}" >&2
stable_probes=0
deadline=$((SECONDS + 90))
while ((stable_probes < 2)); do
  if ssh -n -F "${ssh_config}" -o ConnectTimeout=5 -o ConnectionAttempts=1 "${ssh_target}" true >/dev/null 2>&1; then
    stable_probes=$((stable_probes + 1))
    if ((stable_probes < 2)); then
      sleep 1
    fi
  else
    stable_probes=0
    if ((SECONDS >= deadline)); then
      printf 'SSH connection to %s did not stabilize within 90s\n' "${host}" >&2
      exit 1
    fi
    sleep 2
  fi
done

NIX_SSHOPTS="-F ${ssh_config}" bash "${script_dir}/nixos-remote-rebuild.sh" "${flake_ref}" "${host}" "${ssh_target}" "${action}" "${debug}"

close_ssh
if ((was_suspended)); then
  printf 'Suspending %s (%s)\n' "${sandbox_name}" "${sandbox_id}" >&2
  instabox --quiet suspend "${sandbox_id}" >/dev/null
fi
