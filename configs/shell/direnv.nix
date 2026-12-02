{
  mzwing.configs."shell/direnv" = {
    managesNixPackage = true;
    home = {hasSoftware, ...}: {
      programs.direnv = {
        enable = true;
        enableFishIntegration = hasSoftware "fish";
        nix-direnv.enable = true;
      };
    };
  };
}
