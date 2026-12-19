{
  mzwing.configs."system/virtualization" = {
    darwin = {pkgs, ...}: {
      environment.systemPackages = [pkgs.container];
      homebrew = {
        brews = ["container-compose"];
        casks = ["orbstack"];
      };
    };
    # TODO: complete podman configuration
    nixos = {pkgs, ...}: {
      virtualisation.vmware.host = {
        enable = true;
        extraPackages = [pkgs.ntfs3g];
      };
    };
    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      ...
    }:
      lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin && hasSoftware "ssh") {
        programs.ssh.includes = lib.mkBefore ["${config.home.homeDirectory}/.orbstack/ssh/config"];
      };
  };
}
