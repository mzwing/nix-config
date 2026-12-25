{
  coreutils,
  findutils,
  gawk,
  gnugrep,
  gnused,
  iproute2,
  lib,
  makeDesktopItem,
  p7zip,
  symlinkJoin,
  udisks,
  winum,
  writeShellApplication,
}: let
  cli = writeShellApplication {
    name = "solidworks";
    runtimeInputs = [
      winum
      coreutils
      findutils
      gawk
      gnugrep
      gnused
      iproute2
      p7zip
      udisks
    ];
    text =
      ''
        export WINUM_UNWRAPPED="${winum.unwrapped}"
      ''
      + "\n"
      + builtins.readFile ./solidworks.sh;
  };

  desktopItem = makeDesktopItem {
    name = "solidworks";
    desktopName = "SOLIDWORKS 2027";
    comment = "SOLIDWORKS 3D CAD via winum and Zink Vulkan";
    exec = "solidworks %F";
    icon = "solidworks";
    terminal = false;
    startupWMClass = "sldworks.exe";
    categories = [
      "Graphics"
      "3DGraphics"
      "Engineering"
    ];
    mimeTypes = [
      "model/step"
      "application/sla"
    ];
  };
in
  symlinkJoin {
    name = "solidworks-wine-${winum.version}";
    paths = [
      cli
      desktopItem
    ];
    meta = {
      description = "SOLIDWORKS 2027 Wine (winum + Mesa Zink Vulkan + FlexNet) installer and launcher";
      license = lib.licenses.mit;
      platforms = ["x86_64-linux"];
      mainProgram = "solidworks";
    };
  }
