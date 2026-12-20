{ inputs, ... }:
let
  aiPackages =
    { pkgs, ... }:
    {
      environment.systemPackages = builtins.attrValues {
        inherit (inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system})
          omp
          antigravity-hub
          chatgpt
          ;
        inherit (inputs.albedo.packages.${pkgs.stdenv.hostPlatform.system}) albedo;
        inherit (inputs.albedo.packages.${pkgs.stdenv.hostPlatform.system}) albedo-desktop;
      };
    };
in
{
  flake.modules.nixos.ai = aiPackages;
  flake.modules.darwin.ai = aiPackages;
}
