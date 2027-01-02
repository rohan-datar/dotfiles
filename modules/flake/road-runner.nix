{
  perSystem =
    { pkgs, ... }:
    let
      version = "0.32.2";
    in
    {
      # The upstream binaries use Go 1.26. The SSH client needs 1.27 for ML-DSA keys.
      packages.road-runner = (pkgs.buildGoModule.override { go = pkgs.go_1_27; }) {
        pname = "road-runner";
        inherit version;

        src = pkgs.fetchFromGitHub {
          owner = "rileyhilliard";
          repo = "rr";
          tag = "v${version}";
          hash = "sha256-y8ZDugZFZJbxkjcw7Qho+GA+4QVmx5gVpRKW++5bp7o=";
        };
        vendorHash = "sha256-d/4gvtI0F4zW6CWUE4aJoENbgszOoa2gDsYuIdO0FKk=";
        subPackages = [ "cmd/rr" ];
        ldflags = [ "-X main.version=${version}" ];
        env.CGO_ENABLED = "0";

        # Avoid shadowing the rr debugger.
        postInstall = ''
          mv "$out/bin/rr" "$out/bin/lab-build"
        '';
        meta.mainProgram = "lab-build";
      };
    };
}
