{
  mzwing.configs."server/openlist" = {
    managesNixPackage = true;
    nixos = {
      hasSoftware,
      inputs,
      lib,
      site,
      ...
    }: {
      imports = [inputs.nur.repos.mzwing.modules.nixos.openlist];
      services.openlist = {
        enable = true;
        env = {
          OPENLIST_SITE_URL = "https://${site}";
          OPENLIST_ADDR = "127.0.0.1";
          OPENLIST_HTTP_PORT = "5244";
        };
      };
      services.caddy.virtualHosts = lib.mkIf (hasSoftware "caddy") {
        ${site} = {
          behindEdgeOne = false;
          extraConfig = "reverse_proxy 127.0.0.1:5244";
        };
      };
    };
  };
}
