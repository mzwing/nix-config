# flake.nix's nixConfig repeats some of this and cannot import it; keep them in step by hand.
{
  # cache.nixos.org must stay listed: core/nix.nix applies this with mkForce, which replaces the module default instead of adding to it.
  defaultSubstituters = [
    "https://cache.nixos.org"
    "https://nix-community.cachix.org"
  ];

  # No cache.nixos.org key on purpose: nixpkgs and nix-darwin both define trusted-public-keys with it, and list settings concatenate.
  defaultPublicKeys = [
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
  ];

  extraSubstituters = [
    "https://cache.nixos-cuda.org"
    "https://cache.numtide.com"
    "https://biri.cachix.org"
    "https://noctalia.cachix.org"
    "https://nix.unom.io"
  ];

  extraPublicKeys = [
    "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    "biri.cachix.org-1:/7mkl8JUUmW3uumnU8XfqsAyDrKq0+H/EkS3Mpb8T6k="
    "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
    "punktfunk-cache-1:yhOJmHxzg6tzXpxSFzlYn6Pc6r0jHprsWqt8MZC654o="
  ];

  nur = {
    mzwing = {
      author = "mzwing";
      cache = {
        url = "https://nix-cache.service.mzwing.eu.org";
        cdnUrl = "https://edgeone.nix-cache.service.mzwing.eu.org";
        publicKey = "nix-cache.service.mzwing.eu.org-1:ZI+74ziFu8O5j5jSAz45VTPo09uLYH7O8F2dBYBQYsk=";
      };
    };

    so1ve = {
      author = "so1ve";
      cache = {
        url = "https://cache.so1ve.dev";
        publicKey = "cache.so1ve.dev-1:SijyzF9iE/VZwMXgMpd/HrNX9iItDZ1tdiNdeGakQGY=";
      };
    };
  };
}
