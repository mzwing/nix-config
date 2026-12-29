darwin_host := "mzwing-MacBook-Pro"
cnb_repo := "MZWNET/nix-config"
repo_dir := justfile_directory()

flake_ref := "."

# agenix only looks for ~/.ssh/id_rsa and ~/.ssh/id_ed25519 on its own, and this is neither: it decrypts secrets and logs into nothing.
age_identity := "~/.ssh/agenix"

default:
  @just --list

[group('darwin')]
darwin-hosts:
  @nix --accept-flake-config --quiet eval --raw {{flake_ref}}#darwinConfigurations \
    --apply 'configs: (builtins.concatStringsSep "\n" (builtins.attrNames configs)) + "\n"'

# Pass `debug` to add --show-trace --verbose.
[group('darwin')]
darwin host=darwin_host debug='':
  bash scripts/darwin-rebuild.sh '{{host}}' '{{debug}}'

[group('nixos')]
nixos-hosts:
  @nix --accept-flake-config --quiet eval --raw {{flake_ref}}#nixosConfigurations \
    --apply 'configs: (builtins.concatStringsSep "\n" (builtins.attrNames configs)) + "\n"'

# Rebuild this NixOS host locally; pass `debug` for --verbose --debug
[group('nixos')]
nixos action='switch' debug='' host='':
  bash scripts/nixos-rebuild.sh '{{flake_ref}}' '{{action}}' '{{debug}}' '{{host}}'

# Push this flake to a remote host and rebuild there; pass `debug` for --verbose --debug
[group('nixos')]
nixos-remote host target action='switch' debug='':
  bash scripts/nixos-remote-rebuild.sh '{{flake_ref}}' '{{host}}' '{{target}}' '{{action}}' '{{debug}}'

[group('nixos')]
nixos-anywhere-preflight target:
  bash scripts/nixos-anywhere-preflight.sh '{{target}}'

# Extra flags go to nixos-anywhere as is, e.g. --no-reboot or --kexec <tarball>.
[group('nixos')]
nixos-anywhere host target *flags:
  nix run {{flake_ref}}#nixos-anywhere -- \
    --flake {{flake_ref}}#{{host}} \
    --target-host {{target}} \
    --build-on remote \
    --copy-host-keys \
    --generate-hardware-config nixos-generate-config {{repo_dir}}/hosts/nixos/{{host}}/_hardware.nix \
    {{flags}}

# Build a host's NixOS on a Debian or Ubuntu machine with Docker and passwordless sudo, then boot it there under systemd-nspawn; `just nixos-remote` takes over afterwards
[group('nixos')]
nspawn-install host target machines_dir='/var/lib/machines':
  bash scripts/nspawn-install.sh '{{flake_ref}}' '{{host}}' '{{target}}' '{{machines_dir}}'

# Wake or start the InstaBox sandbox if needed, rebuild mzwing-instabox once SSH stabilizes, and re-suspend if it was sleeping
[group('nixos')]
instabox action='switch' debug='' sandbox='':
  bash scripts/instabox-rebuild.sh '{{flake_ref}}' '{{action}}' '{{debug}}' '{{sandbox}}'

# Trigger the mzwing-cnb image build pipeline on CNB
[group('nixos')]
cnb *flags:
  @cnb run rerun -R '{{cnb_repo}}' -b master -e api_trigger_image -T 'Build image' {{ if flags == "" { "-q '(.buildLogUrl | select(length > 0)) // \"https://cnb.cool/" + cnb_repo + "/-/build/logs/\\(.sn)\"'" } else { flags } }}

[group('home')]
home-hosts:
  @nix --accept-flake-config --quiet eval --raw {{quote(flake_ref)}}#homeConfigurations \
    --apply 'configs: (builtins.concatStringsSep "\n" (builtins.attrNames configs)) + "\n"'

# Build and activate a standalone Home Manager host locally; pass `debug` for --verbose --debug
[group('home')]
home action='switch' debug='' host='':
  bash scripts/home-rebuild.sh {{quote(flake_ref)}} {{quote(action)}} {{quote(debug)}} {{quote(host)}}

# Push this flake to a remote host and activate its standalone Home Manager profile there; pass `debug` for --verbose --debug
[group('home')]
home-remote host target action='switch' debug='':
  bash scripts/home-remote-rebuild.sh {{quote(flake_ref)}} {{quote(host)}} {{quote(target)}} {{quote(action)}} {{quote(debug)}}

[group('openwrt')]
openwrt-hosts:
  @nix --accept-flake-config --quiet eval --raw {{flake_ref}}#lib.openwrtHosts \
    --apply 'hosts: (builtins.concatStringsSep "\n" (builtins.attrNames hosts)) + "\n"'

[group('openwrt')]
openwrt-diff host target='' *flags:
  bash scripts/openwrt-deploy.sh '{{flake_ref}}' '{{age_identity}}' '{{host}}' diff '{{target}}' {{flags}}

[group('openwrt')]
openwrt host target='' *flags:
  bash scripts/openwrt-deploy.sh '{{flake_ref}}' '{{age_identity}}' '{{host}}' deploy '{{target}}' {{flags}}

# Names as registry.nix spells them, without the .age suffix that `secret` adds back.
[group('secrets')]
secrets:
  @nix --accept-flake-config --quiet eval --raw --file {{repo_dir}}/secrets/registry.nix \
    --apply 'r: (builtins.concatStringsSep "\n" (builtins.attrNames r)) + "\n"'

# Edit one secret in $EDITOR; saving re-encrypts it to whoever registry.nix says may read it.
[group('secrets')]
secret name:
  cd {{repo_dir}}/secrets && agenix -e {{name}}.age -i {{age_identity}}

# Re-encrypt every secret. Run after changing recipients or adding a host.
[group('secrets')]
rekey:
  cd {{repo_dir}}/secrets && agenix --rekey -i {{age_identity}}

# Passwords and keys in the shapes sing-box inbounds take.
[group('sing-box')]
password-gen subcommand='' *args:
  bash scripts/password-gen.sh '{{subcommand}}' {{args}}

[group('nix')]
flake-check:
  nix flake check --show-trace {{flake_ref}} --all-systems

# What CI would build and cache.
[group('nix')]
ci-targets:
  @nix eval --json .#legacyPackages.x86_64-linux.ci.targets | jq

# Every check CI runs, `just flake-check` aside.
[group('lint')]
lint: lint-nix lint-nix-types lint-actions lint-shell lint-python lint-configs lint-environments

[group('lint')]
lint-nix:
  nix fmt -- --check {{flake_ref}}

[group('lint')]
lint-nix-types:
  tix check

[group('lint')]
lint-actions:
  actionlint

# Not shell embedded in Nix packages: shfmt rewrites associative-array subscripts as arithmetic
[group('lint')]
lint-shell:
  git ls-files 'scripts/*.sh' | xargs shfmt --diff
  git ls-files 'scripts/*.sh' | xargs shellcheck

[group('lint')]
lint-python:
  ruff format --check modules/pkgs internal/_pkgs internal/_scripts
  ruff check modules/pkgs internal/_pkgs internal/_scripts
  ty check modules/pkgs internal/_pkgs internal/_scripts

[group('lint')]
lint-configs:
  bash scripts/ci/check-configs.sh

[group('lint')]
lint-environments:
  bash scripts/ci/check-environments.sh

[group('nix')]
show:
  nix flake show --no-write-lock-file {{flake_ref}}

# Re-resolve the pinned skill sources; a rebuild never does.
[group('nix')]
skills-update:
  nix run {{flake_ref}}#skills-sources-lock

# Re-resolve Incipit's Go vendorHash; a rebuild never does
[group('nix')]
incipit-update:
  nix run {{flake_ref}}#incipit-vendor-lock

# Pass the extension's Chrome Web Store or addons.mozilla.org page; the name defaults to the one in its URL.
[group('nix')]
browser-extension-add page *name:
  python3 modules/pkgs/browser-extensions/browser_extensions.py \
    --crx configs/browser/chromium/_data/extensions.json configs/browser/chromium/_data/extensions.lock.json \
    --crx configs/browser/yab/_data/extensions.json configs/browser/yab/_data/extensions.lock.json \
    --zen-extensions configs/browser/zen/_data/extensions.json \
    add '{{page}}' {{name}}

# Re-resolve the pinned Chromium extensions; a rebuild never does.
[group('nix')]
chromium-extensions-update:
  python3 modules/pkgs/browser-extensions/browser_extensions.py \
    --crx configs/browser/chromium/_data/extensions.json configs/browser/chromium/_data/extensions.lock.json \
    update

# Re-resolve the pinned Yab extensions; a rebuild never does
[group('nix')]
yab-extensions-update:
  python3 modules/pkgs/browser-extensions/browser_extensions.py \
    --crx configs/browser/yab/_data/extensions.json configs/browser/yab/_data/extensions.lock.json \
    update

# Re-resolve all pinned CRX extensions across browsers; a rebuild never does
[group('nix')]
browser-extensions-update:
  python3 modules/pkgs/browser-extensions/browser_extensions.py \
    --crx configs/browser/chromium/_data/extensions.json configs/browser/chromium/_data/extensions.lock.json \
    --crx configs/browser/yab/_data/extensions.json configs/browser/yab/_data/extensions.lock.json \
    update

[group('nix')]
up:
  nix flake update

[group('nix')]
upp input:
  nix flake update {{input}}

[group('nix')]
history:
  nix profile history --profile /nix/var/nix/profiles/system

[group('nix')]
repl:
  nix repl -f flake:nixpkgs

[group('nix')]
clean:
  sudo nix profile wipe-history --profile /nix/var/nix/profiles/system --older-than 3d

[group('nix')]
gc:
  sudo nix-collect-garbage --delete-older-than 3d
  nix-collect-garbage --delete-older-than 3d

[group('nix')]
fmt:
  nix fmt

[group('nix')]
gcroot:
  ls -al /nix/var/nix/gcroots/auto/
