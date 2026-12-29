{
  description = "mzwing's nix config";

  # Nix requires a literal here, duplicating the list built by internal/core/nix.nix and platforms/common/china-mirrors.nix
  nixConfig = {
    substituters = [
      # "https://mirrors.cernet.edu.cn/nix-channels/store"
      # "https://mirror.sjtu.edu.cn/nix-channels/store"
      # "https://mirrors.tuna.tsinghua.edu.cn/nix-channels/store"
      "https://mirrors.ustc.edu.cn/nix-channels/store"
      "https://mirror.nju.edu.cn/nix-channels/store"
      # "https://mirrors.cqupt.edu.cn/nix-channels/store"
      "https://cache.nixos.org"
      "https://nix-community.cachix.org"
      "https://cache.nixos-cuda.org?priority=41"
      "https://cache.numtide.com?priority=41"
      "https://biri.cachix.org?priority=41"
      "https://noctalia.cachix.org?priority=41"
      "https://nix.unom.io?priority=41"
      "https://nix-cache.service.mzwing.eu.org"
      "https://cache.so1ve.dev"
    ];
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "biri.cachix.org-1:/7mkl8JUUmW3uumnU8XfqsAyDrKq0+H/EkS3Mpb8T6k="
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      "punktfunk-cache-1:yhOJmHxzg6tzXpxSFzlYn6Pc6r0jHprsWqt8MZC654o="
      "nix-cache.service.mzwing.eu.org-1:ZI+74ziFu8O5j5jSAz45VTPo09uLYH7O8F2dBYBQYsk="
      "cache.so1ve.dev-1:SijyzF9iE/VZwMXgMpd/HrNX9iItDZ1tdiNdeGakQGY="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixpkgs-darwin.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs-darwin";
    };

    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nur = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-vscode-extensions = {
      url = "github:nix-community/nix-vscode-extensions";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    js-toolchain-overlay = {
      url = "github:so1ve/js-toolchain-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    qiuchenly-cli = {
      url = "github:MZWNET/qiuchenly_cli";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    paseo = {
      url = "github:getpaseo/paseo";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    incipit = {
      url = "github:caelyreth/incipit";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    llama-cpp = {
      url = "github:MZWNET/llama.cpp/qwen4-apple-opt";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    # Deliberately no `follows`: upstream only builds against its own nixpkgs pin, and overriding it means cache.numtide.com misses and everything rebuilds.
    llm-agents.url = "github:numtide/llm-agents.nix";

    # No `follows` either, so the builds match nix-cache.service.mzwing.eu.org's
    uniconverter.url = "github:LiteUni/UniConverter";
    unihistory.url = "github:LiteUni/UniHistory";
    sing-box-check.url = "github:MZWNET/sing-box-check";

    # No `follows`, so uptarn-agent matches cache.so1ve.dev's build
    uptarn.url = "github:so1ve/uptarn";

    # No `follows` either, so these match cache.so1ve.dev's builds
    latchshot.url = "github:so1ve/latchshot";
    relvi.url = "github:so1ve/relvi";
    so1ve-nur.url = "github:so1ve/nur-packages";
    xwayclip.url = "github:so1ve/xwayclip";

    # No `follows`, so the server matches nix-cache.service.mzwing.eu.org's build
    alpha-persei-cluster.url = "github:MZWNET/Alpha-Persei-Cluster";

    # No `follows`, so biri hits biri.cachix.org, luciole hits noctalia.cachix.org, and punktfunk-web/scripting hit nix.unom.io
    biri.url = "github:barrulus/biri";
    luciole.url = "github:noctalia-dev/luciole/cachix";
    punktfunk.url = "git+https://git.unom.io/unom/punktfunk?ref=nix-stable";

    # No `follows`, so the builds match nix-cache.service.mzwing.eu.org's
    nox.url = "github:mzwing/nox";
    tree-sitter-narra.url = "github:mzwing/tree-sitter-narra";
    zed-narra.url = "github:mzwing/zed-narra";

    # Only for its home-manager module; the omp package still comes from llm-agents.
    oh-my-pi = {
      url = "github:can1357/oh-my-pi";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Skills are pinned in configs/ai/skills/_data/sources.lock.json
    agent-skills = {
      url = "github:Kyure-A/agent-skills-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    flatpaks.url = "github:in-a-dil-emma/declarative-flatpak/latest";

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-anywhere = {
      url = "github:nix-community/nixos-anywhere";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.disko.follows = "disko";
    };

    openwrt-nix = {
      url = "github:lonerOrz/openwrt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    tix = {
      url = "github:JRMurr/tix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    tangled = {
      url = "git+https://tangled.org/did:plc:j5hmlfdrwkvtxm7cjmu7j2is";
      inputs.nixpkgs.follows = "nixpkgs";
      # Upstream's Lix lock puts ?rev= in a tarball URL, which CppNix rejects on `nix flake archive`
      inputs.flake-compat.follows = "tix/flake-compat";
    };

    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:denful/import-tree";
  };

  outputs = inputs:
    inputs.flake-parts.lib.mkFlake {inherit inputs;} {
      imports = [
        (inputs.import-tree ./internal)
        (inputs.import-tree ./patches)
        (inputs.import-tree ./platforms)
        (inputs.import-tree ./configs)
        (inputs.import-tree ./hosts)
      ];
    };
}
