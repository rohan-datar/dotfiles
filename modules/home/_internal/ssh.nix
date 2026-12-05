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
    IdentityFile = [
      "~/.ssh/id_mldsa44_ed25519"
      "~/.ssh/id_ed25519"
    ];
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

          "github.com".KexAlgorithms = pqKex;
          # The Storage Box runs OpenSSH 9.6: sntrup761x25519 is its only hybrid.
          "*.your-storagebox.de".KexAlgorithms = pqKex;

          #  prefer hybrid key exchange but still reach devices without it.
          "*".KexAlgorithms = [ "^${builtins.head pqKex}" ] ++ builtins.tail pqKex;
        };
      };
    };
}
