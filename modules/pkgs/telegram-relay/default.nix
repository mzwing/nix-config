{writers}:
writers.writePython3Bin "telegram-relay" {
  flakeIgnore = [
    "E501"
    "W503"
  ];
} (builtins.readFile ./telegram_relay.py)
