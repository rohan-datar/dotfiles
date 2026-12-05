{ lib, ... }:
let
  mkVariables = flakeDir: {
    environment.variables = {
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
