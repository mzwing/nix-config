{
  mzwing.hosts.nixos.mzwing-cnb = {
    hostname = "mzwing-cnb";
    system = "x86_64-linux";
    type = "container";
    # CNB runs everything in the workspace as root.
    username = "root";
    useremail = "mzwing@mzwing.eu.org";

    features = [
      "core/nix"
      "home/base"
      "network/china-mirrors"
      "nixos/container"
      "software/ai/baton"
      "software/ai/harness/omp"
      "software/ai/harness/pi-coding-agent"
      "software/ai/mcp"
      "software/ai/deja-vu"
      "software/ai/paseo"
      "software/ai/skills"
      "software/development/tools"
      "software/development/wakatime"
      "software/editor/code-server"
      "software/editor/neovim"
      "software/network/syncthing"
      "software/network/tailscale"
      "software/security/gpg"
      "software/security/ssh"
      "software/shell"
      "software/vcs"
    ];

    modules = [
      ./_container.nix
    ];
  };
}
