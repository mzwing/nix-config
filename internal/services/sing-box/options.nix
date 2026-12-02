{...}: {
  config.mzwing.internal."services/sing-box/options".system = {
    lib,
    type,
    ...
  }: {
    options.mzwing.sing-box = {
      role = lib.mkOption {
        type = lib.types.enum [
          "server"
          "client"
        ];
        default =
          if type == "server"
          then "server"
          else "client";
      };
      serverProfile = lib.mkOption {
        type = lib.types.str;
        default = "server";
      };
      clientProfile = lib.mkOption {
        type = lib.types.str;
        default = "linux";
      };
      profileDir = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
      };
      subsCheckConfig = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
      };
    };
  };
}
