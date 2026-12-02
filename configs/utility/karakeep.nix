let
  endpoint = import ../../data/magpie.nix;
in {
  mzwing.configs."utility/karakeep" = {
    managesNixPackage = true;
    nixos = {
      hasSoftware,
      lib,
      ...
    }: {
      services.karakeep = {
        enable = true;
        onDemandBrowser.enable = true;
        extraEnvironment =
          {
            HOSTNAME = "127.0.0.1";
            PORT = "3000";
            NEXTAUTH_URL = "https://karakeep.service.mzwing.eu.org";
            DISABLE_SIGNUPS = "true";
            DISABLE_NEW_RELEASE_CHECK = "true";
            DB_WAL_MODE = "true";
          }
          // lib.optionalAttrs (hasSoftware "magpie") {
            OPENAI_BASE_URL = endpoint.baseUrl;
            OPENAI_API_KEY = "magpie-karakeep";
            INFERENCE_TEXT_MODEL = "gpt-6-luna";
            INFERENCE_IMAGE_MODEL = "gpt-6-luna";
            INFERENCE_USE_MAX_COMPLETION_TOKENS = "true";
          };
      };
      services.caddy.virtualHosts = lib.mkIf (hasSoftware "caddy") {
        "karakeep.service.mzwing.eu.org".extraConfig = "reverse_proxy 127.0.0.1:3000";
      };
    };
  };
}
