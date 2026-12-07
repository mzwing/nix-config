#!/usr/bin/env bash
set -euo pipefail

status=0

if [[ -e environments/.envrc ]]; then
  printf '::error file=environments/.envrc::legacy direnv file should be removed\n'
  status=1
fi

for dir in environments/*/; do
  [[ -d "${dir}" ]] || continue

  nix_file="${dir}devenv.nix"
  yaml_file="${dir}devenv.yaml"

  for legacy_file in "${dir}.envrc" "${dir}.gitignore"; do
    if [[ -e "${legacy_file}" ]]; then
      printf '::error file=%s::forbidden legacy file in environment template\n' "${legacy_file}"
      status=1
    fi
  done

  if [[ ! -f "${nix_file}" ]]; then
    printf '::error file=%s::missing devenv.nix\n' "${dir}"
    status=1
  else
    if ! nix-instantiate --parse "${nix_file}" >/dev/null; then
      printf '::error file=%s::invalid Nix syntax\n' "${nix_file}"
      status=1
    fi

    enter_test="$(
      python3 - "${nix_file}" <<'PY'
import pathlib
import re
import sys
import textwrap

text = pathlib.Path(sys.argv[1]).read_text()
match = re.search(r"enterTest\s*=\s*''(.*?)'';", text, re.DOTALL)
if match:
    body = textwrap.dedent(match.group(1).strip("\n")).replace("'''", "''").replace("''$", "$")
    sys.stdout.write(body)
PY
    )"
    if [[ -n "${enter_test}" ]] && ! bash -n <<<"${enter_test}"; then
      printf '::error file=%s::invalid shell syntax in enterTest\n' "${nix_file}"
      status=1
    fi
  fi

  if [[ ! -f "${yaml_file}" ]]; then
    printf '::error file=%s::missing devenv.yaml\n' "${dir}"
    status=1
  else
    if ! grep -q '^inputs:' "${yaml_file}"; then
      printf '::error file=%s::missing inputs block in devenv.yaml\n' "${yaml_file}"
      status=1
    fi
    if grep -q '^allow_unfree:' "${yaml_file}"; then
      printf '::error file=%s::use nixpkgs.allow_unfree instead of top-level allow_unfree\n' "${yaml_file}"
      status=1
    fi
  fi
done

if ((status == 0)); then
  printf 'All environment templates are valid.\n'
fi

exit "${status}"
