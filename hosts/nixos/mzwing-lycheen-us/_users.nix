let
  identities = import ../../../data/identities.nix;
in {
  users.users.root.openssh.authorizedKeys.keys = [
    identities.users.so1ve
  ];
}
