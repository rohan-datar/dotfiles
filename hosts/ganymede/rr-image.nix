{ config, pkgs, ... }:
let
  tools = pkgs.buildEnv {
    name = "rr-tools";
    pathsToLink = [ "/bin" ];
    paths = with pkgs; [
      bashInteractive
      cargo
      cargo-nextest
      clippy
      coreutils
      findutils
      gawk
      gitMinimal
      gnugrep
      gnused
      go
      gzip
      nix
      openssh
      procps
      rsync
      rustc
      rustfmt
      stdenv.cc
      util-linux
    ];
  };
  # Only this node runs the worker. Stream the image directly into containerd,
  # without a registry credential or a second tarball in the Nix store.
  image = pkgs.dockerTools.streamLayeredImage {
    name = "localhost/rr-worker";
    tag = "1"; # bump together with apps/build/rr.pkl in oort-cloud
    contents = [
      tools
      pkgs.cacert
    ];
    extraCommands = ''
      mkdir -p etc run/sshd work
      echo 'builder:x:10002:10002:Builder:/work:/bin/bash' > etc/passwd
      echo 'builder:x:10002:' > etc/group
      ln -s /work/tmp tmp
      mkdir -p usr
      ln -s /bin usr/bin
    '';
    config = {
      User = "10002:10002";
      Entrypoint = [
        "${pkgs.openssh}/bin/sshd"
        "-D"
        "-e"
        "-f"
        "/etc/rr/sshd_config"
      ];
    };
  };
in
{
  systemd.services.rr-image = {
    description = "Load the Road Runner worker image into k3s";
    wantedBy = [ "multi-user.target" ];
    after = [ "k3s.service" ];
    requires = [ "k3s.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      StateDirectory = "rr-image";
      Nice = 15;
      TimeoutStartSec = "15min";
    };
    script = ''
      set -o pipefail
      k3s=${config.services.k3s.package}/bin/k3s
      # Reuse an unchanged image across reboots, but recover after image GC.
      if [ "$(cat "$STATE_DIRECTORY/loaded" 2>/dev/null)" = "${image}" ] &&
        "$k3s" ctr images list -q | ${pkgs.gnugrep}/bin/grep -Fx 'localhost/rr-worker:1'; then
        exit 0
      fi
      ${image} | "$k3s" ctr images import -
      echo '${image}' > "$STATE_DIRECTORY/loaded"
    '';
  };
}
