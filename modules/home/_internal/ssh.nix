{ config, lib, ... }:
let
  topology = config.flake.meta.topology;

  # Hybrid post-quantum key exchange. Apple's OpenSSH 10.5 and nixpkgs' 10.6 both
  # support these; Apple's default otherwise picks ecdh-sha2-nistp256 first.
  pqKex = [
    "mlkem768x25519-sha256"
    "sntrup761x25519-sha512"
    "sntrup761x25519-sha512@openssh.com"
  ];

  homelabHost =
    isDarwin: lanAddress:
    {
      HostName = lanAddress;
      User = "rdatar";
      IdentityFile = [
        "~/.ssh/id_mldsa44_ed25519"
        "~/.ssh/id_ed25519"
      ];
      KexAlgorithms = pqKex;
      # Don't let ssh re-learn the classical host keys into ~/.ssh/known_hosts: the ML-DSA
      # ones are pinned system-wide (modules/ssh-known-hosts.nix), and a known ed25519 key
      # would make ssh prefer it again.
      UpdateHostKeys = "no";
    }
    # Accept only the ML-DSA host key. Not on macOS: Apple's /usr/bin/ssh (10.5) reads this
    # file too and rejects the algorithm name, which would break every ssh it runs.
    // lib.optionalAttrs (!isDarwin) { HostKeyAlgorithms = [ "ssh-mldsa44-ed25519" ]; };
in
{
  flake.modules.homeManager.ssh =
    { lib, pkgs, ... }:
    let
      homelab = homelabHost pkgs.stdenv.hostPlatform.isDarwin;
    in
    {
      programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        package = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin pkgs.openssh;
        settings = {
          "uwgcloud" = {
            HostName = "104.198.64.179";
            User = "rdatar";
            IdentityFile = "~/.ssh/id_rsa";
          };

          "europa" = homelab topology.hosts.europa.lanAddress;
          "homemedia" = homelab topology.hosts.europa.lanAddress;
          "ceres" = homelab topology.hosts.ceres.lanAddress;
          "callisto" = homelab topology.hosts.callisto.lanAddress;
          "io" = homelab topology.hosts.io.lanAddress;
          "ganymede" = homelab topology.hosts.ganymede.lanAddress;
          "pallas" = homelab topology.hosts.pallas.lanAddress;

          "github.com" = {
            KexAlgorithms = pqKex;
            # GitHub doesn't accept ML-DSA user keys yet; ECDSA P-384 is the stopgap. The
            # ed25519 fallback goes once the P-384 key is registered on GitHub.
            IdentityFile = [
              "~/.ssh/id_ecdsa_p384"
              "~/.ssh/id_ed25519"
            ];
          };
          # The Storage Box runs OpenSSH 9.6: sntrup761x25519 is its only hybrid.
          "*.your-storagebox.de".KexAlgorithms = pqKex;

          #  prefer hybrid key exchange but still reach devices without it.
          "*".KexAlgorithms = [ "^${builtins.head pqKex}" ] ++ builtins.tail pqKex;
        };
      };
    };
}
