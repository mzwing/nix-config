let
  dns = import ../../data/dns.nix;
in {
  mzwing.configs."server/mosdns" = {
    managesNixPackage = true;
    nixos = {
      config,
      hasSoftware,
      hostname,
      lib,
      pkgs,
      ...
    }: let
      self = dns.servers.${hostname};
      isOverseas = self.role == "overseas";
      isCampus = self.role == "campus";

      allServers = builtins.attrValues dns.servers;
      otherServers = builtins.filter (server: server.address != self.address) allServers;
      campusPeers = builtins.filter (server: server.role == "campus") allServers;
      overseasPeers = builtins.filter (server: server.role == "overseas") allServers;
      dohUpstreamIps = lib.unique (map (upstream: upstream.dial_addr) (
        if isOverseas
        then dns.overseasUpstreams
        else dns.domesticUpstreams
      ));
      peerUpstreams = map (peer: {
        addr = "tcp://${peer.address}:${toString dns.port}";
        enable_pipeline = true;
      });

      listenAddresses = lib.unique (["127.0.0.1" self.address] ++ (self.extraListenAddresses or []));
      listeners =
        lib.concatMap (ip: let
          suffix = builtins.replaceStrings ["." ":"] ["_" "_"] ip;
          listen = "${ip}:${toString dns.port}";
        in [
          {
            tag = "udp_${suffix}";
            type = "udp_server";
            args = {
              entry = "main_sequence";
              inherit listen;
            };
          }
          {
            tag = "tcp_${suffix}";
            type = "tcp_server";
            args = {
              entry = "main_sequence";
              inherit listen;
            };
          }
        ])
        listenAddresses;

      cnDomainsFile =
        pkgs.runCommand "mosdns-cn-domains.txt" {
          nativeBuildInputs = [
            pkgs.jq
            pkgs.sing-box
          ];
          preferLocalBuild = true;
        } ''
          for srs in \
            "${pkgs.sing-geosite}/share/sing-box/rule-set/geosite-cn.srs" \
            "${pkgs.sing-geosite}/share/sing-box/rule-set/geosite-bytedance.srs"
          do
            sing-box rule-set decompile "$srs" -o "$TMPDIR/decompiled.json"
            jq -r '
              .. | objects |
              ((.domain // [])[] | "full:" + .),
              ((.domain_suffix // [])[] | sub("^\\."; "") | select(length > 0) | "domain:" + .),
              ((.domain_keyword // [])[] | "keyword:" + .),
              ((.domain_regex // [])[] | "regexp:" + .)
            ' "$TMPDIR/decompiled.json"
          done | sort -u > "$out"

          test -s "$out"
        '';
    in
      lib.mkMerge [
        {
          services.mosdns = {
            enable = true;
            settings = {
              log.level = "warn";
              plugins =
                [
                  {
                    tag = "cache";
                    type = "cache";
                    args = {
                      size = 32768;
                      lazy_cache_ttl = 86400;
                    };
                  }
                  {
                    tag = "campus_domains";
                    type = "domain_set";
                    args.exps = map (domain: "domain:${domain}") dns.campusDomains;
                  }
                  {
                    tag = "forward_overseas";
                    type = "forward";
                    args = {
                      concurrent = 2;
                      upstreams =
                        if isOverseas
                        then dns.overseasUpstreams
                        else peerUpstreams overseasPeers;
                    };
                  }
                ]
                ++ lib.optionals (!isOverseas) [
                  {
                    tag = "cn_domains";
                    type = "domain_set";
                    args = {
                      exps = map (domain: "domain:${domain}") dns.domesticExtraDomains;
                      files = ["${cnDomainsFile}"];
                    };
                  }
                  {
                    tag = "forward_domestic";
                    type = "forward";
                    args = {
                      concurrent = 2;
                      upstreams = dns.domesticUpstreams;
                    };
                  }
                ]
                ++ [
                  {
                    tag = "forward_campus_upstreams";
                    type = "forward";
                    args =
                      if isCampus
                      then {
                        concurrent = 3;
                        upstreams = map (ip: {addr = "udp://${ip}:${toString dns.port}";}) dns.campusUpstreams;
                      }
                      else {
                        upstreams = peerUpstreams campusPeers;
                      };
                  }
                  {
                    tag = "forward_campus";
                    type = "fallback";
                    args = {
                      primary = "forward_campus_upstreams";
                      secondary =
                        if isOverseas
                        then "forward_overseas"
                        else "forward_domestic";
                      threshold = 1000;
                      always_standby = false;
                    };
                  }
                  {
                    tag = "main_sequence";
                    type = "sequence";
                    args =
                      [
                        {
                          matches = "qtype 65";
                          exec = "reject 0";
                        }
                        {exec = "$cache";}
                        {
                          matches = "has_resp";
                          exec = "accept";
                        }
                        {
                          matches = "qname $campus_domains";
                          exec = "$forward_campus";
                        }
                        {
                          matches = "qname $campus_domains";
                          exec = "accept";
                        }
                      ]
                      ++ lib.optionals (!isOverseas) [
                        {
                          matches = "qname $cn_domains";
                          exec = "$forward_domestic";
                        }
                        {
                          matches = "qname $cn_domains";
                          exec = "accept";
                        }
                      ]
                      ++ [
                        {exec = "$forward_overseas";}
                        {exec = "accept";}
                      ];
                  }
                ]
                ++ listeners;
            };
          };

          # Allows binding tailscale/tun0 addresses before interfaces appear or across sing-box restarts
          boot.kernel.sysctl."net.ipv4.ip_nonlocal_bind" = 1;

          networking.firewall.interfaces.tailscale0 = {
            allowedTCPPorts = [dns.port];
            allowedUDPPorts = [dns.port];
          };
        }
        (lib.mkIf (hasSoftware "sing-box" && config.services.sing-box.enable) {
          # auto_redirect wraps IPv4 flows as ::ffff:tun, skipping router user matching on TCP, so match upstream (ip_cidr, port) instead
          services.sing-box.settings.route.rules = lib.mkBefore (
            [
              {
                ip_cidr = map (peer: "${peer.address}/32") otherServers;
                port = dns.port;
                action = "route";
                outbound = "mzwing-tailscale-endpoint";
              }
            ]
            ++ lib.optionals (config.mzwing.sing-box.role != "server") (
              lib.optionals isCampus [
                {
                  ip_cidr = map (ip: "${ip}/32") dns.campusUpstreams;
                  port = dns.port;
                  action = "route";
                  outbound = "direct";
                }
              ]
              ++ [
                {
                  ip_cidr = map (ip: "${ip}/32") dohUpstreamIps;
                  port = 443;
                  action = "route";
                  outbound = "direct";
                }
              ]
            )
          );

          systemd.services.sing-box = let
            isServer = config.mzwing.sing-box.role == "server";
            jqArgs = lib.optionalString isServer ''--argjson uid "$(${pkgs.coreutils}/bin/id -u ${config.services.mosdns.user})" '';
            tunPatch = ''.dns_mode = "native"'' + lib.optionalString isServer " | .exclude_uid = [$uid]";
          in {
            wants = ["mosdns.service"];
            after = ["mosdns.service"];
            # dns_mode "native" stops auto_redirect nftables from rewriting upstream :53 before route rules match; servers also exclude mosdns UID from tun
            serviceConfig.ExecStartPre = lib.mkAfter [
              "+${pkgs.writeShellScript "sing-box-mosdns-tun" ''
                set -eu
                ${lib.getExe pkgs.jq} ${jqArgs}'(.inbounds[] | select(.type == "tun")) |= (${tunPatch})' \
                  /run/sing-box/config.json > /run/sing-box/config.json.tmp
                ${pkgs.coreutils}/bin/mv /run/sing-box/config.json.tmp /run/sing-box/config.json
              ''}"
            ];
          };
        })
      ];
  };
}
