{
  bash,
  python3,
  writeShellScriptBin,
}:
# Nix Bash 5 is required because macOS /bin/bash 3.2 rejects `exec {fd}<` inside nix print-dev-env output
writeShellScriptBin "devenv-async" ''
  export _DEVENV_ASYNC_BASH="${bash}/bin/bash"
  export _DEVENV_ASYNC_HOOK_FISH="${./hook.fish}"
  export _DEVENV_ASYNC_BIN="$0"
  exec "${python3}/bin/python3" "${./devenv_async.py}" "$@"
''
