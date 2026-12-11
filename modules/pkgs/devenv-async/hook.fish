status is-interactive; or return

# Remove any upstream vendor_conf.d devenv PTY hook to avoid colliding with native activation
functions -e _devenv_hook _devenv_hook_activate 2>/dev/null

# Leave manually invoked `devenv shell` sessions untouched
if set -q DEVENV_ROOT; and not set -q _DEVENV_ASYNC_STATE
  return
end

function _devenv_async_encode_list
  if test (count $argv) -eq 0
    printf "="
    return
  end
  set -l parts
  for item in $argv
    set -a parts (string escape --style=url -- "$item")
  end
  string join "," -- $parts
end

function _devenv_async_url_decode --argument-names target raw
  if test -z "$raw"
    set -g $target ""
    return
  end
  # Trailing marker prevents command substitution from stripping genuine trailing newlines
  set -l marked "$(string unescape --style=url -- "$raw"; printf x)"
  set -l len (math (string length -- "$marked") - 2)
  if test $len -gt 0
    set -l decoded ""
    printf "%s\0" "$marked" | read -z -n $len decoded
    set -g $target "$decoded"
  else
    set -g $target ""
  end
end

function _devenv_async_decode_list --argument-names target raw
  set -g $target
  test "$raw" = "="; and return
  for part in (string split "," -- "$raw")
    _devenv_async_url_decode __devenv_async_tmp_val "$part"
    set -ga $target "$__devenv_async_tmp_val"
  end
  set -e __devenv_async_tmp_val
end

function _devenv_async_export_state
  set -l f_root (string escape --style=url -- "$__devenv_async_root")
  set -l f_gen (string escape --style=url -- "$__devenv_async_gen")
  set -l f_pre_path (_devenv_async_encode_list $__devenv_async_pre_path)
  set -l f_inj_path (_devenv_async_encode_list $__devenv_async_injected_path)
  set -l f_had_xdg (string escape --style=url -- "$__devenv_async_had_xdg")
  set -l f_pre_xdg (string escape --style=url -- "$__devenv_async_pre_xdg")
  set -l f_inj_xdg (_devenv_async_encode_list $__devenv_async_injected_xdg)
  set -l f_added (_devenv_async_encode_list $__devenv_async_added_keys)
  set -l f_saved_k (_devenv_async_encode_list $__devenv_async_saved_keys)
  set -l f_saved_v (_devenv_async_encode_list $__devenv_async_saved_vals)
  set -gx _DEVENV_ASYNC_STATE (string join "|" -- "$f_root" "$f_gen" "$f_pre_path" "$f_inj_path" "$f_had_xdg" "$f_pre_xdg" "$f_inj_xdg" "$f_added" "$f_saved_k" "$f_saved_v")
end

function _devenv_async_hydrate_state
  set -q _DEVENV_ASYNC_STATE; or return
  set -l parts (string split "|" -- "$_DEVENV_ASYNC_STATE")
  test (count $parts) -eq 10; or return
  _devenv_async_url_decode __devenv_async_root "$parts[1]"
  _devenv_async_url_decode __devenv_async_gen "$parts[2]"
  _devenv_async_decode_list __devenv_async_pre_path "$parts[3]"
  _devenv_async_decode_list __devenv_async_injected_path "$parts[4]"
  _devenv_async_url_decode __devenv_async_had_xdg "$parts[5]"
  _devenv_async_url_decode __devenv_async_pre_xdg "$parts[6]"
  _devenv_async_decode_list __devenv_async_injected_xdg "$parts[7]"
  _devenv_async_decode_list __devenv_async_added_keys "$parts[8]"
  _devenv_async_decode_list __devenv_async_saved_keys "$parts[9]"
  _devenv_async_decode_list __devenv_async_saved_vals "$parts[10]"
end

function _devenv_async_assign_var --argument-names key val
  if test "$key" = MANPATH -o "$key" = CDPATH
    set -gx $key (string split ":" -- "$val")
  else
    set -gx $key "$val"
  end
end

function _devenv_async_revert
  set -l idx 1
  set -l total (count $__devenv_async_saved_keys)
  while test $idx -le $total
    _devenv_async_assign_var "$__devenv_async_saved_keys[$idx]" "$__devenv_async_saved_vals[$idx]"
    set idx (math $idx + 1)
  end

  for key in $__devenv_async_added_keys
    set -e $key
  end

  if set -q __devenv_async_pre_path
    set -l restored_path
    for entry in $PATH
      if not contains -- "$entry" $__devenv_async_injected_path; and not contains -- "$entry" $__devenv_async_pre_path
        set -a restored_path "$entry"
      end
    end
    set -gx PATH $restored_path $__devenv_async_pre_path
  end

  if test "$__devenv_async_had_xdg" = 1
    set -gx XDG_DATA_DIRS "$__devenv_async_pre_xdg"
  else
    set -e XDG_DATA_DIRS
  end

  set -e __devenv_async_pre_path __devenv_async_injected_path __devenv_async_had_xdg __devenv_async_pre_xdg __devenv_async_injected_xdg __devenv_async_added_keys __devenv_async_saved_keys __devenv_async_saved_vals
  set -e _DEVENV_ASYNC_STATE
end

function _devenv_async_begin_apply
  if set -q _DEVENV_ASYNC_STATE
    _devenv_async_revert
  end
  set -g __devenv_async_pre_path $PATH
  set -g __devenv_async_injected_path
  if set -q XDG_DATA_DIRS
    set -g __devenv_async_had_xdg 1
    set -g __devenv_async_pre_xdg "$XDG_DATA_DIRS"
  else
    set -g __devenv_async_had_xdg 0
    set -g __devenv_async_pre_xdg ""
  end
  set -g __devenv_async_injected_xdg
  set -g __devenv_async_added_keys
  set -g __devenv_async_saved_keys
  set -g __devenv_async_saved_vals
end

function _devenv_async_prepend_path
  set -g __devenv_async_injected_path $argv
  set -l next_path $argv
  for entry in $__devenv_async_pre_path
    if not contains -- "$entry" $next_path
      set -a next_path "$entry"
    end
  end
  set -gx PATH $next_path
end

function _devenv_async_prepend_xdg
  set -g __devenv_async_injected_xdg $argv
  set -l next_xdg $argv
  if test -n "$__devenv_async_pre_xdg"
    for entry in (string split ":" -- "$__devenv_async_pre_xdg")
      if test -n "$entry"; and not contains -- "$entry" $next_xdg
        set -a next_xdg "$entry"
      end
    end
  end
  set -gx XDG_DATA_DIRS (string join ":" -- $next_xdg)
end

function _devenv_async_record_original --argument-names key
  if contains -- "$key" $__devenv_async_saved_keys; or contains -- "$key" $__devenv_async_added_keys
    return
  end
  if set -q $key
    set -ga __devenv_async_saved_keys "$key"
    if test "$key" = MANPATH -o "$key" = CDPATH
      set -ga __devenv_async_saved_vals (string join ":" -- $$key)
    else
      set -ga __devenv_async_saved_vals "$$key"
    end
  else
    set -ga __devenv_async_added_keys "$key"
  end
end

function _devenv_async_set --argument-names key val
  _devenv_async_record_original "$key"
  _devenv_async_assign_var "$key" "$val"
end

function _devenv_async_unset --argument-names key
  _devenv_async_record_original "$key"
  set -e $key
end

function _devenv_async_finish_apply --argument-names gen
  set -g __devenv_async_gen $gen
  _devenv_async_export_state
end

function _devenv_async_current_badge
  if set -q _DEVENV_STATUS_BUILDING
    echo building
  else if set -q _DEVENV_STATUS_READY
    echo ready
  else if set -q _DEVENV_STATUS_FAILED
    echo failed
  else
    echo none
  end
end

function _devenv_async_set_badge --argument-names state
  set -l prev (_devenv_async_current_badge)
  test "$prev" = "$state"; and return 1

  set -e _DEVENV_STATUS_BUILDING _DEVENV_STATUS_READY _DEVENV_STATUS_FAILED
  switch "$state"
    case building
      set -gx _DEVENV_STATUS_BUILDING "[⟳ devenv]"
    case ready
      set -gx _DEVENV_STATUS_READY "[✓ devenv]"
    case failed
      set -gx _DEVENV_STATUS_FAILED "[✗ devenv]"
  end
  return 0
end

function _devenv_async_clear_progress
  if test "$__devenv_async_osc9_4" = 1 -a -n "$__devenv_async_tty"
    printf '\e]9;4;0\e\\' > "$__devenv_async_tty" 2>/dev/null; or true
  end
end

function _devenv_async_repaint
  if functions -q __async_prompt_fire
    __async_prompt_fire
  else
    commandline -f repaint >/dev/null 2>/dev/null
  end
end

function _devenv_async_init_tty
  if not set -q __devenv_async_tty
    set -l tty_path (command tty 2>/dev/null)
    if test $status -eq 0 -a -n "$tty_path" -a "$tty_path" != "not a tty"
      set -g __devenv_async_tty "$tty_path"
    else
      set -g __devenv_async_tty ""
    end
  end
  if test \( "$TERM_PROGRAM" = ghostty -o "$TERM" = xterm-ghostty \) -a -z "$TMUX" -a -n "$__devenv_async_tty"
    set -g __devenv_async_osc9_4 1
  else
    set -g __devenv_async_osc9_4 0
  end
end

function _devenv_async_sync_status
  set -q __devenv_async_runtime_dir; or return 1
  set -l status_file "$__devenv_async_runtime_dir/status.fish"
  test -f "$status_file"; or return 1

  set -e __devenv_async_daemon_status __devenv_async_daemon_gen
  source "$status_file"

  set -l changed 1
  if test -n "$__devenv_async_daemon_gen" -a "$__devenv_async_daemon_gen" != "$__devenv_async_gen"
    set -l apply_file "$__devenv_async_cache_dir/apply.fish"
    if test -f "$apply_file"
      source "$apply_file"
      set changed 0
    end
  end

  if test "$__devenv_async_daemon_status" != "$__devenv_async_seen_status" -o "$__devenv_async_daemon_gen" != "$__devenv_async_seen_gen"
    set -g __devenv_async_seen_status "$__devenv_async_daemon_status"
    set -g __devenv_async_seen_gen "$__devenv_async_daemon_gen"
    if _devenv_async_set_badge "$__devenv_async_daemon_status"
      set changed 0
    end
  end
  set -e __devenv_async_daemon_status __devenv_async_daemon_gen
  return $changed
end

function _devenv_async_check_pwd
  _devenv_async_init_tty
  if test "$__devenv_async_last_pwd" = "$PWD"
    _devenv_async_sync_status
    return $status
  end

  set -l before_root "$__devenv_async_root"
  set -l before_gen "$__devenv_async_gen"
  set -l before_badge (_devenv_async_current_badge)

  @DEVENV_ASYNC_BIN@ activate --pid $fish_pid --pwd "$PWD" --prev-root "$__devenv_async_root" --untrusted-pwd "$__devenv_async_untrusted" --tty "$__devenv_async_tty" --osc9-4 $__devenv_async_osc9_4 | source

  set -l after_badge (_devenv_async_current_badge)

  if test "$before_root" != "$__devenv_async_root" -o "$before_gen" != "$__devenv_async_gen" -o "$before_badge" != "$after_badge"
    return 0
  end
  return 1
end

function _devenv_async_on_usr2 --on-signal USR2
  if _devenv_async_sync_status
    _devenv_async_repaint
  end
end

function _devenv_async_on_pwd --on-variable PWD
  if _devenv_async_check_pwd
    _devenv_async_repaint
  end
end

function _devenv_async_on_prompt --on-event fish_prompt
  if _devenv_async_check_pwd
    _devenv_async_repaint
  end
end

function _devenv_async_on_preexec --on-event fish_preexec
  if set -q _DEVENV_STATUS_READY
    set -e _DEVENV_STATUS_READY
  end
  if set -q _DEVENV_STATUS_FAILED
    _devenv_async_clear_progress
  end
end

function _devenv_async_on_postexec --on-event fish_postexec
  if string match -qr '^(devenv\s+(allow|revoke)|.*\bdevenv\s+(allow|revoke)\b)' -- "$argv[1]"
    set -g __devenv_async_last_pwd ""
    set -g __devenv_async_untrusted ""
  end
end

function _devenv_async_on_exit --on-event fish_exit
  if set -q _DEVENV_STATUS_BUILDING; or set -q _DEVENV_STATUS_FAILED
    _devenv_async_clear_progress
  end
  if set -q __devenv_async_root; and test -n "$__devenv_async_root"
    @DEVENV_ASYNC_BIN@ unregister --pid $fish_pid --root "$__devenv_async_root" >/dev/null 2>&1
  end
end

function devenv-log --description "Show latest background devenv build log"
  @DEVENV_ASYNC_BIN@ log --pwd "$PWD"
end

function devenv-reload --description "Trigger immediate background devenv rebuild"
  @DEVENV_ASYNC_BIN@ reload --pwd "$PWD"
end

_devenv_async_hydrate_state
