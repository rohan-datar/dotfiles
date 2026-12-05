{ self, lib, ... }:
let
  arcMax = 16 * 1024 * 1024 * 1024; # 16 GiB
  topology = self.meta.topology;
in
{
  imports = [
    ./hardware-configuration.nix
    ./disks.nix
    self.modules.nixos.rdatar # your admin account + ssh keys
    self.modules.nixos.server # openssh, fail2ban, ragenix, base server tools
    self.modules.nixos.intel-cpu # N100
    self.modules.nixos.k3s-joining-server # tainted, embedded etcd + API
    self.modules.nixos.nas-zfs
    self.modules.nixos.nas-samba
    self.modules.nixos.nas-nfs
    self.modules.nixos.nas-iscsi # k3s durable storage tier (ADR 0014)
    self.modules.nixos.nas-k8s-volume-backup # zvol clone → restic (Storage Box + ganymede)
    self.modules.nixos.nas-snapshots
    self.modules.nixos.mail # msmtp transport for the two aspects below
    self.modules.nixos.nas-alerts
    self.modules.nixos.nas-restic # offsite documents backup (Storage Box)
    self.modules.nixos.metrics-agent
    self.modules.nixos.nas-metrics # zfs + smartctl exporters
    self.modules.nixos.auto-upgrade # unattended upgrades
    self.modules.nixos.albedo-ops # albedo VM: observe + deploy-merged-main (tiers)
  ];

  # Termix: add only this host's public key here, not the private key.
  users.users.rdatar.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILIg+/4BKXGCepaFElPicq5L0yfeuCoE7C4uZt2sTod7 ceres-termix"
  ];

  # Match the UID/GID rdatar had on TrueNAS so ownership of existing pool data
  # (written over SMB as uid/gid 3001) stays correct. Other hosts keep uid 1000.
  users.users.rdatar = {
    uid = 3001;
    group = "rdatar";
    extraGroups = [ "media" ];
  };
  users.groups.rdatar.gid = 3001;

  services.k3s = {
    # PreferNoSchedule (owner, 2026-12-05, after the 32 GiB upgrade): apps normally land on
    # the workers, but ceres can take pods when they have no room (e.g. a worker is down).
    # k3s applies --node-taint only at first registration: change the live taint with kubectl.
    extraFlags = lib.mkAfter [ "--node-taint=node-role.kubernetes.io/control-plane=:PreferNoSchedule" ];
    extraKubeletConfig = {
      # 32 GiB: 16 GiB ZFS ARC + ~2 GiB NAS services (Samba, NFS, LIO, exporters) are the
      # system share; k3s server (etcd + apiserver, ~2.3 GiB observed) is the kube share.
      # Leaves ~10 GiB allocatable for pods.
      systemReserved = {
        cpu = "1000m";
        memory = "18Gi";
      };
      kubeReserved = {
        cpu = "500m";
        memory = "3Gi";
      };
    };
  };
  services.keepalived.vrrpInstances.k3s-api = {
    interface = "enp2s0";
    priority = 120;
  };

  networking = {
    hostName = "ceres";
    # Required by ZFS; arbitrary but must stay stable for this host.
    hostId = "9796c885";
    interfaces = {
      # LAN (2.5G), matches current NAS IP so Caddy/homepage upstreams don't change.
      enp2s0.ipv4.addresses = [
        {
          address = topology.hosts.ceres.lanAddress;
          prefixLength = 19;
        }
      ];
    };
    defaultGateway = {
      address = topology.gatewayAddress;
      interface = "enp2s0";
    };
    nameservers = [ topology.gatewayAddress ];
    # SSH, plus the node (9100), zfs (9134) and smartctl (9633) exporters for
    # the controller's Prometheus. LAN interface only.
    firewall.interfaces.enp2s0.allowedTCPPorts = [
      22
      9100
      9134
      9633
    ];
  };

  # ZFS ARC cap: 16 GiB of 32 (was 8 GiB of 16). The kernel parameter covers boot; the unit
  # below applies a changed value live on switch, without a reboot.
  boot.kernelParams = [ "zfs.zfs_arc_max=${toString arcMax}" ];
  systemd.services.zfs-arc-max = {
    description = "Apply the ZFS ARC cap (zfs_arc_max) at runtime";
    wantedBy = [ "multi-user.target" ];
    after = [ "zfs-import.target" ];
    restartTriggers = [ (toString arcMax) ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = "echo ${toString arcMax} > /sys/module/zfs/parameters/zfs_arc_max";
  };
  boot.loader.systemd-boot.enable = lib.mkDefault true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Import the existing TrueNAS pool. It is NOT a boot filesystem, so use extraPools.
  boot.zfs.extraPools = [ "data-pool" ];
  # No ZFS root here; don't force-import at boot (also the 26.11 default).
  boot.zfs.forceImportRoot = false;

  # Compressed RAM-backed swap: absorbs transient spikes (backups, OCR bursts)
  # without swap-on-ZFS deadlocks. systemd-oomd handles real leaks above this.
  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  # etcd server: own upgrade window, apart from the other servers (see auto-upgrade.nix).
  system.autoUpgrade.dates = "*-*-* 05:00";

  system.stateVersion = "25.11";
}
