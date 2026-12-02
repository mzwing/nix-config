{writers}:
writers.writePython3 "magpie-verify" {
  flakeIgnore = [
    "E501"
    "W503"
  ];
} (builtins.readFile ./magpie_verify.py)
