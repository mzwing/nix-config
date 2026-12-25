{
  lib,
  pkgs,
  ...
}: {
  # networkd's SLAAC default keeps the EUI-64 address points at
  networking.useNetworkd = true;

  # PVE's MASQUERADE NAT corrupts UDP checksums on virtio_net USO bursts
  systemd.services.disable-ens18-udp-gso = {
    description = "Disable UDP GSO on ens18";
    wantedBy = ["multi-user.target"];
    after = ["sys-subsystem-net-devices-ens18.device"];
    bindsTo = ["sys-subsystem-net-devices-ens18.device"];
    before = ["network-pre.target" "sing-box.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${lib.getExe pkgs.ethtool} -K ens18 tx-udp-segmentation off";
    };
  };

  mzwing.nix = {
    unreachableSubstituters = [
      "https://mirror.sjtu.edu.cn/nix-channels/store"
      "https://mirrors.tuna.tsinghua.edu.cn/nix-channels/store"
    ];
    useCacheCdn = true;
  };

  mzwing.sing-box = {
    role = "client";
    clientProfile = "matrix";
  };
}
