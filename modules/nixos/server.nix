{ inputs, self, ... }:
{
  flake.modules.nixos.server =
    {
      pkgs,
      lib,
      ...
    }:
    let
      inherit (pkgs.stdenv.hostPlatform) system;
      rex = inputs.rex.packages.${system}.rex;
    in
    {
      services.openssh = {
        enable = true;
        # Each host opens port 22 on its LAN interface only.
        openFirewall = false;
      };

      services.fail2ban.enable = true;

      # Mitigate systemd-ssh-generator local socket exposure.
      # https://www.openwall.com/lists/oss-security/2025/12/28/4
      systemd.generators.systemd-ssh-generator = "/dev/null";
      systemd.sockets.sshd-unix-local.enable = lib.mkForce false;
      systemd.sockets.sshd-vsock.enable = lib.mkForce false;

      # Personal Rex server over SSH. No shared account or network listener.
      # Keep the user manager alive after the last SSH client disconnects.
      users.users.rdatar = {
        linger = true;
        openssh.authorizedKeys.keys = [
          "ecdsa-sha2-nistp384 AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBGe5SVvHJdHmWRKuI8GJvqPHm51mlmrrA539P2qdPTxcyqhR1C9myEXfKPhBkzsa52b+wrZfCP77QVJHPQHBsvRHeR4lPQ4lfymPCkLplztL2SzpschBsBVwQyiisqCgGA== rex@iPhone"
        ];
      };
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

      environment.systemPackages = [
        rex
        pkgs.gcc
        pkgs.curl
        pkgs.cifs-utils
        inputs.editorconfig.packages.${system}.nvim-minimal
        # Server editors must not pull in workstation toolchains such as TeX.
        inputs.editorconfig.packages.${system}.helix-minimal
        # Graphical hosts install wrapped direnv through Home Manager.
        (lib.hiPrio self.packages.${system}.direnv)
      ];
    };
}
