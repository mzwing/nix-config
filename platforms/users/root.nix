let
  identities = import ../../data/identities.nix;
in {
  mzwing.platforms."users/root".nixos.users.users.root.openssh.authorizedKeys.keys = [identities.users.mzwing];
}
