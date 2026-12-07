{
  mzwing.hosts.nixos.mzwing-instabox = {
    hostname = "mzwing-instabox";
    system = "x86_64-linux";
    type = "container";
    # Container features decrypt system secrets through this user's agenix into /run/agenix, which takes root
    username = "root";
    useremail = "mzwing@mzwing.eu.org";

    platforms = [
      "nixos/container/nspawn"
      "nixos/server/ssh"
      "users/root"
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
      "editor/neovim"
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
