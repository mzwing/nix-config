{
  mzwing.configs."security/triwarden" = {
    darwin.homebrew.casks = ["triwarden"];
    home = {
      config,
      hasSoftware,
      lib,
      pkgs,
      type,
      ...
    }: let
      socket = "${config.home.homeDirectory}/Library/Group Containers/FX3VR69P5K.io.github.sinhong2011.triwarden/agent.sock";
    in
      lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin && type == "desktop" && hasSoftware "ssh") {
        home.sessionVariables.SSH_AUTH_SOCK = socket;
        programs.ssh.settings."*" = {
          # Home Manager renders IdentityAgent unquoted; Group Containers contains a space
          IdentityAgent = ''"${socket}"'';
          AddKeysToAgent = false;
        };
      };
  };
}
