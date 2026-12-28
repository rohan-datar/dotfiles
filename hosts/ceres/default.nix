{
  self,
  lib,
  pkgs,
  ...
}:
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
    self.modules.nixos.nas-immich # photo library dataset for Immich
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
    self.modules.nixos.ups-secondary # shuts down when ganymede's UPS says so
  ];

  # Termix: add only this host's public key here, not the private key.
  users.users.rdatar.openssh.authorizedKeys.keys = [
    # ECDSA P-384: Termix's ssh2 has no ML-DSA.
    "ecdsa-sha2-nistp384 AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBNCIPM7qfkrxx26edD2Kz6qH5sPbbGCeCHkhVJz5Pm18asupKFCAI7uJfc3MqSOdUruOdGXbT/VsTyjuiY4qWUfUp+hDIrb0LCieNRSy/quJVY7ZyQiyHccPef++jiDEug== ceres-termix"
  ];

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
    firewall.interfaces.enp2s0.allowedTCPPorts = [
      22
      9100
      9134
      9633
    ];
  };

  boot.kernelParams = [ "zfs.zfs_arc_max=${toString arcMax}" ];
  boot.loader.systemd-boot.enable = lib.mkDefault true;
  boot.loader.efi.canTouchEfiVariables = true;

  boot.zfs.extraPools = [ "data-pool" ];
  boot.zfs.forceImportRoot = false;

  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  system.autoUpgrade.dates = "*-*-* 05:00";

  homelab.ups.wakeOnLanInterface = "enp2s0";
  homelab.ups.waitForStorageClients = true;

  system.stateVersion = "25.11";
}
