let
  # Force Qt Quick (Noctalia, Noctalia Greeter, Quickshell) onto FreeType outlines at exact 1.25x scale instead of blurry RGB-fringed SDF
  qtQuickEnv = {
    QML_DISABLE_DISTANCEFIELD = "1";
    QT_SCALE_FACTOR_ROUNDING_POLICY = "PassThrough";
  };
  gtkFontRendering = {
    gtk-xft-antialias = 1;
    gtk-xft-hinting = 1;
    gtk-xft-hintstyle = "hintslight";
    gtk-xft-rgba = "none";
  };
in {
  mzwing.configs."desktop/niri" = {
    managesNixPackage = true;
    nixos = {
      inputs,
      lib,
      pkgs,
      username,
      ...
    }: {
      imports = [
        inputs.luciole.nixosModules.default
      ];
      environment.sessionVariables =
        qtQuickEnv
        // {
          NIXOS_OZONE_WL = "1";
          QT_QPA_PLATFORMTHEME = "kde";
          QT_STYLE_OVERRIDE = "breeze";
          XCURSOR_SIZE = "24";
          XCURSOR_THEME = "macOS";
        };
      environment.pathsToLink = ["/share/color-schemes"];
      programs.dconf.enable = true;
      programs.niri = {
        enable = true;
        package = inputs.biri.packages.${pkgs.stdenv.hostPlatform.system}.niri;
        useNautilus = false;
      };
      programs.luciole.enable = true;
      programs.noctalia = {
        enable = true;
        systemd.enable = true;
        recommendedServices.enable = true;
      };
      services.displayManager = {
        defaultSession = "niri";
        noctalia-greeter = {
          enable = true;
          passwordlessSyncUsers = [username];
          # noctalia-greeter 1.7.3 leaves keyboard_numlock off unless declared in greeter.toml, despite upstream docs
          settings.keyboard.numlock = lib.mkDefault true;
        };
      };
      services.accounts-daemon.enable = true;
      hardware.i2c.enable = true;
      services.logind.settings.Login = {
        HandleLidSwitch = "suspend";
        HandleLidSwitchExternalPower = "suspend";
        HandleLidSwitchDocked = "ignore";
      };
      xdg = {
        mime.defaultApplications."inode/directory" = "dev.noctalia.luciole.desktop";
        portal = {
          extraPortals = [inputs.luciole.packages.${pkgs.stdenv.hostPlatform.system}.default];
          config.niri."org.freedesktop.impl.portal.FileChooser" = lib.mkForce [
            "luciole"
            "gtk"
          ];
        };
      };
      environment.systemPackages = [
        pkgs.apple-cursor
        pkgs.ddcutil
        pkgs.kdePackages.breeze
        pkgs.kdePackages.plasma-integration
        pkgs.kdePackages.qtsvg
        pkgs.whitesur-icon-theme
        pkgs.wl-clipboard
        pkgs.xwayland-satellite
      ];
      mzwing.ci.packages = [
        pkgs.noctalia
        pkgs.noctalia-greeter
        pkgs.quickshell
        pkgs.xwayland-satellite
      ];
    };
    home = {
      config,
      inputs,
      lib,
      pkgs,
      ...
    }: let
      renderFcitxNoctaliaSeed = name: path:
        pkgs.writeText "fcitx5-noctalia-${name}" (
          builtins.replaceStrings
          [
            "{{ colors.surface_container_high.default.hex }}"
            "{{ colors.outline_variant.default.hex }}"
            "{{ colors.on_surface.default.hex }}"
            "{{ colors.on_surface_variant.default.hex }}"
            "{{ colors.primary_container.default.hex }}"
            "{{ colors.on_primary_container.default.hex }}"
          ]
          [
            "#282a32"
            "#444752"
            "#e3e2e9"
            "#c4c6d0"
            "#3b475a"
            "#dae2f9"
          ]
          (builtins.readFile path)
        );
      fcitxNoctaliaSeedFiles = {
        panel = renderFcitxNoctaliaSeed "panel.svg" ./_data/noctalia/templates/fcitx5/panel.svg;
        highlight = renderFcitxNoctaliaSeed "highlight.svg" ./_data/noctalia/templates/fcitx5/highlight.svg;
        theme = renderFcitxNoctaliaSeed "theme.conf" ./_data/noctalia/templates/fcitx5/theme.conf;
      };
      stageManagerCtl = pkgs.writeShellApplication {
        name = "niri-stage-manager-ctl";
        runtimeInputs = [pkgs.coreutils];
        text = ''
          runtime_dir="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
          mode_file="$runtime_dir/niri-stage-manager-mode"
          desktop_file="$runtime_dir/niri-stage-manager-desktop"

          current="auto"
          if [ -f "$mode_file" ]; then
            current="$(tr -d '[:space:]' <"$mode_file")"
          fi

          write_mode() {
            tmp="$(mktemp "$runtime_dir/.niri-stage-manager-mode.XXXXXX")"
            printf '%s\n' "$1" >"$tmp"
            mv -f "$tmp" "$mode_file"
          }

          trigger_desktop() {
            tmp="$(mktemp "$runtime_dir/.niri-stage-manager-desktop.XXXXXX")"
            date +%s%N >"$tmp"
            mv -f "$tmp" "$desktop_file"
          }

          case "''${1:-toggle}" in
            toggle)
              case "$current" in
                auto) write_mode pinned ;;
                pinned) write_mode hidden ;;
                *) write_mode auto ;;
              esac
              ;;
            desktop)
              trigger_desktop
              ;;
            mode)
              case "''${2:-}" in
                auto | pinned | hidden) write_mode "$2" ;;
                *)
                  printf 'usage: niri-stage-manager-ctl [toggle | desktop | mode <auto|pinned|hidden>]\n' >&2
                  exit 1
                  ;;
              esac
              ;;
            *)
              printf 'usage: niri-stage-manager-ctl [toggle | desktop | mode <auto|pinned|hidden>]\n' >&2
              exit 1
              ;;
          esac
        '';
      };
    in {
      imports = [
        inputs.luciole.homeModules.default
        inputs.relvi.homeManagerModules.default
        inputs.xwayclip.homeManagerModules.default
      ];
      programs.luciole = {
        enable = true;
        settings = {
          schema_version = 1;
          browser = {
            color_scheme = "auto";
            terminal_command = "ghostty";
          };
        };
      };
      services.relvi.enable = true;
      services.xwayclip.enable = true;
      # Seed writable fallback assets for first boot before Noctalia writes rendered files
      home.activation.seedFcitxNoctaliaTheme = lib.hm.dag.entryBetween ["reloadNoctalia"] ["writeBoundary"] ''
        fcitx_theme_dir=${lib.escapeShellArg "${config.xdg.dataHome}/fcitx5/themes/noctalia"}
        if [ ! -f "$fcitx_theme_dir/theme.conf" ]; then
          ${pkgs.coreutils}/bin/install -D -m 0644 ${lib.escapeShellArg fcitxNoctaliaSeedFiles.panel} "$fcitx_theme_dir/panel.svg"
          ${pkgs.coreutils}/bin/install -D -m 0644 ${lib.escapeShellArg fcitxNoctaliaSeedFiles.highlight} "$fcitx_theme_dir/highlight.svg"
          ${pkgs.coreutils}/bin/install -D -m 0644 ${lib.escapeShellArg fcitxNoctaliaSeedFiles.theme} "$fcitx_theme_dir/theme.conf"
        fi
      '';
      home.activation.reloadNoctalia = lib.hm.dag.entryAfter ["linkGeneration"] ''
        if ${pkgs.procps}/bin/pgrep -u "$USER" -x noctalia >/dev/null 2>&1; then
          ${lib.getExe pkgs.noctalia} msg config-reload >/dev/null 2>&1 || true
          ${lib.getExe pkgs.noctalia} msg dock-reload >/dev/null 2>&1 || true
          ${lib.getExe pkgs.noctalia} msg templates-apply >/dev/null 2>&1 || true
        fi
      '';
      # KF6's KColorScheme reads [Colors:*] RGB groups from kdeglobals, falling back to light Breeze when only ColorScheme=BreezeDark is set
      home.activation.breezeDarkPalette = lib.hm.dag.entryBetween ["kconfig"] ["writeBoundary"] ''
        kdeglobals="${config.xdg.configHome}/kdeglobals"
        if [ ! -f "$kdeglobals" ] || ! ${lib.getExe pkgs.gnugrep} -q '^\[Colors:View\]' "$kdeglobals"; then
          ${pkgs.coreutils}/bin/install -D -m 0644 ${pkgs.kdePackages.breeze}/share/color-schemes/BreezeDark.colors "$kdeglobals"
        fi
      '';
      home.guiSessionVariables = qtQuickEnv;
      dconf.settings."org/gnome/desktop/interface" = {
        font-antialiasing = "grayscale";
        font-hinting = "slight";
      };
      home.pointerCursor = {
        enable = true;
        gtk.enable = true;
        x11.enable = true;
        name = "macOS";
        package = pkgs.apple-cursor;
        size = 24;
      };
      gtk = {
        enable = true;
        colorScheme = "dark";
        font = {
          name = "SF Pro Text";
          size = 10;
        };
        iconTheme = {
          name = "WhiteSur-dark";
          package = pkgs.whitesur-icon-theme;
        };
        gtk3.extraConfig = gtkFontRendering;
        gtk4.extraConfig = gtkFontRendering;
      };
      qt = {
        enable = true;
        platformTheme = {
          name = "kde";
          package = pkgs.kdePackages.plasma-integration;
        };
        style = {
          name = "breeze";
          package = pkgs.kdePackages.breeze;
        };
        kde.settings.kdeglobals = {
          General = {
            ColorScheme = "BreezeDark";
            fixed = "JetBrainsMono Nerd Font,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1";
            font = "SF Pro Text,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1";
          };
          Icons.Theme = "WhiteSur-dark";
          KDE = {
            LookAndFeelPackage = "org.kde.breezedark.desktop";
            widgetStyle = "Breeze";
          };
          UiSettings.ColorScheme = "BreezeDark";
        };
      };
      home.packages = [
        inputs.latchshot.packages.${pkgs.stdenv.hostPlatform.system}.default
        pkgs.jq
        pkgs.playerctl
        pkgs.python3
        pkgs.quickshell
        stageManagerCtl
      ];
      xdg.desktopEntries = {
        "dev.noctalia.Noctalia" = {
          name = "Settings";
          comment = "Noctalia desktop settings";
          exec = "noctalia msg settings-open";
          icon = "preferences-system";
          terminal = false;
          categories = [
            "Settings"
            "DesktopSettings"
          ];
          settings.StartupWMClass = "dev.noctalia.Noctalia";
        };
        "dev.so1ve.Relvi" = {
          name = "Relvi";
          comment = "Search and launch applications";
          exec = "relvi toggle";
          icon = "dev.so1ve.Relvi";
          terminal = false;
          categories = ["Utility"];
        };
      };
      xdg.configFile = {
        "niri".source = ./_data/niri;
        "noctalia/config.toml".source = ./_data/noctalia/config.toml;
        "noctalia/templates/fcitx5".source = ./_data/noctalia/templates/fcitx5;
      };
      systemd.user.services.niri-stage-manager = {
        Unit = {
          Description = "Niri macOS-style Stage Manager sidebar";
          After = ["graphical-session.target"];
          PartOf = ["graphical-session.target"];
        };
        Service = {
          ExecStart = "${lib.getExe pkgs.quickshell} -p ${./_data/stage-manager}";
          Environment = [
            "PATH=${lib.makeBinPath [pkgs.python3 pkgs.jq]}:/run/current-system/sw/bin"
          ];
          Restart = "on-failure";
          RestartSec = 2;
        };
        Install.WantedBy = ["niri.service"];
      };
      mzwing.ci.packages = [
        stageManagerCtl
      ];
    };
  };
}
