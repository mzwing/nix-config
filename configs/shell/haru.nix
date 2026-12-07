{
  mzwing.configs."shell/haru" = {
    managesNixPackage = true;
    system = {pkgs, ...}: let
      haru = pkgs.nur.repos.mzwing.haru;
    in {
      environment.systemPackages = [haru];
      mzwing.ci.packages = [haru];
    };
  };
}
