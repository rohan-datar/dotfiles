{
  pkgs,
  inputs,
  lib,
  self,
  ...
}:
let
  topology = self.meta.topology;
  inherit (pkgs.stdenv.hostPlatform) system;

  mailspring = pkgs.symlinkJoin {
    name = "mailspring-wrapped";
    paths = [ pkgs.mailspring ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/mailspring \
        --add-flags "--password-store=gnome-libsecret"
    '';
  };
in
{
  imports = [
    ./hardware-configuration.nix
    ./user.nix
    self.modules.nixos.rdatar
    self.modules.nixos.pallas-access # albedo VM may SSH in as rdatar (owner, 2026-11-22)
    self.modules.nixos.graphical
    self.modules.nixos.niri-desktop
    self.modules.nixos.intel-cpu
    self.modules.nixos.nvidia
    self.modules.nixos.sound
    self.modules.nixos.bluetooth
    self.modules.nixos.emulation
    self.modules.nixos.printing
    self.modules.nixos.sshd-algorithms
  ];

  environment.sessionVariables = {
    GDK_SCALE = "2";
    WLR_DRM_NO_ATOMIC = "1";
  };

  boot.binfmt.emulatedSystems = [
    "aarch64-linux"
    "x86_64-windows"
  ];

  environment.systemPackages = [
    pkgs.sbctl # NEEDED FOR SECURE BOOT
    pkgs.cargo
    pkgs.clang
    pkgs.gcc
    pkgs.lua
    pkgs.gnumake
    pkgs.cacert
    pkgs.wl-clipboard
    pkgs.libnotify
    pkgs.glib
    mailspring
    pkgs.cifs-utils
    pkgs.nautilus
    pkgs.font-manager
    pkgs.beeper
    pkgs.mpv
    inputs.editorconfig.packages.${system}.rdmacs
    inputs.renux.packages.${system}.renux
    inputs.zen-browser.packages.${system}.default
  ];

  services.openssh.enable = true;
  # see https://www.openwall.com/lists/oss-security/2025/12/28/4
  systemd.generators.systemd-ssh-generator = "/dev/null";
  systemd.sockets.sshd-unix-local.enable = lib.mkForce false;
  systemd.sockets.sshd-vsock.enable = lib.mkForce false;

  services.emacs = {
    enable = true;
    package = inputs.editorconfig.packages.${system}.rdmacs;
    startWithGraphical = true; # Wait for graphical-session.target
  };

  services.lorri.enable = true;
  networking = {
    networkmanager = {
      enable = true;
      dns = "systemd-resolved";
    };
    nameservers = [ topology.gatewayAddress ];
    enableIPv6 = false;
  };

  # Local caching resolver.
  services.resolved = {
    enable = true;
    settings.Resolve.DNSSEC = "false";
  };

  time.hardwareClockInLocalTime = true;

  system.stateVersion = "25.11";
}
