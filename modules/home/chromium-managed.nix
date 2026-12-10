{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkEnableOption mkOption types;
  browserManaged = import ../lib/browser-managed.nix;
  cfg = config.programs.chromium.managed;
  mobile = cfg.darwinMobileconfig;
  lockedCrxs = browserManaged.resolveLockedCrxs {
    inherit lib pkgs;
    caller = "chromium-managed";
    inherit (cfg) lockedExtensions;
  };
  mobileconfig = browserManaged.mkDarwinMobileconfig {
    inherit lib pkgs mobile;
    fileName = "chromium-policies.mobileconfig";
    payloadType = "org.chromium.Chromium";
  };
  chromiumDir =
    if pkgs.stdenv.hostPlatform.isDarwin
    then "${config.home.homeDirectory}/Library/Application Support/Chromium"
    else "${config.xdg.configHome}/chromium";
  mergeProfilePrefs = pkgs.writeShellApplication {
    name = "chromium-merge-profile-prefs";
    runtimeInputs = [pkgs.jq];
    text = ''
      jq -c --argjson prefs ${lib.escapeShellArg (builtins.toJSON cfg.mutablePreferences)} '. * $prefs' "$1" > "$1.tmp"
      mv "$1.tmp" "$1"
    '';
  };
in {
  options.programs.chromium.managed = {
    enable = mkEnableOption "managed Chromium extensions, preferences, and Darwin mobileconfig";
    lockedExtensions = browserManaged.mkLockedExtensionsOptions lib;
    mutablePreferences = mkOption {
      type = types.attrs;
      default = {};
    };
    darwinMobileconfig = browserManaged.mkDarwinMobileconfigOptions {
      inherit lib;
      description = "Chromium configuration profile";
      identifierPrefix = "org.nixos.chromium";
      displayName = "Chromium";
      innerPayloadUUID = "D8773A86-1ABB-4027-9545-F65C9680A115";
    };
  };
  config = lib.mkIf cfg.enable {
    programs.chromium = {
      enable = true;
      package = lib.mkDefault null;
      extensions = lockedCrxs;
    };
    home.activation = {
      chromiumPolicies = lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin && mobile.enable) (browserManaged.mkMobileconfigActivation {
        inherit lib mobileconfig;
        warning = "Install the Chromium profile in System Settings > General > Device Management; until then Chromium keeps its previous extension policy.";
      });
      chromiumProfilePrefs = lib.mkIf (cfg.mutablePreferences != {}) (lib.hm.dag.entryAfter ["writeBoundary"] ''
        prefs=${lib.escapeShellArg "${chromiumDir}/Default/Preferences"}
        if [[ -L ${lib.escapeShellArg "${chromiumDir}/SingletonLock"} ]]; then
          warnEcho "Chromium is running, so its settings were left unchanged; quit it and switch again."
        elif [[ -f $prefs ]]; then
          run ${lib.getExe mergeProfilePrefs} "$prefs"
        fi
      '');
    };
  };
}
