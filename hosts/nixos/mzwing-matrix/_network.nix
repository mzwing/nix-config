{...}: {
  # networkd's SLAAC default keeps the EUI-64 address points at
  networking.useNetworkd = true;

  mzwing.nix.useCacheCdn = true;

  mzwing.sing-box = {
    role = "client";
    clientProfile = "matrix";
  };
}
