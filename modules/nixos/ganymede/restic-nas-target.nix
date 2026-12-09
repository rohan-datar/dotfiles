_: {
  # On-site copy of the k3s durable tier (ADR 0014): ceres writes a restic repository
  # here over SFTP, on ganymede's Btrfs RAID1 (separate disks from the NAS pool).
  # The key may only run the SFTP server; the user owns nothing but its repository dir.
  flake.modules.nixos.restic-nas-target =
    { pkgs, ... }:
    {
      users.groups.restic-nas = { };
      users.users.restic-nas = {
        isSystemUser = true;
        group = "restic-nas";
        home = "/srv/restic-nas";
        createHome = true;
        shell = pkgs.bashInteractive;
        openssh.authorizedKeys.keys = [
          ''restrict,command="${pkgs.openssh}/libexec/sftp-server" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJlCBTd67mged4MQhYBhRxyjVtw9l8uQ8dvslOHDiH/V ceres-k8s-backup''
          ''restrict,command="${pkgs.openssh}/libexec/sftp-server" ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAmxPx2Od/ZoTqMSjuFwSlo7VuaUHRW4sg3XV1iZmCKjqDGHgaUpRRGi/QJ9Aiwd+be4ziI/DWjPX6xpNMsOLXqry1DeXGiufUH6XoaHYDaPEaMDfqzYJj5zGBMiff3WtADcY8SlfJoPZKV2g0022qoYCtizC4H3M6Gb3lH7LvOV5qBof5jyFTUdKYEWrx8g9tUYjUzB//b5nnNxFEPVFT63ZVD1i0WVoLyPs4cMnZvA/E/qZZ9sDEkDDI//0JyNFZoh/QmyMZSMozwjESo1KlfApOI9MRLdtmZpRaLLhwipVe78b1tKpWt6Zg/osqOHSo9GHacA3Hl+IwO5UWstOobEBDGd38p0rjFcIYbfay/9zg6+6y3hR+r/JCBPGQ/pGFHMsfrAknV3mCdEonjSs7P4EP0WQMk7F/VpxuRXlpNcPJwUloTop9RSembVfdxz4EX5uG5Kh5s5u7lFLFKTBPG0x2xw7fT/uwe+bP25L7mhJHsbTjOtwNjr8pgeHqnPETLW10EcYL4ueEzWszFWFL8vap/5Skf0nVmVpkQjPUkutDsj5nw0wyAGlXhtN++VP/qR5R4g5viWZTfxy7DXEQDgf9agwC3fYtvaNNuneQ9PU1b/xIpiPFqAfwUww72wk7jLHMSxY35ebQBfBBKnfaEcv7tfIX1gUtxtChGa997b5iaVIREmJsLT7XIdc4fij4r2FcfyRS4VUwxzGyVzlJJSJ31JC82bLEwuHrH9H4jm3lUVLUflCR4vlO4ziBmutMsTbRjt9I0qMmCzhEtoLNicsGYKNJqYyMKfEvYiqosp6NdJ8dg8lBfDP234GecDo/T9SzkF57pDQkd4toIwveT1mcpS21M0sydPM4W3ZtXLzM1PN9CLD6NKypHcML25Zp+e5zcr3qsf0ggA7b49e/9T/y1Wx2XjSAJzcS6Z/y6jowuqF/d+4A4oPIY5EAupRJpHRcXECuOq2CO/i2j1KSpfNHMSkzKPXNzKgxZ4atSCTSTWP5eAlrS6HvRohI/yQ2zFZpTin8uO01azlfTp3wgA7d+F9RevbQ49uWPzxjxcPDRHOvHTmtnRnkIrCXkV4iU1Xz+Qa2NpdvalsPJnLM7WgNFIB83UScHXT2n0CYFqwFL9do0wMKiZNgcWnf6FFFXivoeGnniznsmM6wFHZEYwe6+nRWhFSQ6Gfp88VUBmoTZS5VyZUL/sq6xV4//sYKBfXvtjreTU+yuL34N7xjnVPXlO0WKi6tRp0XLtfRZKZdC+2yYPcpI/2aY6BnTsrHvHqYtyrGnOvge72uXE//Jtf0T4YGKHTcoLuN5itMdGbRPVKhQR//PPhiMsQ0Dm3rV49CpWs1RpWH8d6Pju8CLlykpwKalbU36IUBx8PY4C19GhZDuvy55zArkU9YjM0GRtzlhP8sMQc9+ZwQc+xQGy5Li4U/MmujVghBWhuHl9ymDkTIqto4SCrphoN2OaJaO3V830i+DBdTQW0vCXPhEvJBOjVaYE0M6/A/2Ufjktr9pkMS2QzCB85i3CbmbrYkOPi1U9ilxdZSMfNqdtTuY6AiNXrxwenfljpM0liGq+IiLko2PsajUoCXYN+oV4e2V5AXBV1VIR543YYA3/s2f67nebvQstnEygn/QIdTOc1DMg37C76zhmWcWxpFydv5k22oL6z7ObtIq9UJBa2yNGROZvMmGOvAcAPEKfcV6ocRUi51XssSAf09Ga3IB7tooRZ7MIONegvlbhqtbvgQoD6tBq1ZhInvbLA+7LIlYDXFEU07T+BT1jKOxL7J8Kkb ceres-k8s-backup''
        ];
      };
      # The data lives on the Btrfs RAID1, whose root (k3s local-path storage) is 0700 root;
      # bind it to its own path so restic-nas can reach it without opening that root up.
      systemd.tmpfiles.rules = [
        "d /var/lib/rancher/k3s/storage/restic 0700 restic-nas restic-nas -"
        "d /srv/restic-nas 0700 restic-nas restic-nas -"
      ];
      fileSystems."/srv/restic-nas" = {
        device = "/var/lib/rancher/k3s/storage/restic";
        fsType = "none";
        options = [
          "bind"
          "x-systemd.requires-mounts-for=/var/lib/rancher/k3s/storage"
        ];
      };
    };
}
