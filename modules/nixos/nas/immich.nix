_:
let
  dataset = "data-pool/immich";
  # Large collections copied in from a relative's own disks, one directory per Immich user. Immich
  # mounts it read-only as external libraries. Its own dataset, so the off-site job never sees it:
  # those disks are the off-site copy. If they go away, back this up first.
  archive = "data-pool/photo-archive";
  uid = 2283; # runAsUser of the Immich pods (oort-cloud apps/immich)
in
{
  # Immich's photo library (oort-cloud apps/immich): one dataset, exported to the k3s nodes by
  # modules/infrastructure/media-storage.nix. Its originals and database dumps go to the Storage
  # Box every night; the live database is a k3s volume and is in k8s-volume-backup.nix.
  flake.modules.nixos.nas-immich =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      zfs = "${config.boot.zfs.package}/bin/zfs";
      snapshot = "${dataset}@restic";
      # A stable path, so restic finds unchanged files from the previous night.
      backupDir = "/run/restic-immich";
      storageBox = "ssh -p 23 -i ${config.age.secrets.storagebox-ssh-key.path} -o StrictHostKeyChecking=accept-new u630851-sub1@u630851.your-storagebox.de";
      minFreeGiB = 100;
      cleanup = ''
        if ${pkgs.util-linux}/bin/mountpoint -q ${backupDir}; then
          ${pkgs.util-linux}/bin/umount ${backupDir}
        fi
        if ${zfs} list -H -t snapshot ${snapshot} >/dev/null 2>&1; then
          ${zfs} destroy ${snapshot}
        fi
      '';
    in
    {
      users.groups.immich.gid = uid;
      users.users.immich = {
        inherit uid;
        isSystemUser = true;
        group = "immich";
      };

      systemd.services.immich-dataset = {
        description = "ZFS datasets for the Immich library and photo archive";
        after = [ "zfs-mount.service" ];
        requires = [ "zfs-mount.service" ];
        # Export the datasets, never the empty directories underneath them.
        before = [ "nfs-server.service" ];
        wantedBy = [
          "multi-user.target"
          "nfs-server.service"
        ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          # 1M records suit whole-file reads of photos and videos; small files still use small blocks.
          for ds in ${dataset} ${archive}; do
            ${zfs} list -H "$ds" >/dev/null 2>&1 || ${zfs} create -o recordsize=1M "$ds"
            chown immich:immich "/mnt/$ds"
            chmod 0750 "/mnt/$ds"
          done
          install -d -o immich -g immich -m 0750 /mnt/${archive}/kiran
        '';
      };

      age.secrets.restic-password.file = ../../../secrets/restic-password.age;
      age.secrets.storagebox-ssh-key.file = ../../../secrets/storagebox-ssh-key.age;

      services.restic.backups.immich = {
        repository = "sftp:u630851-sub1@u630851.your-storagebox.de:restic/immich";
        passwordFile = config.age.secrets.restic-password.path;
        extraOptions = [ "sftp.command='${storageBox} -s sftp'" ];
        initialize = true;
        paths = [ backupDir ];
        # Immich can regenerate these from the originals.
        exclude = [
          "${backupDir}/thumbs"
          "${backupDir}/encoded-video"
        ];
        backupPrepareCommand = ''
          set -euo pipefail
          ${cleanup}
          # Every other off-site backup shares this Storage Box: fail (and send mail) before
          # photos fill it.
          free=$(${pkgs.openssh}/bin/${storageBox} df | ${pkgs.gawk}/bin/awk 'NR == 2 { print int($4 / 1048576) }')
          if [ "''${free:-0}" -lt ${toString minFreeGiB} ]; then
            echo "Storage Box has ''${free:-an unknown number of} GiB free, need ${toString minFreeGiB}" >&2
            exit 1
          fi
          ${zfs} snapshot ${snapshot}
          mkdir -p ${backupDir}
          ${pkgs.util-linux}/bin/mount -t zfs -o ro ${snapshot} ${backupDir}
        '';
        backupCleanupCommand = cleanup;
        timerConfig = {
          OnCalendar = "02:30"; # after Immich's 02:00 database dump
          Persistent = true;
          RandomizedDelaySec = "10m";
        };
        pruneOpts = [
          "--keep-daily 7"
          "--keep-weekly 5"
          "--keep-monthly 6"
        ];
        runCheck = true;
        checkOpts = [ "--read-data-subset=2G" ]; # a fixed amount: the library is too big for a percentage
      };

      systemd.services."restic-backups-immich" = {
        unitConfig.OnFailure = [ "backup-failure-email@%n.service" ];
        # With PrivateTmp, restic would not see the snapshot mounted by the prepare step.
        serviceConfig.PrivateTmp = lib.mkForce false;
      };

      # Undo for accidental deletions. Shorter than `production`: a deleted import should
      # give its space back within two weeks.
      services.sanoid = {
        datasets.${dataset}.useTemplate = [ "photos" ];
        datasets.${archive}.useTemplate = [ "photos" ];
        templates.photos = {
          hourly = 24;
          daily = 14;
          monthly = 0;
          yearly = 0;
          autosnap = true;
          autoprune = true;
        };
      };
    };
}
