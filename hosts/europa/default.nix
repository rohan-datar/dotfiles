{
  config,
  lib,
  self,
  ...
}:
let
  topology = self.meta.topology;
in
{
  imports = [
    ./hardware-configuration.nix
    ./disks.nix
    self.modules.nixos.rdatar
    self.modules.nixos.server
    self.modules.nixos.intel-cpu
    self.modules.nixos.intel-gpu
    self.modules.nixos.bluetooth
    self.modules.nixos.k3s-agent
    self.modules.nixos.metrics-agent
    self.modules.nixos.media-watchdog # watches callisto from the outside
    self.modules.nixos.auto-upgrade # unattended upgrades; canary slot, first
    self.modules.nixos.albedo-ops # albedo VM: observe + deploy-merged-main (tiers)
    self.modules.nixos.mail # msmtp transport for backup failure mail
    self.modules.nixos.media-storage
    self.modules.nixos.ups-secondary # on the SKE UPS; follows ganymede's CyberPower (same circuit)
  ];

  # Termix: add only this host's public key here, not the private key.
  users.users.rdatar.openssh.authorizedKeys.keys = [
    # ECDSA P-384: Termix's ssh2 has no ML-DSA.
    "ecdsa-sha2-nistp384 AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBD8r1TZUPAqj0vRDR6hzr5EDVnxLhu/6lTqgVFDQ3lrAs+i3Tdei3+VMMSCVfVHFtaR0rUecoPZ1gXkcA2BrAexf7/wLxBOge32KUIe9+KgYM6EMhMZW8IQfLD66FVAtnQ== europa-termix"
  ];

  # Native recovery bastion; only OPNsense Caddy can reach the backend.
  # Use fresh state; the retired Warpgate deployment used /var/lib/warpgate.
  services.warpgate = {
    enable = true;
    settings = {
      database_url = "sqlite:/var/lib/warpgate-recovery/db";
      http = {
        listen = "${topology.hosts.europa.lanAddress}:8888";
        external_host = "portal.rdatar.com";
        external_port = 443;
        certificate = "/var/lib/warpgate-recovery/tls.certificate.pem";
        key = "/var/lib/warpgate-recovery/tls.key.pem";
        trust_x_forwarded_headers = true;
      };
      ssh = {
        enable = false;
        keys = "/var/lib/warpgate-recovery/ssh-keys";
      };
      sso_providers = [ ];
    };
  };
  systemd.services.warpgate.serviceConfig.StateDirectory = lib.mkForce "warpgate-recovery";

  age.secrets.k3s-token.file = ../../secrets/k3s-token.age;

  services.k3s = {
    serverAddr = "https://${topology.k3sApiAddress}:6443";
    tokenFile = config.age.secrets.k3s-token.path;
    # Native media services are gone (Wave 4, 2026-11-21): europa is a regular agent. Reserve
    # only what the OS itself needs. Note: k3s applies --node-taint at registration only, so the
    # old homelab.dev/staging taint must also be removed with kubectl.
    extraKubeletConfig = {
      systemReserved = {
        cpu = "250m";
        memory = "1Gi";
      };
      kubeReserved = {
        cpu = "250m";
        memory = "768Mi";
      };
    };
  };

  system.autoUpgrade.dates = "*-*-* 03:30";

  boot.kernelModules = [ "btusb" ];

  networking = {
    hostName = "europa";
    interfaces = {
      enp1s0.ipv4.addresses = [
        {
          address = topology.hosts.europa.lanAddress;
          prefixLength = 19;
        }
      ];
    };
    defaultGateway = {
      address = topology.gatewayAddress;
      interface = "enp1s0";
    };

    nameservers = [ topology.gatewayAddress ];

    # SSH, and node_exporter for the controller's Prometheus. LAN interface
    # only, so the VPN namespace on wg-br cannot reach sshd.
    firewall.interfaces.enp1s0.allowedTCPPorts = [
      22
      9100
    ];

    # Prepend both rules so trusted interfaces and other allow rules cannot
    # bypass the source check for this forwarded-header-trusting listener.
    firewall.extraCommands = ''
      iptables -I nixos-fw 1 -d ${topology.hosts.europa.lanAddress}/32 -p tcp --dport 8888 -j DROP
      iptables -I nixos-fw 1 -i enp1s0 -s ${topology.gatewayAddress}/32 -d ${topology.hosts.europa.lanAddress}/32 -p tcp --dport 8888 -j nixos-fw-accept
    '';
  };

  homelab.ups.wakeOnLanInterface = "enp1s0";

  system.stateVersion = "25.11";
}
