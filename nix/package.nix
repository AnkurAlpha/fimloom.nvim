{
  lib,
  vimUtils,
}:

vimUtils.buildVimPlugin {
  pname = "fimloom-nvim";
  version = "unstable-3d538fe-dirty";

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../lua
      ../plugin
      ../doc
      ../LICENSE
    ];
  };

  # curl must be on Neovim's PATH at runtime.
  # The inference server and model are managed separately.
  meta = {
    description = "Local-first inline code completion for Neovim";
    homepage = "https://github.com/AnkurAlpha/fimloom.nvim";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
  };
}
