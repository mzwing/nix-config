{lib, ...}: let
  extensions = lib.importJSON ./_data/extensions.json;
  policies = {
    "search.engine" = "duckduckgo";
    "search.suggest" = true;
    "passwords.yab" = false;
    "passwords.save" = false;
    "passwords.fill" = false;
    "shield.source" = extensions."ublock-origin-lite";
    "shield.sourceKnown" = true;
    "activity.send" = false;
    "crash.send" = false;
    "update.automatic" = true;
    "sync.addons" = false;
    "sync.history" = true;
    "sync.passwords" = false;
  };
in {
  mzwing.configs."browser/yab" = {
    darwin.homebrew.casks = ["yab"];
    home = {config, ...}: let
      inherit (config.mzwing.magpie) gateway;
    in {
      programs.yab.managed = {
        enable = true;
        enableCli = true;
        lockedExtensions = {
          manifest = extensions;
          lock = lib.importJSON ./_data/extensions.lock.json;
          lockFileHint = "configs/browser/yab/_data/extensions.lock.json";
        };
        pinnedExtensions = ["bitwarden"];
        claudeAccounts.magpie =
          {
            label = "Magpie";
            baseUrl = lib.removeSuffix "/v1" gateway.baseUrl;
            models = {
              opus = "auto/gemini-4-carbon";
              sonnet = "auto/gemini-4-neon";
              haiku = "auto/gemini-4-hydrogen";
            };
          }
          // (
            if gateway.keyFile == null
            then {authToken = "magpie-yab";}
            else {apiKeyHelper = "cat ${lib.escapeShellArg gateway.keyFile}";}
          );
        mutablePreferences = {
          bench = true;
          "engine.default" = "auto";
          sidebar = true;
          welcomed = true;
        };
        darwinMobileconfig = {
          enable = true;
          identifierPrefix = "nix-config.yab";
          displayName = "Yab";
          inherit policies;
        };
      };
    };
  };
}
