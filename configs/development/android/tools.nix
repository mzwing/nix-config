{
  mzwing.configs."development/android/tools" = {
    system = {pkgs, ...}: {
      environment.systemPackages = with pkgs; [
        android-tools
        payload-dumper-go
        samloader-rs
        scrcpy
      ];
    };
  };
}
