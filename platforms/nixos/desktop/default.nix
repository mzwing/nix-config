let
  freetypeProperties = builtins.concatStringsSep " " [
    "cff:no-stem-darkening=0"
    "cff:darkening-parameters=500,250,1000,175,1667,125,2333,0"
    "autofitter:no-stem-darkening=0"
    "autofitter:darkening-parameters=500,250,1000,175,1667,125,2333,0"
    "type1:no-stem-darkening=0"
    "t1cid:no-stem-darkening=0"
  ];
in {
  mzwing.platforms."nixos/desktop" = {
    nixos = {
      config,
      hostname,
      lib,
      pkgs,
      username,
      ...
    }: {
      networking.hostName = hostname;
      boot.tmp.cleanOnBoot = true;
      users.users.${username}.linger = false;
      services.openssh.settings.PermitRootLogin = "no";
      networking.networkmanager.enable = true;
      boot.kernelPackages = lib.mkDefault pkgs.linuxPackages_latest;
      age.identityPaths = ["${config.users.users.${username}.home}/.ssh/agenix"];
      environment.sessionVariables.FREETYPE_PROPERTIES = freetypeProperties;
      i18n = {
        defaultLocale = "zh_CN.UTF-8";
        supportedLocales = [
          "C.UTF-8/UTF-8"
          "en_US.UTF-8/UTF-8"
          "zh_CN.UTF-8/UTF-8"
        ];
      };
      fonts = {
        enableDefaultPackages = true;
        packages = [
          pkgs.apple-sf-pro
          pkgs.inter
          pkgs.noto-fonts-cjk-sans
          pkgs.noto-fonts-cjk-serif
          pkgs.noto-fonts-color-emoji
        ];
        fontconfig = {
          antialias = true;
          hinting = {
            enable = true;
            style = "slight";
          };
          # Fractional Wayland scaling (1.25x) and dark UI produce color fringing when RGB subpixel masks are resampled or sRGB-blended
          subpixel = {
            rgba = "none";
            lcdfilter = "none";
          };
          defaultFonts = {
            sansSerif = [
              "SF Pro Text"
              "SF Pro"
              "PingFang SC"
              "Inter"
              "Noto Sans CJK SC"
            ];
            serif = [
              "PingFang SC"
              "Noto Serif CJK SC"
            ];
            monospace = [
              "JetBrainsMono Nerd Font"
              "JetBrains Mono"
              "PingFang SC"
              "Noto Sans CJK SC"
            ];
            emoji = ["Noto Color Emoji"];
          };
        };
      };
      security.polkit.enable = true;
      security.rtkit.enable = true;
      services = {
        pipewire = {
          enable = true;
          alsa.enable = true;
          alsa.support32Bit = true;
          pulse.enable = true;
          wireplumber.enable = true;
        };
        pulseaudio.enable = false;
        gvfs.enable = true;
        udisks2.enable = true;
        upower.enable = true;
        power-profiles-daemon.enable = true;
      };
      xdg.portal = {
        enable = true;
        extraPortals = [
          pkgs.xdg-desktop-portal-gtk
          pkgs.xdg-desktop-portal-gnome
        ];
      };
    };
    home = {
      home.guiSessionVariables.FREETYPE_PROPERTIES = freetypeProperties;
    };
  };
}
