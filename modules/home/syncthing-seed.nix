{
  config,
  lib,
  pkgs,
  ...
}: let
  initialConfig = ''
    <configuration>
      <options>
        <crashReportingEnabled>false</crashReportingEnabled>
        <globalAnnounceEnabled>false</globalAnnounceEnabled>
        <listenAddress>tcp://0.0.0.0:22000</listenAddress>
        <localAnnounceEnabled>false</localAnnounceEnabled>
        <natEnabled>false</natEnabled>
        <relaysEnabled>false</relaysEnabled>
        <urAccepted>-1</urAccepted>
      </options>
    </configuration>
  '';
in {
  options.services.syncthing.seedSafeDefaults.enable = lib.mkEnableOption "seed initial Syncthing config.xml with relays, NAT, and discovery disabled before first start";

  config.home.activation.syncthingInitialConfig = lib.mkIf (pkgs.stdenv.hostPlatform.isLinux && config.services.syncthing.seedSafeDefaults.enable) (lib.hm.dag.entryBetween ["reloadSystemd"] ["writeBoundary"] ''
    config=${lib.escapeShellArg "${config.xdg.stateHome}/syncthing/config.xml"}
    if [[ ! -e $config ]]; then
      run install -Dm600 ${pkgs.writeText "syncthing-config.xml" initialConfig} "$config"
    fi
  '');
}
