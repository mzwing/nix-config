{
  mzwing.hosts.openwrt.mzwing-f50 = {
    hostname = "mzwing-f50";
    target = "root@192.168.0.1";
    secrets = ["f50/uci"];
    singBoxProfile = "openwrt";
    modules = [./_uci.nix];
  };
}
