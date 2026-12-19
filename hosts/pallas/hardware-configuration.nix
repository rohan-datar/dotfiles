# KubeVirt guest hardware (ADR 0017): virtio disks and NIC, BIOS boot, serial console.
{
  lib,
  modulesPath,
  ...
}:
{
  imports = [
    # BIOS GRUB on /dev/vda, root ext4 labelled "nixos" grown to the disk, serial console,
    # QEMU guest agent, qcow2 image builder
    # (nix build .#nixosConfigurations.pallas.config.system.build.kubevirtImage).
    "${modulesPath}/virtualisation/kubevirt.nix"
  ];

  # The VM is configured by Nix, not by its cloud-init disk.
  services.cloud-init.enable = lib.mkForce false;

  # Durable home on its own nas-iscsi disk (KubeVirt disk serial "pallas-home"): ext4 on the
  # whole device, no partition table, so ceres' zvol backup mounts it unchanged. Formatted once
  # at first boot (2026-12-19); never auto-formatted again, so a read glitch at boot cannot wipe
  # it. Mounted in the initrd because activation creates /home/rdatar before ordinary mounts.
  fileSystems."/home" = {
    device = "/dev/disk/by-id/virtio-pallas-home";
    fsType = "ext4";
    neededForBoot = true;
  };
}
