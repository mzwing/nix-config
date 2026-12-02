{
  mzwing.configs."shell/ghostty" = {
    managesNixPackage = true;
    darwin.homebrew.casks = ["ghostty"];
    home = {
      hasSoftware,
      pkgs,
      ...
    }: {
      programs.ghostty = {
        enable = true;
        package =
          if pkgs.stdenv.hostPlatform.isDarwin
          then null
          else pkgs.ghostty;
        enableFishIntegration = hasSoftware "fish";
        settings = {
          font-style = "Retina";
          font-size = 17;
          font-family = "JetBrains Mono";
          mouse-hide-while-typing = true;
          cursor-style-blink = true;
          shell-integration-features = "ssh-terminfo,ssh-env";
          background-blur = true;
        };
      };
    };
  };
}
