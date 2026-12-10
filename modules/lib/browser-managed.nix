{
  mkLockedExtensionsOptions = lib: {
    manifest = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {};
    };
    lock = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = {};
    };
    lockFileHint = lib.mkOption {
      type = lib.types.str;
      default = "extensions.lock.json";
    };
  };

  resolveLockedCrxs = {
    lib,
    pkgs,
    caller,
    lockedExtensions,
  }:
    lib.mapAttrsToList (name: id: let
      pin = lockedExtensions.lock.${id} or (throw "${caller}: extension '${name}' (${id}) is missing from ${lockedExtensions.lockFileHint}");
    in {
      inherit id;
      inherit (pin) version;
      crxPath = pkgs.fetchurl {
        name = "${name}-${pin.version}.crx";
        inherit (pin) url hash;
      };
    })
    lockedExtensions.manifest;

  mkDarwinMobileconfigOptions = {
    lib,
    description,
    identifierPrefix,
    displayName,
    innerPayloadUUID,
  }: {
    enable = lib.mkEnableOption description;
    identifierPrefix = lib.mkOption {
      type = lib.types.str;
      default = identifierPrefix;
    };
    displayName = lib.mkOption {
      type = lib.types.str;
      default = displayName;
    };
    innerPayloadUUID = lib.mkOption {
      type = lib.types.str;
      default = innerPayloadUUID;
    };
    policies = lib.mkOption {
      type = lib.types.attrs;
      default = {};
    };
  };

  mkDarwinMobileconfig = {
    lib,
    pkgs,
    fileName,
    payloadType,
    mobile,
  }: let
    hex = lib.toUpper (builtins.hashString "md5" (builtins.toJSON mobile.policies));
    part = start: length: builtins.substring start length hex;
    uuid = "${part 0 8}-${part 8 4}-${part 12 4}-${part 16 4}-${part 20 12}";
    file = pkgs.writeText fileName (lib.generators.toPlist {escape = true;} {
      PayloadType = "Configuration";
      PayloadVersion = 1;
      PayloadIdentifier = mobile.identifierPrefix;
      PayloadUUID = uuid;
      PayloadDisplayName = mobile.displayName;
      PayloadScope = "User";
      PayloadContent = [
        (mobile.policies
          // {
            PayloadType = payloadType;
            PayloadVersion = 1;
            PayloadIdentifier = "${mobile.identifierPrefix}.policies";
            PayloadUUID = mobile.innerPayloadUUID;
          })
      ];
    });
  in {
    inherit uuid file;
  };

  mkMobileconfigActivation = {
    lib,
    mobileconfig,
    warning,
  }:
    lib.hm.dag.entryAfter ["writeBoundary"] ''
      if ! /usr/bin/profiles show -type configuration | grep -F 'profileUUID: ${mobileconfig.uuid}' >/dev/null; then
        run /usr/bin/open ${mobileconfig.file}
        warnEcho ${lib.escapeShellArg warning}
      fi
    '';
}
