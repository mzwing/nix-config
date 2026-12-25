{
  alsa-lib,
  buildFHSEnv,
  bzip2,
  cabextract,
  coreutils,
  cups,
  curl,
  dbus,
  fetchurl,
  fontconfig,
  freetype,
  giflib,
  glib,
  gnutls,
  gst_all_1,
  krb5,
  lib,
  libglvnd,
  libgphoto2,
  libpcap,
  libpulseaudio,
  libusb1,
  libv4l,
  libx11,
  libxcb,
  libxcomposite,
  libxcursor,
  libxext,
  libxfixes,
  libxi,
  libxinerama,
  libxkbcommon,
  libxml2,
  libxrandr,
  libxrender,
  libxxf86vm,
  mesa,
  mesa-demos,
  ocl-icd,
  p7zip,
  pcsclite,
  procps,
  samba,
  sane-backends,
  sdl2-compat,
  stdenvNoCC,
  systemdLibs,
  unixodbc,
  unzip,
  v4l-utils,
  vulkan-loader,
  wayland,
  wget,
  winetricks,
  writeShellScript,
  xz,
  zlib,
  zstd,
}: let
  version = "11.23-2";

  unwrapped = stdenvNoCC.mkDerivation {
    pname = "winum-unwrapped";
    inherit version;

    src = fetchurl {
      url = "https://github.com/Harvi654/winum/releases/download/winum-${version}/winum-${version}-x86_64.tar.xz";
      sha256 = "21a7a57e5cce86ad3bf727d64e23e2be292952c7a39c4bd641eb5eb60d0a6262";
    };

    nativeBuildInputs = [xz];

    # Skip fixup so strip and patchelf do not corrupt MinGW PE DLLs or binary provenance
    dontConfigure = true;
    dontBuild = true;
    dontFixup = true;

    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp -a . "$out/"
      test -x "$out/bin/wine"
      test -d "$out/share/wine/mono"
      runHook postInstall
    '';

    meta = {
      description = "Fortified Wine for engineering CAD and CAE software (unwrapped)";
      homepage = "https://github.com/Harvi654/winum";
      license = lib.licenses.lgpl21Plus;
      platforms = ["x86_64-linux"];
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    };
  };

  dispatcher = writeShellScript "winum-run" ''
    set -euo pipefail
    if [ "$#" -eq 0 ]; then
      exec "${unwrapped}/bin/wine"
    fi
    cmd="$1"
    case "$cmd" in
      */*)
        exec "${unwrapped}/bin/wine" "$@"
        ;;
    esac
    if [ -x "${unwrapped}/bin/$cmd" ]; then
      exec "${unwrapped}/bin/$cmd" "''${@:2}"
    fi
    case "$cmd" in
      winetricks | glxinfo | bash | sh | env)
        exec "$@"
        ;;
      *)
        exec "${unwrapped}/bin/wine" "$@"
        ;;
    esac
  '';
in
  buildFHSEnv {
    pname = "winum";
    inherit version;

    targetPkgs = _: [
      alsa-lib
      bzip2
      cabextract
      coreutils
      cups
      curl
      dbus
      fontconfig
      freetype
      giflib
      glib
      gnutls
      gst_all_1.gst-plugins-base
      gst_all_1.gst-plugins-good
      gst_all_1.gstreamer
      krb5
      libglvnd
      libgphoto2
      libpcap
      libpulseaudio
      libusb1
      libv4l
      libx11
      libxcb
      libxcomposite
      libxcursor
      libxext
      libxfixes
      libxi
      libxinerama
      libxkbcommon
      libxml2
      libxrandr
      libxrender
      libxxf86vm
      mesa
      mesa-demos
      ocl-icd
      p7zip
      pcsclite
      procps
      samba
      sane-backends
      sdl2-compat
      systemdLibs
      unixodbc
      unzip
      v4l-utils
      vulkan-loader
      wayland
      wget
      winetricks
      xz
      zlib
      zstd
    ];

    # Expose NixOS GPU drivers and Vulkan ICDs inside the FHS namespace
    profile = ''
      export PATH="${unwrapped}/bin:$PATH"
      if [ -d /run/opengl-driver/lib ]; then
        export LD_LIBRARY_PATH="/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      fi
      if [ -d /run/opengl-driver/share ]; then
        export XDG_DATA_DIRS="/run/opengl-driver/share''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"
      fi
    '';

    runScript = dispatcher;

    passthru = {
      inherit unwrapped;
    };

    meta =
      unwrapped.meta
      // {
        description = "Fortified Wine for engineering CAD and CAE software";
        mainProgram = "winum";
      };
  }
