{
  writeShellApplication,
  go-crx3,
  age,
}:
writeShellApplication {
  name = "chromium-pack-crx";
  runtimeInputs = [go-crx3 age];
  text = ''
    age_args=()
    for id in "''${@:4}"; do
      age_args+=(-i "$id")
    done
    crx3 pack "$1" -p <(age --decrypt "''${age_args[@]}" "$2") -o "$3"
  '';
}
