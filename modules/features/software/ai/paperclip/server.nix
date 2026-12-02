let
  data = import ../../../../../data/paperclip;
  magpie = import ../../../../../data/magpie.nix;
in {
  mzwing.features."software/ai/paperclip/server" = {
    meta.platforms = ["nixos"];
    requires = [
      "software/ai/skills"
      "software/network/tailscale"
    ];

    nixos = {
      config,
      inputs,
      lib,
      pkgs,
      secrets,
      system,
      username,
      ...
    }: let
      workspace = inputs.uv2nix.lib.workspace.loadWorkspace {workspaceRoot = ../../../../../scripts/paperclip;};
      pythonSet = (pkgs.callPackage inputs.pyproject-nix.build.packages {python = pkgs.python3;}).overrideScope (lib.composeManyExtensions [
        inputs.pyproject-build-systems.overlays.wheel
        (workspace.mkPyprojectOverlay {sourcePreference = "wheel";})
      ]);
      tools = pythonSet.mkVirtualEnv "paperclip-tools-env" workspace.deps.default;
      watcher = command: writable: {
        environment = {
          PAPERCLIP_LIFE_DIR = data.lifeDir;
          PAPERCLIP_WATCH_STATE = watchState;
          PAPERCLIP_PATCHES_FILE = "${../../../../../data/paperclip/patches.toml}";
          PAPERCLIP_FEEDS_FILE = "${../../../../../data/paperclip/feeds.toml}";
          TZ = "Asia/Shanghai";
        };
        serviceConfig = {
          User = "paperclip-watch";
          Group = "paperclip-life";
          EnvironmentFile = config.age.secrets.paperclip-watch-env.path;
          ExecStart = "${tools}/bin/${command}";
          UMask = "0027";
          StateDirectory = "paperclip-watch";
          StateDirectoryMode = "0700";
          ReadWritePaths = writable;
          CapabilityBoundingSet = [""];
          NoNewPrivileges = true;
          PrivateDevices = true;
          PrivateTmp = true;
          ProtectControlGroups = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          ProtectSystem = "strict";
          RestrictSUIDSGID = true;
        };
      };
      watchState = "/var/lib/paperclip-watch";
    in {
      imports = [inputs.nur.repos.mzwing.modules.nixos.paperclip];

      age.secrets = {
        paperclip-env = {
          file = secrets."matrix/paperclip/env";
          owner = "paperclip";
        };
        paperclip-watch-env = {
          file = secrets."matrix/paperclip/watch-env";
          owner = "paperclip-watch";
        };
        paperclip-github-app-key = {
          file = secrets."matrix/paperclip/github-app-key";
          owner = "paperclip-watch";
        };
      };

      services.paperclip = {
        enable = true;
        package = inputs.llm-agents.packages.${system}.paperclip;
        host = "0.0.0.0";
        inherit (data) port;
        environmentFiles = [config.age.secrets.paperclip-env.path];
        env.PAPERCLIP_PI_PROVIDERS = builtins.toJSON {
          magpie = {
            api = "openai-completions";
            baseUrl = "https://${magpie.publicDomain}/v1";
            apiKey = "{env:MAGPIE_API_KEY}";
            authHeader = true;
            models =
              map (id: {
                inherit id;
                reasoning = true;
              }) [
                "auto/claude-opus-5-5"
                "auto/gemini-4-hydrogen"
                "auto/deepseek-v4.1-flash"
              ];
          };
        };
        extraPackages = [
          inputs.llm-agents.packages.${system}.pi
          tools
          pkgs.git
          pkgs.curl
          pkgs.jq
        ];
        settings = {
          server.allowedHostnames = ["mzwing-matrix" data.ciGate.host];
          auth.disableSignUp = true;
          database.backup = {
            enabled = true;
            intervalMinutes = 360;
            retentionDays = 14;
          };
        };
      };

      users.users.paperclip-watch = {
        isSystemUser = true;
        group = "paperclip-life";
      };
      users.groups.paperclip-life.members = ["paperclip" "paperclip-watch"];

      systemd.tmpfiles.rules = [
        "d ${config.services.paperclip.dataDir}/.agents 0750 paperclip paperclip -"
        "L+ ${config.services.paperclip.dataDir}/.agents/skills - - - - ${config.home-manager.users.${username}.programs.agent-skills.bundlePath}"
        "d ${data.lifeDir} 0750 paperclip-watch paperclip-life -"
        "d ${data.lifeDir}/schedule 2770 paperclip-watch paperclip-life -"
        "d ${data.lifeDir}/ledger 2770 paperclip-watch paperclip-life -"
        "d ${data.lifeDir}/status 2750 paperclip-watch paperclip-life -"
        "d ${data.lifeDir}/news 2750 paperclip-watch paperclip-life -"
        "d ${watchState}/ci 0700 paperclip-watch paperclip-life -"
      ];

      systemd.services = {
        paperclip.serviceConfig = {
          ReadWritePaths = ["${data.lifeDir}/schedule" "${data.lifeDir}/ledger"];
          ProtectHome = true;
          UMask = lib.mkForce "0007";
        };
        paperclip-life-sync = lib.recursiveUpdate (watcher "life-sync" [watchState "${data.lifeDir}/status"]) {
          serviceConfig.Type = "oneshot";
        };
        paperclip-finance-watch = lib.recursiveUpdate (watcher "finance-watch" [watchState "${data.lifeDir}/status"]) {
          serviceConfig.Type = "oneshot";
          environment = {
            GIT_CONFIG_COUNT = "1";
            GIT_CONFIG_KEY_0 = "safe.directory";
            GIT_CONFIG_VALUE_0 = "${data.lifeDir}/ledger";
          };
        };
        paperclip-patch-watch = lib.recursiveUpdate (watcher "patch-watch" [watchState]) {
          serviceConfig.Type = "oneshot";
        };
        paperclip-rss-fetch = lib.recursiveUpdate (watcher "rss-fetch" ["${data.lifeDir}/news"]) {
          serviceConfig.Type = "oneshot";
        };
        paperclip-ci-gate = lib.recursiveUpdate (watcher "ci-gate" ["${watchState}/ci"]) {
          wantedBy = ["multi-user.target"];
          wants = ["network-online.target"];
          after = ["network-online.target"];
          environment = {
            CI_GATE_LISTEN = "0.0.0.0:${toString data.ciGate.port}";
            GITHUB_APP_KEY_FILE = config.age.secrets.paperclip-github-app-key.path;
          };
        };
      };

      systemd.paths = {
        paperclip-life-sync = {
          wantedBy = ["multi-user.target"];
          pathConfig.PathChanged = "${data.lifeDir}/schedule/schedule.db";
        };
        paperclip-finance-watch = {
          wantedBy = ["multi-user.target"];
          pathConfig.PathChanged = ["${data.lifeDir}/ledger/main.beancount" "${data.lifeDir}/ledger/subscriptions.toml"];
        };
      };

      systemd.timers = {
        paperclip-life-sync = {
          wantedBy = ["timers.target"];
          timerConfig.OnCalendar = "daily";
        };
        paperclip-finance-watch = {
          wantedBy = ["timers.target"];
          timerConfig.OnCalendar = "*-*-* 09:00:00";
        };
        paperclip-patch-watch = {
          wantedBy = ["timers.target"];
          timerConfig = {
            OnCalendar = "*-*-* 10:00:00";
            Persistent = true;
          };
        };
        paperclip-rss-fetch = {
          wantedBy = ["timers.target"];
          timerConfig = {
            OnCalendar = "*-*-* 07:00:00";
            Persistent = true;
          };
        };
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [data.port data.ciGate.port];
    };
  };
}
