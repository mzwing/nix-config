{
  mzwing.configs."network/sing-box" = {
    managesNixPackage = true;
    system.mzwing.sing-box = {
      profileDir = ./_data;
      subsCheckConfig = ./_data/subs-check.yaml;
    };
    darwin.homebrew.casks = ["sfm@alpha"];
  };
}
