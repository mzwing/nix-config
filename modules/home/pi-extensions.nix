{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.pi-coding-agent;
  jsonFormat = pkgs.formats.json {};
in {
  options.programs.pi-coding-agent = {
    extensionSettings = lib.mkOption {
      type = lib.types.attrsOf jsonFormat.type;
      default = {};
    };
    enableMcpIntegration = lib.mkOption {
      type = lib.types.bool;
      default = false;
    };
  };
  config = lib.mkIf cfg.enable {
    home.file =
      (lib.mapAttrs' (name: value: lib.nameValuePair "${cfg.configDir}/extensions/${name}/config.json" {source = jsonFormat.generate "${name}-config.json" value;}) cfg.extensionSettings)
      // lib.optionalAttrs cfg.enableMcpIntegration {
        "${cfg.configDir}/mcp.json".source = jsonFormat.generate "pi-mcp.json" {
          mcpServers = lib.mapAttrs (_: server: lib.hm.mcp.transformMcpServer {inherit server;} // {exposure = "direct";}) config.programs.mcp.servers;
        };
      };
  };
}
