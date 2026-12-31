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
case ";${WINEDLLOVERRIDES:-};" in
  *";${base_overrides};"*) ;;
  ";;") export WINEDLLOVERRIDES="${base_overrides}" ;;
  *) export WINEDLLOVERRIDES="${base_overrides};${WINEDLLOVERRIDES}" ;;
esac

# Method B: steer host GLX through Mesa Zink onto the discrete NVIDIA Vulkan ICD
export __NV_PRIME_RENDER_OFFLOAD="${__NV_PRIME_RENDER_OFFLOAD:-1}"
export __VK_LAYER_NV_optimus="${__VK_LAYER_NV_optimus:-NVIDIA_only}"
if [ "$SOLIDWORKS_ZINK" = "1" ]; then
  export __GLX_VENDOR_LIBRARY_NAME="${__GLX_VENDOR_LIBRARY_NAME:-mesa}"
  export MESA_LOADER_DRIVER_OVERRIDE="${MESA_LOADER_DRIVER_OVERRIDE:-zink}"
  # Force NVIDIA ICD because VkLayer_MESA_device_select may still pick an iGPU inside the FHS namespace
  if [ -z "${VK_DRIVER_FILES:-}" ] && [ -z "${VK_ICD_FILENAMES:-}" ] && [ -f /run/opengl-driver/share/vulkan/icd.d/nvidia_icd.json ]; then
    export VK_DRIVER_FILES="/run/opengl-driver/share/vulkan/icd.d/nvidia_icd.json"
  fi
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
aedebug_suppressed=0

restore_aedebug() {
  if [ "$aedebug_suppressed" -eq 1 ]; then
    winum "$REG_EXE" add 'HKLM\Software\Microsoft\Windows NT\CurrentVersion\AeDebug' /v Auto /t REG_SZ /d 0 /f >/dev/null 2>&1 || true
    winum "$REG_EXE" add 'HKLM\Software\Microsoft\Windows NT\CurrentVersion\AeDebug' /v Debugger /t REG_SZ /d 'winedbg --auto %ld %ld' /f >/dev/null 2>&1 || true
    aedebug_suppressed=0
  fi
}

cleanup() {
  restore_aedebug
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
  solidworks flexnet [start|stop|status|serve]
  solidworks install --media <ISO_OR_DIR> [options]
  solidworks wine <ARGS...>
  solidworks regedit | winecfg | shell | kill

Install options:
  --media PATH            Official SOLIDWORKS ISO file or extracted directory (required)
  --license-server ADDR   Remote FlexNet server (e.g. 25734@192.168.1.100)
  --reg PATH              Import .reg file or directory of .reg files (repeatable; use this or interactive UI for serials)
  --lang MODE             auto | zh-cn | en (default: auto)
  --dotnet48              Install Microsoft .NET 4.8 from the ISO instead of Wine-Mono
  --passive               Run main MSI and suite MSIs with /qn instead of interactive UI
  --addlocal FEATURES     Explicit MSI ADDLOCAL feature list
  --property NAME=VALUE   Extra MSI property (repeatable)
  --core-only             Install only core SOLIDWORKS Design, Toolbox, and language pack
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
  local standard_exe="$WINEPREFIX/drive_c/Program Files/SOLIDWORKS Corp/SOLIDWORKS/SLDWORKS.exe"
  if [ -f "$standard_exe" ]; then
    ensure_state_dir
    printf '%s\n' "$standard_exe" >"$cache_file"
    printf '%s\n' "$standard_exe"
    return 0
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

assert_no_running_sw() {
  if grep -azEiq '(^|[/\\])sldworks\.exe$' /proc/[0-9]*/cmdline 2>/dev/null; then
    die "SOLIDWORKS is currently running; close it before running install"
  fi
}

settle_wine_prefix() {
  # Resident SOLIDWORKS/FlexNet/Visualize services block unbounded wineserver -w
  if ! timeout --foreground 25 winum wineserver -w >/dev/null 2>&1; then
    winum wineserver -k >/dev/null 2>&1 || true
    timeout --foreground 15 winum wineserver -w >/dev/null 2>&1 || true
  fi
}

clean_spatial_temp_zips() {
  local -a temp_dirs=()
  local temp_dir leftover_zip
  for temp_dir in "$WINEPREFIX/drive_c/users"/*/AppData/Local/Temp; do
    [ -d "$temp_dir" ] && temp_dirs+=("$temp_dir")
  done
  [ "${#temp_dirs[@]}" -gt 0 ] || return 0
  while IFS= read -r -d '' leftover_zip; do
    chmod -f u+w "$leftover_zip" 2>/dev/null || true
    rm -f -- "$leftover_zip"
  done < <(find "${temp_dirs[@]}" -maxdepth 1 -type f -regextype posix-extended -regex '.*/spatialiop_[0-9A-Za-z_-]+\.zip(\.tmp)?$' -print0 2>/dev/null)
}

is_product_registered() {
  local display_name="$1"
  [ -s "$WINEPREFIX/system.reg" ] && grep -Fq "\"DisplayName\"=\"${display_name}\"" "$WINEPREFIX/system.reg"
}

resolve_installed_sw_product_code() {
  [ -s "$WINEPREFIX/system.reg" ] || return 0
  awk '
    /^\[Software\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Uninstall\\\\\{[0-9A-Fa-f-]+\}\]/ {
      match($0, /\{[0-9A-Fa-f-]+\}/)
      guid = substr($0, RSTART, RLENGTH)
      next
    }
    /^\[/ { guid = "" }
    guid != "" && /^"DisplayName"="SOLIDWORKS 20[0-9][0-9] SP/ {
      print guid
      exit
    }
  ' "$WINEPREFIX/system.reg"
}

run_msi_wsh() {
  # Launch msiexec via GUI-subsystem wscript //B so properties with spaces are not double-quoted by Wine argv and no conhost window opens
  local js_file js_win line='C:\windows\system32\msiexec.exe' arg name val
  for arg in "$@"; do
    case "$arg" in
      *\"* | *$'\r'* | *$'\n'*)
        die "invalid quote or newline in MSI argument: $arg"
        ;;
    esac
    if [[ "$arg" == *=* ]]; then
      name="${arg%%=*}"
      val="${arg#*=}"
      if [[ "$val" =~ [[:space:]\&\|\<\>\^\(\)] ]]; then
        line+=" ${name}=\"${val}\""
      else
        line+=" ${name}=${val}"
      fi
    elif [[ "$arg" =~ [[:space:]\&\|\<\>\^\(\)] ]] || [[ "$arg" == [A-Za-z]:\\* ]]; then
      line+=" \"${arg}\""
    else
      line+=" ${arg}"
    fi
  done

  local js_cmd="${line//\\/\\\\}"
  js_cmd="${js_cmd//\"/\\\"}"

  js_file="$(mktemp --suffix=.js)"
  cleanup_items+=("$js_file")
  printf 'var sh = new ActiveXObject("WScript.Shell");\r\nWScript.Quit(sh.Run("%s", 0, true));\r\n' "$js_cmd" >"$js_file"
  js_win="$(winum winepath -w "$js_file")"
  local status=0
  winum 'C:\windows\system32\wscript.exe' //B //NoLogo //E:JScript "$js_win" || status=$?
  rm -f -- "$js_file"
  return "$status"
}

run_msi_step() {
  local label="$1"
  local log_file="$2"
  local spatial_zip="$3"
  local spatial_dest="$4"
  shift 4

  local msi_status=0
  log "Running $label..."
  run_msi_wsh "$@" || msi_status=$?
  case "$msi_status" in
    0 | 102 | 194 | 3010) ;;
    # Wine lacks zipfldr.dll SHBindToObject, and PDM's post-commit ISXmlFinalize cleanup fails after InstallFinalize
    67)
      if grep -Fq 'WIDll_InstallSpatialIOP|Unzip failed' "$log_file" 2>/dev/null; then
        log "$label finished core install; extracting Spatial InterOp translators natively"
      elif grep -Fq 'InstallFinalize. Return value 1.' "$log_file" 2>/dev/null &&
        grep -Fq 'ISXmlFinalize. Return value 0.' "$log_file" 2>/dev/null; then
        log "$label completed InstallFinalize"
      else
        die "$label failed with exit status $msi_status (log: $log_file)"
      fi
      ;;
    91)
      if grep -Fq 'PublishProduct. Return value 1.' "$log_file" 2>/dev/null &&
        grep -Fq 'Register_SWMarketplaceAddin. Return value 0.' "$log_file" 2>/dev/null; then
        log "$label published product; registering SWMarketplaceAddin.dll directly"
        winum 'C:\windows\system32\regsvr32.exe' /s 'C:\Program Files\Common Files\SOLIDWORKS Shared\3DEXPERIENCE Marketplace\SWMarketplaceAddin.dll'
      else
        die "$label failed with exit status $msi_status (log: $log_file)"
      fi
      ;;
    *)
      die "$label failed with exit status $msi_status (log: $log_file)"
      ;;
  esac

  disable_suite_autostart_services
  settle_wine_prefix

  if [ -n "$spatial_zip" ]; then
    if [ -s "$spatial_zip" ] && [ ! -d "$spatial_dest/code" ]; then
      local spatial_log="${log_file%.log}-spatialiop.log"
      log "Extracting Spatial InterOp translators to $spatial_dest..."
      mkdir -p "$spatial_dest"
      7z x -y -o"$spatial_dest" "$spatial_zip" >"$spatial_log" 2>&1 ||
        die "failed to extract $spatial_zip; check $spatial_log"
    fi
    clean_spatial_temp_zips
  fi
}

copy_wpf_themes_to() {
  local system_wpf="$1"
  local target_dir="$2"
  [ -d "$system_wpf" ] && [ -d "$target_dir" ] || return 0
  local theme_dll
  for theme_dll in \
    PresentationFramework.Luna.dll \
    PresentationFramework.Aero.dll \
    PresentationFramework.Aero2.dll \
    PresentationFramework.Classic.dll \
    PresentationFramework.Royale.dll \
    PresentationFramework.AeroLite.dll; do
    if [ -s "$system_wpf/$theme_dll" ]; then
      cp -f "$system_wpf/$theme_dll" "$target_dir/$theme_dll"
    fi
  done
}

populate_toolbox_data() {
  local iso_root="$1"
  local toolbox_unix="$2"
  local log_dir="$3"
  local browser_dir="$toolbox_unix/browser"
  mkdir -p "$browser_dir"

  if [ ! -s "$toolbox_unix/ToolboxStandards.xml" ]; then
    cat >"$toolbox_unix/ToolboxStandards.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<ToolboxStandards>
  <Standard>
    <Name>Ansi Inch</Name>
    <Source>ansi_inch.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>Ansi Metric</Name>
    <Source>ansi_metric.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>AS</Name>
    <Source>as.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>BSI</Name>
    <Source>bsi.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>CISC</Name>
    <Source>cisc.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>DIN</Name>
    <Source>din.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>GB</Name>
    <Source>gb.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>IS</Name>
    <Source>is.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>ISO</Name>
    <Source>iso.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>JIS</Name>
    <Source>jis.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>KS</Name>
    <Source>ks.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>MIL</Name>
    <Source>mil.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>PEM Inch</Name>
    <Source>pem_inch.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>PEM Metric</Name>
    <Source>pem_metric.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>SKF</Name>
    <Source>skf.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>Torrington Inch</Name>
    <Source>torrington_inch.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>Torrington Metric</Name>
    <Source>torrington_metric.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>Truarc</Name>
    <Source>truarc.zip</Source>
    <Install>Yes</Install>
  </Standard>
  <Standard>
    <Name>Unistrut</Name>
    <Source>unistrut.zip</Source>
    <Install>Yes</Install>
  </Standard>
</ToolboxStandards>
EOF
  fi

  if [ -f "$browser_dir/ToolboxFiles.index" ] && [ "$(find "$browser_dir" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l)" -ge 19 ]; then
    return 0
  fi

  local toolbox_src
  toolbox_src="$(find "$iso_root" -maxdepth 1 -type d -iname 'toolbox' -print -quit 2>/dev/null || true)"
  [ -n "$toolbox_src" ] || return 0

  local tb_log="$log_dir/toolbox.log"
  : >"$tb_log"
  local zip_file
  while IFS= read -r -d '' zip_file; do
    log "Extracting Toolbox library ($(basename "$zip_file"))..."
    # -aos preserves files already extracted and metadata-indexed by sldtoolboxupdater
    7z x -aos -y -o"$browser_dir" "$zip_file" >>"$tb_log" 2>&1 ||
      die "failed to extract Toolbox archive $(basename "$zip_file"); check $tb_log"
  done < <(find "$toolbox_src" -maxdepth 1 -type f -iname '*.zip' -print0 | sort -z)
}

find_iso_msi() {
  local iso_root="$1"
  local dir_name="$2"
  local msi_name="$3"
  local sub_dir
  sub_dir="$(find "$iso_root" -maxdepth 1 -type d -iname "$dir_name" -print -quit 2>/dev/null || true)"
  [ -n "$sub_dir" ] || return 0
  find "$sub_dir" -maxdepth 1 -type f -iname "$msi_name" -print -quit 2>/dev/null || true
}

stage_patched_pdm_msi() {
  local src_msi="$1"
  local pdm_stage="$2"
  local src_dir entry patched_msi
  src_dir="$(dirname "$src_msi")"

  for entry in "$src_dir"/*; do
    [ -e "$entry" ] || continue
    if [ "$entry" = "$src_msi" ]; then
      continue
    fi
    ln -s "$entry" "$pdm_stage/$(basename "$entry")"
  done

  patched_msi="$pdm_stage/$(basename "$src_msi")"
  # Wine cond.y rejects component names starting with a digit after $, so rewrite to same-length owning feature checks
  # shellcheck disable=SC2016
  LC_ALL=C sed \
    -e 's/\$2DeditorPlugin\.dll1>2/\&_2DeditorPlugin64 > 2/g' \
    -e 's/Installed And \$2DeditorPlugin\.dll1=2/Installed And \&_2DeditorPlugin64 = 2/g' \
    -e 's/\$2DeditorPlugin\.dll>2/\&_2DeditorPlugin >  2/g' \
    -e 's/Installed And \$2DeditorPlugin\.dll=2/Installed And \&_2DeditorPlugin =  2/g' \
    -e 's/\$3DViaPlugin\.dll1>2/\&_3DViaPlugin64 > 2/g' \
    -e 's/Installed And \$3DViaPlugin\.dll1=2/Installed And \&_3DViaPlugin64 = 2/g' \
    -e 's/\$3DViaPlugin\.dll>2/\&_3DViaPlugin >  2/g' \
    -e 's/Installed And \$3DViaPlugin\.dll=2/Installed And \&_3DViaPlugin =  2/g' \
    "$src_msi" >"$patched_msi"
}

disable_suite_autostart_services() {
  [ -s "$WINEPREFIX/system.reg" ] || return 0
  local svc
  for svc in SWVisualize2027.BoostService SWVisualize2027.Queue.Server ewserver; do
    if grep -Fiq "[System\\\\ControlSet001\\\\Services\\\\${svc}]" "$WINEPREFIX/system.reg" ||
      grep -Fiq "[System\\\\CurrentControlSet\\\\Services\\\\${svc}]" "$WINEPREFIX/system.reg"; then
      local key="HKLM\\System\\CurrentControlSet\\Services\\${svc}"
      winum "$REG_EXE" add "$key" /v Start /t REG_DWORD /d 3 /f >/dev/null 2>&1 || true
      winum 'C:\windows\system32\sc.exe' stop "$svc" >/dev/null 2>&1 || true
    fi
  done
}

query_reg_value() {
  local key="$1"
  local value_name="$2"
  winum "$REG_EXE" query "$key" /v "$value_name" 2>/dev/null |
    awk -F'REG_(SZ|EXPAND_SZ|MULTI_SZ)[[:space:]]+' 'NF>1 {gsub(/\r/, "", $2); print $2}' |
    tail -n1 || true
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

has_flexnet_systemd_unit() {
  command -v systemctl >/dev/null 2>&1 && systemctl --user cat solidworks-flexnet.service >/dev/null 2>&1
}

# Keep lmgrd.exe in its own Wine prefix so wineserver -w/-k on the app prefix never stalls or kills it
prepare_flexnet_wine_prefix() {
  local lic_file="$1"
  mkdir -p "$SW_FLEXNET_PREFIX"
  if [ ! -s "$SW_FLEXNET_PREFIX/system.reg" ]; then
    log "Initializing dedicated FlexNet Wine prefix at $SW_FLEXNET_PREFIX..." >&2
    WINEPREFIX="$SW_FLEXNET_PREFIX" WINEDLLOVERRIDES="mscoree,mshtml=" winum wineboot -u
    WINEPREFIX="$SW_FLEXNET_PREFIX" winum wineserver -w
  fi
  ensure_state_dir
  WINEPREFIX="$SW_FLEXNET_PREFIX" winum winepath -w "$lic_file"
  WINEPREFIX="$SW_FLEXNET_PREFIX" winum winepath -w "$STATE_DIR/flexnet.log"
}

configure_ui_fonts() {
  local fonts_key='HKLM\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
  local substitutes_key='HKLM\Software\Microsoft\Windows NT\CurrentVersion\FontSubstitutes'
  local system_link_key='HKLM\Software\Microsoft\Windows NT\CurrentVersion\FontLink\SystemLink'
  local uniscribe_fallback_key='HKCU\Software\Wine\Uniscribe\Fallback'
  local han_script_tag='696e6168'
  local noto_win_path noto_unix_path noto_file noto_link tahoma_links

  noto_win_path="$(query_reg_value "$fonts_key" 'Noto Sans CJK SC (TrueType)')"
  if [ -z "$noto_win_path" ]; then
    warn "Noto Sans CJK SC not registered in Wine; skipping CJK UI font fallback"
    return 0
  fi

  noto_unix_path="$(winum winepath -u "$noto_win_path" 2>/dev/null | tr -d '\r' || true)"
  if [ -z "$noto_unix_path" ] || [ ! -f "$noto_unix_path" ]; then
    warn "could not resolve Noto Sans CJK SC font path ($noto_win_path); skipping CJK UI font fallback"
    return 0
  fi

  noto_file="$(basename "$noto_unix_path")"
  mkdir -p "$WINEPREFIX/drive_c/windows/Fonts"
  # FontLink\SystemLink resolves filenames inside C:\windows\Fonts rather than Z:\nix\store paths
  ln -sfn "$noto_unix_path" "$WINEPREFIX/drive_c/windows/Fonts/$noto_file"
  noto_link="${noto_file},Noto Sans CJK SC"

  tahoma_links="$(query_reg_value "$system_link_key" Tahoma)"
  if [ -z "$tahoma_links" ]; then
    tahoma_links="$noto_link"
  else
    case "$tahoma_links" in
      "$noto_link" | "$noto_link\\0"* | *"\\0$noto_link" | *"\\0$noto_link\\0"*) ;;
      *)
        tahoma_links="$(awk -v new="$noto_link" -F'\\\\0' '{
          out = new
          for (i = 1; i <= NF; i++) {
            if ($i != "" && $i !~ /,Noto Sans CJK SC$/) out = out "\\0" $i
          }
          print out
        }' <<<"$tahoma_links")"
        ;;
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
    WINEDLLOVERRIDES="mshtml=" winum wineboot -u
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
    mono_msi="$(find "$WINUM_UNWRAPPED/share/wine/mono" -maxdepth 3 -type f \( -name 'wine-mono-*.msi' -o -name 'winemono-support.msi' \) -print -quit 2>/dev/null || true)"
    if [ -n "$mono_msi" ]; then
      log "Installing bundled Wine-Mono runtime..."
      WINEDLLOVERRIDES="mshtml=" winum msiexec /i "$mono_msi" /quiet /norestart
      winum wineserver -w
    fi
  fi

  # Wine-Mono 11.x omits regasm/regsvcs/aspnet_regiis from v4.0.30319, breaking SOLIDWORKS SWRegAsm
  local tool
  for tool in regasm.exe regsvcs.exe aspnet_regiis.exe; do
    if [ -f "$WINUM_UNWRAPPED/lib/wine/x86_64-windows/$tool" ] && [ ! -f "$WINEPREFIX/drive_c/windows/Microsoft.NET/Framework64/v4.0.30319/$tool" ]; then
      install -Dm755 "$WINUM_UNWRAPPED/lib/wine/x86_64-windows/$tool" \
        "$WINEPREFIX/drive_c/windows/Microsoft.NET/Framework64/v4.0.30319/$tool"
    fi
    if [ -f "$WINUM_UNWRAPPED/lib/wine/i386-windows/$tool" ] && [ ! -f "$WINEPREFIX/drive_c/windows/Microsoft.NET/Framework/v4.0.30319/$tool" ]; then
      install -Dm755 "$WINUM_UNWRAPPED/lib/wine/i386-windows/$tool" \
        "$WINEPREFIX/drive_c/windows/Microsoft.NET/Framework/v4.0.30319/$tool"
    fi
  done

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
  local flexnet_unit="solidworks-flexnet.service"

  case "$action" in
    start)
      if [ -n "$SW_LICENSE_SERVER" ]; then
        if has_flexnet_systemd_unit; then
          systemctl --user stop "$flexnet_unit" >/dev/null 2>&1 || true
        fi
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

      if has_flexnet_systemd_unit; then
        log "Starting $flexnet_unit via systemd..."
        systemctl --user start "$flexnet_unit" || die "failed to start $flexnet_unit"
        local _
        for _ in $(seq 1 25); do
          if is_port_25734_listening; then
            log "Local FlexNet server ready at 25734@127.0.0.1"
            return 0
          fi
          sleep 1
        done
        die "$flexnet_unit did not listen on port 25734 within 25s; check 'systemctl --user status $flexnet_unit' and $log_file"
      fi

      local lic_win log_win
      {
        read -r lic_win
        read -r log_win
      } < <(prepare_flexnet_wine_prefix "$lic_file")

      log "Starting local FlexNet daemon from $flex_dir..."
      (
        cd "$flex_dir" || exit 1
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
    serve)
      [ -z "$SW_LICENSE_SERVER" ] || die "SW_LICENSE_SERVER is set ($SW_LICENSE_SERVER); refusing to serve local FlexNet"
      [ -n "$flex_dir" ] || die "no lmgrd.exe found in $SW_FLEXNET_DIR or $WINEPREFIX/drive_c/SolidWorks_Flexnet_Server"

      local lic_file
      lic_file="$(find "$flex_dir" -maxdepth 1 -type f -name '*.lic' -print -quit)"
      [ -n "$lic_file" ] || die "found lmgrd.exe in $flex_dir but no .lic file"

      set_license_address "25734@127.0.0.1"
      local lic_win log_win
      {
        read -r lic_win
        read -r log_win
      } < <(prepare_flexnet_wine_prefix "$lic_file")
      cd "$flex_dir" || exit 1
      # -z keeps lmgrd in the foreground so systemd supervises the main process
      exec env WINEPREFIX="$SW_FLEXNET_PREFIX" WINEDLLOVERRIDES="winemenubuilder.exe=d" \
        winum "$flex_dir/lmgrd.exe" -z -c "$lic_win" -l "$log_win"
      ;;
    stop)
      if has_flexnet_systemd_unit && systemctl --user is-active --quiet "$flexnet_unit"; then
        systemctl --user stop "$flexnet_unit"
      fi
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
      if has_flexnet_systemd_unit; then
        printf 'Systemd unit: %s\n' "$(systemctl --user is-active "$flexnet_unit" 2>/dev/null || true)"
      fi
      if [ -f "$log_file" ]; then
        printf '\nLast 20 lines of %s:\n' "$log_file"
        tail -n 20 "$log_file"
      fi
      ;;
    *)
      die "usage: solidworks flexnet [start|stop|status|serve]"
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

  # .NET 4.8.1 stores WPF theme assemblies inside an x64 CAB rather than netfx_Full.mzz
  7z e -y -o"$temp_dir" "$dotnet_exe" 'x64-Windows10.0-*-x64.cab' >>"$log_file" 2>&1 || true
  local cab_file
  cab_file="$(find "$temp_dir" -maxdepth 1 -type f -iname 'x64-Windows10.0-*-x64.cab' -print -quit)"
  if [ -n "$cab_file" ] && [ -s "$cab_file" ]; then
    if ! 7z e -y -o"$temp_dir" "$cab_file" 'amd64_presentationframework.*/presentationframework.*.dll' >>"$log_file" 2>&1; then
      warn "could not extract WPF theme DLLs from $(basename "$cab_file")"
      return 0
    fi
    mkdir -p "$dest_dir"
    local theme source_name
    while IFS='|' read -r theme source_name; do
      if [ -s "$temp_dir/$source_name" ]; then
        cp -f "$temp_dir/$source_name" "$dest_dir/PresentationFramework.${theme}.dll"
      fi
    done <<'EOF'
Luna|presentationframework.luna.dll
Aero|presentationframework.aero.dll
Aero2|presentationframework.aero2.dll
Classic|presentationframework.classic.dll
Royale|presentationframework.royale.dll
AeroLite|presentationframework.aerolite.dll
EOF
    rm -rf -- "$temp_dir"
    return 0
  fi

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
  local core_only=0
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
      --core-only)
        core_only=1
        shift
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
  assert_no_running_sw
  if [ -n "$license_server" ]; then
    export SW_LICENSE_SERVER="$license_server"
  fi

  # Run directly (not via command substitution) so loop cleanup state stays in this shell
  mount_iso_if_needed "$media_input"
  local media_root="$MOUNTED_MEDIA_ROOT"
  log "Using installation media at $media_root"

  cmd_init

  if [ "$passive" -eq 1 ]; then
    # Suppress interactive winedbg crash modals during unattended passive installs
    winum "$REG_EXE" add 'HKLM\Software\Microsoft\Windows NT\CurrentVersion\AeDebug' /v Auto /t REG_SZ /d 1 /f >/dev/null 2>&1 || true
    winum "$REG_EXE" add 'HKLM\Software\Microsoft\Windows NT\CurrentVersion\AeDebug' /v Debugger /t REG_SZ /d "" /f >/dev/null 2>&1 || true
    aedebug_suppressed=1
  fi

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

  local corp_win='C:\Program Files\SOLIDWORKS Corp'
  local corp_unix="$WINEPREFIX/drive_c/Program Files/SOLIDWORKS Corp"
  local sw_win="${corp_win}\\SOLIDWORKS"
  local toolbox_win='C:\SOLIDWORKS Data'
  local toolbox_unix="$WINEPREFIX/drive_c/SOLIDWORKS Data"

  local dotnet_exe
  dotnet_exe="$(find "$iso_root/PreReqs" -type f -iname 'ndp48*.exe' -print -quit 2>/dev/null || true)"
  if [ "$use_dotnet48" -eq 1 ]; then
    [ -n "$dotnet_exe" ] || die "--dotnet48 requested but ndp48*.exe was not found under $iso_root/PreReqs"
    if [ -d "$WINEPREFIX/drive_c/windows/mono/mono-2.0" ]; then
      local mono_guid
      mono_guid="$(winum "$REG_EXE" query 'HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall' /s /f 'Wine Mono Runtime' 2>/dev/null |
        sed -nE 's/.*\\(\{[0-9A-Fa-f-]+\}).*/\1/p' | head -n1 || true)"
      if [ -n "$mono_guid" ]; then
        run_installer_step "Wine-Mono removal" winum msiexec /x "$mono_guid" /qn /norestart
        settle_wine_prefix
      fi
    fi
    run_installer_step "Microsoft .NET Framework 4.8" winum "$dotnet_exe" /q /norestart
    settle_wine_prefix
  fi

  local system_wpf="$WINEPREFIX/drive_c/windows/Microsoft.NET/Framework64/v4.0.30319/WPF"
  if [ -n "$dotnet_exe" ]; then
    extract_wpf_themes "$dotnet_exe" "$system_wpf" "$log_dir/wpf-themes.log"
  fi

  local vc_x64 vc_x86
  vc_x64="$(find "$iso_root/PreReqs" -type f -iname 'VC_redist.x64.exe' 2>/dev/null | LC_ALL=C sort -r | head -n1 || true)"
  vc_x86="$(find "$iso_root/PreReqs" -type f -iname 'VC_redist.x86.exe' 2>/dev/null | LC_ALL=C sort -r | head -n1 || true)"
  if [ -n "$vc_x64" ] && ! { [ -s "$WINEPREFIX/system.reg" ] && grep -Fq '"DisplayName"="Microsoft Visual C++ 2015-2022 Redistributable (x64)' "$WINEPREFIX/system.reg"; }; then
    run_installer_step "VC++ x64 redistributable" winum "$vc_x64" /install /quiet /norestart
    settle_wine_prefix
  fi
  if [ -n "$vc_x86" ] && ! { [ -s "$WINEPREFIX/system.reg" ] && grep -Fq '"DisplayName"="Microsoft Visual C++ 2015-2022 Redistributable (x86)' "$WINEPREFIX/system.reg"; }; then
    run_installer_step "VC++ x86 redistributable" winum "$vc_x86" /install /quiet /norestart
    settle_wine_prefix
  fi

  local vba_msi vba_name
  while IFS='|' read -r vba_msi vba_name; do
    if [ -f "$iso_root/PreReqs/VBA/$vba_msi" ] && ! is_product_registered "$vba_name"; then
      run_installer_step "VBA ($vba_msi)" winum msiexec /i "$iso_root/PreReqs/VBA/$vba_msi" /qn /norestart
      settle_wine_prefix
    fi
  done <<'EOF'
vba71.msi|Microsoft Visual Basic for Applications 7.1 (x64)
vba71_1033.msi|Microsoft Visual Basic for Applications 7.1 (x64) English
vba71_2052.msi|Microsoft Visual Basic for Applications 7.1 (x64) Chinese (Simplified)
EOF

  local odbc_msi oledb_msi
  odbc_msi="$(find "$iso_root/PreReqs" -type f -iname 'msodbcsql.msi' -print -quit 2>/dev/null || true)"
  if [ -n "$odbc_msi" ] && ! is_product_registered "Microsoft ODBC Driver 17 for SQL Server"; then
    run_installer_step "ODBC Driver 17 for SQL Server" winum msiexec /i "$odbc_msi" /qn /norestart DISABLEROLLBACK=1 IACCEPTMSODBCSQLLICENSETERMS=YES SKIPPENDINGREBOOTCHECK=1
    settle_wine_prefix
  fi
  oledb_msi="$(find "$iso_root/PreReqs" -type f -iname 'msoledbsql.msi' -print -quit 2>/dev/null || true)"
  if [ -n "$oledb_msi" ] && ! is_product_registered "Microsoft OLE DB Driver 19 for SQL Server"; then
    run_installer_step "OLE DB Driver 19 for SQL Server" winum msiexec /i "$oledb_msi" /qn /norestart DISABLEROLLBACK=1 IACCEPTMSOLEDBSQLLICENSETERMS=YES SKIPPENDINGREBOOTCHECK=1
    settle_wine_prefix
  fi

  local pkg_msi cef_dir
  if ! is_product_registered "CEF for SOLIDWORKS Applications"; then
    for cef_dir in "$iso_root/cef" "$iso_root/swcef"; do
      if [ -d "$cef_dir" ]; then
        while IFS= read -r -d '' pkg_msi; do
          run_installer_step "CEF ($(basename "$pkg_msi"))" winum msiexec /i "$pkg_msi" /qn /norestart DISABLEROLLBACK=1
          settle_wine_prefix
        done < <(find "$cef_dir" -maxdepth 1 -type f -iname '*.msi' -print0 | sort -z)
      fi
    done
  fi

  if [ -d "$iso_root/swloginmgr" ] && ! is_product_registered "SOLIDWORKS Login Manager"; then
    while IFS= read -r -d '' pkg_msi; do
      run_installer_step "Login Manager ($(basename "$pkg_msi"))" winum msiexec /i "$pkg_msi" /qn /norestart DISABLEROLLBACK=1
      settle_wine_prefix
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
  local ui_suite_flag="/qb"
  if [ "$passive" -eq 1 ]; then
    ui_flag="/qn"
    ui_suite_flag="/qn"
  fi

  local sw_product_code
  sw_product_code="$(resolve_installed_sw_product_code)"
  if ! is_product_registered "SOLIDWORKS ${SOLIDWORKS_YEAR} SP0" && [ -z "$sw_product_code" ]; then
    # set_InstallDesktopExtra appends ,i386_Treehouse to ADDLOCAL, so list all core features explicitly
    local sw_addlocal="$addlocal"
    if [ -z "$sw_addlocal" ]; then
      sw_addlocal="SolidWorks,ProgramFiles,i386_ProgramFiles,AddIns,FeatureWorks,SolidWorksToolbox,SolidWorksRoutedsystems,RtLibraryManager,SolidWorksUtilities,ScanTo3D,CoreSolidWorksTaskScheduler,TolAnalyst,Simulation,SimulationTopology,SimulationTopologyCode,SimulationTopologyReffiles,SimulationTopologySmatsoresources,SimulationTopologyTools,Motion,SolidWorksCosting,SolidWorksDesignChecker,RealViewGraphicsdisplay,ExampleFiles,Manuals,HelpFiles,CircuitWorks,PCB,SldGreen,SGData,SGGraphics,i386_CosmosXpressFiles,CosmosXpressCVM,SwTeamHub,i386_CgmiFiles,i386_DCubeFiles,i386_SWFiles,i386_SwLoginManager"
    fi

    local main_msi_win msi_log_win
    main_msi_win="$(winum winepath -w "$main_msi")"
    msi_log_win="$(winum winepath -w "$log_dir/solidworks-msi.log")"

    # Omit SLDIM=1 here because WriteToolboxStandardsXML only runs when SLDIM=0
    local -a msi_args=(
      /i "$main_msi_win" "$ui_flag" /norestart
      DISABLEROLLBACK=1
      "INSTALLDIR=$sw_win"
      "INSTALLLEVEL=200"
      OFFICEOPTION=3
      ENABLEPERFORMANCE=0
      "TOOLBOXFOLDER=$toolbox_win"
      "ADDLOCAL=$sw_addlocal"
      /l*v "$msi_log_win"
    )
    if [ -n "$active_server" ]; then
      msi_args+=("SERVERLIST=${active_server// /}")
    fi

    local temp_online_license=0
    if [ "$passive" -eq 1 ]; then
      local has_license_prop=0 prop
      for prop in "${msi_properties[@]}"; do
        case "$prop" in
          SOLIDWORKSSERIALNUMBER=* | SWUSEONLINELICENSE=*)
            has_license_prop=1
            break
            ;;
        esac
      done
      if [ "$has_license_prop" -eq 0 ] && [ -z "$(query_reg_value 'HKLM\Software\SolidWorks\Licenses\Serial Numbers' SolidWorks)" ]; then
        # WIDll_QuiteModeActions aborts with 1603 without a serial unless online licensing is enabled during install
        msi_args+=("SWUSEONLINELICENSE=1")
        temp_online_license=1
      fi
    fi
    msi_args+=("${msi_properties[@]}")

    run_msi_step \
      "SOLIDWORKS Design" \
      "$log_dir/solidworks-msi.log" \
      "$(dirname "$main_msi")/spatialiop.zip" \
      "$corp_unix/SOLIDWORKS/spiop/files" \
      "${msi_args[@]}"

    if [ "$temp_online_license" -eq 1 ]; then
      winum "$REG_EXE" delete 'HKLM\Software\SolidWorks\Licenses\Online' /f >/dev/null 2>&1 || true
      winum "$REG_EXE" delete 'HKLM\Software\Wow6432Node\SolidWorks\Licenses\Online' /f >/dev/null 2>&1 || true
    fi
    sw_product_code="$(resolve_installed_sw_product_code)"
  elif [ -s "$(dirname "$main_msi")/spatialiop.zip" ] && [ ! -d "$corp_unix/SOLIDWORKS/spiop/files/code" ]; then
    log "Extracting Spatial InterOp translators to $corp_unix/SOLIDWORKS/spiop/files..."
    mkdir -p "$corp_unix/SOLIDWORKS/spiop/files"
    7z x -y -o"$corp_unix/SOLIDWORKS/spiop/files" "$(dirname "$main_msi")/spatialiop.zip" >"$log_dir/solidworks-spatialiop.log" 2>&1 ||
      die "failed to extract spatialiop.zip; check $log_dir/solidworks-spatialiop.log"
    clean_spatial_temp_zips
  fi

  if [ "$lang" = "zh-cn" ] || [ "$lang" = "auto" ]; then
    if ! is_product_registered "SOLIDWORKS ${SOLIDWORKS_YEAR} Chinese Simplified Resources"; then
      local zh_msi
      zh_msi="$(find "$iso_root/swwi/lang/chinese-simplified" -maxdepth 1 -type f -iname '*.msi' -print -quit 2>/dev/null || true)"
      if [ -n "$zh_msi" ]; then
        local zh_msi_win
        zh_msi_win="$(winum winepath -w "$zh_msi")"
        run_installer_step "Simplified Chinese language pack" \
          run_msi_wsh /i "$zh_msi_win" "$ui_suite_flag" /norestart DISABLEROLLBACK=1 "INSTALLDIR=$sw_win" INSTALLLEVEL=200
        settle_wine_prefix
      elif [ "$lang" = "zh-cn" ]; then
        die "--lang zh-cn requested but no MSI found under $iso_root/swwi/lang/chinese-simplified"
      fi
    fi
  fi

  populate_toolbox_data "$iso_root" "$toolbox_unix" "$log_dir"

  install_suite_msi() {
    local slug="$1"
    local display_name="$2"
    local msi_path="$3"
    shift 3
    [ -n "$msi_path" ] && [ -f "$msi_path" ] || return 0
    if is_product_registered "$display_name"; then
      return 0
    fi

    local suite_log="$log_dir/${slug}.log"
    local msi_win suite_log_win
    msi_win="$(winum winepath -w "$msi_path")"
    suite_log_win="$(winum winepath -w "$suite_log")"
    local -a suite_args=(
      /i "$msi_win" "$ui_suite_flag" /norestart
      DISABLEROLLBACK=1
      SLDIM=1
      REBOOT=ReallySuppress
    )
    if [ -n "$active_server" ]; then
      suite_args+=("SERVERLIST=${active_server// /}")
    fi
    suite_args+=("$@" /l*v "$suite_log_win")
    run_msi_step "$display_name" "$suite_log" "" "" "${suite_args[@]}"
  }

  if [ "$core_only" -eq 0 ]; then
    local pkg
    pkg="$(find_iso_msi "$iso_root" "eDrawings" "eDrawings.msi")"
    install_suite_msi edrawings "SOLIDWORKS eDrawings ${SOLIDWORKS_YEAR} SP0" "$pkg" \
      "INSTALLDIR=${corp_win}\\eDrawings" \
      "INSTALLDIR.11CCDA48_0F59_4209_ACA1_FCDB865558EA=${corp_win}\\eDrawings" \
      LOGPERFORMANCE=0 SHOWLAUNCHREADME=0 SHOWLAUNCHPROGRAM=0

    pkg="$(find_iso_msi "$iso_root" "SWFileUtilities" "SOLIDWORKS File Utilities.msi")"
    install_suite_msi file-utilities "SOLIDWORKS File Utilities ${SOLIDWORKS_YEAR} SP0" "$pkg" \
      "INSTALLDIR=${corp_win}\\SOLIDWORKS File Utilities"

    pkg="$(find_iso_msi "$iso_root" "swdocmgr" "SOLIDWORKS Document Manager API.msi")"
    install_suite_msi docmgr-api "SOLIDWORKS ${SOLIDWORKS_YEAR} Document Manager API" "$pkg" \
      "INSTALLDIR=${corp_win}\\SOLIDWORKS Document Manager API"

    pkg="$(find_iso_msi "$iso_root" "apisdk" "SOLIDWORKS API SDK.msi")"
    install_suite_msi api-sdk "SOLIDWORKS ${SOLIDWORKS_YEAR} API SDK" "$pkg" \
      "INSTALLDIR=${corp_win}\\SOLIDWORKS API SDK"

    pkg="$(find_iso_msi "$iso_root" "eDrwAPISDK" "eDrawings API SDK.msi")"
    install_suite_msi edrawings-api-sdk "eDrawings ${SOLIDWORKS_YEAR} API SDK" "$pkg" \
      "INSTALLDIR=${corp_win}\\eDrawings API SDK"

    pkg="$(find_iso_msi "$iso_root" "Flow Simulation" "SOLIDWORKS Flow Simulation.msi")"
    install_suite_msi flow-simulation "SOLIDWORKS Flow Simulation ${SOLIDWORKS_YEAR} SP0 " "$pkg" \
      "INSTALLDIR=${corp_win}\\SOLIDWORKS Flow Simulation" \
      "SOLIDWORKSPATH=${sw_win}" \
      CWUPGRADEINSTALL=1 INSTALLLEVEL=200

    # Wine FindRelatedProducts overflows 8-bit minor version on VersionMax 35.9999.9999, leaving SWFOUND unset
    pkg="$(find_iso_msi "$iso_root" "plastics" "SOLIDWORKS Plastics.msi")"
    install_suite_msi plastics "SOLIDWORKS Plastics ${SOLIDWORKS_YEAR} SP0" "$pkg" \
      "INSTALLDIR=${corp_win}\\SOLIDWORKS Plastics" \
      ${sw_product_code:+"SWFOUND=$sw_product_code"}

    pkg="$(find_iso_msi "$iso_root" "cam" "SOLIDWORKS CAM.msi")"
    install_suite_msi cam "SOLIDWORKS CAM ${SOLIDWORKS_YEAR} SP0" "$pkg" \
      "INSTALLDIR=${corp_win}\\SOLIDWORKS CAM" \
      ${sw_product_code:+"SWFOUND=$sw_product_code"}

    pkg="$(find_iso_msi "$iso_root" "inspection" "SOLIDWORKS Inspection.msi")"
    install_suite_msi inspection "SOLIDWORKS Inspection ${SOLIDWORKS_YEAR} SP0" "$pkg" \
      "INSTALLDIR=${corp_win}\\SOLIDWORKS Inspection"

    # Composer.msi bundles Composer Player and refuses to coexist with standalone swComposerPlayer
    # Help_ITA/JPN/KOR/RUS contain upstream double-pipe FileName typos (||cps-t-importopen.htm) that fail CreateFileW under Wine, and Level=1 requires explicit REMOVE
    pkg="$(find_iso_msi "$iso_root" "swComposer" "SOLIDWORKS Composer.msi")"
    if [ -n "$pkg" ]; then
      local composer_help="Help_ENU"
      local composer_remove="Help_CHT,Help_CZE,Help_DEU,Help_ESN,Help_FRA,Help_ITA,Help_JPN,Help_KOR,Help_POL,Help_PTB,Help_RUS,Help_TRK"
      if [ "$lang" = "zh-cn" ] || [ "$lang" = "auto" ]; then
        composer_help="Help_ENU,Help_CHS"
      else
        composer_remove="Help_CHS,${composer_remove}"
      fi
      install_suite_msi composer "SOLIDWORKS Composer ${SOLIDWORKS_YEAR} SP0" "$pkg" \
        "INSTALLDIR=${corp_win}\\SOLIDWORKS Composer" \
        "ADDLOCAL=Composer,APISamples,CatiaV5,Catia_3DXML,Eula,Help,${composer_help},InterOps,Licensing,PlugIns,SWComposerCommon,SWPlayer,Sync3Dvia" \
        "REMOVE=${composer_remove}"
      winum "$REG_EXE" add 'HKLM\Software\Dassault Systemes\3DVIAComposer\Settings' /v InstallFrom /t REG_SZ /d SW /f >/dev/null 2>&1 || true
    fi

    pkg="$(find_iso_msi "$iso_root" "visualize" "SOLIDWORKS Visualize.msi")"
    if [ -n "$pkg" ] && ! is_product_registered "SOLIDWORKS Visualize ${SOLIDWORKS_YEAR} SP0"; then
      local vis_log="$log_dir/visualize.log"
      local vis_msi_win vis_log_win
      vis_msi_win="$(winum winepath -w "$pkg")"
      vis_log_win="$(winum winepath -w "$vis_log")"
      local -a vis_args=(
        /i "$vis_msi_win" "$ui_suite_flag" /norestart
        DISABLEROLLBACK=1
        SLDIM=1
        REBOOT=ReallySuppress
        "INSTALLDIR=${corp_win}\\SOLIDWORKS Visualize"
      )
      if [ -n "$active_server" ]; then
        vis_args+=("SERVERLIST=${active_server// /}")
      fi
      vis_args+=(/l*v "$vis_log_win")
      run_msi_step \
        "SOLIDWORKS Visualize ${SOLIDWORKS_YEAR} SP0" \
        "$vis_log" \
        "$(dirname "$pkg")/spatialiop.zip" \
        "$corp_unix/SOLIDWORKS Visualize/Plugins/sp.x" \
        "${vis_args[@]}"
    fi

    pkg="$(find_iso_msi "$iso_root" "visualizeboost" "SOLIDWORKS Visualize Boost.msi")"
    install_suite_msi visualize-boost "SOLIDWORKS Visualize Boost ${SOLIDWORKS_YEAR} SP0" "$pkg" \
      "INSTALLDIR=${corp_win}\\SOLIDWORKS Visualize Boost"

    # Exclude SQLServer feature because local MSSQL Engine does not run inside Wine
    pkg="$(find_iso_msi "$iso_root" "swelectric" "SOLIDWORKS Electrical.msi")"
    install_suite_msi electrical "SOLIDWORKS Electrical ${SOLIDWORKS_YEAR} SP0" "$pkg" \
      "INSTALLDIR=${corp_win}\\SOLIDWORKS Electrical" \
      'DATADIR=C:\ProgramData\SOLIDWORKS Electrical' \
      COLLABSVRHOST=127.0.0.1 \
      COLLABSVRPORT=26666 \
      "ADDLOCAL=ElectricalClient,Client2D,Client3D,Client2D3DShared,CEF,ECPDownloader,Licensing,Help,Documentation,Eula,GhostScript,CollabServer,Data,Database,DatabaseTemplate,EPDM_BOM,ErpDatabase,Glossary,Palette,BidXlsTemplate,Block,BlockA,BlockB,BlockC,BlockD,BomTemplate,DrawingStyle,LibraryImport,Macros,PlotStyles,ProjectTemplate,SolidWorks,TitleBlock,XMLConfig,XlsAutomation" \
      "REMOVE=SQLServer"

    pkg="$(find_iso_msi "$iso_root" "SWPDMClient" "SOLIDWORKS PDM Client.msi")"
    if [ -n "$pkg" ] && ! is_product_registered "SOLIDWORKS PDM Client ${SOLIDWORKS_YEAR} SP0"; then
      local pdm_stage_dir
      pdm_stage_dir="$(mktemp -d)"
      cleanup_items+=("$pdm_stage_dir")
      stage_patched_pdm_msi "$pkg" "$pdm_stage_dir"
      install_suite_msi pdm-client "SOLIDWORKS PDM Client ${SOLIDWORKS_YEAR} SP0" "$pdm_stage_dir/$(basename "$pkg")" \
        "INSTALLDIR=${corp_win}\\SOLIDWORKS PDM" \
        PDMTYPE=1 \
        'PTID={05AD35C4-8A9A-4114-B51F-32186222ABA1}' \
        "ADDLOCAL=Shared,PDMType,Shared64,PDMTypeX64,Client,ProductID,Client64,ClientPDMWorksEnt,ConisioAdmin64,DefaultData,HelpFiles,eDrw,InsoViewer,InsoPlugin64,SolidWorks,ItemExplorer,ItemExplorer64,Electrical,DraftSight,Plugins,AutoVuePlugin,AutoVuePlugin64,AviPlugin,AviPlugin64,CalsPlugin,CalsPlugin64,CompDocPlugin,CompDocPlugin64,CrdPlugin,CrdPlugin64,HtmlPlugin,HtmlPlugin64,ImagePlugin,ImagePlugin64,IniPlugin,IniPlugin64,InventorPlugin,InventorPlugin64,ItemPlugin,ItemPlugin64,MsgPlugin,MsgPlugin64,PDFPlugin,PDFPlugin64,SWVisualizePlugin,SWVisualizePlugin64,SolidEdgePlugin,SolidEdgePlugin64,SolidWorksPlugin,SolidWorksPlugin64,VirtFilePlugin,VirtFilePlugin64,XpsPlugin,_2DeditorPlugin,_2DeditorPlugin64,_3DViaPlugin,_3DViaPlugin64"
      rm -rf -- "$pdm_stage_dir"
    fi

    pkg="$(find_iso_msi "$iso_root" "SWManageClient" "SOLIDWORKS Manage Client.msi")"
    install_suite_msi manage-client "SOLIDWORKS Manage Client ${SOLIDWORKS_YEAR} SP0" "$pkg" \
      "INSTALLDIR=${corp_win}\\SOLIDWORKS Manage" \
      'PTID={05AD35C4-8A9A-4114-B51F-32186222ABA1}' \
      "ADDLOCAL=SWManageClient,Core,Viewer,Contributor,Editor,AddIn,Licensing,Languages,English,Chinese_Simplified,Chinese_Simplified1" \
      "REMOVE=MSOfficeAddIn"

    pkg="$(find_iso_msi "$iso_root" "SW3DXExchange" "3DEXPERIENCE Exchange for SOLIDWORKS.msi")"
    install_suite_msi 3dx-exchange "3DEXPERIENCE Exchange for SOLIDWORKS" "$pkg"

    pkg="$(find_iso_msi "$iso_root" "marketplace" "3dexperience marketplace.msi")"
    install_suite_msi 3dx-marketplace "3DEXPERIENCE Marketplace for SOLIDWORKS" "$pkg" \
      ${sw_product_code:+"SWFOUND=$sw_product_code"}

    pkg="$(find_iso_msi "$iso_root" "swlicmgr" "SOLIDWORKS SolidNetWork License Manager.msi")"
    install_suite_msi snl-manager "SOLIDWORKS SolidNetWork License Manager" "$pkg" \
      "INSTALLDIR=${corp_win}\\SolidNetWork License Manager" \
      "ADDLOCAL=SolidWorksSolidNetWorkLicenseManager,Program_Files,HINSTALLS,Utils,HelpFiles,SupportedLanguages,English,ChineseSimplified"
  fi

  rm -f -- "$STATE_DIR/exe-path" "$STATE_DIR/realview-stamp"
  local sw_exe sw_dir
  sw_exe="$(find_sw_exe)"
  [ -n "$sw_exe" ] || die "installation finished but SLDWORKS.exe was not found; check $log_dir/solidworks-msi.log"
  sw_dir="$(dirname "$sw_exe")"

  local app_dir
  for app_dir in \
    "$sw_dir" \
    "$corp_unix/SOLIDWORKS Visualize" \
    "$corp_unix/SOLIDWORKS Visualize Boost" \
    "$corp_unix/SOLIDWORKS Inspection" \
    "$corp_unix/SOLIDWORKS Manage"; do
    copy_wpf_themes_to "$system_wpf" "$app_dir"
  done

  # Resource Monitor spawns focus-stealing popups under Wine
  if [ -f "$sw_dir/sldProcMon.exe" ]; then
    mv -f "$sw_dir/sldProcMon.exe" "$sw_dir/sldProcMon.exe.disable"
    log "Disabled sldProcMon.exe"
  fi

  disable_suite_autostart_services
  configure_ui_fonts
  cmd_realview --quiet
  restore_aedebug
  settle_wine_prefix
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
