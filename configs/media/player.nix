{
  mzwing.configs."media/player" = {
    system = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        ffmpeg
        ffmpegthumbnailer
      ];
    };
    nixos = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        kid3
        piliplus
        vlc
      ];
    };
    darwin.homebrew.casks = [
      "kid3"
      "mac-music-player"
      "piliplus"
      "vlc"
      "xld"
      "rune@alpha"
    ];
  };
}
