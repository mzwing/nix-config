{
  mzwing.configs."system/winboat" = {
    managesNixPackage = true;
    nixos = {
      config,
      pkgs,
      username,
      ...
    }: let
      vmDataDir = "${config.users.users.${username}.home}/winboat";
      userGroup = config.users.users.${username}.group;
    in {
      environment.systemPackages = [pkgs.winboat];
      users.users.${username}.extraGroups = ["kvm"];
      # WinBoat mounts ~/winboat as /storage for the VM disk, so disable Btrfs CoW before first run
      systemd.tmpfiles.rules = [
        "d ${vmDataDir} 0700 ${username} ${userGroup} - -"
        "h ${vmDataDir} - - - - +C"
      ];
    };
  };
}
