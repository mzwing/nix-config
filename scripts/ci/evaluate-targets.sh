#!/usr/bin/env bash
# Every source-built package this repository caches, for mzwing/nix-actions' distributed-build workflow
set -euo pipefail

# Same contents whichever system you read it from; this job runs on x86_64-linux
nix eval --json '.#legacyPackages.x86_64-linux.ci.targets' >"$1"
