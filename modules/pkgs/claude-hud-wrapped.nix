{
  coreutils,
  gawk,
  writeShellScriptBin,
  claude-hud,
  fallbackColumns ? 120,
  marginColumns ? 4,
}:
writeShellScriptBin "claude-hud-statusline" ''
  cols=''${COLUMNS:-}
  case "$cols" in
    ""|*[!0-9]*) cols=$(${coreutils}/bin/stty size 2>/dev/null </dev/tty | ${gawk}/bin/awk '{print $2}');;
  esac
  case "$cols" in
    ""|*[!0-9]*) cols=${toString fallbackColumns};;
  esac
  export COLUMNS=$(( cols > ${toString marginColumns} ? cols - ${toString marginColumns} : 1 ))
  exec ${claude-hud}/bin/claude-hud
''
