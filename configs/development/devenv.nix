{
  mzwing.configs."development/devenv" = {
    managesNixPackage = true;
    system = {pkgs, ...}: {
      environment.systemPackages = [pkgs.devenv];
    };
    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      ...
    }:
      lib.mkMerge [
        (lib.mkIf (!config.submoduleSupport.enable) {
          home.packages = [pkgs.devenv];
        })
        (lib.mkIf (hasSoftware "fish") {
          home.packages = [pkgs.devenv-async];
          programs.fish.interactiveShellInit = lib.mkAfter ''
            ${lib.getExe pkgs.devenv-async} hook fish | source
          '';
        })
        (lib.mkIf (hasSoftware "starship") {
          xdg.configFile."devenv/config.yaml".text = ''
            version: 1
            shell:
              prompt_prefix: false
          '';
          programs.starship.settings.env_var = {
            devenv_building = {
              variable = "_DEVENV_STATUS_BUILDING";
              format = "[$env_value]($style) ";
              style = "bold yellow";
            };
            devenv_ready = {
              variable = "_DEVENV_STATUS_READY";
              format = "[$env_value]($style) ";
              style = "bold green";
            };
            devenv_failed = {
              variable = "_DEVENV_STATUS_FAILED";
              format = "[$env_value]($style) ";
              style = "bold red";
            };
          };
        })
      ];
  };
}
