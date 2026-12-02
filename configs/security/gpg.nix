{
  mzwing.configs."security/gpg" = {
    triggers = [
      "security/gpg"
      "gpg"
      "gnupg"
    ];
    managesNixPackage = true;
    nixos = {pkgs, ...}: {environment.systemPackages = [pkgs.gnupg];};
    home = {
      hasSoftware,
      pkgs,
      type,
      ...
    }: {
      programs.gpg.enable = true;
      services.gpg-agent = {
        enable = true;
        enableFishIntegration = hasSoftware "fish";
        enableSshSupport = type != "desktop" && hasSoftware "ssh";
        pinentry.package =
          if pkgs.stdenv.hostPlatform.isDarwin
          then pkgs.pinentry_mac
          else pkgs.pinentry-curses;
      };
    };
  };
}
