{
  _7zz,
  fetchurl,
  lib,
  stdenvNoCC,
}:
stdenvNoCC.mkDerivation {
  pname = "apple-sf-pro";
  version = "2026-12-11";

  src = fetchurl {
    url = "https://devimages-cdn.apple.com/design/resources/download/SF-Pro.dmg";
    hash = "sha256-W5FliCV8KIw7PISpE96NUmipbppqCYofjZFgQodGBcY=";
  };

  nativeBuildInputs = [_7zz];

  dontUnpack = true;
  preferLocalBuild = true;
  allowSubstitutes = false;

  installPhase = ''
    runHook preInstall

    7zz x -y "$src" SFProFonts.pkg >/dev/null
    7zz x -y SFProFonts.pkg "SFProFontsPackage.pkg/Payload" >/dev/null
    7zz x -y SFProFontsPackage.pkg/Payload >/dev/null
    7zz x -y "Payload~" >/dev/null

    install -d "$out/share/fonts/opentype" "$out/share/fonts/truetype"
    install -m 0444 Library/Fonts/*.otf "$out/share/fonts/opentype/"
    install -m 0444 Library/Fonts/*.ttf "$out/share/fonts/truetype/"

    runHook postInstall
  '';

  meta = {
    description = "Apple San Francisco (SF Pro, SF Pro Text, SF Pro Display, SF Pro Rounded) fonts";
    homepage = "https://developer.apple.com/fonts/";
    license = lib.licenses.unfree;
    platforms = lib.platforms.all;
  };
}
