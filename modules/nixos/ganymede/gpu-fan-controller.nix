_: {
  # P100 blower duty curve on the ARCTIC fan controller (ml350-physical, 2026-12-15).
  # The BFB1012HH blower is plugged into port 10 of an ARCTIC ACFAN00351A
  # (internal USB, hwmon name "arctic_fan", in-kernel driver since 7.3). A fixed
  # knob speed could not be both quiet at idle and safe under load: the slot-6
  # qualification (2026-12-10) measured ~40% -> 78 C abort under sustained load,
  # ~55% -> 70-72 C (79 C on a warm day), ~75% -> 64-65 C, 100% -> 61 C. This
  # service reads nvidia-smi and follows a temperature curve instead: ~25% at
  # idle, 100% by 72 C, settling near 65 C under sustained load. Failures are
  # loud: any stop parks the blower at full duty, systemd restarts the unit and
  # ntfy pages. The OCSD bridge (chassis fans following GPU+15) and the card's
  # own thermal limits remain underneath as independent layers.
  flake.modules.nixos.gpu-fan-controller =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      smi = "${config.hardware.nvidia.package.bin}/bin/nvidia-smi";
      curve = pkgs.writers.writePython3Bin "gpu-fan-curve" { } (builtins.readFile ./gpu-fan-curve.py);
      # Any stop - clean, failed or timed out - parks the blower at full duty.
      failLoud = pkgs.writeShellScript "gpu-fan-fail-loud" ''
        for d in /sys/class/hwmon/hwmon*; do
          if [ "$(cat "$d"/name 2>/dev/null)" = arctic_fan ]; then
            printf 255 > "$d"/pwm10 || true
          fi
        done
      '';
    in
    {
      systemd.services.gpu-fan-curve = {
        description = "P100 blower duty curve on the ARCTIC fan controller";
        wantedBy = [ "multi-user.target" ];
        after = [ "nvidia-persistenced.service" ];
        wants = [ "nvidia-persistenced.service" ];
        environment = {
          NVIDIA_SMI = smi;
          HWMON_NAME = "arctic_fan";
          PWM_PORT = "10";
        };
        # A dead controller leaves iLO holding the fans via the OCSD bridge; page
        # once systemd gives up restarting this unit (template from the auto-upgrade aspect).
        onFailure = [ "ntfy-failure@%n.service" ];
        serviceConfig = {
          Type = "notify";
          ExecStart = lib.getExe curve;
          ExecStopPost = failLoud;
          Restart = "on-failure";
          RestartSec = "3";
          # A loop is ~2 s (nvidia-smi up to 4 s); several missed pings is a hang.
          WatchdogSec = "45";
          MemoryMax = "128M";
          NoNewPrivileges = true;
          # /sys stays writable (API filesystem); deliberately no ProtectKernelTunables.
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          RestrictAddressFamilies = [ "AF_UNIX" ];
        };
      };
    };
}
