{
  mzwing.platforms."nixos/server/ssh".nixos.services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
  };
}
