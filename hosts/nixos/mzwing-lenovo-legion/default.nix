{
  mzwing.hosts.nixos.mzwing-lenovo-legion = {
    hostname = "mzwing-lenovo-legion";
    system = "x86_64-linux";
    type = "desktop";
    username = "mzwing";
    useremail = "mzwing@mzwing.eu.org";

    platforms = [
      "common/china-mirrors"
      "common/fonts"
      "nixos/desktop"
      "nixos/server/base"
      "nixos/server/ssh"
      "nixos/server/zram"
      "users/mzwing"
      "users/root"
    ];

    configs = [
      "ai/antigravity"
      "ai/baton"
      "ai/claude-code"
      "ai/colab"
      "ai/deja-vu"
      "ai/devin-search"
      "ai/gryph"
      "ai/magpie"
      "ai/mcp"
      "ai/oh-my-webbridge"
      "ai/omp"
      "ai/paseo"
      "ai/pi-coding-agent"
      "ai/skills"
      "ai/tools"
      "ai/zcode"
      "browser/chromium"
      "browser/zen"
      "desktop/niri"
      "development/android/tools"
      "development/devenv"
      "development/tools"
      "development/wakatime"
      "editor/neovim"
      "editor/vscode"
      "editor/zed"
      "games/heroic"
      "media/player"
      "network/downloader"
      "network/sing-box"
      "network/syncthing"
      "network/tailscale"
      "network/tools"
      "office/communication"
      "office/document"
      "office/email"
      "remote/moonlight"
      "remote/punktfunk"
      "security/bitwarden"
      "security/gpg"
      "security/ssh"
      "server/caddy"
      "shell/direnv"
      "shell/eza"
      "shell/fd"
      "shell/fish"
      "shell/ghostty"
      "shell/haru"
      "shell/starship"
      "shell/yazi"
      "system/java"
      "system/uptarn"
      "system/virtualization"
      "system/winboat"
      "system/wine"
      "utility/cad"
      "utility/creative"
      "utility/ctf"
      "utility/gh"
      "utility/tangled"
      "utility/tools"
      "vcs/git"
      "vcs/jujutsu"
    ];

    packages = {
      system = pkgs: [
        pkgs.any-nix-shell
        pkgs.bind
        pkgs.pciutils
        pkgs.usbutils
        pkgs.nvme-cli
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
      ./_legion.nix
      ./_gpu.nix
      ./_network.nix
    ];
  };
}
