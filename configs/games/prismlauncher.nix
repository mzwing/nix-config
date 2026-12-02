{
  mzwing.configs."games/prismlauncher" = {
    managesNixPackage = true;
    # TODO: complete Prism Launcher configuration
    home = {
      lib,
      pkgs,
      ...
    }:
      lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        programs.prismlauncher.enable = true;
      };
  };
}
