let
  relay = import ../../../../data/telegram-relay.nix;
in {
  mzwing.features."software/server/telegram-relay" = {
    meta.platforms = ["nixos"];

    nixos = {
      config,
      pkgs,
      secrets,
      ...
    }: {
      age.secrets.telegram-relay-bot-token.file = secrets."telegram-relay/bot-token";

      systemd.services.telegram-relay = {
        description = "Forward what tailnet machines POST to mzwing's Telegram";
        wantedBy = ["multi-user.target"];
        wants = ["network-online.target"];
        after = ["network-online.target"];
        environment = {
          LISTEN = "0.0.0.0:${toString relay.port}";
          CHAT_ID = relay.chatId;
        };
        serviceConfig = {
          ExecStart = pkgs.writers.writePython3 "telegram-relay" {flakeIgnore = ["E501"];} (builtins.readFile ../../../../scripts/telegram_relay.py);
          DynamicUser = true;
          # Holds BOT_TOKEN=…
          EnvironmentFile = config.age.secrets.telegram-relay-bot-token.path;
          Restart = "on-failure";
        };
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [relay.port];
    };
  };
}
