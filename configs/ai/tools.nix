{
  mzwing.configs."ai/tools" = {
    system = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        nur.repos.mzwing.autocli
        nur.repos.mzwing.hfd
        nur.repos.mzwing.stable-diffusion-cpp
        defuddle
        llama-cpp
      ];
    };
    darwin.homebrew.brews = [
      {
        name = "manboster@rc";
        link = true;
      }
    ];
  };
}
