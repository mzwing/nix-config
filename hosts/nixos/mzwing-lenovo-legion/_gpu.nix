{
  config,
  lib,
  pkgs,
  ...
}: let
  legionCli = lib.getExe' pkgs.lenovo-legion "legion_cli";
  legionGui = lib.getExe' pkgs.lenovo-legion "legion_gui";
  # Upstream legion_cli.policy hardcodes /usr/local/bin and /usr/bin, so pkexec will not match the Nix store binary
  legionGpuMode = pkgs.writeShellApplication {
    name = "legion-gpu-mode";
    text = ''
      usage() {
        cat <<'EOF'
      usage: legion-gpu-mode <status|hybrid|dgpu|gui>
        Default boot entry = Hybrid PRIME offload
        dgpu boot entry    = Discrete NVIDIA
      EOF
      }

      run_legion_cli() {
        if [[ $EUID -eq 0 ]]; then
          "${legionCli}" "$@"
        else
          /run/wrappers/bin/sudo "${legionCli}" "$@"
        fi
      }

      case "''${1:-}" in
      status)
        echo "Default boot entry = Hybrid PRIME offload"
        echo "dgpu boot entry    = Discrete NVIDIA"
        "${legionCli}" hybrid-mode-status
        ;;
      hybrid)
        run_legion_cli hybrid-mode-enable
        echo "Reboot and select the default boot entry (Hybrid PRIME offload)."
        ;;
      dgpu)
        run_legion_cli hybrid-mode-disable
        echo "Reboot and select the dgpu boot entry (Discrete NVIDIA)."
        ;;
      gui)
        exec "${legionGui}"
        ;;
      *)
        usage >&2
        exit 1
        ;;
      esac
    '';
  };
in {
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
      intel-media-driver
      vpl-gpu-rt
    ];
  };

  # nvidia.nix skips loading these when services.xserver.enable is false
  boot.kernelModules = [
    "nvidia"
    "nvidia_modeset"
    "nvidia_drm"
  ];

  services.xserver.videoDrivers = [
    "modesetting"
    "nvidia"
  ];

  hardware.nvidia = {
    modesetting.enable = true;
    open = true;
    nvidiaSettings = true;
    dynamicBoost.enable = false;
    powerManagement = {
      enable = true;
      finegrained = true;
    };
    package = config.boot.kernelPackages.nvidiaPackages.stable;
    prime = {
      offload = {
        enable = true;
        enableOffloadCmd = true;
      };
      intelBusId = "PCI:0:2:0";
      nvidiaBusId = "PCI:1:0:0";
    };
  };

  environment.systemPackages = [legionGpuMode];

  specialisation.dgpu.configuration = {
    system.nixos.tags = ["dgpu"];
    services.xserver.videoDrivers = lib.mkForce ["nvidia"];
    hardware.nvidia.prime.offload = {
      enable = lib.mkForce false;
      enableOffloadCmd = lib.mkForce false;
    };
    hardware.nvidia.powerManagement.finegrained = lib.mkForce false;
  };
}
