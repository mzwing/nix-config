{
  config,
  lib,
  ...
}: let
  cfg = config.services.caddy.edgeOne;
in {
  options.services.caddy.edgeOne = {
    enable = lib.mkEnableOption "EdgeOne origin-header guard";
    defaultBehindEdgeOne = lib.mkOption {
      type = lib.types.bool;
      default = false;
    };
    headerName = lib.mkOption {
      type = lib.types.str;
      default = "X-Origin-Auth";
    };
    envVarName = lib.mkOption {
      type = lib.types.str;
      default = "EDGEONE_ORIGIN_AUTH";
    };
    autoUseHostACME = lib.mkOption {
      type = lib.types.bool;
      default = false;
    };
  };
  options.services.caddy.virtualHosts = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule ({
      config,
      name,
      ...
    }: {
      options.behindEdgeOne = lib.mkOption {
        type = lib.types.bool;
        default = cfg.defaultBehindEdgeOne;
      };
      config = lib.mkMerge [
        (lib.mkIf (cfg.enable && cfg.autoUseHostACME) {useACMEHost = lib.mkDefault name;})
        (lib.mkIf (cfg.enable && config.behindEdgeOne) {
          extraConfig = lib.mkBefore ''
            @untrusted not header ${cfg.headerName} {''$${cfg.envVarName}}
            abort @untrusted
          '';
        })
      ];
    }));
  };
}
