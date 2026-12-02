{
  mzwing.platforms."nixos/cloud/upcloud".nixos = {modulesPath, ...}: {
    imports = [(modulesPath + "/profiles/qemu-guest.nix")];
  };
}
