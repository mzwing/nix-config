let
  agentContext = import ../../data/agent-context.nix;
in {
  mzwing.configs."ai/zcode" = {
    managesNixPackage = true;
    darwin.homebrew.casks = ["zcode"];
    home = {
      lib,
      pkgs,
      ...
    }: {
      programs.zcode = {
        enable = true;
        package = lib.mkIf pkgs.stdenv.hostPlatform.isLinux pkgs.zcode;
        context = ''
          ${agentContext.rules}
          ${agentContext.codegraph}
        '';
      };
    };
  };
}
