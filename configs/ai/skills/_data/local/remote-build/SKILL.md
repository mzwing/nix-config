---
name: remote-build
description: Select, connect to, size, and clean up remote build and test workspaces (CNB, InstaBox, and mzwing-matrix), plus handle macOS/Xcode-only builds. Load whenever compiling or testing non-trivial or native projects outside local pure-Node.js exceptions.
---

# Remote builds

- If already running inside `mzwing-instabox` or `mzwing-cnb` (`*@cnb.space`), run builds and tests directly there; otherwise sync local edits to one of the remote targets below, run checks, pull back updated lockfiles or needed artifacts, and report actual command outputs faithfully.
- **CNB (`cnb`, `mzwing-cnb`)**: scales from `2C4G` up to `64C128G` (`--cpus`, which defaults to `8` when omitted) across intermediate tiers. Monthly workspace credits easily cover `64` CPUs on every run and the user's time matters far more than free credits, so pick high-core tiers (such as `32` or `64` CPUs) for compilation instead of waiting on `8` CPUs. Prefer CNB for disk-heavy or CPU-heavy builds. CNB runs on Mainland China networking and takes time to finish starting up; always obtain the direct connection address from the `cnb` CLI rather than connecting over Tailscale so heavy traffic stays off relay servers.
- **InstaBox (`instabox`, `mzwing-instabox`)**: single persistent `4C8G` sandbox (`16G` outer Ubuntu `/` with `4G` swap + `20G` persistent `/data`); wake or resume `mzwing-instabox` rather than creating a new sandbox. The NixOS environment runs inside a `systemd-nspawn` container reachable as `root` on SSH port `2222` (port `22` and `instabox exec` land on the outer Ubuntu host). Because `/data` also holds the container's `/nix/store` and `/root`, only a few GiB of free space remain—always clean up build artifacts and temporary files afterwards.
- **Matrix (`mzwing-matrix`)**: available for compilation, though its CPU lacks some instruction-set extensions (so certain Go binaries fail to start there). Always delete build artifacts and temporary files afterwards to free disk space.
- **macOS-only or Xcode-dependent projects**: when running on the user's Mac, ask the user whether local building and testing on the Mac is allowed. If approved, build and test directly on the Mac; if declined, sync the project to an eligible remote build machine, download a macOS SDK there to cross-compile, and pull built artifacts back to the Mac for testing.
