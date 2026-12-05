{ inputs, ... }:
{
  flake.modules.nixos.extras =
    { config, lib, ... }:
    {
      imports = [
        inputs.ragenix.nixosModules.default
        inputs.disko.nixosModules.disko
      ];

      # Post-quantum (ML-KEM-768 + X25519) age identity, created out of band with
      # `age-keygen -pq`. Secrets move to its `age1pq1…` recipient because SSH keys
      # cannot be post-quantum age recipients. agenix skips unreadable paths, so the
      # SSH host keys below keep decrypting until every file is re-encrypted.
      age.identityPaths = [
        "/var/lib/agenix/host-pq.key"
      ]
      # agenix's default: the host's RSA and Ed25519 SSH keys.
      ++ map (key: key.path) (
        lib.filter (key: key.type == "rsa" || key.type == "ed25519") config.services.openssh.hostKeys
      );
    };
}
