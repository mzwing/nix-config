{
  mzwing.configs."security/rbw" = {
    triggers = [
      "security/rbw"
      "rbw"
    ];
    managesNixPackage = true;

    nixos = {
      lib,
      secrets,
      type,
      username,
      ...
    }: {
      age.secrets.rbw-email = lib.mkIf (type == "server") {
        file = secrets."rbw/email";
        owner = username;
      };
    };

    home = {
      config,
      hasSoftware,
      lib,
      osConfig,
      pkgs,
      secrets,
      type,
      ...
    }: let
      useSystemAgenix = config.submoduleSupport.enable && type == "server";
      emailPath =
        if useSystemAgenix
        then osConfig.age.secrets.rbw-email.path
        else config.age.secrets.rbw-email.path;
      pinentry =
        if pkgs.stdenv.hostPlatform.isDarwin
        then pkgs.pinentry_mac
        else if type == "desktop"
        then pkgs.pinentry-gnome3
        else pkgs.pinentry-curses;
      configDir =
        if pkgs.stdenv.hostPlatform.isDarwin
        then "${config.home.homeDirectory}/Library/Application Support/rbw"
        else "${config.xdg.configHome}/rbw";
      configFile = "${configDir}/config.json";
      baseConfig = builtins.toJSON {
        base_url = "https://passmgr.sysu.edu.cn";
        pinentry = lib.getExe pinentry;
      };
      # Merge at activation/startup so the email stays out of /nix/store and config.json stays writable for runtime `rbw config set`
      syncRbwConfig = pkgs.writeShellScript "rbw-sync-config" ''
        set -euo pipefail
        umask 077
        email_file="${emailPath}"
        if [ ! -r "$email_file" ]; then
          exit 0
        fi
        config_dir="${configDir}"
        config_file="${configFile}"
        mkdir -p "$config_dir"
        chmod 0700 "$config_dir"
        existing='{}'
        if [ -f "$config_file" ] && [ ! -L "$config_file" ]; then
          if parsed="$(${lib.getExe pkgs.jq} -c 'if type == "object" then . else {} end' "$config_file" 2>/dev/null)"; then
            existing="$parsed"
          fi
        fi
        tmp="$(${lib.getExe' pkgs.coreutils "mktemp"} "$config_dir/config.json.XXXXXX")"
        trap 'rm -f "$tmp"' EXIT
        ${lib.getExe pkgs.jq} -n \
          --argjson existing "$existing" \
          --argjson base ${lib.escapeShellArg baseConfig} \
          --rawfile email "$email_file" \
          '$existing + $base + { email: ($email | sub("[\r\n]+$"; "")) }' > "$tmp"
        mv -f "$tmp" "$config_file"
      '';
      useSshAgent = pkgs.stdenv.hostPlatform.isLinux && hasSoftware "ssh";
    in
      lib.mkMerge [
        {
          age.secrets.rbw-email = lib.mkIf (!useSystemAgenix) (
            {file = secrets."rbw/email";}
            // lib.optionalAttrs (type == "container") {path = "${osConfig.age.secretsDir}/rbw-email";}
          );

          programs.rbw.enable = true;
          home.activation.configureRbw = lib.hm.dag.entryAfter ["writeBoundary"] "${syncRbwConfig}";
        }
        (lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
          systemd.user = {
            # Match rbw-ng's unit names and FileDescriptorNames so `rbw ssh-agent status` recognizes the service
            sockets = {
              rbw-agent = {
                Unit.Description = "rbw-agent's socket";
                Socket = {
                  ListenStream = "%t/rbw/socket";
                  SocketMode = "0600";
                  RemoveOnStop = false;
                  DirectoryMode = "0700";
                  FileDescriptorName = "control";
                  Service = "rbw-agent.service";
                };
                Install.WantedBy = ["sockets.target"];
              };
              rbw-agent-ssh = lib.mkIf useSshAgent {
                Unit.Description = "rbw-agent's SSH socket";
                Socket = {
                  ListenStream = "%t/rbw/ssh-agent-socket";
                  SocketMode = "0600";
                  RemoveOnStop = false;
                  DirectoryMode = "0700";
                  FileDescriptorName = "ssh";
                  Service = "rbw-agent.service";
                };
                Install.WantedBy = ["sockets.target"];
              };
            };
            services.rbw-agent = let
              socketUnits = ["rbw-agent.socket"] ++ lib.optional useSshAgent "rbw-agent-ssh.socket";
            in {
              Unit = {
                Description = "rbw-agent, the Bitwarden vault and SSH key agent of rbw";
                Documentation = "https://github.com/TimotheFCN/rbw-ng/wiki";
                Wants = socketUnits;
                After = socketUnits;
              };
              Service = {
                ExecStartPre = "${syncRbwConfig}";
                ExecStart = "${lib.getExe' pkgs.rbw "rbw-agent"} --service";
                Environment = [
                  "PATH=${lib.makeBinPath [pkgs.rbw pinentry pkgs.coreutils]}"
                ];
              };
            };
          };
        })
        (lib.mkIf useSshAgent {
          sshAuthSock = {
            enable = true;
            initialization = {
              bash = ''export SSH_AUTH_SOCK="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/rbw/ssh-agent-socket"'';
              fish = ''
                if set -q XDG_RUNTIME_DIR; and test -n "$XDG_RUNTIME_DIR"
                  set -gx SSH_AUTH_SOCK "$XDG_RUNTIME_DIR/rbw/ssh-agent-socket"
                else
                  set -gx SSH_AUTH_SOCK "/run/user/"(id -u)"/rbw/ssh-agent-socket"
                end
              '';
              nushell = ''$env.SSH_AUTH_SOCK = $"($env.XDG_RUNTIME_DIR)/rbw/ssh-agent-socket"'';
            };
            systemd.socketProviderUnit = "rbw-agent-ssh.socket";
          };
          systemd.user.sessionVariables.SSH_AUTH_SOCK = lib.mkDefault "\${XDG_RUNTIME_DIR}/rbw/ssh-agent-socket";
          programs.ssh.settings."*" = {
            # %i expands to the local UID in OpenSSH even when XDG_RUNTIME_DIR is unset
            IdentityAgent = lib.mkDefault "/run/user/%i/rbw/ssh-agent-socket";
            AddKeysToAgent = lib.mkDefault false;
          };
        })
      ];
  };
}
