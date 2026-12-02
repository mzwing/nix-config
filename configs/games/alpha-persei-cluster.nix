{
  mzwing.configs."games/alpha-persei-cluster" = {
    managesNixPackage = true;
    nixos = {
      config,
      hasSoftware,
      inputs,
      lib,
      pkgs,
      ...
    }: let
      cfg = config.services.alpha-persei-cluster;
      ip = lib.getExe' pkgs.iproute2 "ip";
      tlsDir = "/run/alpha-persei-cluster-tls";
      hosts =
        [
          "ys4fun.com"
          "*.ys4fun.com"
          "ys4fun.cn"
          "*.ys4fun.cn"
          "soboten.com"
          "*.soboten.com"
        ]
        ++ lib.optional (cfg.hostIp != null) cfg.hostIp;
      site = scheme: extraConfig: {
        hostName = lib.concatMapStringsSep ", " (host: "${scheme}://${host}") hosts;
        logFormat = null;
        behindEdgeOne = false;
        useACMEHost = null;
        extraConfig = ''
          ${extraConfig}
          reverse_proxy https://127.0.0.1:${toString cfg.httpsPort} {
            header_up X-Real-IP {remote_host}
            transport http {
              tls_server_name open.ys4fun.com
              tls_trust_pool file ${tlsDir}/sdk_ca.crt
            }
          }
        '';
      };
    in {
      imports = [inputs.alpha-persei-cluster.nixosModules.default];
      config = lib.mkMerge [
        {
          services.alpha-persei-cluster = {
            enable = true;
            webBind = "127.0.0.1";
            httpsPort = 18443;
            httpPort = 0;
          };
          services.caddy = {
            enable = true;
            globalConfig = "default_sni open.ys4fun.com";
            virtualHosts = {
              alpha-persei-cluster-https = site "https" "tls ${tlsDir}/sdk_cert.pem ${tlsDir}/sdk_key.pem";
              alpha-persei-cluster-http = site "http" "";
            };
          };
          systemd.services.caddy = {
            wants = ["alpha-persei-cluster.service"];
            after = ["alpha-persei-cluster.service"];
            serviceConfig.BindReadOnlyPaths = ["/var/lib/alpha-persei-cluster/server/network/data:${tlsDir}"];
          };
          users.users.alpha-persei-cluster = {
            isSystemUser = true;
            group = "alpha-persei-cluster";
          };
          users.groups.alpha-persei-cluster = {};
          networking.firewall.interfaces.tailscale0 = {
            allowedTCPPorts = [
              80
              443
              cfg.gamePort
            ];
            allowedTCPPortRanges = [
              {
                from = cfg.gatewayPort;
                to = cfg.gatewayPort + 32;
              }
            ];
            allowedUDPPorts = [cfg.battlePort];
          };
        }
        (lib.mkIf (hasSoftware "sing-box" && config.services.sing-box.enable) {
          systemd.services.sing-box.postStart = ''
            until [[ $(${ip} link show dev tun0 up 2>/dev/null) ]]; do
              sleep 0.1
            done
            ${ip} route replace 100.64.0.0/10 dev tun0 src 198.51.100.1
          '';
          services.sing-box.settings.route.rules = lib.mkBefore [
            {
              user = ["alpha-persei-cluster"];
              action = "route";
              outbound = "direct";
            }
          ];
        })
      ];
    };
  };
}
