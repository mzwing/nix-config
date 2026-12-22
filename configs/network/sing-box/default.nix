{
  mzwing.configs."network/sing-box" = {
    managesNixPackage = true;
    system.mzwing.sing-box = {
      profileDir = ./_data;
      checkConfig = ./_data/check.yaml;
    };
  };
}
