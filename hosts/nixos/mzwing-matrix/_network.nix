{...}: {
  # networkd's SLAAC default keeps the EUI-64 address points at
  networking.useNetworkd = true;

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
