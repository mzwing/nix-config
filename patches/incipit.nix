{
  # caelyreth/incipit bumped ekesti.dev/etch past d0896850 without refreshing vendorHash or matching etch's removal of loose resized PNGs; drop once upstream updates nix/package.nix
  mzwing.patches.incipit = final: prev: {
    incipit =
      if prev.incipit.vendorHash != "sha256-9NI77JasYjxiVOZbKTMdFgoGGXtgmNgh3sGQN1gUk1E="
      then prev.incipit
      else
        prev.incipit.overrideAttrs (old: {
          vendorHash = "sha256-XiPZJwUVHx/9epC3C/cgNFqYchn/i1aHK/i7DMc3rGs=";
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
}
