{ config, lib, ... }:
let
  inherit (config.flake.meta) defaults;

  mkVariables = flakeDir: {
    environment.variables = {
      EDITOR = defaults.editor;
      SYSTEMD_PAGERSECURE = "true";
      FLAKE = lib.mkDefault flakeDir;
      NH_FLAKE = lib.mkDefault flakeDir;
    };
  };
in
{
  flake.modules.nixos.variables = mkVariables "/home/rdatar/nix";
  flake.modules.darwin.variables = mkVariables "/Users/rohandatar/nix";
}
