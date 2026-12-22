{ nixvim }:

let
  system = "x86_64-linux";
  pkgs = import nixvim.inputs.nixpkgs { inherit system; };
  inherit (pkgs) lib;
  defaultPackage = pkgs.callPackage ./package.nix { };
  overridePackage = defaultPackage.overrideAttrs (_: {
    pname = "fimloom-test-override";
  });

  pre = ''
    _G.fimloom_test = { calls = 0, probes = 0 }
    if vim.env.FIMLOOM_TEST_CASE ~= "disabled" then
      local api = require("fimloom")
      local providers = require("fimloom.providers")
      providers.health = function(_, callback)
        _G.fimloom_test.probes = _G.fimloom_test.probes + 1
        callback({ ok = false, error = { message = "offline in test" } })
        return { cancel = function() return false end }
      end
      local setup = api.setup
      api.setup = function(settings)
        _G.fimloom_test.calls = _G.fimloom_test.calls + 1
        _G.fimloom_test.settings = vim.deepcopy(settings)
        return setup(settings)
      end
      vim.notify = function() end
    end
  '';

  hasPackage = packages: package:
    lib.any (p: lib.isDerivation p && toString p == toString package) packages;

  mkCase = { name, enable, package ? defaultPackage, settings ? { } }:
    let
      evaluated = nixvim.lib.evalNixvim {
        inherit system;
        modules = [
          ./nixvim.nix
          {
            nixpkgs.pkgs = pkgs;
            plugins.fimloom = { inherit enable package settings; };
            extraConfigLuaPre = pre;
          }
        ];
      };
      cfg = evaluated.config;
    in
    assert hasPackage cfg.extraPlugins package == enable;
    assert hasPackage cfg.extraPackages pkgs.curl == enable;
    assert name != "override" || !(hasPackage cfg.extraPlugins defaultPackage);
    cfg.build.package;

  cases = {
    disabled = mkCase { name = "disabled"; enable = false; };
    enabled = mkCase { name = "enabled"; enable = true; };
    settings = mkCase {
      name = "settings";
      enable = true;
      settings = {
        completion.debounce_ms = 321;
        completion.context.filetypes.allow = [ "lua" "nix" ];
        server.auto_start = false;
        server.command = [ "fimloom-test-server-must-not-run" ];
      };
    };
    override = mkCase {
      name = "override";
      enable = true;
      package = overridePackage;
    };
  };
in
assert toString overridePackage != toString defaultPackage;
pkgs.runCommand "fimloom-nixvim-checks" { } ''
  set -eu
  export HOME="$TMPDIR/home"
  export XDG_CONFIG_HOME="$HOME/config"
  export XDG_DATA_HOME="$HOME/data"
  export XDG_STATE_HOME="$HOME/state"
  export XDG_CACHE_HOME="$HOME/cache"
  export FIMLOOM_EXPECTED_CURL="${pkgs.curl}/bin/curl"
  unset NVIM_APPNAME VIMINIT EXINIT LUA_PATH LUA_CPATH
  mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME"
  cd "$HOME"
  ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: package: ''
    echo "Testing ${name}"
    FIMLOOM_TEST_CASE=${name} ${package}/bin/nvim --headless -i NONE -n \
      -c 'lua dofile("${./nixvim-check.lua}")' -c 'qa!'
  '') cases)}
  touch "$out"
''
