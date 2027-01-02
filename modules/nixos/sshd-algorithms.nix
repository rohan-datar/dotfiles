{
  # Keep sshd off the 256-bit curves NIST deprecated on 2026-12-30 (X25519 alone, Ed25519,
  # P-256): https://csrc.nist.gov/projects/crypto-transitions
  flake.modules.nixos.sshd-algorithms = {
    services.openssh.settings = {
      KexAlgorithms = [
        "mlkem768x25519-sha256"
        "sntrup761x25519-sha512"
        "sntrup761x25519-sha512@openssh.com"
        # Not post-quantum: democratic-csi and Termix connect with node ssh2 1.x, which has no
        # hybrid exchange. Remove once Termix is retired and democratic-csi ships ssh2 2.x.
        "ecdh-sha2-nistp384"
      ];
      # The Ed25519 host key stays on disk but is no longer offered. Clients without ML-DSA
      # get the P-384 key.
      HostKeyAlgorithms = "ssh-mldsa44-ed25519,ecdsa-sha2-nistp384,rsa-sha2-512,rsa-sha2-256";
    };
  };
}
