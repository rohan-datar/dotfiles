{ lib, config, ... }:
{
  options.flake.meta.topology = lib.mkOption {
    type = lib.types.submodule {
      options = {
        hosts = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule {
              options = {
                lanAddress = lib.mkOption {
                  type = lib.types.str;
                  description = "Host's LAN address";
                };
              };
            }
          );
          description = "LAN inventory of managed hosts plus infra endpoints";
        };

        gatewayAddress = lib.mkOption {
          type = lib.types.str;
          description = "Default gateway (OPNsense)";
        };

        k3sApiAddress = lib.mkOption {
          type = lib.types.str;
          description = "Floating LAN IPv4 address for the k3s API";
        };

        identity = lib.mkOption {
          type = lib.types.submodule {
            options = {
              autheliaVip = lib.mkOption {
                type = lib.types.str;
                description = "Cilium L4 VIP for Caddy and the europa SSO watchdog";
              };
              lldapProbeVip = lib.mkOption {
                type = lib.types.str;
                description = "Cilium L4 VIP for the native directory watchdog";
              };
              hostname = lib.mkOption {
                type = lib.types.str;
                description = "Public hostname of the identity provider (Authelia's datars.org portal)";
              };
              baseUrl = lib.mkOption {
                type = lib.types.str;
                readOnly = true;
                default = "https://${config.flake.meta.topology.identity.hostname}";
                description = "Derived identity provider base URL";
              };
              issuerUrl = lib.mkOption {
                type = lib.types.str;
                readOnly = true;
                default = config.flake.meta.topology.identity.baseUrl;
                description = "Derived OIDC issuer URL (Authelia issues at its portal root)";
              };
            };
          };
          description = "Identity provider (Authelia) addressing";
        };

        mediaStorage = lib.mkOption {
          type = lib.types.submodule {
            options = {
              exportPath = lib.mkOption {
                type = lib.types.str;
                description = "Export path on the NAS (ceres) for the media NFS share";
              };
              mountPoint = lib.mkOption {
                type = lib.types.str;
                description = "Mount point on the consumer (europa)";
              };
            };
          };
          description = "NAS↔media NFS storage relationship";
        };
      };
    };
    description = "Shared topology inventory: host addresses, gateway, identity provider URLs, media storage paths";
  };

  # The inventory itself. mediaStorage paths live in
  # infrastructure/media-storage.nix so the NAS↔media relationship owns them.
  config.flake.meta.topology = {
    hosts = {
      ceres = {
        lanAddress = "10.10.1.10";
      };
      europa = {
        lanAddress = "10.10.1.11";
      };
      callisto = {
        lanAddress = "10.10.1.13";
      };
      io = {
        lanAddress = "10.10.1.14";
      };
      ganymede = {
        lanAddress = "10.10.1.15";
      };
      # The albedo VM (ADR 0017): KubeVirt on the cluster, reached over its SSH LoadBalancer VIP
      # (oort-cloud homelab.pallasSshVip). Its web UI goes through the gateway, not this address.
      pallas = {
        lanAddress = "10.10.2.29";
      };
      # External HAOS VM endpoint, not a managed flake host.
      homeassistant = {
        lanAddress = "10.10.1.12";
      };
    };
    gatewayAddress = "10.10.0.1";
    k3sApiAddress = "10.10.2.1";
    identity = {
      autheliaVip = "10.10.2.26";
      lldapProbeVip = "10.10.2.27";
      hostname = "auth.datars.org";
    };
  };
}
