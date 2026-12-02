{
  mzwing.platforms."nixos/server/base".nixos = {
    hostname,
    username,
    ...
  }: {
    networking.hostName = hostname;
    boot.tmp.cleanOnBoot = true;
    users.users.${username}.linger = true;
  };
}
