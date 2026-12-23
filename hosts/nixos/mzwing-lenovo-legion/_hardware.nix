{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}: {
  imports = [(modulesPath + "/installer/scan/not-detected.nix")];

  boot.initrd.availableKernelModules = [
    "xhci_pci"
    "thunderbolt"
    "vmd"
    "nvme"
    "usbhid"
    "usb_storage"
    "sd_mod"
  ];
  boot.kernelModules = [
    "kvm-intel"
    "legion-laptop"
  ];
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

  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
  hardware.enableRedistributableFirmware = true;
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

  services.hardware.bolt.enable = true;
  services.thermald.enable = true;
  services.fwupd.enable = true;
  services.fstrim.enable = true;
}
