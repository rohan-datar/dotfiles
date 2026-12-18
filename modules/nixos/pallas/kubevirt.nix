{ inputs, self, ... }:
{
  # pallas as a KubeVirt VM (ADR 0017): a whole NixOS machine on the cluster's pod network,
  # restarted on another VM node when ganymede is drained. Defined outside easy-hosts on
  # purpose: the default NixOS aspects need agenix secrets (Nix access tokens, the binary-cache
  # netrc) that pallas cannot decrypt until it has its own host age key (follow-up).
  # Image: nix build .#nixosConfigurations.pallas.config.system.build.kubevirtImage
  flake.nixosConfigurations.pallas = inputs.nixpkgs.lib.nixosSystem {
    modules = [ self.modules.nixos.pallas-kubevirt ];
  };

  flake.modules.nixos.pallas-kubevirt =
    {
      config,
      lib,
      pkgs,
      modulesPath,
      ...
    }:
    let
      home = config.users.users.rdatar.home;
    in
    {
      imports = [
        # BIOS GRUB on /dev/vda, root ext4 labelled "nixos" grown to the disk, serial console,
        # QEMU guest agent, qcow2 image builder.
        "${modulesPath}/virtualisation/kubevirt.nix"
        self.modules.nixos.pallas-guest
        # Man pages only, as on every host; no -doc outputs (python311's fails to build).
        self.modules.nixos.documentation
      ];

      nixpkgs = {
        hostPlatform = "x86_64-linux";
        config.allowUnfree = true;
      };

      # The VM is configured by Nix, not by its cloud-init disk.
      services.cloud-init.enable = lib.mkForce false;

      # Durable home on its own nas-iscsi disk (KubeVirt disk serial "pallas-home"): ext4 on
      # the whole device, no partition table, so ceres' zvol backup mounts it unchanged.
      # autoFormat is for the first boot only: it formats when blkid sees no filesystem, so on
      # the durable disk a read glitch at boot could format /home. Remove it once the real
      # disk is formatted (ADR 0017 step 5). Mounted in the initrd because activation creates
      # /home/rdatar before ordinary mounts.
      fileSystems."/home" = {
        device = "/dev/disk/by-id/virtio-pallas-home";
        fsType = "ext4";
        autoFormat = true;
        neededForBoot = true;
      };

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

      # The guest's own address (binds the listener) and the gateway's Envoy, which connects
      # from the nodes' cilium_host addresses in the pod CIDR.
      pallas.webAllow = [
        "10.0.2.0/24"
        "10.42.0.0/16"
      ];

      # App-consistent copy of the albedo database inside /home, written before ceres
      # snapshots the volume (01:00): online SQLite backup, integrity-checked, then swapped in.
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

      # Upgrades from merged main, outside the volume backups (01:00-02:30) and the server
      # windows (03:30-07:00). No failure ntfy yet: its token is an agenix secret (follow-up).
      system.autoUpgrade = {
        enable = true;
        flake = "github:rohan-datar/dotfiles";
        dates = "*-*-* 02:45";
        randomizedDelaySec = "10min";
        allowReboot = false;
        persistent = true;
      };

      nix = {
        gc = {
          automatic = true;
          dates = "Sun *-*-* 23:30"; # clear of the 01:00-02:30 volume backups
          options = "--delete-older-than 10d";
        };
        # Deduplicate as paths are added; no periodic full optimise pass.
        settings.auto-optimise-store = true;
      };

      system.stateVersion = "27.05";
    };
}
