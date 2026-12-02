{
  mzwing.configs."ai/deja-vu" = {
    managesNixPackage = true;
    home = {
      hasSoftware,
      lib,
      pkgs,
      ...
    }: {
      home = {
        packages = [pkgs.deja-vu];
        sessionVariables.DEJA_NO_UPDATE_NOTICE = "1";
      };
      programs = {
        mcp.servers.deja = lib.mkIf (hasSoftware "mcp") {
          command = lib.getExe pkgs.deja-vu;
          args = ["mcp"];
          env.DEJA_NO_UPDATE_NOTICE = "1";
        };
        agent-skills.skills.enable = lib.mkIf (hasSoftware "skills") ["deja-search"];
        omp.rules.deja-vu = lib.mkIf (hasSoftware "omp") ./_data/omp-rule.md;
      };
    };
  };
}
