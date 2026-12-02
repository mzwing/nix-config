{
  lib,
  symlinkJoin,
  writeShellScript,
  git,
  git-cow,
}: let
  wrapper = writeShellScript "git" ''
    if [ "''${1-}" = worktree ] && [ "''${2-}" = add ] && [ -z "''${GIT_COW_WRAPPED:-}" ]; then
      shift 2
      GIT_COW_WRAPPED=1 exec ${git-cow}/bin/git-cow add "$@"
    fi
    exec ${git}/bin/git "$@"
  '';
in
  symlinkJoin {
    name = "git-with-cow-${git.version}";
    inherit (git) version meta;
    paths = [git];
    postBuild = ''
      rm $out/bin/git
      ln -s ${wrapper} $out/bin/git
    '';
  }
