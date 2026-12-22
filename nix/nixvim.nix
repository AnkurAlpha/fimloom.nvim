{ config, lib, pkgs, ... }:

let
  cfg = config.plugins.fimloom;
in
{
  options.plugins.fimloom = {
    enable = lib.mkEnableOption "FIMLoom inline completion";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ./package.nix { };
      defaultText = lib.literalExpression "pkgs.callPackage ./package.nix { }";
      description = "FIMLoom Neovim plugin package.";
    };

    settings = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Options passed to require('fimloom').setup.";
    };
  };

  config = lib.mkIf cfg.enable {
    extraPlugins = [ cfg.package ];
    extraPackages = [ pkgs.curl ];
    extraConfigLua = ''
      require("fimloom").setup(${lib.nixvim.lua.toLua' { removeEmptyAttrValues = false; } cfg.settings})
    '';
  };
}
