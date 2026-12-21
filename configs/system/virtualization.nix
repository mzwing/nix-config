{
  mzwing.configs."system/virtualization" = {
    darwin = {pkgs, ...}: {
      environment.systemPackages = [pkgs.container];
      homebrew = {
        brews = ["container-compose"];
        casks = ["orbstack"];
      };
    };
    nixos = {pkgs, ...}: {
      virtualisation = {
        podman = {
          enable = true;
          dockerCompat = true;
          defaultNetwork.settings.dns_enabled = true;
          extraPackages = [pkgs.docker-compose];
        };
        containers = {
          containersConf.settings.engine.compose_warning_logs = false;
          registries.settings.unqualified-search-registries = ["docker.io"];
        };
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
