{
  mzwing.hosts.nixos.mzwing-huaweicloud-gz = {
    hostname = "mzwing-huaweicloud-gz";
    system = "x86_64-linux";
    type = "server";
    username = "mzwing";
    useremail = "mzwing@mzwing.eu.org";

    # No provider feature: an ECS is a plain QEMU guest, and _hardware.nix imports qemu-guest.nix itself.
    platforms = [
      "common/china-mirrors"
      "nixos/disk/vda-ext4"
      "nixos/server/base"
      "nixos/server/ssh"
      "nixos/server/zram"
      "users/mzwing"
      "users/root"
    ];

    configs = [
      "ai/magpie"
      "editor/neovim"
      "network/syncthing"
      "network/tailscale"
      "security/gpg"
      "security/rbw"
      "security/ssh"
      "server/caddy"
      "server/mosdns"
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
      ./_swap.nix
    ];
  };
}
