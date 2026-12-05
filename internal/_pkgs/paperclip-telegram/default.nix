{
  lib,
  nodejs,
  paperclip,
  runtimeShell,
  stdenvNoCC,
  typescript,
}:
stdenvNoCC.mkDerivation {
  pname = "paperclip-telegram";
  version = "0.1.0";
  src = ./.;

  nativeBuildInputs = [typescript];

  buildPhase = ''
    runHook preBuild
    ln -s ${paperclip}/lib/node_modules/paperclipai/node_modules node_modules
    tsc --project tsconfig.json
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib/paperclip-telegram" "$out/bin"
    cp package.json "$out/lib/paperclip-telegram/"
    cp -r dist "$out/lib/paperclip-telegram/"
    ln -s ${paperclip}/lib/node_modules/paperclipai/node_modules "$out/lib/paperclip-telegram/node_modules"
    printf '#!%s\nexec %s "%s/lib/paperclip-telegram/dist/sync.js" "$@"\n' \
      "${runtimeShell}" "${lib.getExe nodejs}" "$out" > "$out/bin/paperclip-telegram-sync"
    chmod +x "$out/bin/paperclip-telegram-sync"
    runHook postInstall
  '';
}
