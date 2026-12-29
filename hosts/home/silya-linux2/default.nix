{
  mzwing.hosts.home.silya-linux2 = {
    hostname = "silya-linux2";
    system = "x86_64-linux";
    type = "server";
    username = "mzwing";
    useremail = "mzwing@mzwing.eu.org";

    platforms = [
      "common/china-mirrors"
    ];

    configs = [
      "development/devenv"
      "development/tools"
      "editor/neovim"
      "security/ssh"
      "shell/direnv"
      "shell/eza"
      "shell/fd"
      "shell/fish"
      "shell/starship"
      "shell/yazi"
      "utility/tools"
      "vcs/git"
      "vcs/jujutsu"
    ];

    packages.home = pkgs: [
      pkgs.any-nix-shell
      pkgs.bat
      pkgs.bind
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

    modules = [
      ({lib, ...}: {
        mzwing.nix = {
          unreachableSubstituters = ["https://cache.nixos-cuda.org"];
          useCacheCdn = true;
        };
        # Shared lab host: do not keep personal signing keys on the machine
        programs.git.signing.signByDefault = lib.mkForce false;
      })
    ];
  };
}
