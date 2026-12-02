{
  mzwing.configs."network/sing-box-warp" = {
    managesNixPackage = true;
    nixos = {
      hasSoftware,
      lib,
      pkgs,
      ...
    }: {
      mzwing.sing-box.serverProfile = lib.mkIf (hasSoftware "sing-box") "server-warp";
      services.sing-box.warp = {
        enable = true;
        regionCheckPackage = pkgs.nur.repos.mzwing.regionrestrictioncheck;
      };
    };
  };
}
