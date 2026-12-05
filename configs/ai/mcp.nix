{
  mzwing.configs."ai/mcp" = {
    managesNixPackage = true;
    home = {
      hasAnySoftware,
      hasSoftware,
      lib,
      ...
    }:
      lib.mkMerge [
        {
          programs.mcp = {
            enable = true;
            servers = {
              # ace-ctx = {
              #   command = lib.getExe pkgs.nur.repos.mzwing.ace-ctx;
              #   env = {
              #     ACE_BASE_URL = "http://localhost:8999";
              #     ACE_TOKEN = "sk-1145141919810";
              #   };
              # };
            };
          };
        }
        (lib.mkIf (hasSoftware "omp") {
          programs.omp.enableMcpIntegration = true;
        })
        (lib.mkIf (hasSoftware "pi-coding-agent") {
          programs.pi-coding-agent.enableMcpIntegration = true;
        })
        (lib.mkIf (hasSoftware "claude-code") {
          programs.claude-code.enableMcpIntegration = true;
        })
        (lib.mkIf (hasSoftware "antigravity") {
          programs.antigravity-cli.enableMcpIntegration = true;
        })
        (lib.mkIf (hasSoftware "zcode") {
          programs.zcode.enableMcpIntegration = true;
        })
        (lib.mkIf (hasAnySoftware [
            "vscode"
            "visual-studio-code"
            "vscodium"
            "code-server"
          ]) {
            programs.vscode.profileDefaults.enableMcpIntegration = true;
          })
        (lib.mkIf (hasAnySoftware [
            "zed"
            "zed-editor"
          ]) {
            programs.zed-editor.enableMcpIntegration = true;
          })
      ];
  };
}
