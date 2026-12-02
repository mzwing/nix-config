{inputs, ...}: {
  # Upstream appends the host's substituters via extra-substituters, keeping cache.nixos.org ahead of them
  perSystem = {
    lib,
    system,
    ...
  }: {
    apps.nixos-anywhere.program = lib.mkForce "${inputs.nixos-anywhere.packages.${system}.default.overrideAttrs {
      postPatch = ''
        substituteInPlace src/nixos-anywhere.sh --replace-fail 'echo "extra-substituters = ' 'echo "substituters = '
      '';
    }}/bin/nixos-anywhere";
  };
}
