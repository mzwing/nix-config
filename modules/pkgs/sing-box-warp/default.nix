{writers}: writers.writePython3Bin "sing-box-warp" {flakeIgnore = ["E501"];} (builtins.readFile ./sing_box_warp.py)
