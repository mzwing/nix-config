{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkEnableOption mkOption types;
  browserManaged = import ../lib/browser-managed.nix;
  cfg = config.programs.yab.managed;
  mobile = cfg.darwinMobileconfig;
  lockedCrxs = browserManaged.resolveLockedCrxs {
    inherit lib pkgs;
    caller = "yab-managed";
    inherit (cfg) lockedExtensions;
  };
  pinnedIds = map (nameOrId: cfg.lockedExtensions.manifest.${nameOrId} or nameOrId) cfg.pinnedExtensions;
  mobileconfig = browserManaged.mkDarwinMobileconfig {
    inherit lib pkgs mobile;
    fileName = "yab-policies.mobileconfig";
    payloadType = cfg.bundleId;
  };
  yabDir = "${config.home.homeDirectory}/Library/Application Support/Yab";
  claudeAccountModule = types.submodule ({name, ...}: {
    options = {
      label = mkOption {
        type = types.str;
        default = name;
      };
      baseUrl = mkOption {
        type = types.str;
      };
      authToken = mkOption {
        type = types.nullOr types.str;
        default = null;
      };
      apiKeyHelper = mkOption {
        type = types.nullOr types.str;
        default = null;
      };
      models = mkOption {
        type = types.submodule {
          options = {
            default = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            opus = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            sonnet = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            haiku = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            fable = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            smallFast = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
          };
        };
        default = {};
      };
      extraSettings = mkOption {
        type = types.attrs;
        default = {};
      };
    };
  });
  syncSpec = pkgs.writeText "yab-sync-spec.json" (builtins.toJSON {
    inherit (cfg) bundleId autoAllowUserScripts mutablePreferences;
    inherit pinnedIds;
    pruneUnlisted = cfg.pruneUnlistedExtensions;
    extensions =
      map (crx: {
        inherit (crx) id version;
        crxPath = "${crx.crxPath}";
      })
      lockedCrxs;
    claudeAccounts =
      map (name: let
        acct = cfg.claudeAccounts.${name};
        # ANTHROPIC_BASE_URL only redirects model calls; telemetry still posts to api.anthropic.com unless disabled
        env = lib.filterAttrs (_: v: v != null) {
          CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1";
          CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1";
          DISABLE_ERROR_REPORTING = "1";
          DISABLE_FEEDBACK_COMMAND = "1";
          DISABLE_GROWTHBOOK = "1";
          DISABLE_TELEMETRY = "1";
          DO_NOT_TRACK = "1";
          ANTHROPIC_BASE_URL = acct.baseUrl;
          ANTHROPIC_AUTH_TOKEN = acct.authToken;
          ANTHROPIC_MODEL =
            if acct.models.default != null
            then acct.models.default
            else acct.models.opus;
          ANTHROPIC_DEFAULT_OPUS_MODEL = acct.models.opus;
          ANTHROPIC_DEFAULT_SONNET_MODEL = acct.models.sonnet;
          ANTHROPIC_DEFAULT_HAIKU_MODEL = acct.models.haiku;
          ANTHROPIC_DEFAULT_FABLE_MODEL =
            if acct.models.fable != null
            then acct.models.fable
            else acct.models.opus;
          ANTHROPIC_SMALL_FAST_MODEL =
            if acct.models.smallFast != null
            then acct.models.smallFast
            else acct.models.haiku;
        };
        settings = lib.recursiveUpdate acct.extraSettings (
          {inherit env;}
          // lib.optionalAttrs (acct.apiKeyHelper != null) {
            inherit (acct) apiKeyHelper;
          }
        );
      in {
        id = "claude.${name}";
        inherit (acct) label;
        inherit settings;
      })
      (builtins.attrNames cfg.claudeAccounts);
  });
  cliExec = ''YAB_CLI=1 exec "${cfg.appPath}/Contents/MacOS/yab" "$@"'';
  yabSync = pkgs.writeShellApplication {
    name = "yab-sync";
    runtimeInputs = [pkgs.python3];
    text = ''exec python3 ${../pkgs/browser-extensions/yab_sync.py} "$@"'';
  };
in {
  options.programs.yab.managed = {
    enable = mkEnableOption "managed Yab extensions, preferences, CLI, and Darwin mobileconfig";
    appPath = mkOption {
      type = types.str;
      default = "/Applications/yab.app";
    };
    bundleId = mkOption {
      type = types.str;
      default = "dev.serafim.fast";
    };
    enableCli = mkEnableOption "Yab CLI wrapper on PATH and in ~/.local/bin/yab";
    lockedExtensions = browserManaged.mkLockedExtensionsOptions lib;
    pinnedExtensions = mkOption {
      type = types.listOf types.str;
      default = [];
    };
    autoAllowUserScripts = mkOption {
      type = types.bool;
      default = true;
    };
    pruneUnlistedExtensions = mkOption {
      type = types.bool;
      default = true;
    };
    mutablePreferences = mkOption {
      type = types.attrsOf (types.oneOf [types.bool types.int types.float types.str (types.listOf types.str)]);
      default = {};
    };
    claudeAccounts = mkOption {
      type = types.attrsOf claudeAccountModule;
      default = {};
    };
    darwinMobileconfig = browserManaged.mkDarwinMobileconfigOptions {
      inherit lib;
      description = "Yab configuration profile";
      identifierPrefix = "org.nixos.yab";
      displayName = "Yab";
      innerPayloadUUID = "9B4E2D1A-6C8F-4A52-B8E1-3F7D09C4A210";
    };
  };

  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isDarwin) {
    home = {
      packages = lib.mkIf cfg.enableCli [
        (pkgs.writeShellScriptBin "yab" cliExec)
      ];
      file.".local/bin/yab" = lib.mkIf cfg.enableCli {
        executable = true;
        force = true;
        text = ''
          #!/bin/sh
          # Put here by yab › Settings › Agents; remove it there.
          ${cliExec}
        '';
      };
      activation = {
        yabPolicies = lib.mkIf mobile.enable (browserManaged.mkMobileconfigActivation {
          inherit lib mobileconfig;
          warning = "Install the Yab profile in System Settings > General > Device Management; until then Yab keeps its previous policy settings.";
        });
        yabManagedState = lib.mkIf (cfg.pruneUnlistedExtensions || cfg.lockedExtensions.manifest != {} || cfg.mutablePreferences != {} || cfg.claudeAccounts != {}) (lib.hm.dag.entryAfter ["writeBoundary"] ''
          status=0
          run ${lib.getExe yabSync} --yab-dir ${lib.escapeShellArg yabDir} --spec ${syncSpec} || status=$?
          if ((status == 20)); then
            warnEcho "Yab is running, so its extensions and mutable settings were left unchanged; quit it and switch again."
          elif ((status != 0)); then
            exit "$status"
          fi
        '');
      };
    };
  };
}
