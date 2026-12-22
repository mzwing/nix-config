{inputs, ...}: let
  goModHash = builtins.hashFile "sha256" "${inputs.incipit}/go.mod";
  goSumHash = builtins.hashFile "sha256" "${inputs.incipit}/go.sum";
  lock = builtins.fromJSON (builtins.readFile ./_data/incipit.lock.json);
in {
  # caelyreth/incipit bumps ekesti.dev/etch without refreshing nix/package.nix's vendorHash or matching etch's removal of loose resized PNGs; drop once upstream updates nix/package.nix
  mzwing.patches.incipit = final: prev: {
    incipit = prev.incipit.overrideAttrs (old: {
      vendorHash =
        if lock.goModHash == goModHash && lock.goSumHash == goSumHash
        then lock.vendorHash
        else prev.incipit.vendorHash;
      postBuild =
        (old.postBuild or "")
        + ''
          for d in dist/linux-*; do
            if [ -f "$d/incipit.png" ] && [ ! -f "$d/incipit-256x256.png" ]; then
              ar p "$d"/incipit_*.deb data.tar.gz | tar -xz -C "$TMPDIR" ./usr/share/icons/hicolor
              cp "$TMPDIR/usr/share/icons/hicolor/256x256/apps/incipit.png" "$d/incipit-256x256.png"
              cp "$TMPDIR/usr/share/icons/hicolor/512x512/apps/incipit.png" "$d/incipit-512x512.png"
            fi
          done
        '';
    });
  };

  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: {
    apps.incipit-vendor-lock = {
      type = "app";
      meta.description = "Re-resolve Incipit's Go vendorHash into patches/_data/incipit.lock.json.";
      program = "${pkgs.writeShellApplication {
        name = "incipit-vendor-lock";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gnused
          pkgs.jq
          pkgs.nix
        ];
        text = ''
          lock_file="patches/_data/incipit.lock.json"
          if [ -f "$lock_file" ] && jq -e --arg mod "${goModHash}" --arg sum "${goSumHash}" \
            '.goModHash == $mod and .goSumHash == $sum' "$lock_file" >/dev/null; then
            exit 0
          fi

          # Use fakeHash because a stale vendorHash can falsely hit a cached go-modules path of the same version
          expr='v: ((import ${inputs.incipit}/nix/package.nix { pkgs = import ${pkgs.path} { system = "${system}"; }; }).overrideAttrs { vendorHash = v; }).goModules'
          build_output="$(nix --extra-experimental-features nix-command build --no-link --impure --expr "($expr) \"${lib.fakeHash}\"" 2>&1 || true)"
          vendor_hash="$(sed -nE 's/.*got:[[:space:]]+(sha256-[A-Za-z0-9+/=]+).*/\1/p' <<<"$build_output" | tail -n 1)"
          if [ -z "$vendor_hash" ]; then
            printf '%s\n' "$build_output" >&2
            exit 1
          fi

          nix --extra-experimental-features nix-command build --no-link --impure --expr "($expr) \"$vendor_hash\""
          jq -S -n \
            --arg goModHash "${goModHash}" \
            --arg goSumHash "${goSumHash}" \
            --arg vendorHash "$vendor_hash" \
            '{$goModHash, $goSumHash, $vendorHash}' >"$lock_file"
        '';
      }}/bin/incipit-vendor-lock";
    };
  };
}
