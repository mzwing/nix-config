{
  mzwing.configs."ai/tools" = {
    system = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        nur.repos.mzwing.autocli
        nur.repos.mzwing.hfd
        defuddle
      ];
      mzwing.ci.packages = [pkgs.nur.repos.mzwing.autocli];
    };
    nixos = {pkgs, ...}: {
      environment.systemPackages = [pkgs.llama-cpp];
    };
    darwin.homebrew.brews = [
      "llama.cpp"
      {
        name = "manboster@rc";
        link = true;
      }
      "stable-diffusion.cpp"
    ];
  };
}
