{
  mzwing.configs."security/ssh" = {
    managesNixPackage = true;
    home = {config, ...}: {
      programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        includes = ["${config.home.homeDirectory}/.ssh/config.d/*"];
      };
    };
  };
}
