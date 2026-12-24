{
  mzwing.configs."remote/punktfunk" = {
    triggers = [
      "remote/punktfunk"
      "punktfunk"
      "punktfunk-host"
      "punktfunk-client"
    ];
    managesNixPackage = true;
    darwin.homebrew.casks = [
      "punktfunk"
      "punktfunk-host"
    ];
    nixos = {
      config,
      inputs,
      lib,
      pkgs,
      type,
      username,
      ...
    }: {
      imports = [inputs.punktfunk.nixosModules.default];
      config = lib.mkIf (type == "desktop" && pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
        services.punktfunk = {
          host = {
            enable = true;
            users = [username];
            gamestream = true;
            openFirewall = true;
            desktopSession = true;
          };
          client = {
            enable = true;
            openFirewall = true;
          };
        };
        mzwing.ci.packages = lib.optional config.services.punktfunk.host.gamescopeHdr config.services.punktfunk.host.gamescopePackage;
      };
    };
  };
}
