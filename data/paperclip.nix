rec {
  port = 3100;
  lifeDir = "/var/lib/paperclip-life";
  ciGate = {
    host = "100.116.24.23";
    port = 3101;
  };
  hooksDomain = "hooks.service.mzwing.eu.org";
  telegram = {
    allowedUserIds = [(import ./telegram-relay.nix).chatId];
    chatId = null;
    topics = {};
  };
}
