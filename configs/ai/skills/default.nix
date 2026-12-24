{
  mzwing.configs."ai/skills" = {
    managesNixPackage = true;
    home = {
      config,
      hasSoftware,
      inputs,
      lib,
      pkgs,
      ...
    }: let
      inherit (import ../../../modules/lib/text-edits.nix) applyEdits;
      inherit (import ../../../modules/lib/agent-skills.nix) staticDest;
      inherit (config.mzwing.magpie) gateway;
      agentLib = inputs.agent-skills.lib.agent-skills;
      lockedSources = agentLib.sourcesFromLock {
        manifestsDir = ./_data/sources;
        lockFile = ./_data/sources.lock.json;
      };
    in {
      home.packages = [pkgs.skills];
      home.sessionVariables =
        {IMAGEGEN_BASE_URL = gateway.baseUrl;}
        // (
          if gateway.keyFile == null
          then {IMAGEGEN_API_KEY = "magpie";}
          else {IMAGEGEN_API_KEY_FILE = gateway.keyFile;}
        );
      programs.agent-skills = {
        enable = true;
        sources =
          lockedSources
          // {
            local = {
              path = ./_data/local;
              filter.maxDepth = 1;
            };
          };
        skills.enable = [
          "chrome-extensions"
          "clarify-code-names"
          "cnb-docs"
          "cnb-pipeline"
          "conventional-commit-message"
          "devenv"
          "design-ui"
          "find-code-simplifications"
          "find-skills"
          "game-art"
          "game-dev"
          "improve-codebase"
          "improve-test-suite"
          "jj-swarm"
          "refactor-for-simplicity"
          "remote-build"
          "rust-dev"
          "semver"
          "speak-plainly"
          "typescript-dev"
          "write-docs"
        ];
        skills.explicit.modern-web-guidance = {
          from = "modern-web-guidance-skills";
          transform = _:
            applyEdits [
              {
                from = "MANDATORY: Execute FIRST for all HTML/CSS and clientside JS tasks. Do NOT skip — web APIs evolve rapidly and training weights contain obsolete patterns.";
                to = "Use at the start of HTML/CSS and client-side JS tasks; training data lags the web platform.";
              }
              {
                from = "Run `modern-web-guidance` directly with `npx` using a";
                to = "Run `modern-web-guidance` with the commands below, using a";
              }
              {
                from = "npx -y modern-web-guidance@latest";
                to = "nix shell nixpkgs#pnpm nixpkgs#nodejs -c pnpx modern-web-guidance@latest";
              }
              {
                from = "- **Attribution**:";
                until = "- Do not run `legacy-scan`";
              }
              {
                from = "## Using npx / pnpx";
                until = "## Guidelines";
              }
            ]
            (builtins.readFile "${lockedSources.modern-web-guidance-skills.path}/${lockedSources.modern-web-guidance-skills.subdir}/modern-web-guidance/SKILL.md");
        };
        targets = {
          agents = {
            enable = true;
            structure = "link";
            dest = staticDest "agents" agentLib.defaultTargets.agents;
          };
          claude = lib.mkIf (hasSoftware "claude-code") {
            enable = true;
            structure = "link";
            dest = staticDest "claude" agentLib.defaultTargets.claude;
          };
          antigravity = lib.mkIf (hasSoftware "antigravity") {
            enable = true;
            structure = "link";
            dest = ".gemini/config/skills";
          };
        };
      };
    };
  };
}
