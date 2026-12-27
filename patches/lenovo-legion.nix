{
  # Upstream setup.cfg names the package legion_linux while nixpkgs sets pname = "lenovo-legion-app", failing pythonMetadataCheckPhase; drop once nixpkgs aligns pname or disables the check
  mzwing.patches.lenovo-legion = final: prev: {
    lenovo-legion =
      if prev.lenovo-legion.pname == "lenovo-legion-app" && !(prev.lenovo-legion.dontCheckPythonMetadata or false)
      then
        prev.lenovo-legion.overridePythonAttrs {
          dontCheckPythonMetadata = true;
        }
      else prev.lenovo-legion;
  };
}
