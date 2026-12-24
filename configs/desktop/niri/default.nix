{
  mzwing.configs."desktop/niri" = {
    managesNixPackage = true;
    nixos = {
      inputs,
      pkgs,
      username,
      ...
    }: {
      environment.sessionVariables.NIXOS_OZONE_WL = "1";
      programs.niri = {
        enable = true;
        package = inputs.biri.packages.${pkgs.stdenv.hostPlatform.system}.niri;
        useNautilus = true;
      };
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
        };
      };
      services.accounts-daemon.enable = true;
      hardware.i2c.enable = true;
      services.logind.settings.Login = {
        HandleLidSwitch = "suspend";
        HandleLidSwitchExternalPower = "suspend";
        HandleLidSwitchDocked = "ignore";
      };
      environment.systemPackages = [
        pkgs.ddcutil
        pkgs.nautilus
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
      inputs,
      lib,
      pkgs,
      ...
    }: let
      stageManagerCtl = pkgs.writeShellApplication {
        name = "niri-stage-manager-ctl";
        runtimeInputs = [pkgs.coreutils];
        text = ''
          runtime_dir="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
          mode_file="$runtime_dir/niri-stage-manager-mode"

          current="auto"
          if [ -f "$mode_file" ]; then
            current="$(tr -d '[:space:]' <"$mode_file")"
          fi

          write_mode() {
            tmp="$(mktemp "$runtime_dir/.niri-stage-manager-mode.XXXXXX")"
            printf '%s\n' "$1" >"$tmp"
            mv -f "$tmp" "$mode_file"
          }

          case "''${1:-toggle}" in
            toggle)
              case "$current" in
                auto) write_mode pinned ;;
                pinned) write_mode hidden ;;
                *) write_mode auto ;;
              esac
              ;;
            mode)
              case "''${2:-}" in
                auto | pinned | hidden) write_mode "$2" ;;
                *)
                  printf 'usage: niri-stage-manager-ctl [toggle | mode <auto|pinned|hidden>]\n' >&2
                  exit 1
                  ;;
              esac
              ;;
            *)
              printf 'usage: niri-stage-manager-ctl [toggle | mode <auto|pinned|hidden>]\n' >&2
              exit 1
              ;;
          esac
        '';
      };
    in {
      imports = [
        inputs.relvi.homeManagerModules.default
        inputs.xwayclip.homeManagerModules.default
      ];
      services.relvi.enable = true;
      services.xwayclip.enable = true;
      home.packages = [
        inputs.latchshot.packages.${pkgs.stdenv.hostPlatform.system}.default
        pkgs.jq
        pkgs.playerctl
        pkgs.python3
        pkgs.quickshell
        stageManagerCtl
      ];
      xdg.configFile = {
        "niri".source = ./_data/niri;
        "noctalia/config.toml".source = ./_data/noctalia/config.toml;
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
