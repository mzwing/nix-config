#!/usr/bin/env bash
set -euo pipefail

target="$1"
ssh "${target}" 'sh -s' <<'REMOTE'
set -eu

printf '### system ###\n'
printf 'arch: %s\n' "$(uname -m)"
printf '\n### disks ###\n'
lsblk -o NAME,PATH,SIZE,TYPE,MOUNTPOINTS
printf '\n### network links ###\n'
ip -br link
printf '\n### network addresses ###\n'
ip -br addr
printf '\n### ipv4 routes ###\n'
ip route
printf '\n### ipv6 routes ###\n'
ip -6 route
REMOTE
