{
  # Upstream caps unpicked providers at 24 exposed models (const manyModels = 24) and slices the editor to 24 without a setting; drop once upstream removes or gates the cap
  mzwing.patches.magpie = final: prev: let
    isDarwin = final.stdenv.hostPlatform.isDarwin;
    python = final.lib.getExe final.python3;
    rcodesign = final.lib.getExe final.rcodesign;
    patchScript = ../internal/_scripts/patch_magpie_models.py;
    entitlements = final.writeText "magpie.entitlements" ''
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0">
      <dict>
        <key>com.apple.security.automation.apple-events</key>
        <true/>
      </dict>
      </plist>
    '';
  in {
    magpie-cli = prev.magpie-cli.overrideAttrs (old: {
      postInstall =
        (old.postInstall or "")
        + ''
          chmod u+w "$out/bin/magpie"
          ${python} ${patchScript} "$out/bin/magpie"
        ''
        + final.lib.optionalString isDarwin ''
          ${rcodesign} sign "$out/bin/magpie"
        '';
    });

    magpie = prev.magpie.overrideAttrs (old: {
      postInstall =
        (old.postInstall or "")
        + (
          if isDarwin
          then ''
            chmod -R u+w "$out/Applications/magpie.app"
            ${python} ${patchScript} "$out/Applications/magpie.app/Contents/MacOS/magpie"
            rm -rf "$out/Applications/magpie.app/Contents/_CodeSignature" "$out/Applications/magpie.app/Contents/CodeResources"
            ${rcodesign} sign --code-signature-flags runtime --entitlements-xml-file ${entitlements} "$out/Applications/magpie.app"
          ''
          else ''
            chmod u+w "$out/libexec/magpie/magpie"
            ${python} ${patchScript} "$out/libexec/magpie/magpie"
          ''
        );
    });
  };
}
