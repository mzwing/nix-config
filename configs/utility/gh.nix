{
  mzwing.configs."utility/gh" = {
    managesNixPackage = true;
    home.programs.gh = {
      enable = true;
      gitCredentialHelper.enable = true;
      settings.git_protocol = "https";
    };
  };
}
