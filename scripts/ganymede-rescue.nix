{
  writeShellApplication,
  btrfs-progs,
  coreutils,
  dosfstools,
  e2fsprogs,
  efibootmgr,
  gawk,
  gnugrep,
  nixos-install-tools,
  systemd,
  util-linux,
  settings ? { },
}:
writeShellApplication {
  name = "ganymede-rescue";
  runtimeInputs = [
    btrfs-progs
    coreutils
    dosfstools
    e2fsprogs
    efibootmgr
    gawk
    gnugrep
    nixos-install-tools
    systemd
    util-linux
  ];
  excludeShellChecks = [ "SC2153" ];
  runtimeEnv = {
    EXPECT_HOST = "ganymede";
    # The pool is mounted through the other HDD (sas1 in hosts/ganymede/disks.nix).
    DISK = "/dev/disk/by-id/ata-MB1000GCEEK_WCAW36RKNDAF";
    POOL = "/var/lib/rancher/k3s/storage";
    POOL_LABEL = "disk-sas2-k3s-storage-2";
    RESCUE_GIB = 160;
    SYSTEM_REF = "github:rohan-datar/dotfiles#nixosConfigurations.ganymede-rescue.config.system.build.toplevel";
  }
  // settings;
  text = builtins.readFile ./ganymede-rescue.sh;
}
