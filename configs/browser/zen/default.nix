{
  mzwing.configs."browser/zen" = {
    triggers = [
      "browser/zen"
      "zen"
      "zen-browser"
    ];
    managesNixPackage = true;
    home = {
      inputs,
      lib,
      ...
    }: let
      extensions = lib.importJSON ./_data/extensions.json;
    in {
      imports = [inputs.zen-browser.homeModules.beta];
      programs.zen-browser = {
        enable = true;
        policies = {
          ExtensionSettings =
            lib.mapAttrs' (_: id:
              lib.nameValuePair id {
                installation_mode = "normal_installed";
                install_url = "https://addons.mozilla.org/firefox/downloads/latest/${id}/latest.xpi";
              })
            extensions
            // {"*".installation_mode = "blocked";};
          PasswordManagerEnabled = false;
          Preferences."browser.startup.page" = {
            Value = 3;
            Status = "locked";
          };
          SearchEngines.Default = "DuckDuckGo";
        };
      };
    };
  };
}
