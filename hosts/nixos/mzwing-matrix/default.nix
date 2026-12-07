{
  mzwing.hosts.nixos.mzwing-matrix = {
    hostname = "mzwing-matrix";
    system = "x86_64-linux";
    type = "server";
    username = "mzwing";
    useremail = "mzwing@mzwing.eu.org";

    platforms = [
      "common/china-mirrors"
      "nixos/server/base"
      "nixos/server/ssh"
      "nixos/server/zram"
      "users/mzwing"
      "users/root"
    ];

    configs = [
      "ai/antigravity"
      "ai/baton"
      "ai/colab"
      "ai/deja-vu"
      "ai/devin-search"
      "ai/gryph"
      "ai/mcp"
      "ai/omp"
      "ai/paperclip/server"
      "ai/paseo"
      "ai/pi-coding-agent"
      "ai/skills"
      "development/devenv"
      "development/tools"
      "development/wakatime"
      "editor/neovim"
      "games/alpha-persei-cluster"
      "network/sing-box"
      "network/syncthing"
      "network/tailscale"
      "security/gpg"
      "security/ssh"
      "shell/direnv"
      "shell/eza"
      "shell/fd"
      "shell/fish"
      "shell/starship"
      "shell/yazi"
      "system/uptarn"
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
      ./_disk.nix
      ./_hardware.nix
      ./_network.nix
      ./_services.nix
    ];
  };
}
