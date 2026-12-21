#!/usr/bin/env bash
set -euo pipefail

status=0

while IFS= read -r file; do
  if [[ "${file}" == */_* ]]; then
    continue
  fi

  expected="${file#configs/}"
  expected="${expected%/default.nix}"
  expected="${expected%.nix}"

  found=0
  while IFS= read -r declared; do
    found=1
    if [[ "${declared}" != "${expected}" ]]; then
      printf '::error file=%s::declared as "%s" but its path says "%s"\n' "${file}" "${declared}" "${expected}"
      status=1
    fi
  done < <(sed -n -E 's/^[[:space:]]*\{?[[:space:]]*mzwing\.configs\.("([^"]+)"|([A-Za-z0-9_-]+))(\.[A-Za-z0-9_."-]+)?[[:space:]]*=.*/\2\3/p' "${file}")

  if ((found == 0)); then
    printf '::error file=%s::declares no config\n' "${file}"
    status=1
  fi
done < <(git ls-files 'configs/*.nix')

while IFS= read -r file; do
  if [[ "${file}" == */_* ]]; then
    continue
  fi

  expected="${file#platforms/}"
  expected="${expected%/default.nix}"
  expected="${expected%.nix}"

  found=0
  while IFS= read -r declared; do
    found=1
    if [[ "${declared}" != "${expected}" ]]; then
      printf '::error file=%s::declared as "%s" but its path says "%s"\n' "${file}" "${declared}" "${expected}"
      status=1
    fi
  done < <(sed -n -E 's/^[[:space:]]*\{?[[:space:]]*mzwing\.platforms\.("([^"]+)"|([A-Za-z0-9_-]+))(\.[A-Za-z0-9_."-]+)?[[:space:]]*=.*/\2\3/p' "${file}")

  if ((found == 0)); then
    printf '::error file=%s::declares no platform\n' "${file}"
    status=1
  fi
done < <(git ls-files 'platforms/*.nix')

while IFS= read -r file; do
  while IFS= read -r match_line; do
    printf '::error file=%s::forbidden personal/repo path reference in reusable modules/: %s\n' "${file}" "${match_line}"
    status=1
  done < <(grep -En '(^|[^[:alnum:]_-])(data/|secrets/|internal/|platforms/|configs/|hosts/|mzwing\.eu\.org)' "${file}" || true)
done < <(git ls-files 'modules/*')

if ((status == 0)); then
  printf 'All config names and module boundaries are valid.\n'
fi

exit "${status}"
