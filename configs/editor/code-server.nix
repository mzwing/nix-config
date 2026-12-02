{
  mzwing.configs."editor/code-server" = {
    managesNixPackage = true;
    home = {
      config,
      lib,
      pkgs,
      ...
    }: {
      programs.vscodium.package = lib.mkForce pkgs.code-server;
      xdg.configFile."code-server/config.yaml".text = ''
        user-data-dir: ${config.xdg.configHome}/VSCodium
        extensions-dir: ${config.home.homeDirectory}/.vscode-oss/extensions
      '';
    };
  };
}
