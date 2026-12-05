let
  data = import ../../../data/paperclip.nix;
  magpie = import ../../../data/magpie.nix;
in {
  mzwing.configs."ai/paperclip/server" = {
    managesNixPackage = true;

    nixos = {
      config,
      hasSoftware,
      inputs,
      lib,
      pkgs,
      secrets,
      username,
      ...
    }: let
      telegramConfig = (pkgs.formats.json {}).generate "paperclip-telegram-config.json" {
        botTokenFile = config.age.secrets.paperclip-telegram-bot-token.path;
        inherit (data.telegram) allowedUserIds chatId topics;
      };
    in {
      imports = [inputs.nur.repos.mzwing.modules.nixos.paperclip];

      mzwing.paperclip = {
        feedsFile = ./_data/feeds.toml;
        patchesFile = ../../../patches/patches.toml;
      };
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
        paperclip-telegram-bot-token = {
          file = secrets."matrix/paperclip/telegram-bot-token";
          owner = "paperclip";
        };
      };
      services.paperclip = {
        enable = true;
        package = pkgs.paperclip;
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
          pkgs.pi-coding-agent
          pkgs.paperclip-telegram
          pkgs.paperclip-tools
          pkgs.git
          pkgs.curl
          pkgs.jq
        ];
        settings = {
          server.allowedHostnames = [
            "mzwing-matrix"
            data.ciGate.host
          ];
          auth.disableSignUp = true;
          database.backup = {
            enabled = true;
            intervalMinutes = 360;
            retentionDays = 14;
          };
        };
      };
      systemd.services.paperclip.serviceConfig.ExecStartPre = [
        "${pkgs.paperclip-telegram}/bin/paperclip-telegram-sync"
      ];
      systemd.tmpfiles.rules =
        [
          "d ${config.services.paperclip.dataDir}/plugins 0750 paperclip paperclip -"
          "L+ ${config.services.paperclip.dataDir}/plugins/mzwing-telegram - - - - ${pkgs.paperclip-telegram}/lib/paperclip-telegram"
          "L+ ${config.services.paperclip.dataDir}/telegram-config.json - - - - ${telegramConfig}"
        ]
        ++ lib.optionals (hasSoftware "skills") [
          "d ${config.services.paperclip.dataDir}/.agents 0750 paperclip paperclip -"
          "L+ ${config.services.paperclip.dataDir}/.agents/skills - - - - ${config.home-manager.users.${username}.programs.agent-skills.bundlePath}"
        ];
      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [data.port];
    };
  };
}
