{
  lib,
  username,
  ...
}: {
  boot.loader = {
    systemd-boot = {
      enable = true;
      configurationLimit = 10;
    };
    efi.canTouchEfiVariables = true;
  };

  # NVMe /dev/nvme*n1 indices can swap across boots, so replace both placeholders with serials from `ls /dev/disk/by-id/nvme-SAMSUNG_*` on the live ISO before running disko
  disko.devices.disk = {
    main = {
      type = "disk";
      device = "/dev/disk/by-id/nvme-SAMSUNG_MZVL21T0HDLU-00BT7_REPLACE-WITH-SERIAL";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = ["umask=0077"];
            };
          };
          root = {
            size = "100%";
            content = {
              type = "btrfs";
              mountpoint = "/";
              mountOptions = [
                "compress=zstd"
                "noatime"
              ];
            };
          };
        };
      };
    };

    extra = {
      type = "disk";
      device = "/dev/disk/by-id/nvme-SAMSUNG_MZVL2512HCJQ-00BL2_REPLACE-WITH-SERIAL";
      content = {
        type = "gpt";
        partitions.extra = {
          size = "100%";
          content = {
            type = "btrfs";
            mountpoint = "/mnt/extra";
            mountOptions = [
              "compress=zstd"
              "noatime"
              "nofail"
            ];
          };
        };
      };
    };
  };

  services.btrfs.autoScrub.enable = true;

  systemd.tmpfiles.rules = ["d /mnt/extra 0700 ${username} users -"];

  # mkForce preserves root as the first entry instead of letting module list merging prepend extra
  services.uptarn-agent.settings.mounts = lib.mkForce [
    {
      path = "/";
      label = "root";
    }
    {
      path = "/mnt/extra";
      label = "extra";
    }
  ];
}
