{
  mzwing.configs."network/downloader" = {
    system = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        aria2
        curl
        wget
        yt-dlp
      ];
    };
    nixos = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        rayburst
        nur.repos.so1ve.baidunetdisk
      ];
    };
    darwin.homebrew = {
      casks = [
        "rayburst"
        "thunder"
      ];
      masApps = {
        "百度网盘" = 547166701;
      };
    };
  };
}
