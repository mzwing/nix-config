{
  mzwing.platforms."nixos/container/docker".nixos = {
    pkgs,
    username,
    ...
  }: {
    boot.dockerSystemctlContainer = {
      enable = true;
      systemctlPackage = pkgs.nur.repos.mzwing.docker-systemctl-replacement;
      extraBootUnits = ["home-manager-${username}.service"];
    };
  };
}
