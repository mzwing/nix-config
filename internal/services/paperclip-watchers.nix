{...}: let
  data = import ../../data/paperclip.nix;
in {
  config.mzwing.internal."services/paperclip-watchers".nixos = {
    config,
    hasSoftware,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.mzwing.paperclip;
    tools = pkgs.paperclip-tools;
    watcher = command: writable: {
      environment = {
        PAPERCLIP_LIFE_DIR = data.lifeDir;
        PAPERCLIP_WATCH_STATE = watchState;
        PAPERCLIP_PATCHES_FILE = toString cfg.patchesFile;
        PAPERCLIP_FEEDS_FILE = toString cfg.feedsFile;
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
    options.mzwing.paperclip = {
      feedsFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
      };
      patchesFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
      };
    };
    config = lib.mkIf (hasSoftware "ai/paperclip/server" && cfg.feedsFile != null && cfg.patchesFile != null) {
      users.users.paperclip-watch = {
        isSystemUser = true;
        group = "paperclip-life";
      };
      users.groups.paperclip-life.members = [
        "paperclip"
        "paperclip-watch"
      ];

      systemd.tmpfiles.rules = [
        "d ${data.lifeDir} 0750 paperclip-watch paperclip-life -"
        "d ${data.lifeDir}/schedule 2770 paperclip-watch paperclip-life -"
        "d ${data.lifeDir}/ledger 2770 paperclip-watch paperclip-life -"
        "d ${data.lifeDir}/status 2750 paperclip-watch paperclip-life -"
        "d ${data.lifeDir}/news 2750 paperclip-watch paperclip-life -"
        "d ${watchState}/ci 0700 paperclip-watch paperclip-life -"
      ];

      systemd.services = {
        paperclip.serviceConfig = {
          ReadWritePaths = [
            "${data.lifeDir}/schedule"
            "${data.lifeDir}/ledger"
          ];
          ProtectHome = true;
          UMask = lib.mkForce "0007";
        };
        paperclip-life-sync =
          lib.recursiveUpdate (watcher "life-sync" [
            watchState
            "${data.lifeDir}/status"
          ]) {
            serviceConfig.Type = "oneshot";
          };
        paperclip-finance-watch =
          lib.recursiveUpdate (watcher "finance-watch" [
            watchState
            "${data.lifeDir}/status"
          ]) {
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
          pathConfig.PathChanged = [
            "${data.lifeDir}/ledger/main.beancount"
            "${data.lifeDir}/ledger/subscriptions.toml"
          ];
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

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [data.ciGate.port];
    };
  };
}
