{ lib, self, ... }:
{
  # TEMPORARY: a bootable copy of ganymede on one of its HDDs, in case the system SSD dies before it is
  # replaced (planned after 2027-01-13). Installed once by hand with scripts/ganymede-rescue.sh.
  # Delete this file and the script after the disk swap.
  flake.nixosConfigurations.ganymede-rescue = self.nixosConfigurations.ganymede.extendModules {
    modules = [
      (
        { lib, ... }:
        {
          fileSystems."/".device = lib.mkForce "/dev/disk/by-partlabel/ganymede-rescue-root";
          fileSystems."/boot".device = lib.mkForce "/dev/disk/by-partlabel/ganymede-rescue-ESP";

          # The script adds the firmware entry, after the normal one.
          boot.loader.efi.canTouchEfiVariables = lib.mkForce false;

          # An upgrade builds the normal ganymede, whose root is the SSD. Never switch to it from here.
          system.autoUpgrade.enable = lib.mkForce false;
          systemd.services.nixos-upgrade.enable = lib.mkForce false;

          users.motd = "RESCUE SYSTEM: ganymede is running from an HDD. Upgrades are disabled.";
        }
      )
    ];
  };

  # sudo nix run github:rohan-datar/dotfiles#ganymede-rescue -- check
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      packages.ganymede-rescue = pkgs.callPackage ../scripts/ganymede-rescue.nix { };
    };
}
