{
  config.mzwing.internal."core/darwin-packages".darwin = {
    config,
    lib,
    ...
  }: {
    services.qiuchenly = {
      enable = lib.mkDefault (config.services.qiuchenly.apps != {} || config.services.qiuchenly.inject != []);
      channels = {
        default = null;
        community = "https://api1.xkji.com/api/v1";
      };
    };
  };
}
