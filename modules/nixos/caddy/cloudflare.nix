{
  config,
  lib,
  ...
}: let
  ranges = builtins.concatStringsSep " " (config.services.caddy.cloudflare.ipv4Ranges ++ config.services.caddy.cloudflare.ipv6Ranges);
in {
  options.services.caddy.cloudflare = {
    ipv4Ranges = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "173.245.48.0/20"
        "103.21.244.0/22"
        "103.22.200.0/22"
        "103.31.4.0/22"
        "141.101.64.0/18"
        "108.162.192.0/18"
        "190.93.240.0/20"
        "188.114.96.0/20"
        "197.234.240.0/22"
        "198.41.128.0/17"
        "162.158.0.0/15"
        "104.16.0.0/13"
        "104.24.0.0/14"
        "172.64.0.0/13"
        "131.0.72.0/22"
      ];
    };
    ipv6Ranges = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "2400:cb00::/32"
        "2606:4700::/32"
        "2803:f800::/32"
        "2405:b500::/32"
        "2405:8100::/32"
        "2a06:98c0::/29"
        "2c0f:f248::/32"
      ];
    };
  };
  options.services.caddy.virtualHosts = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule ({config, ...}: {
      options = {
        cloudflareOnly = lib.mkEnableOption "aborting requests outside Cloudflare IP ranges";
        cloudflareRoutes = lib.mkOption {
          type = lib.types.attrsOf (lib.types.submodule {
            options = {
              method = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = "POST";
              };
              path = lib.mkOption {type = lib.types.str;};
              upstream = lib.mkOption {type = lib.types.str;};
            };
          });
          default = {};
        };
        cloudflareFallbackStatus = lib.mkOption {
          type = lib.types.int;
          default = 404;
        };
      };
      config = lib.mkMerge [
        (lib.mkIf config.cloudflareOnly {
          extraConfig = lib.mkBefore ''
            @untrustedCloudflare not remote_ip ${ranges}
            abort @untrustedCloudflare
          '';
        })
        (lib.mkIf (config.cloudflareRoutes != {}) {
          extraConfig =
            lib.concatStringsSep "\n" (lib.mapAttrsToList (routeName: route: ''
                @${routeName} {
                  ${lib.optionalString (route.method != null) "method ${route.method}"}
                  path ${route.path}
                  remote_ip ${ranges}
                }
                handle @${routeName} {
                  reverse_proxy ${route.upstream}
                }
              '')
              config.cloudflareRoutes)
            + ''
              handle {
                respond ${toString config.cloudflareFallbackStatus}
              }
            '';
        })
      ];
    }));
  };
}
