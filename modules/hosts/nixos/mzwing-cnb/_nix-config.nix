{
  unreachableSubstituters,
  useCacheCdn,
  ...
}: let
  inherit (import ../../../../flake.nix) nixConfig;
  cacheData = import ../../../../data/caches.nix;

  cdnUrls = builtins.listToAttrs (map (entry: {
    name = entry.cache.url;
    value = entry.cache.cdnUrl or entry.cache.url;
  }) (builtins.attrValues cacheData.nur));

  reachable = url: !builtins.elem (builtins.head (builtins.split "\\?" url)) unreachableSubstituters;
  nurUrl = url:
    if useCacheCdn
    then cdnUrls.${url} or url
    else url;
in ''
  substituters = ${toString (map nurUrl (builtins.filter reachable nixConfig.substituters))}
  extra-trusted-public-keys = ${toString nixConfig.extra-trusted-public-keys}
''
