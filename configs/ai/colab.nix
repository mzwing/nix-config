{
  mzwing.configs."ai/colab" = {
    managesNixPackage = true;
    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      ...
    }: let
      inherit (import ../../modules/lib/text-edits.nix) applyEdits;
      skillSource = config.programs.agent-skills.sources.google-colab-cli-skills;
    in {
      home.packages = [pkgs.nur.repos.mzwing.google-colab-cli];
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
