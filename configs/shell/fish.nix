{
  mzwing.configs."shell/fish" = {
    managesNixPackage = true;
    system = {
      pkgs,
      username,
      ...
    }: {
      programs.fish.enable = true;
      environment.shells = [pkgs.fish];
      users.users.${username}.shell = pkgs.fish;
    };
    home = {
      hasSoftware,
      lib,
      pkgs,
      ...
    }: {
      programs = {
        fish = {
          enable = true;
          generateCompletions = true;
          plugins =
            map (x: {
              name = x.pname;
              src = x;
            }) (with pkgs.nur.repos.mzwing; [
              replay-fish
              getopts-fish
            ])
            ++ map (x: {inherit (x) name src;}) (with pkgs.fishPlugins; [
              async-prompt
              autopair
              done
              fzf-fish
              z
            ]);
          shellAliases = {
            ".." = "cd ../";
            gg = lib.mkIf (hasSoftware "lazygit") "lazygit";
          };
          shellInit = "set -g fish_greeting";
          interactiveShellInit =
            lib.optionalString (hasSoftware "any-nix-shell") "any-nix-shell fish --info-right | source\n"
            + ''
              if set -q FISH_FORK_PWD_HINT
                if test (string match -r '^/' $FISH_FORK_PWD_HINT)
                  cd $FISH_FORK_PWD_HINT
                end
              end

              if test -x /opt/homebrew/bin/brew
                /opt/homebrew/bin/brew shellenv | source

                if test -d (brew --prefix)"/share/fish/completions"
                  set -p fish_complete_path (brew --prefix)/share/fish/completions
                end

                if test -d (brew --prefix)"/share/fish/vendor_completions.d"
                  set -p fish_complete_path (brew --prefix)/share/fish/vendor_completions.d
                end
              end
            '';
        };
        skim.enableFishIntegration = lib.mkIf (hasSoftware "skim") true;
        zoxide.enableFishIntegration = lib.mkIf (hasSoftware "zoxide") true;
        fzf.enableFishIntegration = lib.mkIf (hasSoftware "fzf") true;
        nix-index.enableFishIntegration = lib.mkIf (hasSoftware "nix-index") true;
      };
      home.shellAliases = {
        urldecode = "python3 -c 'import sys, urllib.parse as ul; print(ul.unquote_plus(sys.stdin.read()))'";
        urlencode = "python3 -c 'import sys, urllib.parse as ul; print(ul.quote_plus(sys.stdin.read()))'";
        nixfmt = "alejandra --exclude ./.devenv --exclude ./.devbox";
      };
    };
  };
}
