let
  mkWanxiangData = pkgs:
    pkgs.nur.repos.so1ve.rime-wanxiang.overrideAttrs (old: {
      # Keep Shift+Space from switching away from the active schema
      postPatch =
        (old.postPatch or "")
        + ''
          for schema in wanxiang.schema.yaml wanxiang_english.schema.yaml; do
            substituteInPlace "$schema" \
              --replace-fail '    - {when: always, accept: Shift+space, select: .next}  #下一个方案' ""
          done
          substituteInPlace wanxiang.schema.yaml \
            --replace-fail '    Left: left_by_char_no_loop' '    Left: left_by_syllable_no_loop' \
            --replace-fail '    Right: right_by_char_no_loop' '    Right: right_by_syllable_no_loop'
        '';
    });
  mkRimePackage = pkgs:
    pkgs.fcitx5-rime.override {
      rimeDataPkgs = [(mkWanxiangData pkgs)];
    };
  fcitxProfile = {
    "Groups/0" = {
      Name = "Default";
      "Default Layout" = "us";
      DefaultIM = "rime";
    };
    "Groups/0/Items/0".Name = "rime";
    "Groups/0/Items/1".Name = "keyboard-us";
    GroupOrder."0" = "Default";
  };
in {
  mzwing.platforms."nixos/desktop" = {
    nixos = {
      config,
      hostname,
      lib,
      pkgs,
      username,
      ...
    }: let
      rimePackage = mkRimePackage pkgs;
    in {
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
            addons = [rimePackage];
            settings.inputMethod = fcitxProfile;
          };
        };
      };
      # Qt does not support the text-input-v3 protocol used by Niri
      environment.variables.QT_IM_MODULE = "fcitx";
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
        rimePackage
        pkgs.nur.repos.so1ve.rime-lmdg
      ];
    };
    home = {
      config,
      lib,
      pkgs,
      ...
    }: let
      rimePackage = mkRimePackage pkgs;
      languageModel = "${pkgs.nur.repos.so1ve.rime-lmdg}/share/rime-data/wanxiang-lts-zh-hans.gram";
    in {
      home.activation.backupFcitxProfile = lib.hm.dag.entryBetween ["linkGeneration"] ["writeBoundary"] ''
        fcitx_profile=${lib.escapeShellArg "${config.xdg.configHome}/fcitx5/profile"}
        if [ -f "$fcitx_profile" ] && [ ! -L "$fcitx_profile" ]; then
          run mv --backup=numbered -- "$fcitx_profile" "$fcitx_profile.before-home-manager"
        fi
      '';
      home.activation.restartFcitx = lib.hm.dag.entryAfter ["onFilesChange" "reloadSystemd"] ''
        if ${pkgs.systemd}/bin/systemctl --user is-active --quiet app-org.fcitx.Fcitx5@autostart.service; then
          run ${pkgs.systemd}/bin/systemctl --user restart app-org.fcitx.Fcitx5@autostart.service
        fi
      '';
      xdg.configFile = {
        "fcitx5/profile" = {
          force = true;
          text = lib.generators.toINI {} fcitxProfile;
        };
        # Clear AltTriggerKeys so Rime handles Shift for Chinese/English toggling
        "fcitx5/config".text = lib.generators.toINI {} {
          "Hotkey/TriggerKeys" = {
            "0" = "Control+space";
            "1" = "Super+space";
          };
          "Hotkey/AltTriggerKeys"."0" = "";
        };
        "fcitx5/conf/rime.conf".text = "PreeditCursorPositionAtBeginning=False\n";
        "fcitx5/conf/classicui.conf".text = ''
          Vertical Candidate List=False
          WheelForPaging=True
          Font="SF Pro Text 11"
          MenuFont="SF Pro Text 10"
          TrayFont="SF Pro Text Bold 10"
          TrayOutlineColor=#00000000
          TrayTextColor=#ffffff
          PreferTextIcon=False
          ShowLayoutNameInIcon=True
          UseInputMethodLanguageToDisplayText=True
          Theme=noctalia
          DarkTheme=noctalia
          UseDarkTheme=False
          UseAccentColor=False
          PerScreenDPI=True
        '';
      };
      xdg.dataFile = {
        "fcitx5/rime/wanxiang-lts-zh-hans.gram".source = languageModel;
        "fcitx5/rime/default.custom.yaml" = {
          text = ''
            # shared-data: ${rimePackage}
            # language-model: ${languageModel}
            patch:
              __include: wanxiang_suggested_default:/
              menu/alternative_select_labels: ['1.', '2.', '3.', '4.', '5.', '6.', '7.', '8.', '9.', '0.']
              schema_list:
                - schema: wanxiang
          '';
          # Nix store mtimes are 1970, so Rime's compiled cache must rebuild explicitly when this file changes
          onChange = ''
            rime_data_dir=${lib.escapeShellArg "${config.xdg.dataHome}/fcitx5/rime"}
            rm -rf "$rime_data_dir/build"
            ${pkgs.librime}/bin/rime_deployer \
              --build "$rime_data_dir" "${rimePackage}/share/rime-data" "$rime_data_dir/build"
            (
              cd "$rime_data_dir"
              ${pkgs.librime}/bin/rime_deployer --set-active-schema wanxiang
            )
          '';
        };
      };
    };
  };
}
