{
  mzwing.configs."utility/tangled" = {
    managesNixPackage = true;
    triggers = [
      "tangled"
      "tangled-cli"
    ];
    system = {pkgs, ...}: {
      environment.systemPackages = [pkgs.tangled-cli];
    };
  };
}
