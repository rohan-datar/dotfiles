{ inputs, ... }:
{
  flake.modules.nixos.rex =
    { pkgs, lib, ... }:
    let
      rex = inputs.rex.packages.${pkgs.stdenv.hostPlatform.system}.rex;
    in
    {
      environment.systemPackages = [ rex ];

      # Personal Unix socket only. The host keeps rdatar's user manager alive.
      systemd.user.services.rex = {
        description = "Rex personal terminal server";
        unitConfig.ConditionUser = "rdatar";
        wantedBy = [ "default.target" ];
        environment.REX_CGROUP_DELEGATED = "1";
        serviceConfig = {
          Type = "notify";
          ExecStart = "${lib.getExe rex} server run";
          Restart = "on-failure";
          RestartSec = "5s";
          # Let Rex save sessions before systemd stops the terminal processes.
          KillMode = "mixed";
          OOMPolicy = "continue";
          Delegate = true;
          DelegateSubgroup = "server";
        };
      };
    };
}
