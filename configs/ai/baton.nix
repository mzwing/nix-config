{
  mzwing.configs."ai/baton" = {
    managesNixPackage = true;
    home = {
      config,
      hasSoftware,
      hostname,
      lib,
      osConfig,
      pkgs,
      secrets,
      ...
    }: let
      inherit (config.home) homeDirectory;
      paseoEnabled = osConfig.services.paseo.enable or false;
      dataDir =
        if pkgs.stdenv.hostPlatform.isDarwin
        then "${homeDirectory}/Library/Application Support/baton"
        else "${config.xdg.dataHome}/baton";
      cacheDir =
        if pkgs.stdenv.hostPlatform.isDarwin
        then "${homeDirectory}/Library/Caches/baton"
        else "${config.xdg.cacheHome}/baton";
      projectsDir = "${homeDirectory}/repos";
      repoRoots = [
        "/Users/mzwing/repos"
        "/home/mzwing/repos"
        "/root/repos"
      ];
      pathMap = lib.concatStringsSep ":" (map (root: "${root}=${projectsDir}") (lib.filter (root: root != projectsDir) repoRoots));
    in {
      age.secrets.baton-git-crypt-key.file = secrets."baton/git-crypt-key";
      age.secrets.agent-history-token.file = secrets."cnb/agent-history-token";
      services.baton-sync = {
        enable = true;
        package = pkgs.baton;
        repository = "https://cnb.cool/MZWNET/agent-history.git";
        hostName = hostname;
        inherit dataDir cacheDir projectsDir pathMap;
        interval = 3600;
        credentialUsername = "cnb";
        tokenFile = config.age.secrets.agent-history-token.path;
        gitCryptKeyFile = config.age.secrets.baton-git-crypt-key.path;
        afterSystemdUnits = ["agenix.service"];
        agents =
          lib.optional (hasSoftware "antigravity") "antigravity"
          ++ lib.optional (hasSoftware "claude-code") "claude"
          ++ lib.optional (hasSoftware "omp") "omp"
          ++ lib.optional (hasSoftware "pi-coding-agent") "pi"
          ++ lib.optional (hasSoftware "zcode") "zcode"
          ++ lib.optional paseoEnabled "paseo";
        extraPathPackages = lib.optional paseoEnabled osConfig.services.paseo.package;
      };
    };
  };
}
