{
  mzwing.configs."remote/moonlight" = {
    triggers = [
      "remote/moonlight"
      "moonlight"
      "moonlight-qt"
    ];
    managesNixPackage = true;
    darwin.homebrew.casks = ["moonlight"];
    nixos = {
      lib,
      type,
      ...
    }:
      lib.mkIf (type == "desktop") {
        programs.moonlight-qt.enable = true;
      };
  };
}
