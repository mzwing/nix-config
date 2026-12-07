{
  mzwing.configs."ai/gryph" = {
    managesNixPackage = true;
    home = {
      config,
      hasSoftware,
      lib,
      ...
    }:
      lib.mkMerge [
        {
          programs.gryph = {
            enable = true;
            settings.storage.retention_days = 30;
          };
          mzwing.ci.packages = [config.programs.gryph.package];
        }
        (lib.mkIf (hasSoftware "claude-code") {
          programs.claude-code.settings.hooks = config.programs.gryph.hooks.claude-code;
        })
        (lib.mkIf (hasSoftware "pi-coding-agent") {
          programs.gryph.enableIntegration.pi-agent = true;
        })
      ];
  };
}
