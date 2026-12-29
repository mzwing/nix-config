{
  mzwing.configs."vcs/git" = {
    managesNixPackage = true;
    system = {pkgs, ...}: {
      environment.systemPackages = [
        pkgs.git-with-cow
        pkgs.git-extras
        pkgs.nur.repos.mzwing.git-cow
      ];
    };
    home = {
      config,
      lib,
      pkgs,
      type,
      useremail,
      ...
    }: {
      home.packages = lib.mkIf (!config.submoduleSupport.enable) [
        pkgs.git-extras
        pkgs.nur.repos.mzwing.git-cow
      ];
      home.activation.removeExistingGitconfig = lib.mkIf config.submoduleSupport.enable (lib.hm.dag.entryBefore ["checkLinkTargets"] ''
        rm -f ~/.gitconfig
      '');
      programs.git = {
        enable = true;
        package = pkgs.git-with-cow;
        lfs.enable = true;
        ignores = [
          ".DS_Store"
          ".devenv*"
          "devenv.local.nix"
          "devenv.local.yaml"
          ".direnv"
          ".pre-commit-config.yaml"
          ".mcp.json"
          ".agents/plugins/devenv"
        ];
        signing = {
          key = null;
          signByDefault = type != "container";
          format = "openpgp";
        };
        includes = [
          {
            path = "~/work/.gitconfig";
            condition = "gitdir:~/work/";
          }
        ];
        settings =
          {
            user.email = useremail;
            user.name = "mzwing";
            init.defaultBranch = "master";
            trim.bases = "develop,master,main";
            push.autoSetupRemote = true;
            pull.rebase = true;
            log.date = "iso";
            color.ui = true;
            alias = {
              br = "branch";
              co = "checkout";
              st = "status";
              ls = "log --pretty=format:\"%C(yellow)%h%Cred%d\\\\ %Creset%s%Cblue\\\\ [%cn]\" --decorate";
              ll = "log --pretty=format:\"%C(yellow)%h%Cred%d\\\\ %Creset%s%Cblue\\\\ [%cn]\" --decorate --numstat";
              cm = "commit -m";
              ca = "commit -am";
              dc = "diff --cached";
              amend = "commit --amend -m";
              update = "submodule update --init --recursive";
              foreach = "submodule foreach";
            };
          }
          // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {credential.helper = "osxkeychain";};
      };
    };
  };
}
