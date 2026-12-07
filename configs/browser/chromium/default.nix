{lib, ...}: let
  extensions = lib.importJSON ./_data/extensions.json;
  policies = {
    ExtensionSettings =
      lib.mapAttrs' (_: id: lib.nameValuePair id {installation_mode = "allowed";}) extensions
      // {"*".installation_mode = "removed";};
    PasswordManagerEnabled = false;
    ShowHomeButton = false;
    RestoreOnStartup = 1;
    DefaultSearchProviderEnabled = true;
    DefaultSearchProviderName = "DuckDuckGo";
    DefaultSearchProviderKeyword = "duckduckgo.com";
    DefaultSearchProviderSearchURL = "https://duckduckgo.com/?q={searchTerms}";
    DefaultSearchProviderSuggestURL = "https://duckduckgo.com/ac/?q={searchTerms}&type=list";
  };
in {
  mzwing.configs."browser/chromium" = {
    triggers = [
      "browser/chromium"
      "chromium"
      "ungoogled-chromium"
    ];
    managesNixPackage = true;
    darwin.homebrew.casks = ["ungoogled-chromium"];
    nixos = {pkgs, ...}: {
      environment.systemPackages = [pkgs.ungoogled-chromium];
      programs.chromium = {
        enable = true;
        extraOpts = policies;
      };
    };
    home = {
      programs.chromium.managed = {
        enable = true;
        lockedExtensions = {
          manifest = extensions;
          lock = lib.importJSON ./_data/extensions.lock.json;
          lockFileHint = "configs/browser/chromium/_data/extensions.lock.json";
        };
        mutablePreferences.vertical_tabs.enabled = true;
        darwinMobileconfig = {
          enable = true;
          identifierPrefix = "nix-config.chromium";
          displayName = "Chromium";
          inherit policies;
        };
      };
    };
  };
}
