{writers}:
writers.writePython3Bin "sing-box-ssh-probe" {
  flakeIgnore = [
    "E501"
    "W503"
  ];
} (builtins.readFile ./sing_box_ssh_probe.py)
