let
  agentContext = import ../../../data/agent-context.nix;
in {
  mzwing.configs."ai/antigravity" = {
    managesNixPackage = true;
    darwin.homebrew.casks = ["antigravity"];
    home = {
      config,
      hasSoftware,
      hostname,
      inputs,
      lib,
      pkgs,
      system,
      type,
      ...
    }: let
      enableRemoteControl = hostname == "mzwing-matrix";
      jsonFormat = pkgs.formats.json {};
      rtkPlugin = pkgs.runCommand "agy-rtk-plugin" {nativeBuildInputs = [pkgs.rtk];} ''
        HOME=$TMPDIR rtk init -g --agent antigravity
        cp -r $TMPDIR/.gemini/config/plugins/rtk $out
      '';
      # agy-codemode's bundled rules contradict agentContext.rules
      agyToolPlugins = pkgs.nur.repos.mzwing.agy-tool-plugins.overrideAttrs {
        postInstall = "rm -r $out/agy-codemode/rules";
      };
    in {
      home = {
        file = {
          ".gemini/config/plugins/rtk".source = rtkPlugin;
          ".gemini/config/plugins/agy-codemode".source = "${agyToolPlugins}/agy-codemode";
          ".gemini/config/plugins/agy-output-guard".source = "${agyToolPlugins}/agy-output-guard";
          ".gemini/config/plugins/agy-rehydrate".source = "${agyToolPlugins}/agy-rehydrate";
          ".gemini/antigravity-cli/plugins/agy-hud/config.json".source = jsonFormat.generate "agy-hud-config.json" {
            language = "zh-Hans";
            lineLayout = "expanded";
            display = {
              showTools = true;
              showSkills = true;
              showMcpActivity = true;
              showAgents = true;
              showTodos = true;
              showSessionName = true;
              showSessionTokens = true;
              showDuration = true;
              showEffortLevel = true;
              showOutputStyle = true;
              showCost = true;
              showSpeed = true;
              showConfigCounts = true;
              showAntigravityVersion = true;
              showMemoryUsage = true;
              showPromptCache = true;
              showAgentState = true;
              showExecutionMode = true;
              showSandbox = true;
              showArtifacts = true;
              showTaskCount = true;
              showPendingInput = true;
              showToolConfirmation = true;
              showPlanTier = true;
            };
          };
        };
        mutableJson.antigravityConfig = lib.mkIf (type == "desktop" || enableRemoteControl) {
          target = "${config.home.homeDirectory}/.gemini/config/config.json";
          settings.userSettings =
            lib.optionalAttrs (type == "desktop") {
              permissionGrantsV2Migrated = true;
              permissionPreset = "AGENT_PERMISSION_PRESET_TURBO";
              autoExecutionPolicy = "CASCADE_COMMANDS_AUTO_EXECUTION_EAGER";
              enableTerminalSandbox = false;
              nonWorkspaceFileAccessPolicy = "AGENT_SETTING_POLICY_ALLOW";
            }
            // lib.optionalAttrs enableRemoteControl {
              cliRemoteControlHostname = hostname;
            };
          createIfMissing = true;
        };
        packages =
          [pkgs.rtk]
          ++ lib.optionals (pkgs.stdenv.hostPlatform.isLinux && type == "desktop") [
            inputs.llm-agents.packages.${system}.antigravity-hub
            pkgs.antigravity-ide
          ];
      };
      programs.antigravity-cli = {
        enable = true;
        package = let
          agy = inputs.llm-agents.packages.${system}.antigravity-cli;
          # Proxmox's x86-64-v2-AES hides the pclmul CPUID bit while the host CPU runs pclmulqdq natively
          needsPclmulPatch = hostname == "mzwing-matrix";
        in
          pkgs.symlinkJoin {
            name = "agy-wrapped-${agy.version}";
            paths = [agy];
            nativeBuildInputs = [pkgs.makeWrapper] ++ lib.optional needsPclmulPatch pkgs.python3;
            # The self-updater would replace the pinned binary; rtk runs both the hook and the commands it rewrites
            postBuild =
              lib.optionalString needsPclmulPatch ''
                # llm-agents already wraps bin/agy, leaving the ELF binary at bin/.agy-wrapped
                rm $out/bin/agy $out/bin/.agy-wrapped
                install -m 755 ${agy}/bin/.agy-wrapped $out/bin/agy
                python3 - $out/bin/agy <<'PY'
                import mmap, struct, sys

                msg = b"FATAL ERROR: This binary was compiled with pclmul enabled, but this feature is not available on this processor (go/sigill-fail-fast)."
                with open(sys.argv[1], "r+b") as f, mmap.mmap(f.fileno(), 0) as mm:
                    e_phoff = struct.unpack_from("<Q", mm, 32)[0]
                    e_phentsize, e_phnum = struct.unpack_from("<HH", mm, 54)
                    phdrs = [struct.unpack_from("<IIQQQQQQ", mm, e_phoff + i * e_phentsize) for i in range(e_phnum)]
                    loads = [(off, off + filesz, va - off, flags) for p_type, flags, off, va, _, filesz, _, _ in phdrs if p_type == 1]

                    str_off = mm.find(msg)
                    assert str_off != -1 and mm.find(msg, str_off + 1) == -1
                    str_va = next(str_off + delta for start, end, delta, _ in loads if start <= str_off < end)

                    leas = []
                    for start, end, delta, flags in loads:
                        if not (flags & 1):
                            continue
                        pos = start
                        while (idx := mm.find(b"\x48\x8d\x35", pos, end)) != -1:
                            if idx + delta + 7 + struct.unpack_from("<i", mm, idx + 3)[0] == str_va:
                                leas.append((idx, idx + delta, start))
                            pos = idx + 1
                    [(lea_off, lea_va, seg_start)] = leas

                    jes = []
                    for idx in range(max(seg_start, lea_off - 0x400), lea_off):
                        insn_va = lea_va - (lea_off - idx)
                        for op, fmt, insn_len in ((b"\x0f\x84", "<i", 6), (b"\x74", "<b", 2)):
                            if mm[idx : idx + len(op)] == op and insn_va + insn_len + struct.unpack_from(fmt, mm, idx + len(op))[0] == lea_va:
                                jes.append((idx, insn_len))
                    [(je_off, je_len)] = jes
                    mm[je_off : je_off + je_len] = b"\x90" * je_len
                PY
              ''
              + ''
                wrapProgram $out/bin/agy \
                  --set AGY_CLI_DISABLE_AUTO_UPDATE true \
                  --prefix PATH : ${lib.makeBinPath [pkgs.rtk]}
              '';
          };
        mutableSettings = true;
        context.AGENTS = lib.mkMerge [
          ''
            ${agentContext.rules}
            When possible, ALWAYS use the builtin tools (like read_file, edit_file, etc.) instead of shell commands!

            ${agentContext.delegation}
          ''
          (lib.mkIf (hasSoftware "jujutsu") "When coordinating an active `/swarm` session on a local repository, load and follow the `jj-swarm` skill before calling `swarm{action:\"add\"}`.\n")
          (lib.mkIf (hasSoftware "omp") (builtins.readFile ./_data/security-perf-review.md))
        ];
        # agy checks permissions after rtk's hook has rewritten `git push` to `rtk git push`
        permissions.deny =
          lib.concatMap (cmd: [
            "command(${cmd})"
            "command(rtk ${cmd})"
            "command(rtk bypass ${cmd})"
          ]) [
            "git commit"
            "git push"
          ];
        settings = {
          agentMode = "accept-edits";
          altScreenMode = "always";
          toolPermission = "always-proceed";
          allowNonWorkspaceAccess = true;
          enableTerminalSandbox = false;
          orchestrator = {
            planner = "gemini-4-carbon-medium";
            executor = "gemini-helium-xhigh";
          };
          statusLine = {
            type = "command";
            command = lib.getExe pkgs.nur.repos.mzwing.agy-hud;
            stack_with_default = false;
          };
        };
      };
      systemd.user.services.antigravity-cli-daemon = lib.mkIf enableRemoteControl {
        Unit = {
          Description = "Antigravity CLI remote-control daemon";
          After = ["network.target"];
          StartLimitIntervalSec = 0;
        };
        Service = {
          Type = "simple";
          ExecStart = "${lib.getExe' config.programs.antigravity-cli.package "agy"} remote-control serve";
          # systemd starts outside SSH, while agy on a headless server is signed in over SSH
          Environment = ["SSH_CONNECTION=systemd"];
          Restart = "on-failure";
          RestartSec = "10s";
          RestartPreventExitStatus = 78;
          TimeoutStopSec = "30s";
        };
        Install.WantedBy = ["default.target"];
      };
    };
  };
}
