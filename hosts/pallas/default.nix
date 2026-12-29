# pallas: the persistent albedo VM, a KubeVirt guest on the k3s cluster (ADR 0012, ADR 0017).
# It restarts on another VM node (ganymede preferred, europa, callisto) when its node is
# drained. Its agenix identity is /var/lib/agenix/host-pq.key, generated inside the VM.
{
  config,
  pkgs,
  self,
  ...
}:
let
  home = config.users.users.rdatar.home;
in
{
  imports = [
    ./hardware-configuration.nix
    self.modules.nixos.pallas-guest # albedo, web gateway, owner account, notes sync, tools
    self.modules.nixos.auto-upgrade # merged main, ntfy on failure
  ];

  # Masquerade binding: the guest gets 10.0.2.2/24 by DHCP from virt-launcher; DNS is
  # kube-dns. Source addresses arrive NATed, so who may connect is decided by the
  # CiliumNetworkPolicy and the SSH VIP's source ranges, not by this firewall.
  networking = {
    useNetworkd = true;
    useDHCP = false;
    firewall.allowedTCPPorts = [
      22
      4317
    ];
  };
  systemd.network = {
    enable = true;
    networks."10-pod" = {
      matchConfig.Type = "ether";
      networkConfig.DHCP = "ipv4";
    };
  };

  systemd.user.services.albedo.serviceConfig = {
    MemoryHigh = "75%";
    MemoryMax = "85%";
  };

  # The guest's own address (binds the listener) and the gateway's Envoy, which connects
  # from the nodes' cilium_host addresses in the pod CIDR.
  pallas.webAllow = [
    "10.0.2.0/24"
    "10.42.0.0/16"
  ];

  services.netbird = {
    enable = true;
    clients.default = {
      openFirewall = false;
      openInternalFirewall = false;
    };
  };

  systemd.services.albedo-db-backup = {
    description = "Consistent copy of the albedo database for the volume backup";
    serviceConfig = {
      Type = "oneshot";
      User = "rdatar";
    };
    path = [
      pkgs.sqlite
      pkgs.coreutils
      pkgs.gnugrep
    ];
    script = ''
      db=${home}/.albedo/albedo.sqlite
      out=${home}/.albedo-backup
      [ -f "$db" ] || exit 0
      mkdir -p "$out"
      sqlite3 "$db" ".backup '$out/albedo.sqlite.tmp'"
      sqlite3 "$out/albedo.sqlite.tmp" "PRAGMA integrity_check;" | grep -qx ok
      mv "$out/albedo.sqlite.tmp" "$out/albedo.sqlite"
      date -Is > "$out/written-at"
    '';
  };
  systemd.timers.albedo-db-backup = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "00:40";
      Persistent = true;
    };
  };

  # Upgrade window clear of the volume backups (01:00-02:30) and the server windows
  # (03:30-07:00). Nix GC and store optimisation come from the default nix aspect.
  system.autoUpgrade = {
    dates = "*-*-* 02:45";
    randomizedDelaySec = "10min";
  };

  system.stateVersion = "27.05";
}
