{
  python3,
  writeShellApplication,
}:
writeShellApplication {
  name = "browser-extensions";
  runtimeInputs = [python3];
  text = ''exec python3 ${./browser_extensions.py} "$@"'';
}
