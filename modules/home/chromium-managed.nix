{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkEnableOption mkOption types;
  cfg = config.programs.chromium.managed;
  mobile = cfg.darwinMobileconfig;
  crxDir = "${config.xdg.stateHome}/chromium-extensions";
  crxPath = ext: "${crxDir}/${baseNameOf ext.source}.crx";
  packCrx = pkgs.callPackage ../pkgs/chromium-pack-crx.nix {age = config.age.package or pkgs.age;};
  lockedCrxs =
    lib.mapAttrsToList (name: id: let
      pin = cfg.lockedExtensions.lock.${id} or (throw "chromium-managed: extension '${name}' (${id}) is missing from ${cfg.lockedExtensions.lockFileHint}");
    in {
      inherit id;
      inherit (pin) version;
      crxPath = pkgs.fetchurl {
        name = "${name}-${pin.version}.crx";
        inherit (pin) url hash;
      };
    })
    cfg.lockedExtensions.manifest;
  signedCrxs =
    lib.mapAttrsToList (_: ext: {
      inherit (ext) id version;
      crxPath = crxPath ext;
    })
    cfg.signedExtensions;
  effectivePolicies =
    mobile.policies
    // {
      ExtensionSettings = (mobile.policies.ExtensionSettings or {}) // (lib.mapAttrs' (_: ext: lib.nameValuePair ext.id {installation_mode = "allowed";}) cfg.signedExtensions);
    };
  mobileconfigUUID = let
    hex = lib.toUpper (builtins.hashString "md5" (builtins.toJSON effectivePolicies));
    part = start: length: builtins.substring start length hex;
  in "${part 0 8}-${part 8 4}-${part 12 4}-${part 16 4}-${part 20 12}";
  mobileconfig = pkgs.writeText "chromium-policies.mobileconfig" (lib.generators.toPlist {escape = true;} {
    PayloadType = "Configuration";
    PayloadVersion = 1;
    PayloadIdentifier = mobile.identifierPrefix;
    PayloadUUID = mobileconfigUUID;
    PayloadDisplayName = mobile.displayName;
    PayloadScope = "User";
    PayloadContent = [
      (effectivePolicies
        // {
          PayloadType = "org.chromium.Chromium";
          PayloadVersion = 1;
          PayloadIdentifier = "${mobile.identifierPrefix}.policies";
          PayloadUUID = mobile.innerPayloadUUID;
        })
    ];
  });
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
    lockedExtensions = {
      manifest = mkOption {
        type = types.attrsOf types.str;
        default = {};
      };
      lock = mkOption {
        type = types.attrsOf types.attrs;
        default = {};
      };
      lockFileHint = mkOption {
        type = types.str;
        default = "extensions.lock.json";
      };
    };
    signedExtensions = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          id = mkOption {type = types.str;};
          version = mkOption {type = types.str;};
          source = mkOption {type = types.path;};
          ageKeyFile = mkOption {type = types.path;};
          identityPaths = mkOption {
            type = types.listOf types.str;
            default = config.age.identityPaths or [];
          };
          cleanupGlob = mkOption {
            type = types.nullOr types.str;
            default = null;
          };
        };
      });
      default = {};
    };
    nativeMessagingHosts = mkOption {
      type = types.listOf types.package;
      default = [];
    };
    mutablePreferences = mkOption {
      type = types.attrs;
      default = {};
    };
    darwinMobileconfig = {
      enable = mkEnableOption "Chromium configuration profile";
      identifierPrefix = mkOption {
        type = types.str;
        default = "org.nixos.chromium";
      };
      displayName = mkOption {
        type = types.str;
        default = "Chromium";
      };
      innerPayloadUUID = mkOption {
        type = types.str;
        default = "D8773A86-1ABB-4027-9545-F65C9680A115";
      };
      policies = mkOption {
        type = types.attrs;
        default = {};
      };
    };
  };
  config = lib.mkIf cfg.enable {
    programs.chromium = {
      enable = true;
      package = lib.mkDefault null;
      extensions = lockedCrxs ++ signedCrxs;
      nativeMessagingHosts = cfg.nativeMessagingHosts;
    };
    home.activation =
      lib.mapAttrs (name: ext:
        lib.hm.dag.entryAfter ["writeBoundary"] ''
          if [[ ! -f ${lib.escapeShellArg (crxPath ext)} ]]; then
            run mkdir -p ${lib.escapeShellArg crxDir}
            run ${lib.getExe packCrx} ${lib.escapeShellArg (toString ext.source)} ${lib.escapeShellArg "${ext.ageKeyFile}"} ${lib.escapeShellArg (crxPath ext)} ${lib.escapeShellArgs ext.identityPaths}
            ${lib.optionalString (ext.cleanupGlob != null) "run find ${lib.escapeShellArg crxDir} -maxdepth 1 -name ${lib.escapeShellArg ext.cleanupGlob} ! -name ${lib.escapeShellArg (baseNameOf (crxPath ext))} -delete"}
          fi
        '')
      cfg.signedExtensions
      // {
        chromiumPolicies = lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin && mobile.enable) (lib.hm.dag.entryAfter ["writeBoundary"] ''
          if ! /usr/bin/profiles show -type configuration | grep -F 'profileUUID: ${mobileconfigUUID}' >/dev/null; then
            run /usr/bin/open ${mobileconfig}
            warnEcho "Install the Chromium profile in System Settings > General > Device Management; until then Chromium keeps its previous extension policy."
          fi
        '');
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
