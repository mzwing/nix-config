{
  mzwing.platforms."common/fonts".system = {pkgs, ...}: {
    fonts.packages = with pkgs; [
      material-design-icons
      font-awesome
      jetbrains-mono
      nerd-fonts.symbols-only
      nerd-fonts.fira-code
      nerd-fonts.jetbrains-mono
      nerd-fonts.iosevka
    ];
  };
}
