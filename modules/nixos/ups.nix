{ config, ... }:
let
  topology = config.flake.meta.topology;
  upsName = "cyberpower";
  remoteUser = "upsmon-remote";
  # The main LAN; the SKE UPS (no data port) feeds the switch, so this network stays up
  # during an outage and carries NUT and the wake-up packets.
  lanCidr = "10.10.0.0/19";
  lanBroadcast = "10.10.31.255";

  afterSecrets = {
    after = [ "agenix-install-secrets.service" ];
    wants = [ "agenix-install-secrets.service" ];
  };

  # Each host turns Wake-on-LAN on for its own LAN NIC (ethtool, no renaming involved).
  wakeOnLanModule =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      nic = config.homelab.ups.wakeOnLanInterface;
    in
    {
      options.homelab.ups.wakeOnLanInterface = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Physical LAN NIC to arm for Wake-on-LAN (magic packet).";
      };

      config.systemd.services.wake-on-lan = lib.mkIf (nic != null) {
        description = "Arm Wake-on-LAN on ${nic}";
        wantedBy = [ "multi-user.target" ];
        bindsTo = [ "sys-subsystem-net-devices-${nic}.device" ];
        after = [ "sys-subsystem-net-devices-${nic}.device" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${lib.getExe pkgs.ethtool} -s ${nic} wol g";
        };
      };
    };
in
{
  # UPS monitoring and whole-lab power-cut handling (owner design, 2026-12-20).
  #
  # Power: the CyberPower CST1500SUC (USB to ganymede) feeds ganymede, ceres and callisto. A
  # SKE VL625 with no usable data port feeds everything else (io, europa, router, switch,
  # modem). Both are on the same circuit, so the CyberPower's "on battery" is the signal for
  # the whole lab.
  #
  # Shutdown: after 3 minutes on battery ganymede raises NUT's forced shutdown (FSD). io,
  # europa, callisto and (about 20 s later) ganymede shut down. ceres holds their iSCSI and
  # NFS disks, so it waits until those connections have closed, 4 minutes at most. ganymede's
  # final step tells the CyberPower to switch its outlets off 6 minutes later, and back on
  # once mains is back. The router, switch and modem are never shut down.
  #
  # Restart: hosts on the CyberPower boot from their BIOS "power on after AC loss". Hosts on
  # the SKE never see their power drop in a short outage, so ganymede wakes them over the LAN
  # (Wake-on-LAN) every time it boots; after a long outage that drains the SKE, their BIOS
  # AC setting starts them too.
  flake.modules.nixos.ups-primary =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.homelab.ups;
      upsc = "${config.power.ups.package}/bin/upsc";
      upsmon = "${config.power.ups.package}/sbin/upsmon";
      localPasswordFile = "/var/lib/nut-local/upsmon-local";
      # Hosts ganymede wakes at boot: everything it does not share a UPS with, plus the
      # CyberPower hosts in case their BIOS AC setting is off. Waking a running host is a no-op.
      wakeTargets = {
        io = "68:1d:ef:4a:3d:e8";
        europa = "68:1d:ef:4a:41:52";
        ceres = "c8:ff:bf:03:c0:d0";
        callisto = "10:e7:c6:0e:07:d0";
      };
    in
    {
      imports = [ wakeOnLanModule ];

      options.homelab.ups.timedShutdown = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Shut the lab down after `onBatterySeconds` on battery. Off until every host's BIOS
          powers on after AC loss (and io/europa wake on LAN); until then only the UPS's own
          low-battery signal shuts hosts down.
        '';
      };
      options.homelab.ups.onBatterySeconds = lib.mkOption {
        type = lib.types.ints.positive;
        default = 180;
        description = "Seconds on battery before the whole lab shuts down.";
      };

      config = {
        age.secrets.nut-upsmon-remote.file = ../../secrets/nut-upsmon-remote.age;

        power.ups = {
          enable = true;
          mode = "netserver";
          ups.${upsName} = {
            driver = "usbhid-ups";
            port = "auto";
            description = "CyberPower CST1500SUC (ganymede, ceres, callisto)";
            directives = [
              "vendorid = 0764"
              "productid = 0601"
              # After ganymede's final shutdown step the outlets go off after offdelay and
              # come back after ondelay once mains has returned. CyberPower firmware wants
              # whole minutes, with ondelay > offdelay. offdelay has to cover the slowest
              # host still running then: ceres (waits up to 4 min for its storage clients)
              # or callisto (pods, then up to 3 min for the Home Assistant VM).
              "offdelay = 360"
              "ondelay = 420"
            ];
          };
          upsd.listen = [
            { address = "127.0.0.1"; }
            { address = topology.hosts.ganymede.lanAddress; }
          ];
          users = {
            upsmon-local = {
              passwordFile = localPasswordFile;
              upsmon = "primary";
            };
            ${remoteUser} = {
              passwordFile = config.age.secrets.nut-upsmon-remote.path;
              upsmon = "secondary";
            };
          };
          upsmon.monitor.${upsName} = {
            system = "${upsName}@localhost";
            user = "upsmon-local";
            type = "primary";
          };
          # Long enough for every secondary to see the forced shutdown (they poll every 5 s).
          # Not longer: ceres stays logged in until ganymede's own disks are released.
          upsmon.settings.HOSTSYNC = 15;
        };

        # upsd and upsmon read their passwords at start; on a switch agenix may still be writing.
        systemd.services.upsd = afterSecrets;
        systemd.services.upsmon = afterSecrets;

        # The primary's own login never leaves this host: a random password made on first boot.
        systemd.services.nut-local-password = {
          description = "Create the local NUT upsmon password";
          before = [
            "upsd.service"
            "upsmon.service"
          ];
          requiredBy = [
            "upsd.service"
            "upsmon.service"
          ];
          unitConfig.ConditionPathExists = "!${localPasswordFile}";
          serviceConfig.Type = "oneshot";
          script = ''
            umask 077
            mkdir -p ${dirOf localPasswordFile}
            ${pkgs.openssl}/bin/openssl rand -hex 24 > ${localPasswordFile}
          '';
        };

        # The 3-minute rule. upssched would run as the unprivileged upsmon user, which can't
        # signal upsmon, so a small root service watches ups.status instead.
        systemd.services.ups-timed-shutdown = lib.mkIf cfg.timedShutdown {
          description = "Shut the lab down after ${toString cfg.onBatterySeconds}s on battery";
          after = [
            "upsd.service"
            "upsmon.service"
          ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig.Restart = "always";
          path = [ pkgs.coreutils ];
          script = ''
            onbatt_since=""
            while sleep 5; do
              status=$(${upsc} ${upsName}@localhost ups.status 2>/dev/null || true)
              case " $status " in
                *" OB "*)
                  now=$(date +%s)
                  if [ -z "$onbatt_since" ]; then
                    onbatt_since=$now
                    echo "on battery ($status); lab shutdown in ${toString cfg.onBatterySeconds}s unless power returns"
                  elif [ $((now - onbatt_since)) -ge ${toString cfg.onBatterySeconds} ]; then
                    echo "on battery for ${toString cfg.onBatterySeconds}s: forced shutdown of the lab"
                    exec ${upsmon} -c fsd
                  fi
                  ;;
                *)
                  if [ -n "$onbatt_since" ]; then echo "power back ($status); shutdown cancelled"; fi
                  onbatt_since=""
                  ;;
              esac
            done
          '';
        };

        # After every boot (which, after an outage, means mains is back), wake the hosts on
        # the other UPS. Repeated for a few minutes while the switch and hosts settle.
        systemd.services.lab-wake = {
          description = "Wake the other lab hosts over the LAN";
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          serviceConfig.Type = "oneshot";
          script = ''
            for round in 1 2 3 4 5 6; do
              ${lib.concatStringsSep "\n    " (
                lib.mapAttrsToList (
                  host: mac: "${pkgs.wakeonlan}/bin/wakeonlan -i ${lanBroadcast} ${mac} >/dev/null # ${host}"
                ) wakeTargets
              )}
              sleep 30
            done
          '';
        };

        # Prometheus: battery, load, runtime and status (:9199). Reads need no NUT login.
        services.prometheus.exporters.nut = {
          enable = true;
          nutServer = "127.0.0.1";
        };

        # NUT (3493) from the LAN only: the secondaries and Home Assistant. The exporter from
        # Prometheus (pods) and callisto, like smartctl_exporter.
        networking.firewall.extraCommands = ''
          iptables -A nixos-fw -p tcp -s ${lanCidr} --dport 3493 -j nixos-fw-accept
          iptables -A nixos-fw -p tcp -s ${topology.hosts.callisto.lanAddress} --dport 9199 -j nixos-fw-accept
          iptables -A nixos-fw -p tcp -s 10.42.0.0/16 --dport 9199 -j nixos-fw-accept
        '';
      };
    };

  flake.modules.nixos.ups-secondary =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      storageClients = map (host: topology.hosts.${host}.lanAddress) [
        "ganymede"
        "io"
        "europa"
        "callisto"
      ];
      # Two clear checks in a row, so a client reconnecting in between is not missed.
      shutdownAfterStorageClients = pkgs.writeShellApplication {
        name = "shutdown-after-storage-clients";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.iproute2
          config.systemd.package
        ];
        text = ''
          deadline=$((SECONDS + 240))
          clear=0
          while [ "$SECONDS" -lt "$deadline" ]; do
            if connections=$(ss -Htn state established '( sport = :3260 or sport = :2049 )') \
              && ! grep -qwF ${
                lib.concatMapStringsSep " " (ip: "-e ${ip}") storageClients
              } <<<"$connections"; then
              clear=$((clear + 1))
              if [ "$clear" -ge 2 ]; then break; fi
            else
              clear=0
            fi
            sleep 5
          done
          if [ "$clear" -ge 2 ]; then
            echo "storage clients are gone after ''${SECONDS}s; shutting down"
          else
            echo "storage clients still connected after ''${SECONDS}s; shutting down anyway"
          fi
          shutdown now
        '';
      };
    in
    {
      imports = [ wakeOnLanModule ];

      options.homelab.ups.waitForStorageClients = lib.mkEnableOption "shutting down only after the other servers have released their iSCSI and NFS disks";

      config = {
        age.secrets.nut-upsmon-remote.file = ../../secrets/nut-upsmon-remote.age;

        systemd.services.upsmon = afterSecrets;

        power.ups = {
          enable = true;
          mode = "netclient";
          upsmon.monitor.${upsName} = {
            system = "${upsName}@${topology.hosts.ganymede.lanAddress}";
            user = remoteUser;
            passwordFile = config.age.secrets.nut-upsmon-remote.path;
            type = "secondary";
          };
          upsmon.settings.SHUTDOWNCMD = lib.mkIf config.homelab.ups.waitForStorageClients (
            lib.getExe shutdownAfterStorageClients
          );
        };
      };
    };
}
