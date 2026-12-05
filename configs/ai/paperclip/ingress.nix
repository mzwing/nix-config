let
  data = import ../../../data/paperclip.nix;
in {
  mzwing.configs."ai/paperclip/ingress" = {
    managesNixPackage = true;
    nixos = {
      hasSoftware,
      lib,
      ...
    }:
      lib.mkIf (hasSoftware "caddy") {
        services.caddy.virtualHosts.${data.hooksDomain} = {
          behindEdgeOne = false;
          extraConfig = ''
            @github {
              method POST
              path /github
            }
            handle @github {
              reverse_proxy http://${data.ciGate.host}:${toString data.ciGate.port}
            }
            handle {
              respond 404
            }
          '';
        };
      };
  };
}
