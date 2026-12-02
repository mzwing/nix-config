{
  mzwing.hosts.nixos.mzwing-azure = {
    hostname = "mzwing-azure";
    system = "x86_64-linux";
    type = "server";
    username = "mzwing";
    useremail = "mzwing@mzwing.eu.org";
    site = "azure.openlist.service.mzwing.eu.org";

    platforms = [
      "nixos/cloud/azure"
      "nixos/server/base"
      "nixos/server/ssh"
      "nixos/server/uefi"
      "nixos/server/zram"
      "users/mzwing"
      "users/root"
    ];

    configs = [
      "ai/magpie"
      "ai/paperclip/ingress"
      "editor/neovim"
      "network/sing-box"
      "network/sing-box-warp"
      "network/syncthing"
      "network/tailscale"
      "security/gpg"
      "security/ssh"
      "server/caddy"
      "server/openlist"
      "server/telegram-relay"
      "shell/direnv"
      "shell/eza"
      "shell/fd"
      "shell/fish"
      "shell/starship"
      "shell/yazi"
      "system/uptarn"
      "vcs/git"
    ];

    packages = {
      system = pkgs: [
        pkgs.any-nix-shell
        pkgs.bind
        pkgs.nur.repos.mzwing.haru
      ];
      home = pkgs: [
        pkgs.bat
        pkgs.btop
        pkgs.fastfetch
        pkgs.fzf
        pkgs.jq
        pkgs.lazygit
        pkgs.man
        pkgs.nix-index
        pkgs.ripgrep
        pkgs.skim
        pkgs.zoxide
      ];
    };

    # No disko feature: the layout spans this VM's own pair of disks, so it lives next to the hardware it describes.
    modules = [
      ./_disk.nix
      ./_hardware.nix
      ./_locale.nix
      ./_network.nix
    ];
  };
}
