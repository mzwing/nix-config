{
  mzwing.configs."office/document" = {
    system = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        ghostscript
        glow
        imagemagick
        pandoc
        poppler
        poppler-utils
        qpdf
      ];
    };
    nixos = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        incipit
        kdePackages.okular
        wpsoffice-cn
      ];
      mzwing.ci.packages = [pkgs.incipit];
    };
    darwin.homebrew = {
      casks = ["incipit"];
      masApps = {
        "Keynote讲演" = 409183694;
        "Microsoft Excel" = 462058435;
        "Microsoft PowerPoint" = 462062816;
        "Microsoft Word" = 462054704;
        "Numbers表格" = 409203825;
        "Pages文稿" = 409201541;
        "WPS Office" = 1443749478;
      };
    };
  };
}
