{ config, ... }:
let
  topology = config.flake.meta.topology;

  # Hybrid post-quantum key exchange. Apple's OpenSSH 10.5 and nixpkgs' 10.6 both
  # support these; Apple's default otherwise picks ecdh-sha2-nistp256 first.
  pqKex = [
    "mlkem768x25519-sha256"
    "sntrup761x25519-sha512"
    "sntrup761x25519-sha512@openssh.com"
  ];

  homelabHost = lanAddress: {
    HostName = lanAddress;
    User = "rdatar";
    # ssh skips key files that do not exist, so the ML-DSA hybrid key takes over
    # once it is generated and authorized, without another config change.
    IdentityFile = [
      "~/.ssh/id_mldsa44_ed25519"
      "~/.ssh/id_ed25519"
    ];
    # Every homelab sshd offers these; refuse a downgrade to classical key exchange.
    KexAlgorithms = pqKex;
  };
in
{
  flake.modules.homeManager.ssh =
    { lib, pkgs, ... }:
    {
      programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        # Apple's /usr/bin/ssh (10.5) only knows the pre-10.6 `ssh-mldsa44-ed25519@openssh.com`
        # name, which the hosts' OpenSSH 10.6 no longer accepts. Put nixpkgs' OpenSSH first on
        # the Mac's PATH so ML-DSA keys work; NixOS already ships it.
        package = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin pkgs.openssh;
        settings = {
          "uwgcloud" = {
            HostName = "104.198.64.179";
            User = "rdatar";
            IdentityFile = "~/.ssh/id_rsa";
          };

          "europa" = homelabHost topology.hosts.europa.lanAddress;
          "homemedia" = homelabHost topology.hosts.europa.lanAddress;
          "ceres" = homelabHost topology.hosts.ceres.lanAddress;
          "callisto" = homelabHost topology.hosts.callisto.lanAddress;
          "io" = homelabHost topology.hosts.io.lanAddress;
          "ganymede" = homelabHost topology.hosts.ganymede.lanAddress;

          # GitHub negotiates mlkem768x25519-sha256 (checked 2026-12-05).
          "github.com".KexAlgorithms = pqKex;
          # The Storage Box runs OpenSSH 9.6: sntrup761x25519 is its only hybrid.
          "*.your-storagebox.de".KexAlgorithms = pqKex;

          # Anywhere else, prefer hybrid key exchange but still reach devices without it.
          # "^" moves the listed algorithms to the head of the client's default list.
          "*".KexAlgorithms = [ "^${builtins.head pqKex}" ] ++ builtins.tail pqKex;
        };
      };
    };
}
