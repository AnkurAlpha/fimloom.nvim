{
  description = "FIMLoom.nvim Neovim plugin";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { self, nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      fimloom = pkgs.callPackage ./nix/package.nix { };
      smokeCheck = name: package: pkgs.runCommand name {
        nativeBuildInputs = [ pkgs.neovim ];
        FIMLOOM_PLUGIN = "${package}";
      } ''
        set -eu
        export HOME="$TMPDIR/fimloom-home"
        export XDG_CONFIG_HOME="$HOME/config"
        export XDG_DATA_HOME="$HOME/data"
        export XDG_STATE_HOME="$HOME/state"
        export XDG_CACHE_HOME="$HOME/cache"
        unset NVIM_APPNAME VIMINIT EXINIT LUA_PATH LUA_CPATH
        mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" \
          "$XDG_STATE_HOME" "$XDG_CACHE_HOME"
        cd "$HOME"
        nvim --headless -u NONE -i NONE -n -l ${./nix/smoke.lua}
        touch "$out"
      '';
      overlayPkgs = pkgs.extend self.overlays.default;
    in
    {
      overlays.default = final: prev: {
        vimPlugins = prev.vimPlugins // {
          fimloom-nvim = final.callPackage ./nix/package.nix { };
        };
      };

      checks.${system} = {
        smoke = smokeCheck "fimloom-smoke" fimloom;
        overlay =
          assert builtins.all
            (name: builtins.hasAttr name overlayPkgs.vimPlugins)
            (builtins.attrNames pkgs.vimPlugins);
          assert overlayPkgs.vimPlugins.plenary-nvim.drvPath == pkgs.vimPlugins.plenary-nvim.drvPath;
          assert overlayPkgs.vimPlugins.fimloom-nvim.drvPath == fimloom.drvPath;
          smokeCheck "fimloom-overlay-smoke" overlayPkgs.vimPlugins.fimloom-nvim;
      };

      nixvimModules.default = import ./nix/nixvim.nix;

      packages.${system} = {
        default = fimloom;
        fimloom-nvim = fimloom;
      };
    };
}
