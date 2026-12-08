{
  mzwing.configs."vcs/jujutsu" = {
    managesNixPackage = true;
    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      ...
    }:
      lib.mkMerge [
        {
          programs = {
            jujutsu = {
              enable = true;
              settings = {
                signing = {
                  behavior = "drop";
                  backend = "gpg";
                };
                git.private-commits = "description(glob:'wip:*') | description(glob:'private:*')";
                remotes.origin.auto-track-created-bookmarks = "*";
                revset-aliases."immutable_heads()" = "builtin_immutable_heads() | (trunk().. & ~mine())";
                templates.draft_commit_description = ''
                  concat(
                    builtin_draft_commit_description,
                    "\nJJ: ignore-rest\n",
                    diff.git(),
                  )
                '';
              };
            };
            jjui.enable = true;
            difftastic = {
              enable = true;
              jujutsu.enable = true;
            };
            mergiraf = {
              enable = true;
              enableJujutsuIntegration = true;
            };
          };
        }
        (lib.mkIf (hasSoftware "git") {
          programs.jujutsu.settings = {
            user = {inherit (config.programs.git.settings.user) name email;};
            revsets.git-sign-on-push = lib.mkIf config.programs.git.signing.signByDefault "~signed() & mine()";
          };
        })
        (lib.mkIf (hasSoftware "starship") {
          mzwing.ci.packages = [pkgs.jj-starship];
          programs.starship.settings = {
            format = "$username$hostname$directory\${custom.jj}$all";
            custom.jj = {
              when = true;
              shell = [(lib.getExe pkgs.jj-starship)];
              format = "($output )";
            };
            git_branch.disabled = true;
            git_commit.disabled = true;
            git_status.disabled = true;
          };
        })
      ];
  };
}
