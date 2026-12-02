{
  mzwing.configs."ai/mcp" = {
    managesNixPackage = true;
    home = {
      hasAnySoftware,
      hasSoftware,
      lib,
      pkgs,
      ...
    }:
      lib.mkMerge [
        {
          home.packages = [pkgs.nur.repos.mzwing.codegraph];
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
              codegraph = {
                command = lib.getExe pkgs.nur.repos.mzwing.codegraph;
                args = [
                  "serve"
                  "--mcp"
                ];
                env = {
                  CODEGRAPH_TELEMETRY = "0";
                  CODEGRAPH_NO_UPDATE_CHECK = "1";
                };
              };
              colab-mcp = {
                command = lib.getExe' pkgs.uv "uvx";
                args = [
                  "--from"
                  "git+https://github.com/googlecolab/colab-mcp@v1.0.2"
                  "colab-mcp"
                ];
                env = {
                  UV_PYTHON = lib.getExe pkgs.python313;
                  UV_PYTHON_DOWNLOADS = "never";
                };
                timeout = 30000;
              };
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
