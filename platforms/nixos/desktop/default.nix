{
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
      i18n = {
        defaultLocale = "zh_CN.UTF-8";
        supportedLocales = [
          "C.UTF-8/UTF-8"
          "en_US.UTF-8/UTF-8"
          "zh_CN.UTF-8/UTF-8"
        ];
        inputMethod = {
          enable = true;
          type = "fcitx5";
          fcitx5 = {
            waylandFrontend = true;
            addons = [pkgs.qt6Packages.fcitx5-chinese-addons];
          };
        };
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
          subpixel.rgba = "rgb";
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
      mzwing.ci.packages = [
        pkgs.qt6Packages.fcitx5-chinese-addons
      ];
    };
  };
}
