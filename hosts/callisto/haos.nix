{ pkgs, ... }:
let
  haosDomain = ./haos.xml;
in
{
  # NixOS defaults to "suspend" (managedsave/restore), which breaks USB passthrough:
  # a resumed guest never re-enumerates its USB bus, so both radios stay unclaimed.
  # Cold shutdown costs ~40s on host shutdown and re-enumerates cleanly at boot.
  virtualisation.libvirtd.onShutdown = "shutdown";
  # Bounded so a stuck guest can't use up the UPS battery during a power-cut shutdown.
  virtualisation.libvirtd.shutdownTimeout = 180;

  # Blacklist host drivers for the passed-through Zigbee and Bluetooth dongles.
  # Otherwise `nixos-rebuild switch` restarts systemd-udevd, which re-probes USB
  # and lets cp210x/btusb steal the dongles from the running guest.
  boot.blacklistedKernelModules = [
    "cp210x"
    "btusb"
  ];

  # libvirt keeps domain definitions in its own state dir, so a hand-run `virsh edit` is
  # invisible to this flake and survives no reinstall. This re-defines the guest from the
  # checked-in XML on every activation, making that file the source of truth.
  systemd.services.haos-domain = {
    description = "Define the HAOS libvirt domain from the flake";
    after = [ "libvirtd.service" ];
    requires = [ "libvirtd.service" ];
    wantedBy = [ "multi-user.target" ];
    # RemainAfterExit would otherwise skip re-running when only the XML changed.
    restartTriggers = [ haosDomain ];
    path = [ pkgs.libvirt ];
    environment.LIBVIRT_DEFAULT_URI = "qemu:///system";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      virsh define ${haosDomain}
      virsh autostart haos
    '';
  };
}
