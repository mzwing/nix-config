let
  mkWanxiangData = pkgs:
    pkgs.nur.repos.so1ve.rime-wanxiang.overrideAttrs (old: {
      # Keep Shift+Space from switching away from the active schema
      postPatch =
        (old.postPatch or "")
        + ''
          for schema in wanxiang.schema.yaml wanxiang_english.schema.yaml; do
            substituteInPlace "$schema" \
              --replace-fail '    - {when: always, accept: Shift+space, select: .next}  #下一个方案' ""
          done
          substituteInPlace wanxiang.schema.yaml \
            --replace-fail $'  - name: emoji\n    states: [表情关, 表情开]' $'  - name: emoji\n    states: [表情关, 表情开]\n    reset: 1' \
            --replace-fail '    Left: left_by_char_no_loop' '    Left: left_by_syllable_no_loop' \
            --replace-fail '    Right: right_by_char_no_loop' '    Right: right_by_syllable_no_loop'
          substituteInPlace default.yaml \
            --replace-fail $'    - emoji\n' ""
        '';
    });
  mkFcitxRimePackage = pkgs:
    pkgs.fcitx5-rime.override {
      rimeDataPkgs = [(mkWanxiangData pkgs)];
    };
  fcitxProfile = {
    "Groups/0" = {
      Name = "Default";
      "Default Layout" = "us";
      DefaultIM = "rime";
    };
    "Groups/0/Items/0".Name = "rime";
    "Groups/0/Items/1".Name = "keyboard-us";
    GroupOrder."0" = "Default";
  };
in {
  mzwing.configs."desktop/wanxiang" = {
    darwin = {
      homebrew.casks = ["squirrel-app@nightly"];
      system = {
        defaults.hitoolbox.AppleFnUsageType = "Change Input Source";
        inputSources = {
          register = ["/Library/Input Methods/Squirrel.app"];
          enabled = [
            "im.rime.inputmethod.Squirrel"
            "im.rime.inputmethod.Squirrel.Hans"
          ];
          disabled = [
            "com.apple.inputmethod.SCIM"
            "com.apple.inputmethod.Kotoeri.RomajiTyping"
            "com.apple.inputmethod.Kotoeri.KanaTyping"
          ];
        };
      };
    };
    nixos = {pkgs, ...}: let
      rimePackage = mkFcitxRimePackage pkgs;
    in {
      i18n.inputMethod = {
        enable = true;
        type = "fcitx5";
        fcitx5 = {
          waylandFrontend = true;
          addons = [rimePackage];
          settings.inputMethod = fcitxProfile;
        };
      };
      # Qt does not support the text-input-v3 protocol used by Niri
      environment.variables.QT_IM_MODULE = "fcitx";
      mzwing.ci.packages = [
        rimePackage
        pkgs.nur.repos.so1ve.rime-lmdg
      ];
    };
    home = {
      config,
      lib,
      pkgs,
      ...
    }: let
      wanxiangData = mkWanxiangData pkgs;
      rimePackage = mkFcitxRimePackage pkgs;
      languageModel = "${pkgs.nur.repos.so1ve.rime-lmdg}/share/rime-data/wanxiang-lts-zh-hans.gram";
      darwinRimeDir = "${config.home.homeDirectory}/Library/Rime";
      squirrelUiConfig = ./_data/squirrel.custom.yaml;
    in
      lib.mkMerge [
        (lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
          home.activation.backupFcitxProfile = lib.hm.dag.entryBetween ["linkGeneration"] ["writeBoundary"] ''
            fcitx_profile=${lib.escapeShellArg "${config.xdg.configHome}/fcitx5/profile"}
            if [ -f "$fcitx_profile" ] && [ ! -L "$fcitx_profile" ]; then
              run mv --backup=numbered -- "$fcitx_profile" "$fcitx_profile.before-home-manager"
            fi
          '';
          home.activation.restartFcitx = lib.hm.dag.entryAfter ["onFilesChange" "reloadSystemd"] ''
            if ${pkgs.systemd}/bin/systemctl --user is-active --quiet app-org.fcitx.Fcitx5@autostart.service; then
              run ${pkgs.systemd}/bin/systemctl --user restart app-org.fcitx.Fcitx5@autostart.service
            fi
          '';
          xdg.configFile = {
            "fcitx5/profile" = {
              force = true;
              text = lib.generators.toINI {} fcitxProfile;
            };
            # Clear AltTriggerKeys so Rime handles Shift for Chinese/English toggling
            "fcitx5/config".text = lib.generators.toINI {} {
              "Hotkey/TriggerKeys" = {
                "0" = "Control+space";
                "1" = "Super+space";
              };
              "Hotkey/AltTriggerKeys"."0" = "";
            };
            "fcitx5/conf/rime.conf".text = "PreeditCursorPositionAtBeginning=False\n";
            "fcitx5/conf/classicui.conf".text = ''
              Vertical Candidate List=False
              WheelForPaging=True
              Font="SF Pro Text 11"
              MenuFont="SF Pro Text 10"
              TrayFont="SF Pro Text Bold 10"
              TrayOutlineColor=#00000000
              TrayTextColor=#ffffff
              PreferTextIcon=False
              ShowLayoutNameInIcon=True
              UseInputMethodLanguageToDisplayText=True
              Theme=noctalia
              DarkTheme=noctalia
              UseDarkTheme=False
              UseAccentColor=False
              PerScreenDPI=True
            '';
          };
          xdg.dataFile = {
            "fcitx5/rime/wanxiang-lts-zh-hans.gram".source = languageModel;
            "fcitx5/rime/default.custom.yaml" = {
              text = ''
                # shared-data: ${rimePackage}
                # language-model: ${languageModel}
                patch:
                  __include: wanxiang_suggested_default:/
                  menu/alternative_select_labels: ['1.', '2.', '3.', '4.', '5.', '6.', '7.', '8.', '9.', '0.']
                  schema_list:
                    - schema: wanxiang
              '';
              # Nix store mtimes are 1970, so Rime's compiled cache must rebuild explicitly when this file changes
              onChange = ''
                rime_data_dir=${lib.escapeShellArg "${config.xdg.dataHome}/fcitx5/rime"}
                rm -rf "$rime_data_dir/build"
                ${pkgs.librime}/bin/rime_deployer \
                  --build "$rime_data_dir" "${rimePackage}/share/rime-data" "$rime_data_dir/build"
                (
                  cd "$rime_data_dir"
                  ${pkgs.librime}/bin/rime_deployer --set-active-schema wanxiang
                )
              '';
            };
          };
        })
        (lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
          mzwing.ci.packages = [
            wanxiangData
            pkgs.nur.repos.so1ve.rime-lmdg
          ];
          # Link incrementally at activation time to avoid IFD and leave directory mtime intact when unchanged
          home.activation.syncSquirrelWanxiang = lib.hm.dag.entryBetween ["onFilesChange"] ["linkGeneration"] ''
            wanxiang_rime_dir=${lib.escapeShellArg darwinRimeDir}
            wanxiang_src_dir=${lib.escapeShellArg "${wanxiangData}/share/rime-data"}
            wanxiang_manifest="$wanxiang_rime_dir/.nix-wanxiang-links"
            wanxiang_prev_lines=()
            wanxiang_next_names=()
            wanxiang_next_lines=()

            if [ ! -d "$wanxiang_rime_dir" ]; then
              run mkdir -p "$wanxiang_rime_dir"
            fi

            if [ -f "$wanxiang_manifest" ]; then
              while IFS= read -r wanxiang_line; do
                [ -n "$wanxiang_line" ] || continue
                wanxiang_prev_lines+=("$wanxiang_line")
              done <"$wanxiang_manifest"
            fi

            wanxiang_prev_target() {
              local query="$1" line name target
              for line in "''${wanxiang_prev_lines[@]}"; do
                IFS=$'\t' read -r name target <<<"$line"
                if [ "$name" = "$query" ]; then
                  printf '%s' "$target"
                  return 0
                fi
              done
              return 1
            }

            wanxiang_has_next() {
              local query="$1" name
              for name in "''${wanxiang_next_names[@]}"; do
                if [ "$name" = "$query" ]; then
                  return 0
                fi
              done
              return 1
            }

            for wanxiang_entry in "$wanxiang_src_dir"/*; do
              [ -e "$wanxiang_entry" ] || continue
              wanxiang_name="$(basename "$wanxiang_entry")"
              wanxiang_target="$wanxiang_rime_dir/$wanxiang_name"
              if [ "$wanxiang_name" = "custom_phrase.txt" ]; then
                if [ -L "$wanxiang_target" ]; then
                  wanxiang_link_target="$(readlink "$wanxiang_target")"
                  wanxiang_recorded="$(wanxiang_prev_target "$wanxiang_name" || true)"
                  if [ -n "$wanxiang_recorded" ] && [ "$wanxiang_link_target" = "$wanxiang_recorded" ]; then
                    run rm -f "$wanxiang_target"
                    run /usr/bin/install -m 0644 "$wanxiang_entry" "$wanxiang_target"
                  fi
                elif [ ! -e "$wanxiang_target" ]; then
                  run /usr/bin/install -m 0644 "$wanxiang_entry" "$wanxiang_target"
                fi
                continue
              fi

              if [ -L "$wanxiang_target" ]; then
                wanxiang_link_target="$(readlink "$wanxiang_target")"
                if [ "$wanxiang_link_target" = "$wanxiang_entry" ]; then
                  wanxiang_next_names+=("$wanxiang_name")
                  wanxiang_next_lines+=("$wanxiang_name"$'\t'"$wanxiang_entry")
                  continue
                fi
                wanxiang_recorded="$(wanxiang_prev_target "$wanxiang_name" || true)"
                if [ -z "$wanxiang_recorded" ] || [ "$wanxiang_link_target" != "$wanxiang_recorded" ]; then
                  printf 'warning: preserving unmanaged symlink %s\n' "$wanxiang_target" >&2
                  continue
                fi
              elif [ -e "$wanxiang_target" ]; then
                printf 'warning: preserving unmanaged file %s\n' "$wanxiang_target" >&2
                continue
              fi

              run ln -sfn "$wanxiang_entry" "$wanxiang_target"
              wanxiang_next_names+=("$wanxiang_name")
              wanxiang_next_lines+=("$wanxiang_name"$'\t'"$wanxiang_entry")
            done

            for wanxiang_line in "''${wanxiang_prev_lines[@]}"; do
              IFS=$'\t' read -r wanxiang_prev_name wanxiang_prev_path <<<"$wanxiang_line"
              [ -n "$wanxiang_prev_name" ] || continue
              if wanxiang_has_next "$wanxiang_prev_name"; then
                continue
              fi
              wanxiang_target="$wanxiang_rime_dir/$wanxiang_prev_name"
              if [ -L "$wanxiang_target" ] && [ "$(readlink "$wanxiang_target")" = "$wanxiang_prev_path" ]; then
                run rm -f "$wanxiang_target"
              fi
            done

            wanxiang_next_manifest=""
            if (( ''${#wanxiang_next_lines[@]} > 0 )); then
              wanxiang_next_manifest="$(printf '%s\n' "''${wanxiang_next_lines[@]}")"
            fi
            wanxiang_old_manifest=""
            if [ -f "$wanxiang_manifest" ]; then
              wanxiang_old_manifest="$(cat "$wanxiang_manifest")"
            fi

            if [ -z "''${DRY_RUN:-}" ] && { [ ! -f "$wanxiang_manifest" ] || [ "$wanxiang_old_manifest" != "$wanxiang_next_manifest" ]; }; then
              wanxiang_manifest_tmp="$(mktemp "$wanxiang_rime_dir/.nix-wanxiang-links.XXXXXX")"
              if ! (
                if (( ''${#wanxiang_next_lines[@]} > 0 )); then
                  printf '%s\n' "''${wanxiang_next_lines[@]}"
                fi
              ) >"$wanxiang_manifest_tmp" || ! mv -f "$wanxiang_manifest_tmp" "$wanxiang_manifest"; then
                rm -f "$wanxiang_manifest_tmp"
                exit 1
              fi
            fi
          '';
          home.file = {
            "Library/Rime/wanxiang-lts-zh-hans.gram".source = languageModel;
            "Library/Rime/squirrel.custom.yaml" = {
              source = squirrelUiConfig;
              # Remove default.yaml alongside squirrel.yaml so Squirrel enters maintenance even when not yet running, while keeping compiled *.bin dictionaries intact
              onChange = ''
                rime_dir=${lib.escapeShellArg darwinRimeDir}
                squirrel_bin="/Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel"

                rm -f "$rime_dir/build/squirrel.yaml" "$rime_dir/build/default.yaml"
                if [ -x "$squirrel_bin" ] && /usr/bin/pgrep -u "$(id -u)" -x Squirrel >/dev/null 2>&1; then
                  "$squirrel_bin" --reload
                fi
              '';
            };
            "Library/Rime/default.custom.yaml" = {
              text = ''
                # shared-data: ${wanxiangData}
                # language-model: ${languageModel}
                patch:
                  __include: wanxiang_suggested_default:/
                  schema_list:
                    - schema: wanxiang
                  # Let macOS Fn input-source switching own Chinese/English state instead of Rime modifier toggles
                  ascii_composer/switch_key:
                    Caps_Lock: noop
                    Shift_L: noop
                    Shift_R: noop
                    Control_L: noop
                    Control_R: noop
              '';
              # Skip rime_deployer --build so Squirrel compiles squirrel.custom.yaml on launch or --reload
              onChange = ''
                rime_dir=${lib.escapeShellArg darwinRimeDir}
                squirrel_app="/Library/Input Methods/Squirrel.app"
                rime_deployer="$squirrel_app/Contents/MacOS/rime_deployer"
                squirrel_bin="$squirrel_app/Contents/MacOS/Squirrel"

                rm -rf "$rime_dir/build"
                if [ -x "$rime_deployer" ]; then
                  (
                    cd "$rime_dir"
                    "$rime_deployer" --set-active-schema wanxiang
                  )
                fi
                if [ -x "$squirrel_bin" ] && /usr/bin/pgrep -u "$(id -u)" -x Squirrel >/dev/null 2>&1; then
                  "$squirrel_bin" --reload
                fi
              '';
            };
          };
        })
      ];
  };
}
