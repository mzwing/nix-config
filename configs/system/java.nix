{
  mzwing.configs."system/java" = {
    triggers = [
      "system/java"
      "java"
      "graalvmPackages.graalvm-ce"
    ];
    managesNixPackage = true;
    darwin = {pkgs, ...}: {
      programs.java.macBundle = {
        enable = true;
        package = pkgs.graalvmPackages.graalvm-ce;
        bundleIdentifier = "org.nixos.java";
      };
    };
    home = {pkgs, ...}: {
      programs.java = {
        enable = true;
        package = pkgs.graalvmPackages.graalvm-ce;
      };
    };
  };
}
