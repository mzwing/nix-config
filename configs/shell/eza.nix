{
  mzwing.configs."shell/eza" = {
    managesNixPackage = true;
    home = {
      hasSoftware,
      lib,
      ...
    }: {
      programs.eza = {
        enable = true;
        enableFishIntegration = hasSoftware "fish";
        git = true;
        icons = "auto";
      };
      programs.fish.shellAliases = lib.mkIf (hasSoftware "fish") {
        ls = "eza --classify=auto --icons=auto --group-directories-first";
        l = "eza --classify=auto --icons=auto --group-directories-first -l";
        ll = "eza --classify=auto --icons=auto --group-directories-first -al";
        tree = "eza --classify=auto --icons=auto --tree";
      };
    };
  };
}
