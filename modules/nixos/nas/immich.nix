_:
let
  dataset = "data-pool/immich";
  path = "/mnt/${dataset}";
  uid = 2283; # runAsUser of the Immich pods (oort-cloud apps/immich)
in
{
  # Immich's photo library (oort-cloud apps/immich): one dataset, exported to the k3s nodes by
  # modules/infrastructure/media-storage.nix. Snapshots only, no restic: the owner keeps the
  # originals elsewhere. The database is a k3s volume and is in k8s-volume-backup.nix.
  flake.modules.nixos.nas-immich =
    { config, ... }:
    let
      zfs = "${config.boot.zfs.package}/bin/zfs";
    in
    {
      users.groups.immich.gid = uid;
      users.users.immich = {
        inherit uid;
        isSystemUser = true;
        group = "immich";
      };

      systemd.services.immich-dataset = {
        description = "ZFS dataset for the Immich library";
        after = [ "zfs-mount.service" ];
        requires = [ "zfs-mount.service" ];
        # Export the dataset, never the empty directory underneath it.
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
          ${zfs} list -H ${dataset} >/dev/null 2>&1 || ${zfs} create -o recordsize=1M ${dataset}
          chown immich:immich ${path}
          chmod 0750 ${path}
        '';
      };

      # Undo for accidental deletions. Shorter than `production`: a deleted import should
      # give its space back within two weeks.
      services.sanoid = {
        datasets.${dataset}.useTemplate = [ "photos" ];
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
