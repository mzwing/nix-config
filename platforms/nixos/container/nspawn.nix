{
  mzwing.platforms."nixos/container/nspawn".nixos = {
    hostname,
    username,
    ...
  }: {
    boot.isNspawnContainer = true;
    users.users.${username}.linger = true;
    networking = {
      hostName = hostname;
      useDHCP = false;
      firewall.enable = false;
    };
    # The machine's own sshd holds port 22
    services.openssh.ports = [2222];
    # The build sandbox mounts a fresh /proc in a user namespace, which the files nspawn masks under /proc forbid
    nix.settings.sandbox = false;
  };
}
