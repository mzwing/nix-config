{
  mzwing.hosts.nixos.mzwing-lycheen-us = {
    hostname = "mzwing-lycheen-us";
    system = "x86_64-linux";
    type = "server";
    username = "mzwing";
    useremail = "mzwing@mzwing.eu.org";
    site = "lycheen.openlist.service.mzwing.eu.org";

    platforms = [
      "nixos/server/base"
      "nixos/server/ssh"
      "nixos/server/uefi"
      "nixos/server/zram"
      "users/mzwing"
      "users/root"
    ];

    configs = [
      "ai/magpie"
      "editor/neovim"
      "network/sing-box"
      "network/syncthing"
      "network/tailscale"
      "security/gpg"
      "security/ssh"
      "server/caddy"
      "server/openlist"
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

    modules = [
      ./_disk.nix
      ./_hardware.nix
      ./_magpie.nix
      ./_network.nix
      ./_users.nix
    ];
  };
}
