{
  config,
  lib,
  pkgs,
  ...
}: let
  safeDefaults = {
    globalAnnounceEnabled = false;
    localAnnounceEnabled = false;
    relaysEnabled = false;
    natEnabled = false;
    urAccepted = -1;
    crashReportingEnabled = false;
    listenAddresses = ["tcp://0.0.0.0:22000"];
  };
  initialConfig = lib.concatStrings (
    ["<configuration>\n  <options>\n"]
    ++ lib.mapAttrsToList (name: value:
      if name == "listenAddresses"
      then lib.concatMapStrings (address: "    <listenAddress>${address}</listenAddress>\n") value
      else "    <${name}>${lib.generators.mkValueStringDefault {} value}</${name}>\n")
    safeDefaults
    ++ ["  </options>\n</configuration>\n"]
  );
in {
  options.services.syncthing.seedSafeDefaults.enable = lib.mkEnableOption "seed initial Syncthing config.xml with relays, NAT, and discovery disabled before first start";

  config.home.activation.syncthingInitialConfig = lib.mkIf (pkgs.stdenv.hostPlatform.isLinux && config.services.syncthing.seedSafeDefaults.enable) (lib.hm.dag.entryBetween ["reloadSystemd"] ["writeBoundary"] ''
    config=${lib.escapeShellArg "${config.xdg.stateHome}/syncthing/config.xml"}
    if [[ ! -e $config ]]; then
      run install -Dm600 ${pkgs.writeText "syncthing-config.xml" initialConfig} "$config"
    fi
  '');
}
