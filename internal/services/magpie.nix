let
  magpie = import ../../data/magpie.nix;
  relay = import ../../data/telegram-relay.nix;
  cliAgents = {
    inputs,
    pkgs,
    system,
  }: [
    pkgs.claude-code
    (pkgs.nur.repos.mzwing.antigravity-cli-modified.override {
      inherit (inputs.llm-agents.packages.${system}) antigravity-cli;
    })
  ];
in {
  config.mzwing.internal."services/magpie" = {
    home = {
      config,
      hasAnySoftware,
      hasSoftware,
      hostname,
      lib,
      osConfig,
      pkgs,
      secrets,
      ...
    }: let
      hasGatewayClient = hasAnySoftware [
        "omp"
        "pi-coding-agent"
        "skills"
      ];
      localGateway = osConfig.services.magpie.enable or false;
    in {
      options.mzwing.magpie.gateway = lib.mkOption {
        type = lib.types.attrsOf (lib.types.nullOr lib.types.str);
        readOnly = true;
        description = "The gateway agents call: its `baseUrl`, and a `keyFile` holding this machine's gateway key, null on loopback, which takes any key.";
      };

      config = lib.mkMerge [
        (lib.mkIf (hasSoftware "magpie") {
          home.packages = [pkgs.nur.repos.mzwing.lmfpd];
        })
        (lib.mkIf hasGatewayClient {
          mzwing.magpie.gateway =
            if localGateway
            then {
              inherit (magpie) baseUrl;
              keyFile = null;
            }
            else {
              baseUrl = "https://${magpie.publicDomain}/v1";
              keyFile = config.age.secrets.magpie-key.path;
            };
        })
        (lib.mkIf (hasGatewayClient && !localGateway) {
          age.secrets.magpie-key.file = secrets."${lib.removePrefix "mzwing-" hostname}/magpie/${magpie.remote}";
        })
      ];
    };

    darwin = {
      hasSoftware,
      lib,
      ...
    }: {
      imports = lib.optional (hasSoftware "magpie") ({
        config,
        inputs,
        pkgs,
        system,
        username,
        ...
      }: {
        imports = [inputs.nur.repos.mzwing.modules.darwin.magpie];
        services.magpie.package = lib.mkDefault inputs.magpie.packages.${system}.magpie;
        services.magpie.logFile = lib.mkDefault "${config.users.users.${username}.home}/Library/Logs/magpie.log";
        launchd.user.agents.magpie.path =
          cliAgents {inherit inputs pkgs system;}
          ++ [
            "/usr/bin"
            "/bin"
            "/usr/sbin"
            "/sbin"
          ];
      });
    };

    nixos = {
      hasSoftware,
      lib,
      ...
    }: {
      imports = lib.optional (hasSoftware "magpie") ({
        config,
        hostname,
        inputs,
        pkgs,
        secrets,
        system,
        type,
        username,
        ...
      }: let
        agents = cliAgents {inherit inputs pkgs system;};
        lmfpd = pkgs.nur.repos.mzwing.lmfpd;
        verifyConfig = (pkgs.formats.json {}).generate "magpie-verify.json" {
          host = hostname;
          gateway = magpie.baseUrl;
          notify = "http://${
            if hostname == relay.host
            then "127.0.0.1"
            else relay.address
          }:${toString relay.port}";
          magpie = lib.getExe config.services.magpie.package;
          fpd = lib.getExe lmfpd;
          bank = "${lmfpd}/lib/node_modules/lmfpd/data/unified_bank.json";
          inherit (magpie.verify) providerChats threshold excludeProviders aliases;
        };
      in {
        imports = [inputs.nur.repos.mzwing.modules.nixos.magpie];
        options.mzwing.magpie.verify = {
          enable = lib.mkEnableOption "periodic Magpie model fingerprint verification";
          calendar = lib.mkOption {
            type = lib.types.str;
            default = "*-*-* 04,16:00:00";
          };
        };
        config = lib.mkMerge [
          {
            services.magpie = {
              package = lib.mkDefault (with inputs.magpie.packages.${system};
                if type == "desktop"
                then magpie
                else magpie-cli);
              user = lib.mkDefault username;
              env.MAGPIE_BUN = lib.getExe pkgs.bun;
            };
            environment.systemPackages = agents;
            systemd.services.magpie.path = agents;
          }
          (lib.mkIf config.mzwing.magpie.verify.enable {
            systemd.services.magpie-verify = {
              description = "Disable magpie models that error or whose fingerprint isn't the model they claim";
              after = ["magpie.service"];
              restartIfChanged = false;
              serviceConfig = {
                Type = "oneshot";
                User = username;
                ExecStart = "${pkgs.magpie-verify} ${verifyConfig}";
              };
            };
            systemd.timers.magpie-verify = {
              wantedBy = ["timers.target"];
              timerConfig = {
                OnCalendar = config.mzwing.magpie.verify.calendar;
                Persistent = true;
              };
            };
          })
          (lib.mkIf (type == "server" && config.services.magpie.web.enable) {
            age.secrets.magpie-web-key.file = secrets."magpie-web/${hostname}";
            systemd.services.magpie.serviceConfig.EnvironmentFile = config.age.secrets.magpie-web-key.path;
            networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
              config.services.magpie.port
              config.services.magpie.web.port
            ];
          })
          (lib.mkIf (hostname == magpie.remote) {
            services.magpie.env.MAGPIE_PUBLIC_URL = "https://${magpie.publicDomain}";
          })
          (lib.mkIf (hasSoftware "caddy" && hostname == magpie.remote) {
            services.caddy.virtualHosts.${magpie.publicDomain}.extraConfig = ''
              reverse_proxy ${magpie.host}:${toString magpie.port} {
                header_up X-Real-IP {header.EO-Connecting-IP}
                header_up X-Forwarded-For {header.EO-Connecting-IP}

                flush_interval -1
              }
            '';
          })
        ];
      });
    };
  };
}
