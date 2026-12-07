{
  mzwing.configs."development/wakatime" = {
    triggers = [
      "development/wakatime"
      "wakatime"
      "wakatime-cli"
    ];
    managesNixPackage = true;
    nixos = {
      lib,
      secrets,
      type,
      username,
      ...
    }: {
      age.secrets.wakatime-api-key = lib.mkIf (type == "server") {
        file = secrets."wakatime/api-key";
        owner = username;
      };
    };
    home = {
      config,
      hasAnySoftware,
      hasSoftware,
      lib,
      osConfig,
      pkgs,
      secrets,
      type,
      ...
    }: let
      keyPath =
        if type == "server"
        then osConfig.age.secrets.wakatime-api-key.path
        else config.age.secrets.wakatime-api-key.path;
      # agenix spells the darwin secrets directory as a command substitution, so the path only resolves inside a shell
      apiKeyCommand = pkgs.writeShellScript "wakatime-api-key" ''
        exec ${lib.getExe' pkgs.coreutils "cat"} "${keyPath}"
      '';
    in
      lib.mkMerge [
        {
          home.packages = [pkgs.wakatime-cli];
          age.secrets.wakatime-api-key = lib.mkIf (type != "server") {file = secrets."wakatime/api-key";};
          home.file.".wakatime.cfg".text = ''
            [settings]
            api_key_vault_cmd = ${apiKeyCommand}
          '';
        }
        (lib.mkIf (hasSoftware "claude-code") {
          programs.claude-code.plugins.claude-code-wakatime = pkgs.nur.repos.mzwing.claude-code-wakatime;
          mzwing.ci.packages = [pkgs.nur.repos.mzwing.claude-code-wakatime];
        })
        (lib.mkIf (hasSoftware "antigravity") {
          home.file.".gemini/config/plugins/antigravity-cli-wakatime".source = pkgs.nur.repos.mzwing.antigravity-wakatime;
        })
        (lib.mkIf (hasSoftware "omp") {
          programs.omp.plugins = ["omp-wakatime"];
        })
        (lib.mkIf (hasSoftware "pi-coding-agent") {
          programs.pi-coding-agent = {
            extraPackages = [pkgs.wakatime-cli];
            settings.packages = ["npm:pi-wakatime"];
          };
        })
        (lib.mkIf (hasAnySoftware [
            "vscode"
            "visual-studio-code"
            "vscodium"
            "code-server"
          ]) {
            programs.vscode.profileDefaults.extensions = [pkgs.vscode-marketplace-release.wakatime.vscode-wakatime];
          })
        (lib.mkIf (hasAnySoftware [
            "zed"
            "zed-editor"
          ]) {
            programs.zed-editor.extensions = ["wakatime"];
          })
      ];
  };
}
