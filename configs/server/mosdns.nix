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
      campusPeers = builtins.filter (server: server.role == "campus") allServers;
      domesticPeers = builtins.filter (server: server.role == "domestic" || server.role == "campus") allServers;
      overseasPeers = builtins.filter (server: server.role == "overseas") allServers;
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
                    tag = "cn_domains";
                    type = "domain_set";
                    args = {
                      exps = map (domain: "domain:${domain}") dns.domesticExtraDomains;
                      files = ["${cnDomainsFile}"];
                    };
                  }
                  {
                    tag = "forward_overseas";
                    type = "forward";
                    args =
                      if isOverseas
                      then {
                        concurrent = 3;
                        upstreams = dns.overseasUpstreams;
                      }
                      else {
                        concurrent = 2;
                        upstreams = peerUpstreams overseasPeers;
                      };
                  }
                ]
                ++ (
                  if isOverseas
                  then [
                    {
                      tag = "forward_domestic_peers";
                      type = "forward";
                      args = {
                        concurrent = 2;
                        upstreams = peerUpstreams domesticPeers;
                      };
                    }
                    {
                      tag = "forward_domestic";
                      type = "fallback";
                      args = {
                        primary = "forward_domestic_peers";
                        secondary = "forward_overseas";
                        threshold = 1500;
                        always_standby = false;
                      };
                    }
                  ]
                  else [
                    {
                      tag = "forward_domestic";
                      type = "forward";
                      args = {
                        concurrent = 3;
                        upstreams = dns.domesticUpstreams;
                      };
                    }
                  ]
                )
                ++ [
                  {
                    tag = "forward_campus_upstreams";
                    type = "forward";
                    args =
                      if isCampus
                      then {
                        concurrent = 3;
                        upstreams = map (addr: {inherit addr;}) dns.campusUpstreams;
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
                      secondary = "forward_domestic";
                      threshold = 1000;
                      always_standby = false;
                    };
                  }
                  {
                    tag = "main_sequence";
                    type = "sequence";
                    args = [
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
                        matches = "has_resp";
                        exec = "accept";
                      }
                      {
                        matches = "qname $cn_domains";
                        exec = "$forward_domestic";
                      }
                      {
                        matches = "has_resp";
                        exec = "accept";
                      }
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
          # Keep mosdns outbound traffic out of sing-box's port-53 DNS hijack and proxy/WARP catch-alls
          services.sing-box.settings.route.rules = lib.mkBefore [
            {
              user = [config.services.mosdns.user];
              ip_cidr = [
                "100.64.0.0/10"
                "fd7a:115c:a1e0::/48"
              ];
              action = "route";
              outbound = "mzwing-tailscale-endpoint";
            }
            {
              user = [config.services.mosdns.user];
              action = "route";
              outbound = "direct";
            }
          ];

          systemd.services.sing-box = {
            wants = ["mosdns.service"];
            after = ["mosdns.service"];
          };
        })
      ];
  };
}
