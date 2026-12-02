let
  relay = import ../../data/telegram-relay.nix;
in {
  mzwing.configs."server/telegram-relay" = {
    managesNixPackage = true;
    nixos = {
      config,
      secrets,
      ...
    }: {
      age.secrets.telegram-relay-bot-token.file = secrets."telegram-relay/bot-token";
      services.telegram-relay = {
        enable = true;
        listenAddress = "0.0.0.0:${toString relay.port}";
        chatId = relay.chatId;
        environmentFile = config.age.secrets.telegram-relay-bot-token.path;
      };
      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [relay.port];
    };
  };
}
