{
  config.mzwing.internal."core/home-base" = {
    home = {
      config,
      lib,
      pkgs,
      ...
    }: {
      programs.home-manager.enable = true;
      programs.command-not-found.enable = false;
      home = {
        stateVersion = "26.11";
        sessionVariables =
          {
            LANG = "zh_CN.UTF-8";
            LANGUAGE = "zh_CN";
            DO_NOT_TRACK = 1;
            HOMEBREW_NO_ANALYTICS = 1;
            NEXT_TELEMETRY_DISABLED = 1;
            NUXT_TELEMETRY_DISABLED = 1;
            TELEMETRY_DISABLED = 1;
          }
          // lib.optionalAttrs (!config.submoduleSupport.enable && pkgs.stdenv.hostPlatform.isLinux) {
            TERMINFO_DIRS = "${config.home.profileDirectory}/share/terminfo:/etc/terminfo:/lib/terminfo:/usr/share/terminfo";
          };
      };
      age.identityPaths = ["${config.home.homeDirectory}/.ssh/agenix"];
    };
  };
}
