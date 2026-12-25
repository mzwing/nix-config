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
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${lib.getExe' pkgs.lenovo-legion "legion_cli"} --donotexpecthwmon batteryconservation-enable";
    };
  };

  hardware.enableRedistributableFirmware = true;
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };

  services.hardware.bolt.enable = true;
  services.thermald.enable = true;
  services.fwupd.enable = true;
  services.fstrim.enable = true;
}
