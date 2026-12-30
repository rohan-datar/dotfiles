{
  config,
  lib,
  pkgs,
  self,
  ...
}:
let
  topology = self.meta.topology;
  nvidia-smi = lib.getExe' config.hardware.nvidia.package "nvidia-smi";
  # The P440ar in HBA mode exposes all three physical disks through SAT.
  # Stable by-id paths avoid probing attached iSCSI PVC devices.
  smartDevices = [
    "/dev/disk/by-id/ata-Fanxiang_S101_128GB_26081394635000016"
    "/dev/disk/by-id/ata-MB1000GCEEK_WCAW31VHVAE2"
    "/dev/disk/by-id/ata-MB1000GCEEK_WCAW36RKNDAF"
  ];
  # The model SSD (disks.nix) is NVMe, so it needs its own smartctl device type.
  nvmeDevice = "/dev/disk/by-id/nvme-TIMETEC_PCIe_3.0_1TB_TAR261002C1E0410";
in
{
  imports = [
    ./hardware-configuration.nix
    ./disks.nix
    ./llama-cpp.nix
    self.modules.nixos.rdatar # admin account + ssh keys
    self.modules.nixos.server # openssh, fail2ban, ragenix, base server tools
    self.modules.nixos.intel-cpu # Xeon E5-2680 v4
    self.modules.nixos.k3s-agent # heavy k3s worker node joined to io
    self.modules.nixos.metrics-agent # node_exporter (:9100) for Prometheus
    self.modules.nixos.gpu-metrics # P100 telemetry via node_exporter textfile (no hwmon/iLO visibility)
    self.modules.nixos.gpu-fan-controller # P100 blower duty curve on the ARCTIC controller (port 10)
    self.modules.nixos.ocsd-thermal-bridge # P100 temperature -> iLO fan control via OCSD (27-PCI 3)
    self.modules.nixos.smart-alerts # SMART journal + email alerts
    self.modules.nixos.auto-upgrade # unattended upgrades
    self.modules.nixos.albedo-ops # albedo VM: observe + deploy-merged-main (tiers)
    self.modules.nixos.mail # msmtp transport for backup failure mail
    self.modules.nixos.onedev-restic # offsite OneDev backup (Storage Box)
    self.modules.nixos.restic-nas-target # on-site repo for ceres k8s volume backups
    self.modules.nixos.ups-primary # CyberPower over USB: NUT server, lab power-cut shutdown, wake-up
  ];

  # Termix: add only this host's public key here, not the private key.
  users.users.rdatar.openssh.authorizedKeys.keys = [
    # ECDSA P-384: Termix's ssh2 has no ML-DSA.
    "ecdsa-sha2-nistp384 AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBM22JUfYpbyOxs21isEzjMhMazG9G+RJTtui9m6EcO0Cy6sfov7POQJ1TrIVDjc/nW555rklsCyc4aNEAfir4jsMh/eRl9OgjdrxtvZ8LtrHoC3nYCpiXyK23o9P/UWegA== ganymede-termix"
  ];

  # The system SSD stalled and was reset twice under load on 2026-12-28. Skip the nightly store-wide
  # read until the disk is replaced (planned after 2027-01-13).
  nix.optimise.automatic = lib.mkForce false;
  # Unpack and compile on the NVMe (disks.nix) instead; only finished store paths go to the system SSD.
  nix.settings.build-dir = "/mnt/models/nix-build";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # iLO 4 Virtual Serial Port (iLO Standard has no post-POST graphical console):
  # `ssh <ilo>` then `vsp`. The VSP is COM2 (ttyS1) by default; RBSU must keep
  # "Virtual Serial Port" on COM2 and "BIOS Serial Console & EMS" at 115200.
  # The last console= is /dev/console; systemd-getty-generator starts
  # serial-getty@ttyS1 for it, and tty0 keeps the local VGA console working.
  boot.kernelParams = [
    "console=tty0"
    "console=ttyS1,115200n8"
  ];

  age.secrets.k3s-token.file = ../../secrets/k3s-token.age;

  services.k3s = {
    serverAddr = "https://${topology.k3sApiAddress}:6443";
    tokenFile = config.age.secrets.k3s-token.path;
  };

  # PVCs live on the Btrfs RAID1 at this path (disks.nix, mounted nofail so the host
  # still boots). Without the mount, local-path would hand pods empty directories on
  # the boot SSD (as happened on 2026-11-06), so k3s must not start without it.
  systemd.services.k3s.unitConfig.RequiresMountsFor = [ "/var/lib/rancher/k3s/storage" ];

  services.prometheus.exporters.smartctl = {
    enable = true; # :9633, scraped only by callisto
    # smartctl_exporter takes "path;type" (not smartctl's "-d" flag).
    devices = map (device: "${device};sat") smartDevices ++ [ "${nvmeDevice};nvme" ];
  };

  services.smartd = {
    autodetect = false;
    devices =
      map (device: {
        inherit device;
        options = "-d sat";
      }) smartDevices
      ++ [
        {
          device = nvmeDevice;
          options = "-d nvme";
        }
      ];
  };

  # Headless NVIDIA Tesla P100 PCIe 16GB (GP100, Pascal) in PCIe Slot 3.
  # NVIDIA 595+ dropped Pascal; the 580 LTSB proprietary driver supports GP100.
  services.xserver.videoDrivers = [ "nvidia" ];
  boot.kernelModules = [
    "nvidia"
    "nvidia_uvm"
  ];
  hardware = {
    graphics.enable = true;
    nvidia = {
      # Stay on the driver that is loaded. Another version only works after a reboot: until then nvidia-smi
      # and CUDA fail, and the power cap, fan control and model server stop with them (2026-12-30).
      # Go back to `branch = "legacy_580"` together with the next planned reboot.
      package = config.boot.kernelPackages.nvidiaPackages.mkDriver {
        version = "580.196.07";
        sha256_64bit = "sha256-CqsFGNtTz3PEEtx/MrvIUMqV6DnYkj0N5L/0LByRac4=";
        openSha256 = "sha256-vCC4RST8aILkEgmM9i29UEyLORLQ5eRvX2LgNypsO4U=";
        settingsSha256 = "sha256-j7ENxh4VYIirMJSVVs2ei+NQULW5an8s4VQEwhVAqhc=";
        persistencedSha256 = "sha256-s7nI5BlnUwwPVoDjdete6B2wjDcoVgDd0UK9aZBrk00=";
      };
      open = false;
      nvidiaSettings = false;
      nvidiaPersistenced = true;
    };
    nvidia-container-toolkit.enable = true;
  };
  environment.systemPackages = [ pkgs.nvtopPackages.nvidia ];

  # Cap the passive P100 at 140 W (full 250 W board power triggers thermal throttling
  # in the ML350 Gen9 chassis). Paired with ocsd-thermal-bridge for iLO fan control.
  systemd.services.nvidia-power-cap = {
    description = "Tesla P100 power cap (140 W)";
    wantedBy = [ "multi-user.target" ];
    after = [ "nvidia-persistenced.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    # -pm 1 is idempotent alongside nvidia-persistenced. Re-applied on boot; a
    # future refinement could re-apply on nvidia module (re)load via udev.
    script = ''
      ${nvidia-smi} -pm 1
      ${nvidia-smi} -pl 140
    '';
  };

  # Keep the LAN bridge (from the retired pallas microVM) L2-only for transit frames, as on callisto:
  # k3s-node loads br_netfilter, but bridged guest traffic must not go through
  # Kubernetes/Cilium's IP FORWARD hooks. The guest runs its own firewall.
  boot.kernel.sysctl = {
    "net.bridge.bridge-nf-call-iptables" = 0;
    "net.bridge.bridge-nf-call-ip6tables" = 0;
  };

  networking = {
    hostName = "ganymede";
    # ens1f0 is now a bridge port; br0 carries the host IP (and k3s nodeIP stays
    # 10.10.1.15). The kernel bridge takes the lowest port MAC, i.e. ens1f0's.
    bridges.br0 = {
      interfaces = [ "ens1f0" ];
      rstp = false;
    };
    # Pin the bridge to ens1f0's MAC so a lower-addressed tap joining later can't
    # change the host's L2 identity (router ARP, VIP announcements). Read 2026-11-22.
    interfaces.br0.macAddress = "14:02:ec:89:da:c0";
    interfaces.br0.ipv4.addresses = [
      {
        address = topology.hosts.ganymede.lanAddress;
        prefixLength = 19;
      }
    ];
    defaultGateway = {
      address = topology.gatewayAddress;
      interface = "br0";
    };
    nameservers = [ topology.gatewayAddress ];
    # SSH and node_exporter on the 10GbE LAN bridge.
    firewall.interfaces.br0.allowedTCPPorts = [
      22
      9100
    ];
    # smartctl_exporter (:9633): native Prometheus plus Cilium-filtered scrapers.
    firewall.extraCommands = ''
      iptables -A nixos-fw -p tcp -s ${topology.hosts.callisto.lanAddress} --dport 9633 -j nixos-fw-accept
      iptables -A nixos-fw -p tcp -s 10.42.0.0/16 --dport 9633 -j nixos-fw-accept
    '';
  };

  system.stateVersion = "25.11";
}
