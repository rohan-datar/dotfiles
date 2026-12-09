{ config, ... }:
let
  topology = config.flake.meta.topology;
  # etcd/control-plane servers, each with its own scheduled window (auto-upgrade.nix).
  serverNames = [
    "io"
    "ceres"
    "callisto"
  ];
in
{
  # Homelab management tiers for the persistent albedo VM (owner-approved 2026-11-22).
  #
  # Tier 1, observe: an unprivileged `albedo` account. Not in wheel/docker/libvirt and not
  # a Nix allowed-user. It is in systemd-journal, which reads EVERY unit's logs; apps
  # sometimes log secrets, an accepted cost of the observe tier.
  #
  # Tier 3, deploy what is already merged: one exact sudo rule for `albedo-deploy-main`,
  # which only starts nixos-upgrade.service. That unit builds the fixed
  # `system.autoUpgrade.flake` (dotfiles main), so the agent can trigger but never choose
  # what gets deployed; root stays with whoever can merge main.
  #
  # On k3s servers every nixos-upgrade run, scheduled or triggered, takes the cluster-wide
  # Lease kube-system/nixos-upgrade first, so two etcd members never switch together.
  flake.modules.nixos.albedo-ops =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      isServer = (config.services.k3s.enable or false) && config.services.k3s.role == "server";
      kubeconfig = "/etc/rancher/k3s/k3s.yaml";
      kubectl = "${pkgs.kubectl}/bin/kubectl --kubeconfig ${kubeconfig}";
      # The lock goes through the API VIP so a server whose own k3s is broken can still take
      # it via a healthy peer and upgrade itself (that upgrade may be the fix).
      kubectlVip = "${kubectl} --server https://${topology.k3sApiAddress}:6443 --request-timeout=10s";
      tools = lib.makeBinPath [
        pkgs.coreutils
        pkgs.gawk
        pkgs.gnugrep
        pkgs.jq
        pkgs.systemd
      ];
      leaseSeconds = 2700; # 45 min, longer than any switch

      # acquire: create the Lease, or take it over only when it is ours or expired.
      # release: delete it only while this host holds it.
      lease = pkgs.writeShellScript "nixos-upgrade-lease" ''
        set -euo pipefail
        PATH=${tools}
        host=$(cat /proc/sys/kernel/hostname)
        manifest() {
          printf '{"apiVersion":"coordination.k8s.io/v1","kind":"Lease","metadata":{"name":"nixos-upgrade","namespace":"kube-system"%s},"spec":{"holderIdentity":"%s","leaseDurationSeconds":${toString leaseSeconds},"acquireTime":"%s","renewTime":"%s"}}' \
            "$1" "$host" "$2" "$2"
        }
        now=$(date -u +%Y-%m-%dT%H:%M:%S.000000Z)
        case "''${1:-}" in
          acquire)
            # No API anywhere means no quorum: the lock protects nothing then, and blocking
            # the upgrade would only remove a repair path. Proceed, loudly.
            if ! ${kubectlVip} get --raw /livez >/dev/null 2>&1; then
              echo "WARNING: Kubernetes API unreachable via ${topology.k3sApiAddress}; upgrading WITHOUT the nixos-upgrade lease" >&2
              exit 0
            fi
            if current=$(${kubectlVip} -n kube-system get lease nixos-upgrade -o json 2>/dev/null); then
              holder=$(jq -r '.spec.holderIdentity // ""' <<<"$current")
              renew=$(jq -r '.spec.renewTime // ""' <<<"$current")
              duration=$(jq -r '.spec.leaseDurationSeconds // 0' <<<"$current")
              version=$(jq -r '.metadata.resourceVersion' <<<"$current")
              expires=$(( $(date -u -d "$renew" +%s 2>/dev/null || echo 0) + duration ))
              if [ "$holder" != "$host" ] && [ "$(date -u +%s)" -lt "$expires" ]; then
                echo "nixos-upgrade lease held by $holder until $(date -u -d @"$expires")" >&2
                exit 1
              fi
              # resourceVersion makes the takeover fail if someone else changed it meanwhile.
              manifest ",\"resourceVersion\":\"$version\"" "$now" | ${kubectlVip} replace -f - >/dev/null
            else
              manifest "" "$now" | ${kubectlVip} create -f - >/dev/null
            fi
            echo "nixos-upgrade lease acquired by $host"
            ;;
          release)
            # The switch may have just restarted k3s: retry for ~3 minutes. Never fail the
            # unit here; an unreleased lease expires on its own (45 min, inside the gaps
            # between the 04:00 / 05:00 / 06:30 server windows).
            for _ in $(seq 18); do
              if holder=$(${kubectlVip} -n kube-system get lease nixos-upgrade \
                   -o jsonpath='{.spec.holderIdentity}' 2>/dev/null); then
                if [ "$holder" = "$host" ]; then
                  ${kubectlVip} -n kube-system delete lease nixos-upgrade --ignore-not-found >/dev/null || true
                fi
                exit 0
              fi
              sleep 10
            done
            echo "could not reach the API to release the nixos-upgrade lease; it expires on its own" >&2
            exit 0
            ;;
          *)
            echo "usage: nixos-upgrade-lease acquire|release" >&2
            exit 2
            ;;
        esac
      '';

      deploy = pkgs.writeShellScriptBin "albedo-deploy-main" ''
        set -euo pipefail
        PATH=${tools}
        host=$(cat /proc/sys/kernel/hostname)
        if [ "$#" -ne 0 ]; then
          echo "albedo-deploy-main takes no arguments" >&2
          exit 2
        fi
        if systemctl is-active --quiet nixos-upgrade.service; then
          echo "nixos-upgrade is already running on $host" >&2
          exit 1
        fi
        ${lib.optionalString isServer ''
          hour=$(date +%H)
          if [ "$hour" -ge 4 ] && [ "$hour" -lt 7 ]; then
            echo "refusing during the scheduled etcd-server windows (04:00-07:00)" >&2
            exit 1
          fi
          # Quorum health: every control-plane node Ready and every server's /readyz ok.
          notready=$(${kubectl} get nodes -l node-role.kubernetes.io/control-plane \
            --no-headers | awk '$2 != "Ready" {print $1}')
          if [ -n "$notready" ]; then
            echo "refusing: control-plane node(s) not Ready: $notready" >&2
            exit 1
          fi
          ${lib.concatMapStrings (name: ''
            if ! ${kubectl} --server https://${topology.hosts.${name}.lanAddress}:6443 \
                 get --raw /readyz >/dev/null 2>&1; then
              echo "refusing: ${name} /readyz is not ok" >&2
              exit 1
            fi
          '') serverNames}
          # The unit itself takes the Lease; checking here gives a clear message early.
          if holder=$(${kubectl} -n kube-system get lease nixos-upgrade \
               -o jsonpath='{.spec.holderIdentity}' 2>/dev/null) && [ -n "$holder" ] && [ "$holder" != "$host" ]; then
            echo "refusing: nixos-upgrade lease is held by $holder" >&2
            exit 1
          fi
        ''}
        echo "starting nixos-upgrade.service on $host (builds ${config.system.autoUpgrade.flake})"
        exec systemctl start --no-block nixos-upgrade.service
      '';
    in
    {
      users.groups.albedo = { };
      users.users.albedo = {
        isNormalUser = true;
        group = "albedo";
        description = "albedo agent (unprivileged)";
        extraGroups = [ "systemd-journal" ];
        openssh.authorizedKeys.keys = [
          "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAYVnT3IYYg+HdoK9H+TEmjoTke9v3/6DC7kMmxZ93tKWxtJJaERuVa9zf7sjdfjPpviQc/6TZ052/zYkIJMbiZcWNo7rQW0bcM4VLLcZ82hHfjoMc/6pR6y8ih80R7OMTtEBqiWVOmsaC8i/BxYJ1DbmM1mRUXOXrQ4kghsf3Z1l2UwiNu6T9Ivx5Gcvy++5udu9NdLPYlaB8HEFMI6X6oDsFMSsdvFNVeHost8sPat59fHtiUqemqLZaWEJJhDQBCBEVNoWUY+XE0nuBgapCtjwyu9fVedDLWkMHntHw3aHw1prKymNtjTvguZbHELSnTwJY4b4orB4zufQBmYBLh1IcZats5Z/LBP+9T9dR3vjFB8Nb6FAMLtlH40TysS394uuyh8zfvrWDB5D7SZX5EwpQ7+lcv3ls2NkPhXc7MSnJAWIg9Bc9zglMa9Wn8eumcA8FFJvrpfkBis++/hrIhLiFa/J2QZu0251cMh7DUqieeIAio7VXrEKgZbEndu3+wh1PCK0a3UOyQyVFWdmXWYjIkjA30WIIYPFCcxKpjT8GZRP6XvmVKr9dfmk+U6RGO1vOGGv0izlobSpiwYcP4xt2T5P1sVNxSEenPM+zVDUZsbo6rHy7YNuMgevwsvkzFdt9wiZXUBu/PtMSXOCm+lEe4/GGtYXylGijdDjR3v//FrqNZIXHmQhUGLkg4Bn2InlaKQ+fpkJnqFMoc6coxX6oA1G/NSjUbGAOtOOmvZJDk/tsenMpHGV9KRgGtRWc/Tvw9vtzQXrNNt2/5lL8E6rB9pVkOxGuj292xU2ANJm2h4+apzktcUMW7qCf1eio6Tw5m1nKvJeUFjijeB/E1bpYNDx9TCRJMRpSiHjMkJfgmUMKdfMXm5hDm/cH3uZHW8kSrO2ikQvQEZQZCocmoxDxnp88+EEMb6fnchf1wO0h6w61XK1mK8gfSwnh1FF0QBrAKaV+rt5YvqqHZoqPH+UOZS/7XkbkQUtE4Ep+DWHLQM7H8QG2sCtoz5wKGu56ldjUJpBNDBQXmKhpBXjml9LGAxUMdrNkreyPSgmqwWMjm0YzhRAru66sLiqoez7CMldUpXcNjmzv0NrYmGAN0xE6JRlOKoDRiyCIveX5vKzr0lls2qWqqU5GAtqOZPbUzpecBQ/LZCMloeTHQ0fFrWeV4gqwTWOXeyFy4mA3R7wJxEyTMmK3s8MtrNGPR/UprVTYrPGLy7lk/I5+3vjfzbO7xvHi9E6KyQDGhrwaV2RTHQXY3mOOahc5BfS7jaBnHCL+kVo7s4T3uzajBD6Czrn2a0A5+yePukNs6iJwvwAWpNbL0/2cHvEcNM2OseJsP/e2tW0kwRvSNpq6tnAKEEVYH3/CX94nVH576lzJxEIqjdWhssBdYR09/kn1j8gwM+cJCY3EbI+KRPtYaFgn71JjXyzO/krHRpDjYl7TyE+6QY8JCgNOqVaSx0kwvQINnjlonVH68kBiPaloJGG6SbVBeCmEbMwikgS2KBozE3TIVw5gLjIP3q23Wa+hCUh1P5/9hUF0e+MgHPupQapzXevrhvF9HFtL3uIym/syqjWUbdEHfbDqqFTgCpjkimVFcgmTvm1r+ibFJK0rJSalmqFIfvoaTI2/ckXKfOm5GtZCDEo4NxVMY9llSz/Vp+IDArfdfAk1iR6CUrbRkMHKzpqmLnV0zjVuH0N0HE2tDTml6kXFS4KARZaZ991AGIweqzSiZy2M8x02Q4WxOdRkiIizo1zWSPU7RE7cvV/xNJQYgUX/LYCPudABSLS5mebj albedo@pallas"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGX9r/aBfkor0VB1lO6OhbTGK/fkf2CA7YetE7pnRmvg albedo@pallas"
        ];
      };

      environment.systemPackages = [ deploy ];

      security.sudo.extraRules = [
        {
          users = [ "albedo" ];
          commands = [
            {
              command = "/run/current-system/sw/bin/albedo-deploy-main";
              options = [ "NOPASSWD" ];
            }
          ];
        }
      ];

      # Scheduled and triggered upgrades alike take the cluster Lease on servers (via the API
      # VIP). Lease held by another server: the run fails and alerts. No API at all: the run
      # proceeds without the lock (quorum is already gone). albedo-deploy-main stays
      # fail-closed.
      systemd.services.nixos-upgrade.serviceConfig = lib.mkIf isServer {
        ExecStartPre = [ "${lease} acquire" ];
        ExecStopPost = [ "${lease} release" ];
      };

      assertions = [
        {
          assertion = !(lib.elem "wheel" config.users.users.albedo.extraGroups);
          message = "the albedo account must never be in wheel (Nix trusted-users is root-equivalent)";
        }
      ];
    };
}
