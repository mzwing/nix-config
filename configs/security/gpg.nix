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
        enableSshSupport = type != "desktop" && hasSoftware "ssh" && !(hasSoftware "rbw");
        pinentry.package =
          if pkgs.stdenv.hostPlatform.isDarwin
          then pkgs.pinentry_mac
          else if type == "desktop"
          then pkgs.pinentry-gnome3
          else pkgs.pinentry-curses;
      };
    };
  };
}
