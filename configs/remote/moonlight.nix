{
  mzwing.configs."remote/moonlight" = {
    triggers = [
      "remote/moonlight"
      "moonlight"
      "moonlight-macos-enhanced"
      "moonlight-qt"
    ];
    managesNixPackage = true;
    darwin.homebrew.casks = ["moonlight-macos-enhanced"];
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
