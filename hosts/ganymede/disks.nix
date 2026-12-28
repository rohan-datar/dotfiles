{ lib, inputs, ... }:
{
  imports = [ inputs.disko.nixosModules.disko ];
  disko.devices.disk = {
    main = {
      type = "disk";
      device = lib.mkDefault "/dev/disk/by-id/ata-Fanxiang_S101_128GB_26081394635000016";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          root = {
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
            };
          };
        };
      };
    };

    # Mirrored (RAID1) 1 TB SAS HDDs behind the P440ar (HBA mode) for bulk k3s PVC storage.
    sas1 = {
      type = "disk";
      device = lib.mkDefault "/dev/disk/by-id/ata-MB1000GCEEK_WCAW31VHVAE2";
      content = {
        type = "gpt";
        partitions.k3s-storage-1 = {
          size = "100%";
          content = {
            type = "btrfs";
            extraArgs = [
              "-f"
              "-L"
              "ganymede-k3s-storage"
              "-m"
              "raid1"
              "-d"
              "raid1"
              "/dev/disk/by-partlabel/disk-sas2-k3s-storage-2"
            ];
            mountpoint = "/var/lib/rancher/k3s/storage";
            mountOptions = [
              "nofail"
              "noatime"
              "compress=zstd"
            ];
          };
        };
      };
    };

    sas2 = {
      type = "disk";
      device = lib.mkDefault "/dev/disk/by-id/ata-MB1000GCEEK_WCAW36RKNDAF";
      content = {
        type = "gpt";
        partitions.k3s-storage-2 = {
          size = "100%";
        };
      };
    };
  };

  # NVMe data disk (TIMETEC 1 TB, PCIe x4 adapter in a CPU 1 slot) for LLM model files.
  # Formatted by hand on 2026-12-21 and deliberately not in disko, so no disko run can wipe it.
  # No redundancy: only re-downloadable data belongs here. nofail: the host boots without it.
  fileSystems."/mnt/models" = {
    device = "/dev/disk/by-label/models";
    fsType = "ext4";
    options = [
      "nofail"
      "noatime"
      "x-systemd.device-timeout=10s"
    ];
  };

  # Directories behind the Kubernetes local PVs (oort-cloud infrastructure/storage). Created only
  # once the disk is mounted: without it they don't exist, so pods fail to start instead of
  # filling the boot SSD. tmpfiles would create them on the root filesystem.
  systemd.services.models-volumes = {
    description = "Create the Kubernetes volume directories on /mnt/models";
    wantedBy = [ "multi-user.target" ];
    unitConfig.RequiresMountsFor = [ "/mnt/models" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    # 10001 is the UID/GID the llm and llm-bench pods run as.
    script = ''
      install -d -m 0750 -o 10001 -g 10001 /mnt/models/llm /mnt/models/llm-bench
      # Nix build scratch space (nix.settings.build-dir in default.nix).
      install -d -m 0755 -o root -g root /mnt/models/nix-build
    '';
  };
}
