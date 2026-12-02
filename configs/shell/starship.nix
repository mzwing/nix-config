{
  mzwing.configs."shell/starship" = {
    managesNixPackage = true;
    home = {hasSoftware, ...}: {
      programs.starship = {
        enable = true;
        enableFishIntegration = hasSoftware "fish";
        enableInteractive = false;
        enableTransience = true;
        presets = [
          "nerd-font-symbols"
          # "jetpack"
        ];
      };
    };
  };
}
