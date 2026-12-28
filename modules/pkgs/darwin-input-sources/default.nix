{
  lib,
  python3,
  writeShellScriptBin,
}:
(writeShellScriptBin "darwin-input-sources" ''
  exec "${python3}/bin/python3" "${./darwin_input_sources.py}" "$@"
'').overrideAttrs (old: {
  meta =
    (old.meta or {})
    // {
      description = "Declarative macOS Text Input Source manager using Carbon TIS";
      mainProgram = "darwin-input-sources";
      platforms = lib.platforms.darwin;
    };
})
