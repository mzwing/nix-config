{
  time.timeZone = "Asia/Shanghai";

  # internal/services/sing-box configures services.resolved.settings.Resolve, and enabling resolved also points NetworkManager at systemd-resolved
  services.resolved.enable = true;

  mzwing.sing-box = {
    role = "client";
    clientProfile = "linux";
  };
}
