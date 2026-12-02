{
  mzwing.configs."office/email" = {
    system = {pkgs, ...}: {
      environment.systemPackages = [pkgs.hydroxide];
    };
    darwin.homebrew.casks = ["thunderbird"];
    nixos.programs.thunderbird.enable = true;
  };
}
