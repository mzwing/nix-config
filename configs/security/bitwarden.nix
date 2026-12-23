{
  mzwing.configs."security/bitwarden" = {
    triggers = [
      "security/bitwarden"
      "bitwarden"
      "bitwarden-desktop"
    ];
    managesNixPackage = true;
    nixos = {
      hasSoftware,
      lib,
      pkgs,
      type,
      ...
    }: {
      environment.systemPackages = [pkgs.bitwarden-desktop];
      services.gnome.gcr-ssh-agent.enable = lib.mkIf (type == "desktop" && hasSoftware "ssh") false;
    };
    darwin.homebrew.masApps."Bitwarden" = 1352778147;
    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      type,
      ...
    }: let
      socket =
        if pkgs.stdenv.hostPlatform.isDarwin
        then "${config.home.homeDirectory}/Library/Containers/com.bitwarden.desktop/Data/.bitwarden-ssh-agent.sock"
        else "${config.home.homeDirectory}/.bitwarden-ssh-agent.sock";
    in
      lib.mkIf (type == "desktop" && hasSoftware "ssh") {
        home.sessionVariables.SSH_AUTH_SOCK = lib.mkDefault socket;
        systemd.user.sessionVariables.SSH_AUTH_SOCK = lib.mkIf pkgs.stdenv.hostPlatform.isLinux (lib.mkDefault socket);
        programs.ssh.settings."*" = {
          IdentityAgent = lib.mkDefault ''"${socket}"'';
          AddKeysToAgent = lib.mkDefault false;
        };
      };
  };
}
