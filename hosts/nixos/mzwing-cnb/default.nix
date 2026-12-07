{
  mzwing.hosts.nixos.mzwing-cnb = {
    hostname = "mzwing-cnb";
    system = "x86_64-linux";
    type = "container";
    # CNB runs everything in the workspace as root.
    username = "root";
    useremail = "mzwing@mzwing.eu.org";

    platforms = [
      "common/china-mirrors"
      "nixos/container/cnb-workspace"
      "nixos/container/docker"
    ];

    configs = [
      "ai/baton"
      "ai/colab"
      "ai/deja-vu"
      "ai/devin-search"
      "ai/gryph"
      "ai/mcp"
      "ai/omp"
      "ai/paseo"
      "ai/pi-coding-agent"
      "ai/skills"
      "development/devenv"
      "development/tools"
      "development/wakatime"
      "editor/code-server"
      "editor/neovim"
      "editor/vscode"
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
  };
}
