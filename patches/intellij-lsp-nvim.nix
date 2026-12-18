{
  # nixpkgs pins predate NVIMLSP-30's Neovim 0.13 fixes (2026-12-17); drop once both nixpkgs inputs pass 0-unstable-2026-12-17
  mzwing.patches.intellij-lsp-nvim = final: prev: {
    vimPlugins = prev.vimPlugins.extend (_: vprev: {
      intellij-lsp-nvim =
        if prev.lib.versionAtLeast vprev.intellij-lsp-nvim.version "0-unstable-2026-12-17"
        then vprev.intellij-lsp-nvim
        else
          vprev.intellij-lsp-nvim.overrideAttrs (old: let
            version = "0-unstable-2026-12-17";
          in {
            inherit version;
            name = "vimplugin-${old.pname}-${version}";
            src = final.fetchFromGitHub {
              owner = "JetBrains";
              repo = "intellij-lsp.nvim";
              rev = "187e954049d53275ffa10036111684380f8d6b03";
              hash = "sha256-W2LwRIvTkkXglsTdflt7xSyaej5tt6fMHSJYPWi2yKs=";
            };
          });
    });
  };
}
