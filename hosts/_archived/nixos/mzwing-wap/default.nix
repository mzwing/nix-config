{
  mzwing.hosts.nixos.mzwing-wap = {
    hostname = "mzwing-wap";
    system = "x86_64-linux";
    type = "server";
    username = "mzwing";
    useremail = "mzwing@mzwing.eu.org";

    # No provider feature: a plain QEMU guest, and _hardware.nix imports qemu-guest.nix itself.
    platforms = [
      "nixos/disk/vda-ext4"
      "nixos/server/base"
      "nixos/server/ssh"
      "nixos/server/zram"
      "users/mzwing"
      "users/root"
    ];

    configs = [
      "editor/neovim"
      "network/sing-box"
      "network/tailscale"
      "security/gpg"
      "security/ssh"
      "server/caddy"
      "shell/direnv"
      "shell/eza"
      "shell/fd"
      "shell/fish"
      "shell/starship"
      "shell/yazi"
      "vcs/git"
      "vcs/jujutsu"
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
      ./_hardware.nix
      ./_network.nix
    ];
  };
}
