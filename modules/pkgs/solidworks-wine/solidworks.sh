# shellcheck shell=bash
# WINUM_UNWRAPPED is injected by the Nix wrapper before this script

export WINEARCH="${WINEARCH:-win64}"
export WINEPREFIX="${SOLIDWORKS_PREFIX:-${XDG_DATA_HOME:-$HOME/.local/share}/solidworks/prefix}"
export SW_FLEXNET_DIR="${SW_FLEXNET_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/solidworks/flexnet}"
export SW_FLEXNET_PREFIX="${SW_FLEXNET_PREFIX:-${XDG_DATA_HOME:-$HOME/.local/share}/solidworks/flexnet-prefix}"
export SW_LICENSE_SERVER="${SW_LICENSE_SERVER:-}"
export SOLIDWORKS_YEAR="${SOLIDWORKS_YEAR:-2027}"
export SOLIDWORKS_ZINK="${SOLIDWORKS_ZINK:-1}"
export WINEDEBUG="${WINEDEBUG:--all}"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/solidworks"
REG_EXE='C:\windows\system32\reg.exe'

base_overrides="winemenubuilder.exe=d;concrt140=n,b;msvcp140=n,b;msvcp140_1=n,b;msvcp140_2=n,b;msvcp140_atomic_wait=n,b;msvcp140_codecvt_ids=n,b;vcruntime140=n,b;vcruntime140_1=n,b;vcomp140=n,b;mfc140u=n,b"
if [ -n "${WINEDLLOVERRIDES:-}" ]; then
  export WINEDLLOVERRIDES="${base_overrides};${WINEDLLOVERRIDES}"
else
  export WINEDLLOVERRIDES="${base_overrides}"
fi

# Method B: steer host GLX through Mesa Zink onto the discrete NVIDIA Vulkan ICD
export __NV_PRIME_RENDER_OFFLOAD="${__NV_PRIME_RENDER_OFFLOAD:-1}"
export __VK_LAYER_NV_optimus="${__VK_LAYER_NV_optimus:-NVIDIA_only}"
if [ "$SOLIDWORKS_ZINK" = "1" ]; then
  export __GLX_VENDOR_LIBRARY_NAME="${__GLX_VENDOR_LIBRARY_NAME:-mesa}"
  export MESA_LOADER_DRIVER_OVERRIDE="${MESA_LOADER_DRIVER_OVERRIDE:-zink}"
else
  export __GLX_VENDOR_LIBRARY_NAME="${__GLX_VENDOR_LIBRARY_NAME:-nvidia}"
fi

log() {
  printf '[solidworks] %s\n' "$*"
}

warn() {
  printf '[solidworks] warning: %s\n' "$*" >&2
}

die() {
  printf '[solidworks] error: %s\n' "$*" >&2
  exit 1
}

cleanup_items=()
mounted_loop_dev=""
we_mounted_loop=0

cleanup() {
  local item
  for item in "${cleanup_items[@]}"; do
    [ -n "$item" ] && rm -rf -- "$item"
  done
  if [ -n "$mounted_loop_dev" ]; then
    if [ "$we_mounted_loop" -eq 1 ]; then
      udisksctl unmount --no-user-interaction --block-device "$mounted_loop_dev" >/dev/null 2>&1 || true
    fi
    udisksctl loop-delete --no-user-interaction --block-device "$mounted_loop_dev" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

usage() {
  cat <<'EOF'
Usage:
  solidworks [run] [FILES...]
  solidworks init
  solidworks realview [--shader-workarounds HEX] [--quiet]
  solidworks flexnet [start|stop|status]
  solidworks install --media <ISO_OR_DIR> [options]
  solidworks wine <ARGS...>
  solidworks regedit | winecfg | shell | kill

Install options:
  --media PATH            Official SOLIDWORKS ISO file or extracted directory (required)
  --license-server ADDR   Remote FlexNet server (e.g. 25734@192.168.1.100)
  --reg PATH              Import .reg file or directory of .reg files (repeatable; use this or interactive UI for serials)
  --lang MODE             auto | zh-cn | en (default: auto)
  --dotnet48              Install Microsoft .NET 4.8 from the ISO instead of Wine-Mono
  --passive               Run main MSI with /qb instead of interactive /qf UI
  --addlocal FEATURES     Explicit MSI ADDLOCAL feature list
  --property NAME=VALUE   Extra MSI property (repeatable)
  --setup-exe             Launch setup.exe directly instead of the MSI chain

Environment:
  SOLIDWORKS_PREFIX       Wine prefix path (default: ~/.local/share/solidworks/prefix)
  SW_FLEXNET_DIR          Local FlexNet folder (default: ~/.local/share/solidworks/flexnet)
  SW_FLEXNET_PREFIX       Dedicated Wine prefix for lmgrd.exe (default: ~/.local/share/solidworks/flexnet-prefix)
  SW_LICENSE_SERVER       Remote FlexNet server address
  SOLIDWORKS_YEAR         Target release year for legacy registry keys (default: 2027)
  SOLIDWORKS_ZINK         1 for Mesa Zink OpenGL-on-Vulkan (default), 0 for native NVIDIA GLX
EOF
}

run_installer_step() {
  local label="$1"
  shift
  local status=0
  log "Running $label..."
  "$@" || status=$?
  # 102, 194, and 3010 denote already-installed or reboot-required success states in Windows installers
  case "$status" in
    0 | 102 | 194 | 3010)
      return 0
      ;;
    *)
      die "$label failed with exit status $status"
      ;;
  esac
}

ensure_state_dir() {
  mkdir -p "$STATE_DIR"
  chmod 700 "$STATE_DIR"
}

find_sw_exe() {
  local cache_file="$STATE_DIR/exe-path"
  local cached=""
  if [ -f "$cache_file" ]; then
    cached="$(<"$cache_file")"
    if [ -n "$cached" ] && [ -f "$cached" ] && [[ "$cached" == "$WINEPREFIX/drive_c/"* ]]; then
      printf '%s\n' "$cached"
      return 0
    fi
  fi
  if [ -d "$WINEPREFIX/drive_c" ]; then
    local found
    found="$(find "$WINEPREFIX/drive_c" -type f -iname 'SLDWORKS.exe' -print -quit 2>/dev/null || true)"
    if [ -n "$found" ]; then
      ensure_state_dir
      printf '%s\n' "$found" >"$cache_file"
      printf '%s\n' "$found"
    fi
  fi
}

query_reg_value() {
  local key="$1"
  local value_name="$2"
  winum "$REG_EXE" query "$key" /v "$value_name" 2>/dev/null \
    | awk -F'REG_(SZ|EXPAND_SZ|MULTI_SZ)[[:space:]]+' 'NF>1 {gsub(/\r/, "", $2); print $2}' \
    | tail -n1 || true
}

resolve_flexnet_dir() {
  if [ -f "$SW_FLEXNET_DIR/lmgrd.exe" ]; then
    printf '%s\n' "$SW_FLEXNET_DIR"
  elif [ -f "$WINEPREFIX/drive_c/SolidWorks_Flexnet_Server/lmgrd.exe" ]; then
    printf '%s\n' "$WINEPREFIX/drive_c/SolidWorks_Flexnet_Server"
  fi
}

set_license_address() {
  local address="$1"
  winum "$REG_EXE" add 'HKLM\SOFTWARE\FLEXlm License Manager' /v SW_D_LICENSE_FILE /t REG_SZ /d "$address" /f >/dev/null
  winum "$REG_EXE" add 'HKCU\SOFTWARE\FLEXlm License Manager' /v SW_D_LICENSE_FILE /t REG_SZ /d "$address" /f >/dev/null
  winum "$REG_EXE" add 'HKLM\System\CurrentControlSet\Control\Session Manager\Environment' /v SOLIDWORKS_LICENSE_FILE /t REG_SZ /d "$address" /f >/dev/null
  winum "$REG_EXE" add 'HKLM\System\CurrentControlSet\Control\Session Manager\Environment' /v SW_D_LICENSE_FILE /t REG_SZ /d "$address" /f >/dev/null
  export SOLIDWORKS_LICENSE_FILE="$address"
  export SW_D_LICENSE_FILE="$address"
}

is_port_25734_listening() {
  ss -tlnH '( sport = :25734 )' 2>/dev/null | grep -q .
}

configure_ui_fonts() {
  local fonts_key='HKLM\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
  local substitutes_key='HKLM\Software\Microsoft\Windows NT\CurrentVersion\FontSubstitutes'
  local system_link_key='HKLM\Software\Microsoft\Windows NT\CurrentVersion\FontLink\SystemLink'
  local uniscribe_fallback_key='HKCU\Software\Wine\Uniscribe\Fallback'
  local han_script_tag='696e6168'
  local noto_link='NotoSansCJK-Regular.ttc,Noto Sans CJK SC'
  local font_registry tahoma_links

  font_registry="$(winum "$REG_EXE" query "$fonts_key" /s 2>/dev/null || true)"
  if ! grep -Fq 'NotoSansCJK-Regular.ttc' <<<"$font_registry"; then
    warn "NotoSansCJK-Regular.ttc not registered in Wine; skipping CJK UI font fallback"
    return 0
  fi

  tahoma_links="$(query_reg_value "$system_link_key" Tahoma)"
  if [ -z "$tahoma_links" ]; then
    tahoma_links="$noto_link"
  else
    case "$tahoma_links" in
      "$noto_link" | "$noto_link\\0"*) ;;
      *) tahoma_links="$noto_link\\0$tahoma_links" ;;
    esac
  fi

  # Redirect only Windows logical UI aliases and keep explicit drawing fonts untouched
  winum "$REG_EXE" add "$substitutes_key" /v 'MS Shell Dlg' /t REG_SZ /d Tahoma /f >/dev/null
  winum "$REG_EXE" add "$substitutes_key" /v 'MS Shell Dlg 2' /t REG_SZ /d Tahoma /f >/dev/null
  winum "$REG_EXE" add "$system_link_key" /v Tahoma /t REG_MULTI_SZ /d "$tahoma_links" /f >/dev/null

  if ! winum "$REG_EXE" query "$uniscribe_fallback_key" /v "$han_script_tag" >/dev/null 2>&1; then
    winum "$REG_EXE" add "$uniscribe_fallback_key" /v "$han_script_tag" /t REG_SZ /d 'Noto Sans CJK SC' /f >/dev/null
  fi
}

cmd_init() {
  mkdir -p "$WINEPREFIX"
  if [ ! -s "$WINEPREFIX/system.reg" ]; then
    log "Initializing Wine prefix at $WINEPREFIX..."
    WINEDLLOVERRIDES="mscoree,mshtml=" winum wineboot -u
    winum wineserver -w
  fi

  # Provide 8.3 short paths so MSI properties do not get quoted around spaces
  if [ -d "$WINEPREFIX/drive_c/Program Files" ]; then
    ln -sfn "Program Files" "$WINEPREFIX/drive_c/PROGRA~1"
  fi
  if [ -d "$WINEPREFIX/drive_c/Program Files (x86)" ]; then
    ln -sfn "Program Files (x86)" "$WINEPREFIX/drive_c/PROGRA~2"
  fi

  local mono_root="$WINEPREFIX/drive_c/windows/mono/mono-2.0"
  local netfx_mscorlib="$WINEPREFIX/drive_c/windows/Microsoft.NET/Framework64/v4.0.30319/mscorlib.dll"
  if [ ! -d "$mono_root" ] && [ ! -s "$netfx_mscorlib" ]; then
    local mono_msi
    mono_msi="$(find "$WINUM_UNWRAPPED/share/wine/mono" -maxdepth 1 -type f -name 'wine-mono-*.msi' -print -quit 2>/dev/null || true)"
    if [ -n "$mono_msi" ]; then
      log "Installing bundled Wine-Mono runtime..."
      WINEDLLOVERRIDES="mshtml=" winum msiexec /i "$mono_msi" /quiet /norestart
      winum wineserver -w
    fi
  fi

  # Force XWayland (winex11) under Niri because winewayland breaks SW child dialogs and GLX contexts
  winum "$REG_EXE" add 'HKCU\Software\Wine' /v Version /t REG_SZ /d win10 /f >/dev/null
  winum "$REG_EXE" add 'HKCU\Software\Wine\Drivers' /v Graphics /t REG_SZ /d x11 /f >/dev/null
  configure_ui_fonts
  log "Prefix ready: $WINEPREFIX"
}

sanitize_reg_key_segment() {
  local raw="$1"
  raw="${raw//$'\r'/}"
  raw="${raw//$'\n'/}"
  raw="${raw//\\/}"
  raw="${raw//]/}"
  printf '%s' "$raw"
}

cmd_realview() {
  local shader_mask="00032408"
  local quiet=0

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --shader-workarounds)
        [ "$#" -ge 2 ] || die "--shader-workarounds requires a hex value"
        shader_mask="${2#0x}"
        shader_mask="${shader_mask#0X}"
        [[ "$shader_mask" =~ ^[0-9a-fA-F]{1,8}$ ]] || die "invalid hex dword: $2"
        printf -v shader_mask '%08x' "0x$shader_mask"
        shift 2
        ;;
      --quiet)
        quiet=1
        shift
        ;;
      *)
        die "unknown realview option: $1"
        ;;
    esac
  done

  local reg_vendor reg_renderer glx_out glx_vendor glx_renderer
  reg_vendor="$(sanitize_reg_key_segment "$(query_reg_value 'HKCU\Software\SolidWorks\AllowList\Current' Vendor)")"
  reg_renderer="$(sanitize_reg_key_segment "$(query_reg_value 'HKCU\Software\SolidWorks\AllowList\Current' Renderer)")"

  glx_vendor=""
  glx_renderer=""
  if [ -n "${DISPLAY:-}" ]; then
    glx_out="$(winum glxinfo -B 2>/dev/null || true)"
    glx_renderer="$(sanitize_reg_key_segment "$(awk -F': ' '/OpenGL renderer string/ {sub(/^[^:]+: /, ""); print; exit}' <<<"$glx_out")")"
    glx_vendor="$(sanitize_reg_key_segment "$(awk -F': ' '/OpenGL vendor string/ {sub(/^[^:]+: /, ""); print; exit}' <<<"$glx_out")")"
  fi

  local -a renderers=()
  if [ -n "$reg_renderer" ]; then
    renderers+=("$reg_renderer")
  fi
  if [ -n "$glx_renderer" ] && [ "$glx_renderer" != "$reg_renderer" ]; then
    renderers+=("$glx_renderer")
  fi

  if [ "${#renderers[@]}" -eq 0 ]; then
    if [ "$quiet" -eq 1 ]; then
      return 0
    fi
    die "could not detect OpenGL renderer; start SOLIDWORKS once or run with DISPLAY set"
  fi

  local reg_file
  reg_file="$(mktemp --suffix=.reg)"
  cleanup_items+=("$reg_file")

  {
    printf 'Windows Registry Editor Version 5.00\n\n'
    printf '[HKEY_CURRENT_USER\\Software\\SolidWorks\\AllowList\\Current]\n'
    printf '"Workarounds"=dword:04000000\n\n'

    local renderer vendor
    for renderer in "${renderers[@]}"; do
      printf '[HKEY_CURRENT_USER\\Software\\SolidWorks\\AllowList\\Gl2Shaders\\NV40\\%s]\n' "$renderer"
      printf '"Workarounds"=dword:%s\n\n' "$shader_mask"

      printf '[HKEY_CURRENT_USER\\Software\\SolidWorks\\AllowList\\Gl2Shaders\\Other\\%s]\n' "$renderer"
      printf '"Workarounds"=dword:%s\n\n' "$shader_mask"

      printf '[HKEY_CURRENT_USER\\Software\\SolidWorks\\AllowList\\Mesa\\%s]\n' "$renderer"
      printf '"Workarounds"=dword:04000000\n\n'

      printf '[HKEY_CURRENT_USER\\Software\\SolidWorks\\AllowList\\NVIDIA Corporation\\%s]\n' "$renderer"
      printf '"Workarounds"=dword:04000000\n\n'

      for vendor in "$reg_vendor" "$glx_vendor"; do
        if [ -n "$vendor" ] && [ "$vendor" != "Mesa" ] && [ "$vendor" != "NVIDIA Corporation" ]; then
          printf '[HKEY_CURRENT_USER\\Software\\SolidWorks\\AllowList\\%s\\%s]\n' "$vendor" "$renderer"
          printf '"Workarounds"=dword:04000000\n\n'
        fi
      done
    done

    printf '[HKEY_CURRENT_USER\\Software\\SolidWorks\\SOLIDWORKS %s\\Performance\\Graphics\\Hardware\\Current]\n' "$SOLIDWORKS_YEAR"
    printf '"Workarounds"=dword:04000000\n\n'

    printf '[HKEY_CURRENT_USER\\Software\\SolidWorks\\SOLIDWORKS %s\\Performance]\n' "$SOLIDWORKS_YEAR"
    printf '"Software OpenGL"=dword:00000000\n'
  } >"$reg_file"

  winum regedit /S "$reg_file"
  rm -f -- "$reg_file"
  ensure_state_dir
  printf '%s|%s|%s|%s\n' "$WINEPREFIX" "$SOLIDWORKS_YEAR" "$SOLIDWORKS_ZINK" "$glx_renderer" >"$STATE_DIR/realview-stamp"
  if [ "$quiet" -eq 0 ]; then
    log "Applied RealView and hardware acceleration allowlist for: ${renderers[*]}"
  fi
}

refresh_realview_if_changed() {
  local stamp_file="$STATE_DIR/realview-stamp"
  local glx_renderer=""
  if [ -n "${DISPLAY:-}" ]; then
    glx_renderer="$(sanitize_reg_key_segment "$(winum glxinfo -B 2>/dev/null | awk -F': ' '/OpenGL renderer string/ {sub(/^[^:]+: /, ""); print; exit}' || true)")"
  fi
  local desired="${WINEPREFIX}|${SOLIDWORKS_YEAR}|${SOLIDWORKS_ZINK}|${glx_renderer}"
  if [ -f "$stamp_file" ] && [ "$(<"$stamp_file")" = "$desired" ]; then
    return 0
  fi
  cmd_realview --quiet
}

cmd_flexnet() {
  local action="${1:-status}"
  local if_present=0
  if [ "$#" -ge 2 ] && [ "$2" = "--if-present" ]; then
    if_present=1
  fi

  local flex_dir
  flex_dir="$(resolve_flexnet_dir || true)"
  local log_file="$STATE_DIR/flexnet.log"

  case "$action" in
    start)
      if [ -n "$SW_LICENSE_SERVER" ]; then
        set_license_address "$SW_LICENSE_SERVER"
        log "Configured remote FlexNet server: $SW_LICENSE_SERVER"
        return 0
      fi

      if [ -z "$flex_dir" ]; then
        if [ "$if_present" -eq 1 ]; then
          return 0
        fi
        die "no SW_LICENSE_SERVER set and no lmgrd.exe found in $SW_FLEXNET_DIR or $WINEPREFIX/drive_c/SolidWorks_Flexnet_Server"
      fi

      local lic_file
      lic_file="$(find "$flex_dir" -maxdepth 1 -type f -name '*.lic' -print -quit)"
      [ -n "$lic_file" ] || die "found lmgrd.exe in $flex_dir but no .lic file"

      set_license_address "25734@127.0.0.1"
      if is_port_25734_listening; then
        log "Local FlexNet server already listening on port 25734"
        return 0
      fi

      # Keep lmgrd.exe in its own Wine prefix so wineserver -w/-k on the app prefix never stalls or kills it
      mkdir -p "$SW_FLEXNET_PREFIX"
      if [ ! -s "$SW_FLEXNET_PREFIX/system.reg" ]; then
        log "Initializing dedicated FlexNet Wine prefix at $SW_FLEXNET_PREFIX..."
        WINEPREFIX="$SW_FLEXNET_PREFIX" WINEDLLOVERRIDES="mscoree,mshtml=" winum wineboot -u
        WINEPREFIX="$SW_FLEXNET_PREFIX" winum wineserver -w
      fi

      ensure_state_dir
      local lic_win log_win
      lic_win="$(WINEPREFIX="$SW_FLEXNET_PREFIX" winum winepath -w "$lic_file")"
      log_win="$(WINEPREFIX="$SW_FLEXNET_PREFIX" winum winepath -w "$log_file")"

      log "Starting local FlexNet daemon from $flex_dir..."
      (
        cd "$flex_dir"
        nohup env WINEPREFIX="$SW_FLEXNET_PREFIX" winum "$flex_dir/lmgrd.exe" -c "$lic_win" -l "$log_win" >/dev/null 2>&1 &
      )

      local _
      for _ in $(seq 1 25); do
        if is_port_25734_listening; then
          log "Local FlexNet server ready at 25734@127.0.0.1"
          return 0
        fi
        sleep 1
      done
      die "local FlexNet server did not listen on port 25734 within 25s; check $log_file"
      ;;
    stop)
      if [ -s "$SW_FLEXNET_PREFIX/system.reg" ]; then
        WINEPREFIX="$SW_FLEXNET_PREFIX" winum wineserver -k >/dev/null 2>&1 || true
      fi
      log "Stopped local FlexNet prefix at $SW_FLEXNET_PREFIX"
      ;;
    status)
      local reg_server
      reg_server="$(query_reg_value 'HKLM\SOFTWARE\FLEXlm License Manager' SW_D_LICENSE_FILE)"
      printf 'SW_D_LICENSE_FILE: %s\n' "${reg_server:-<unset>}"
      printf 'Local FlexNet dir: %s\n' "${flex_dir:-<none>}"
      printf 'FlexNet prefix:    %s\n' "$SW_FLEXNET_PREFIX"
      if is_port_25734_listening; then
        printf 'Port 25734: listening\n'
      else
        printf 'Port 25734: not listening\n'
      fi
      if [ -f "$log_file" ]; then
        printf '\nLast 20 lines of %s:\n' "$log_file"
        tail -n 20 "$log_file"
      fi
      ;;
    *)
      die "usage: solidworks flexnet [start|stop|status]"
      ;;
  esac
}

MOUNTED_MEDIA_ROOT=""

mount_iso_if_needed() {
  local input="$1"
  if [ -d "$input" ]; then
    MOUNTED_MEDIA_ROOT="$input"
    return 0
  fi
  [ -f "$input" ] || die "media path does not exist: $input"

  local loop_out loop_dev mount_point
  loop_out="$(udisksctl loop-setup --read-only --no-user-interaction --file "$input")"
  loop_dev="$(sed -nE 's/.*as (\/dev\/loop[0-9]+)\.?$/\1/p' <<<"$loop_out" | head -n1)"
  [ -n "$loop_dev" ] || die "failed to parse loop device from: $loop_out"
  mounted_loop_dev="$loop_dev"

  # Allow desktop automounter races to settle by checking /proc/mounts before and after mounting
  mount_point="$(awk -v dev="$loop_dev" '$1 == dev {gsub(/\\040/, " ", $2); print $2; exit}' /proc/mounts)"
  if [ -z "$mount_point" ]; then
    if udisksctl mount --no-user-interaction --block-device "$loop_dev" >/dev/null 2>&1; then
      we_mounted_loop=1
    fi
    mount_point="$(awk -v dev="$loop_dev" '$1 == dev {gsub(/\\040/, " ", $2); print $2; exit}' /proc/mounts)"
  fi
  [ -n "$mount_point" ] || die "could not mount ISO loop device $loop_dev"
  MOUNTED_MEDIA_ROOT="$mount_point"
}

extract_wpf_themes() {
  local dotnet_exe="$1"
  local dest_dir="$2"
  local log_file="$3"
  [ -s "$dotnet_exe" ] || return 0

  local temp_dir
  temp_dir="$(mktemp -d)"
  cleanup_items+=("$temp_dir")

  if ! 7z e -y -o"$temp_dir" "$dotnet_exe" netfx_Full.mzz >>"$log_file" 2>&1; then
    warn "could not extract netfx_Full.mzz from $dotnet_exe; skipping WPF themes"
    return 0
  fi
  if [ ! -s "$temp_dir/netfx_Full.mzz" ]; then
    return 0
  fi
  if ! 7z e -y -o"$temp_dir" "$temp_dir/netfx_Full.mzz" \
    PresentationFramework.Luna_amd64.dll \
    PresentationFramework.Aero_amd64.dll \
    PresentationFramework.Classic_amd64.dll \
    PresentationFramework.Royale_amd64.dll \
    PresentationFramework.AeroLite.dll_amd64 \
    >>"$log_file" 2>&1; then
    warn "could not extract WPF theme DLLs from netfx_Full.mzz"
    return 0
  fi

  mkdir -p "$dest_dir"
  local theme source_name
  while IFS='|' read -r theme source_name; do
    if [ -s "$temp_dir/$source_name" ]; then
      cp -f "$temp_dir/$source_name" "$dest_dir/PresentationFramework.${theme}.dll"
    fi
  done <<'EOF'
Luna|PresentationFramework.Luna_amd64.dll
Aero|PresentationFramework.Aero_amd64.dll
Classic|PresentationFramework.Classic_amd64.dll
Royale|PresentationFramework.Royale_amd64.dll
AeroLite|PresentationFramework.AeroLite.dll_amd64
EOF
  rm -rf -- "$temp_dir"
}

cmd_install() {
  local media_input=""
  local license_server=""
  local lang="auto"
  local use_dotnet48=0
  local passive=0
  local use_setup_exe=0
  local addlocal=""
  local -a reg_paths=()
  local -a msi_properties=()

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --media)
        [ "$#" -ge 2 ] || die "--media requires a path"
        media_input="$2"
        shift 2
        ;;
      --license-server)
        [ "$#" -ge 2 ] || die "--license-server requires a server address"
        license_server="$2"
        shift 2
        ;;
      --reg)
        [ "$#" -ge 2 ] || die "--reg requires a file or directory path"
        reg_paths+=("$2")
        shift 2
        ;;
      --lang)
        [ "$#" -ge 2 ] || die "--lang requires auto, zh-cn, or en"
        case "$2" in
          auto | zh-cn | en) lang="$2" ;;
          *) die "invalid --lang value: $2" ;;
        esac
        shift 2
        ;;
      --dotnet48)
        use_dotnet48=1
        shift
        ;;
      --passive)
        passive=1
        shift
        ;;
      --addlocal)
        [ "$#" -ge 2 ] || die "--addlocal requires a feature list"
        addlocal="$2"
        shift 2
        ;;
      --property)
        [ "$#" -ge 2 ] || die "--property requires NAME=VALUE"
        [[ "$2" == *=* ]] || die "invalid --property value (expected NAME=VALUE): $2"
        msi_properties+=("$2")
        shift 2
        ;;
      --setup-exe)
        use_setup_exe=1
        shift
        ;;
      *)
        die "unknown install option: $1"
        ;;
    esac
  done

  [ -n "$media_input" ] || die "--media is required"
  if [ -n "$license_server" ]; then
    export SW_LICENSE_SERVER="$license_server"
  fi

  # Run directly (not via command substitution) so loop cleanup state stays in this shell
  mount_iso_if_needed "$media_input"
  local media_root="$MOUNTED_MEDIA_ROOT"
  log "Using installation media at $media_root"

  cmd_init

  local log_dir="${XDG_STATE_HOME:-$HOME/.local/state}/solidworks/install"
  umask 077
  mkdir -p "$log_dir"
  chmod 700 "$log_dir"

  if [ "$use_setup_exe" -eq 1 ]; then
    local setup_exe
    setup_exe="$(find "$media_root" -maxdepth 3 -type f -iname 'setup.exe' -print -quit)"
    [ -n "$setup_exe" ] || die "setup.exe not found under $media_root"
    log "Launching $setup_exe..."
    winum "$setup_exe"
    return 0
  fi

  local main_msi iso_root
  main_msi="$(find "$media_root" -type f -ipath '*/swwi/*/solidworks.msi' -print -quit)"
  [ -n "$main_msi" ] || die "could not locate solidworks.msi under $media_root"
  iso_root="$(dirname "$(dirname "$(dirname "$main_msi")")")"

  local dotnet_exe
  dotnet_exe="$(find "$iso_root/PreReqs" -type f -iname 'ndp48*.exe' -print -quit 2>/dev/null || true)"
  if [ "$use_dotnet48" -eq 1 ]; then
    [ -n "$dotnet_exe" ] || die "--dotnet48 requested but ndp48*.exe was not found under $iso_root/PreReqs"
    if [ -d "$WINEPREFIX/drive_c/windows/mono/mono-2.0" ]; then
      local mono_guid
      mono_guid="$(winum "$REG_EXE" query 'HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall' /s /f 'Wine Mono Runtime' 2>/dev/null \
        | sed -nE 's/.*\\(\{[0-9A-Fa-f-]+\}).*/\1/p' | head -n1 || true)"
      if [ -n "$mono_guid" ]; then
        run_installer_step "Wine-Mono removal" winum msiexec /x "$mono_guid" /qn /norestart
        winum wineserver -w
      fi
    fi
    run_installer_step "Microsoft .NET Framework 4.8" winum "$dotnet_exe" /q /norestart
    winum wineserver -w
  fi

  local system_wpf="$WINEPREFIX/drive_c/windows/Microsoft.NET/Framework64/v4.0.30319/WPF"
  if [ -n "$dotnet_exe" ]; then
    extract_wpf_themes "$dotnet_exe" "$system_wpf" "$log_dir/wpf-themes.log"
  fi

  local vc_x64 vc_x86
  vc_x64="$(find "$iso_root/PreReqs" -type f -iname 'VC_redist.x64.exe' 2>/dev/null | LC_ALL=C sort -r | head -n1 || true)"
  vc_x86="$(find "$iso_root/PreReqs" -type f -iname 'VC_redist.x86.exe' 2>/dev/null | LC_ALL=C sort -r | head -n1 || true)"
  if [ -n "$vc_x64" ]; then
    run_installer_step "VC++ x64 redistributable" winum "$vc_x64" /install /quiet /norestart
  fi
  if [ -n "$vc_x86" ]; then
    run_installer_step "VC++ x86 redistributable" winum "$vc_x86" /install /quiet /norestart
  fi

  local vba_msi
  for vba_msi in vba71.msi vba71_1033.msi vba71_2052.msi; do
    if [ -f "$iso_root/PreReqs/VBA/$vba_msi" ]; then
      run_installer_step "VBA ($vba_msi)" winum msiexec /i "$iso_root/PreReqs/VBA/$vba_msi" /qn /norestart
      winum wineserver -w
    fi
  done

  local pkg_msi
  if [ -d "$iso_root/cef" ]; then
    while IFS= read -r -d '' pkg_msi; do
      run_installer_step "CEF ($(basename "$pkg_msi"))" winum msiexec /i "$pkg_msi" /qn /norestart DISABLEROLLBACK=1
      winum wineserver -w
    done < <(find "$iso_root/cef" -maxdepth 1 -type f -iname '*.msi' -print0 | sort -z)
  fi

  if [ -d "$iso_root/swloginmgr" ]; then
    while IFS= read -r -d '' pkg_msi; do
      run_installer_step "Login Manager ($(basename "$pkg_msi"))" winum msiexec /i "$pkg_msi" /qn /norestart DISABLEROLLBACK=1
      winum wineserver -w
    done < <(find "$iso_root/swloginmgr" -maxdepth 1 -type f -iname '*.msi' -print0 | sort -z)
  fi

  local reg_input reg_file
  for reg_input in "${reg_paths[@]}"; do
    if [ -f "$reg_input" ]; then
      log "Importing registry file: $reg_input"
      winum regedit /S "$reg_input"
    elif [ -d "$reg_input" ]; then
      while IFS= read -r -d '' reg_file; do
        log "Importing registry file: $reg_file"
        winum regedit /S "$reg_file"
      done < <(find "$reg_input" -maxdepth 1 -type f -iname '*.reg' -print0 | sort -z)
    else
      die "--reg path does not exist: $reg_input"
    fi
  done

  cmd_flexnet start --if-present

  local active_server="$SW_LICENSE_SERVER"
  if [ -z "$active_server" ] && is_port_25734_listening; then
    active_server="25734@127.0.0.1"
  fi

  local ui_flag="/qf"
  if [ "$passive" -eq 1 ]; then
    ui_flag="/qb"
  fi

  local msi_log_win
  msi_log_win="$(winum winepath -w "$log_dir/solidworks-msi.log")"

  local -a msi_args=(
    msiexec /i "$main_msi" "$ui_flag" /norestart
    DISABLEROLLBACK=1
    INSTALLLEVEL=100
    OFFICEOPTION=3
    ENABLEPERFORMANCE=0
    'TOOLBOXFOLDER=C:\SWData'
    /l*v "$msi_log_win"
  )
  if [ -n "$active_server" ]; then
    msi_args+=("SERVERLIST=${active_server// /}")
  fi
  if [ -n "$addlocal" ]; then
    msi_args+=("ADDLOCAL=$addlocal")
  elif [ "$passive" -eq 1 ]; then
    msi_args+=("ADDLOCAL=SolidWorks,ProgramFiles,i386_ProgramFiles,i386_ThirdPtyFiles,i386_DCubeFiles,i386_SWFiles,i386_VistaFiles,FeatureWorks,Motion,Simulation,FlowSimulation,PhotoView,TolAnalyst,Routing,Toolbox")
  fi
  msi_args+=("${msi_properties[@]}")

  run_installer_step "SOLIDWORKS MSI" winum "${msi_args[@]}"
  if ! timeout --foreground 30 winum wineserver -w; then
    warn "stopping leftover background Wine helpers after MSI install"
    winum wineserver -k || true
    timeout --foreground 30 winum wineserver -w || true
  fi

  if [ "$lang" = "zh-cn" ] || [ "$lang" = "auto" ]; then
    local zh_msi
    zh_msi="$(find "$iso_root/swwi/lang/chinese-simplified" -maxdepth 1 -type f -iname '*.msi' -print -quit 2>/dev/null || true)"
    if [ -n "$zh_msi" ]; then
      run_installer_step "Simplified Chinese language pack" winum msiexec /i "$zh_msi" /qb /norestart DISABLEROLLBACK=1
      winum wineserver -w
    elif [ "$lang" = "zh-cn" ]; then
      die "--lang zh-cn requested but no MSI found under $iso_root/swwi/lang/chinese-simplified"
    fi
  fi

  rm -f -- "$STATE_DIR/exe-path" "$STATE_DIR/realview-stamp"
  local sw_exe sw_dir
  sw_exe="$(find_sw_exe)"
  [ -n "$sw_exe" ] || die "installation finished but SLDWORKS.exe was not found; check $log_dir/solidworks-msi.log"
  sw_dir="$(dirname "$sw_exe")"

  if [ -d "$system_wpf" ]; then
    local theme_dll
    for theme_dll in PresentationFramework.Luna.dll PresentationFramework.Aero.dll PresentationFramework.Classic.dll PresentationFramework.Royale.dll PresentationFramework.AeroLite.dll; do
      if [ -s "$system_wpf/$theme_dll" ]; then
        cp -f "$system_wpf/$theme_dll" "$sw_dir/$theme_dll"
      fi
    done
  fi

  # Resource Monitor spawns focus-stealing popups under Wine
  if [ -f "$sw_dir/sldProcMon.exe" ]; then
    mv -f "$sw_dir/sldProcMon.exe" "$sw_dir/sldProcMon.exe.disable"
    log "Disabled sldProcMon.exe"
  fi

  configure_ui_fonts
  cmd_realview --quiet
  log "SOLIDWORKS installed at $sw_exe (logs: $log_dir)"
}

cmd_run() {
  local sw_exe
  sw_exe="$(find_sw_exe)"
  [ -n "$sw_exe" ] || die "SOLIDWORKS is not installed in $WINEPREFIX; run 'solidworks install --media <ISO_OR_DIR>'"

  cmd_flexnet start --if-present
  refresh_realview_if_changed

  local -a win_files=()
  if [ "$#" -gt 0 ]; then
    mapfile -d '' -t win_files < <(winum winepath -w -0 "$@")
  fi

  exec winum "$sw_exe" "${win_files[@]}"
}

case "${1:-}" in
  "")
    cmd_run
    ;;
  init)
    shift
    cmd_init "$@"
    ;;
  realview)
    shift
    cmd_realview "$@"
    ;;
  flexnet)
    shift
    cmd_flexnet "$@"
    ;;
  install)
    shift
    cmd_install "$@"
    ;;
  run)
    shift
    cmd_run "$@"
    ;;
  wine)
    shift
    exec winum "$@"
    ;;
  regedit)
    shift
    exec winum regedit "$@"
    ;;
  winecfg)
    shift
    exec winum winecfg "$@"
    ;;
  shell)
    shift
    exec "${SHELL:-bash}" "$@"
    ;;
  kill)
    shift
    exec winum wineserver -k "$@"
    ;;
  help | -h | --help)
    usage
    ;;
  -*)
    usage >&2
    exit 2
    ;;
  *)
    if [ -e "$1" ]; then
      cmd_run "$@"
    else
      case "${1,,}" in
        *.sldprt | *.sldasm | *.slddrw | *.step | *.stp | *.iges | *.igs | *.stl)
          cmd_run "$@"
          ;;
        *)
          printf '[solidworks] error: unknown command: %s\n\n' "$1" >&2
          usage >&2
          exit 2
          ;;
      esac
    fi
    ;;
esac
