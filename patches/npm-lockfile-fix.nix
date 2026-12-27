{
  # Tag v0.1.1 leaves version="0.1.0" in setup.py, failing pythonMetadataCheckPhase; drop once NixOS/nixpkgs#607248 reaches unstable
  mzwing.patches.npm-lockfile-fix = final: prev: {
    npm-lockfile-fix =
      if prev.npm-lockfile-fix.version == "0.1.1" && (prev.npm-lockfile-fix.postPatch or "") == ""
      then
        prev.npm-lockfile-fix.overridePythonAttrs (old: {
          postPatch = ''
            substituteInPlace setup.py \
              --replace-fail 'version="0.1.0"' 'version="${old.version}"'
          '';
        })
      else prev.npm-lockfile-fix;
  };
}
