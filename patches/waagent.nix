{
  # Upstream setup.py names the package WALinuxAgent while nixpkgs sets pname = "waagent", failing pythonMetadataCheckPhase; drop once NixOS/nixpkgs#608011 aligns pname or disables the check
  mzwing.patches.waagent = final: prev: {
    waagent =
      if prev.waagent.pname == "waagent" && !(prev.waagent.dontCheckPythonMetadata or false)
      then
        prev.waagent.overridePythonAttrs {
          dontCheckPythonMetadata = true;
        }
      else prev.waagent;
  };
}
