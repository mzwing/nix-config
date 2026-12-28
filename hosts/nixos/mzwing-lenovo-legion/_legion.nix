{
  config,
  lib,
  pkgs,
  ...
}: {
  boot.initrd.availableKernelModules = ["vmd"];
  boot.kernelModules = ["legion-laptop"];
  boot.extraModulePackages = [config.boot.kernelPackages.lenovo-legion-module];

  # pkgs.lenovo-legion does not ship legiond or systemd units, only legion_cli, legion_gui, desktop entry, and polkit policies
  environment.systemPackages = [pkgs.lenovo-legion];

  systemd.services.legion-battery-conservation = {
    description = "Enable Lenovo Legion battery conservation mode";
    after = ["systemd-modules-load.service"];
    wantedBy = ["multi-user.target"];
    path = [
      pkgs.bash
      pkgs.util-linux
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${lib.getExe' pkgs.lenovo-legion "legion_cli"} --donotexpecthwmon batteryconservation-enable";
    };
  };

  # Cap PL1/PL2 (45W/60W vs BIOS 70-90W/92-135W) and max turbo (3.8GHz vs 4.6GHz; BIOS locks MSR 0x1a2 TCC offset); no RemainAfterExit so resume re-applies them
  systemd.services.legion-cpu-limits = {
    description = "Apply Lenovo Legion CPU power and frequency limits";
    after = [
      "systemd-modules-load.service"
      "suspend.target"
      "hibernate.target"
      "hybrid-sleep.target"
    ];
    wantedBy = [
      "multi-user.target"
      "suspend.target"
      "hibernate.target"
      "hybrid-sleep.target"
    ];
    serviceConfig.Type = "oneshot";
    script = ''
      for rapl in /sys/class/powercap/intel-rapl:0 /sys/class/powercap/intel-rapl-mmio:0; do
        if [ -d "$rapl" ]; then
          echo 45000000 > "$rapl/constraint_0_power_limit_uw"
          echo 60000000 > "$rapl/constraint_1_power_limit_uw"
        fi
      done

      for freq in /sys/devices/system/cpu/cpu*/cpufreq/scaling_max_freq; do
        echo 3800000 > "$freq"
      done
    '';
  };

  systemd.services.numlock-on-tty = {
    description = "Enable NumLock on virtual consoles";
    after = ["systemd-vconsole-setup.service"];
    before = [
      "display-manager.service"
      "getty.target"
    ];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      for tty in /dev/tty{1..6}; do
        ${lib.getExe' pkgs.kbd "setleds"} -D +num < "$tty"
      done
    '';
  };

  hardware.enableRedistributableFirmware = true;
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };

  services.hardware.bolt.enable = true;
  services.fwupd.enable = true;
  services.fstrim.enable = true;
}
