{
  config,
  lib,
  ...
}: let
  cfg = config.boot.dockerSystemctlContainer;
  setupUnits = ["systemd-tmpfiles-setup.service"] ++ lib.optional config.services.openssh.enable "sshd-keygen.service" ++ cfg.extraBootUnits;
in {
  options.boot.dockerSystemctlContainer = {
    enable = lib.mkEnableOption "Docker container activation via docker-systemctl-replacement";
    systemctlPackage = lib.mkOption {type = lib.types.package;};
    extraBootUnits = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
    };
  };
  config = lib.mkIf cfg.enable {
    boot.isContainer = true;
    environment.variables.NIX_REMOTE = lib.mkForce "local";
    nix.settings.sandbox = false;
    environment.systemPackages = [cfg.systemctlPackage];
    system.activationScripts = {
      specialfs = lib.mkForce "";
      setupUnits = lib.stringAfter ["users" "etc"] ''
        ${lib.getExe cfg.systemctlPackage} start ${lib.escapeShellArgs setupUnits}
      '';
    };
  };
}
