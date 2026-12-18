{
  mzwing.configs."ai/colab" = {
    managesNixPackage = true;
    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      type,
      ...
    }: let
      inherit (import ../../modules/lib/text-edits.nix) applyEdits;
      skillSource = config.programs.agent-skills.sources.google-colab-cli-skills;
      googleColabCli =
        if pkgs.stdenv.hostPlatform.isLinux && type != "desktop"
        then
          pkgs.nur.repos.mzwing.google-colab-cli.overridePythonAttrs (old: {
            # Headless Linux lacks a D-Bus Secret Service, so fall back to PlaintextKeyring (priority 0.5)
            dependencies = (old.dependencies or []) ++ [pkgs.python3Packages.keyrings-alt];
          })
        else pkgs.nur.repos.mzwing.google-colab-cli;
    in {
      home.packages = [googleColabCli];
      programs.agent-skills.skills.explicit.colab-operator = lib.mkIf (hasSoftware "skills") {
        from = "google-colab-cli-skills";
        transform = _:
          applyEdits [
            {
              from = "## Installation";
              until = "## Mental model (read this first)";
            }
            {
              from = " After editing CLI behavior, reinstall before testing shebangs — they resolve `colab` via `$PATH`, not the editable install.";
              to = "";
            }
          ]
          (builtins.readFile "${toString skillSource.path}/${skillSource.subdir}/colab-operator/SKILL.md");
      };
    };
  };
}
