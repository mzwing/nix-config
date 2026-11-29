{
  mzwing.features."nixos/server/base" = {
    meta.platforms = ["nixos"];

    nixos = {
      hostname,
      username,
      ...
    }: {
      networking.hostName = hostname;
      boot.tmp.cleanOnBoot = true;

      # Home Manager's user services (agenix, baton-sync) must run without anyone logged in
      users.users.${username}.linger = true;
    };
  };
}
