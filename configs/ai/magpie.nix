{lib, ...}: let
  magpie = import ../../data/magpie.nix;
in {
  mzwing.configs."ai/magpie" = {
    managesNixPackage = true;

    system.services.magpie = {
      enable = true;
      host = lib.mkDefault magpie.host;
      inherit (magpie) port;
      settings.bareModelIDs = true;
      env.DO_NOT_TRACK = "1";
    };

    nixos = {
      hostname,
      lib,
      type,
      ...
    }:
      lib.mkMerge [
        {
          mzwing.magpie.verify = {
            enable = true;
            calendar = "*-*-* 04,16:00:00";
          };
        }
        (lib.mkIf (type == "server") {
          services.magpie = {
            host = "0.0.0.0";
            settings = {
              lan = true;
              gatewayMode = "on";
            };
            web = {
              enable = true;
              host = "0.0.0.0";
            };
          };
        })
        (lib.mkIf (hostname == magpie.remote) {
          services.magpie.settings.lan = true;
        })
      ];
  };
}
