let
  # The persistent albedo VM's own SSH identities. Owner decision: albedo may use the owner's
  # account on the workstations only. Never add these to rdatar.nix's shared list, which is
  # also root's on every server.
  mldsa = "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAYVnT3IYYg+HdoK9H+TEmjoTke9v3/6DC7kMmxZ93tKWxtJJaERuVa9zf7sjdfjPpviQc/6TZ052/zYkIJMbiZcWNo7rQW0bcM4VLLcZ82hHfjoMc/6pR6y8ih80R7OMTtEBqiWVOmsaC8i/BxYJ1DbmM1mRUXOXrQ4kghsf3Z1l2UwiNu6T9Ivx5Gcvy++5udu9NdLPYlaB8HEFMI6X6oDsFMSsdvFNVeHost8sPat59fHtiUqemqLZaWEJJhDQBCBEVNoWUY+XE0nuBgapCtjwyu9fVedDLWkMHntHw3aHw1prKymNtjTvguZbHELSnTwJY4b4orB4zufQBmYBLh1IcZats5Z/LBP+9T9dR3vjFB8Nb6FAMLtlH40TysS394uuyh8zfvrWDB5D7SZX5EwpQ7+lcv3ls2NkPhXc7MSnJAWIg9Bc9zglMa9Wn8eumcA8FFJvrpfkBis++/hrIhLiFa/J2QZu0251cMh7DUqieeIAio7VXrEKgZbEndu3+wh1PCK0a3UOyQyVFWdmXWYjIkjA30WIIYPFCcxKpjT8GZRP6XvmVKr9dfmk+U6RGO1vOGGv0izlobSpiwYcP4xt2T5P1sVNxSEenPM+zVDUZsbo6rHy7YNuMgevwsvkzFdt9wiZXUBu/PtMSXOCm+lEe4/GGtYXylGijdDjR3v//FrqNZIXHmQhUGLkg4Bn2InlaKQ+fpkJnqFMoc6coxX6oA1G/NSjUbGAOtOOmvZJDk/tsenMpHGV9KRgGtRWc/Tvw9vtzQXrNNt2/5lL8E6rB9pVkOxGuj292xU2ANJm2h4+apzktcUMW7qCf1eio6Tw5m1nKvJeUFjijeB/E1bpYNDx9TCRJMRpSiHjMkJfgmUMKdfMXm5hDm/cH3uZHW8kSrO2ikQvQEZQZCocmoxDxnp88+EEMb6fnchf1wO0h6w61XK1mK8gfSwnh1FF0QBrAKaV+rt5YvqqHZoqPH+UOZS/7XkbkQUtE4Ep+DWHLQM7H8QG2sCtoz5wKGu56ldjUJpBNDBQXmKhpBXjml9LGAxUMdrNkreyPSgmqwWMjm0YzhRAru66sLiqoez7CMldUpXcNjmzv0NrYmGAN0xE6JRlOKoDRiyCIveX5vKzr0lls2qWqqU5GAtqOZPbUzpecBQ/LZCMloeTHQ0fFrWeV4gqwTWOXeyFy4mA3R7wJxEyTMmK3s8MtrNGPR/UprVTYrPGLy7lk/I5+3vjfzbO7xvHi9E6KyQDGhrwaV2RTHQXY3mOOahc5BfS7jaBnHCL+kVo7s4T3uzajBD6Czrn2a0A5+yePukNs6iJwvwAWpNbL0/2cHvEcNM2OseJsP/e2tW0kwRvSNpq6tnAKEEVYH3/CX94nVH576lzJxEIqjdWhssBdYR09/kn1j8gwM+cJCY3EbI+KRPtYaFgn71JjXyzO/krHRpDjYl7TyE+6QY8JCgNOqVaSx0kwvQINnjlonVH68kBiPaloJGG6SbVBeCmEbMwikgS2KBozE3TIVw5gLjIP3q23Wa+hCUh1P5/9hUF0e+MgHPupQapzXevrhvF9HFtL3uIym/syqjWUbdEHfbDqqFTgCpjkimVFcgmTvm1r+ibFJK0rJSalmqFIfvoaTI2/ckXKfOm5GtZCDEo4NxVMY9llSz/Vp+IDArfdfAk1iR6CUrbRkMHKzpqmLnV0zjVuH0N0HE2tDTml6kXFS4KARZaZ991AGIweqzSiZy2M8x02Q4WxOdRkiIizo1zWSPU7RE7cvV/xNJQYgUX/LYCPudABSLS5mebj albedo@pallas";
  # macOS's sshd (Apple OpenSSH 10.5) can't verify the ML-DSA key name, so the Mac gets
  # ECDSA P-384. The ed25519 key goes once albedo is confirmed on the P-384 one.
  p384 = "ecdsa-sha2-nistp384 AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBNv7/+Dd/8XKOXfVKMsIXeiorPmu4NHewUAbNV0KTouqOC+sDKKpawPqwew+0swss0j3zbi1ffeyB5EBYM9shZ6RBe2mMSZEhRYbDT/08/dOxqV4iFYhynkIpTihgUp5vg== albedo@pallas";
  ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGX9r/aBfkor0VB1lO6OhbTGK/fkf2CA7YetE7pnRmvg albedo@pallas";
in
{
  flake.modules.nixos.pallas-access = {
    users.users.rdatar.openssh.authorizedKeys.keys = [ mldsa ];
  };
  flake.modules.darwin.pallas-access = {
    users.users.rohandatar.openssh.authorizedKeys.keys = [
      p384
      ed25519
    ];
  };
}
