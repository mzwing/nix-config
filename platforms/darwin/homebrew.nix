{
  mzwing.platforms."darwin/homebrew".darwin = {
    homebrew = {
      enable = true;
      onActivation = {
        autoUpdate = true;
        upgrade = true;
        cleanup = "zap";
      };
      taps =
        map (name: {
          inherit name;
          trusted = true;
        }) [
          "AnInsomniacy/rayburst"
          "anomalyco/tap"
          "farion1231/ccswitch"
          "jetbrains/utils"
          "libkrun/krun"
          "mzwnet/tap"
          "octane0411/tap"
          "samzong/tap"
          "sinhong2011/tap"
          "tw93/tap"
          "nohajc/anylinuxfs"
        ];
    };
  };
}
