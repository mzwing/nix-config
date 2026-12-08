{
  mzwing.configs."shell/haru" = {
    managesNixPackage = true;
    system = {pkgs, ...}: {
      environment.systemPackages = [pkgs.nur.repos.mzwing.haru];
    };
  };
}
