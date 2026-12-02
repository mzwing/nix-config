{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.java.macBundle;
  java = cfg.package;
  javaBundle =
    java.bundle or (let
      infoPlist = (pkgs.formats.plist {}).generate "Info.plist" {
        CFBundleExecutable = "java";
        CFBundleIdentifier = cfg.bundleIdentifier;
        CFBundleInfoDictionaryVersion = "7.0";
        CFBundleName = java.pname;
        CFBundlePackageType = "BNDL";
        CFBundleShortVersionString = java.version;
        CFBundleVersion = java.version;
        JavaVM = {
          JVMCapabilities = ["CommandLine"];
          JVMPlatformVersion = java.version;
          JVMVendor = java.pname;
          JVMVersion = java.version;
        };
      };
    in
      pkgs.runCommand "${java.pname}-${java.version}.jdk" {} ''
        mkdir -p "$out/Contents/MacOS"
        ln -s "${java}" "$out/Contents/Home"
        ln -s "${java}/bin/java" "$out/Contents/MacOS/java"
        ln -s "${infoPlist}" "$out/Contents/Info.plist"
      '');
in {
  options.programs.java.macBundle = {
    enable = lib.mkEnableOption "macOS /Library/Java/JavaVirtualMachines symlink";
    package = lib.mkOption {type = lib.types.package;};
    targetPath = lib.mkOption {
      type = lib.types.str;
      default = "/Library/Java/JavaVirtualMachines/nix-java.jdk";
    };
    bundleIdentifier = lib.mkOption {
      type = lib.types.str;
      default = "org.nixos.openjdk";
    };
  };

  config = lib.mkIf cfg.enable {
    system.activationScripts.extraActivation.text = ''
      echo "linking Java into place..." >&2
      ${lib.getExe' pkgs.coreutils "mkdir"} -p ${lib.escapeShellArg (builtins.dirOf cfg.targetPath)}
      ${lib.getExe' pkgs.coreutils "ln"} -sfnT ${lib.escapeShellArg (toString javaBundle)} ${lib.escapeShellArg cfg.targetPath}
    '';
  };
}
