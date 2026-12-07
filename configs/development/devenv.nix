{
  mzwing.configs."development/devenv" = {
    managesNixPackage = true;
    system = {pkgs, ...}: {
      environment.systemPackages = [pkgs.devenv];
    };
    home = {
      hasSoftware,
      lib,
      ...
    }:
      lib.mkMerge [
        (lib.mkIf (hasSoftware "fish") {
          # nixpkgs's devenv package ships completions without vendor_conf.d
          programs.fish.interactiveShellInit = lib.mkAfter ''
            devenv hook fish | source
          '';
        })
        (lib.mkIf (hasSoftware "starship") {
          xdg.configFile."devenv/config.yaml".text = ''
            version: 1
            shell:
              prompt_prefix: false
          '';
        })
      ];
  };
}
