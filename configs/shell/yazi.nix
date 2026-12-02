{
  mzwing.configs."shell/yazi" = {
    managesNixPackage = true;
    home = {hasSoftware, ...}: {
      programs.yazi = {
        enable = true;
        enableFishIntegration = hasSoftware "fish";
        settings.manager = {
          show_hidden = true;
          sort_dir_first = true;
        };
      };
    };
  };
}
