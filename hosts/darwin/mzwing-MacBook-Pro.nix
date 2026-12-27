{
  mzwing.hosts.darwin."mzwing-MacBook-Pro" = {
    hostname = "mzwing-MacBook-Pro";
    system = "aarch64-darwin";
    type = "desktop";
    username = "mzwing";
    useremail = "mzwing@mzwing.eu.org";

    platforms = [
      "common/china-mirrors"
      "common/fonts"
      "darwin/homebrew"
      "darwin/system"
      "users/mzwing"
    ];

    configs = [
      "ai/antigravity"
      "ai/claude-code"
      "ai/colab"
      "ai/deja-vu"
      "ai/devin-search"
      "ai/gemini"
      "ai/gryph"
      "ai/magpie"
      "ai/mcp"
      "ai/oh-my-webbridge"
      "ai/omp"
      "ai/paseo"
      "ai/pi-coding-agent"
      "ai/skills"
      "ai/tools"
      "ai/unihistory"
      "ai/zcode"
      "browser/arc"
      "browser/chromium"
      "browser/safari"
      "browser/yab"
      "browser/zen"
      "desktop/wanxiang"
      "development/android/tools"
      "development/devenv"
      "development/tools"
      "development/wakatime"
      "editor/neovim"
      "editor/vscode"
      "editor/winc"
      "editor/zed"
      "games/heroic"
      "games/pvz"
      "games/xmcl"
      "media/player"
      "network/downloader"
      "network/sing-box"
      "network/syncthing"
      "network/tools"
      "office/communication"
      "office/document"
      "office/email"
      "remote/moonlight"
      "remote/punktfunk"
      "remote/windows-app"
      "security/bitwarden"
      "security/gpg"
      "security/ssh"
      "security/triwarden"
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
      "system/virtualization"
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
        pkgs.bash
        pkgs.bind
        pkgs.iproute2mac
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
