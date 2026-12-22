{
  description = "FIMLoom.nvim Neovim plugin";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      fimloom = pkgs.callPackage ./nix/package.nix { };
    in
    {
      checks.${system}.smoke = pkgs.runCommand "fimloom-smoke" {
        nativeBuildInputs = [ pkgs.neovim ];
        FIMLOOM_PLUGIN = "${fimloom}";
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

      nixvimModules.default = import ./nix/nixvim.nix;

      packages.${system} = {
        default = fimloom;
        fimloom-nvim = fimloom;
      };
    };
}
