{
  config,
  inputs,
  lib,
  pkgs,
  self,
  ...
}:
let
  host = self.meta.topology.hosts.ganymede.lanAddress;
  port = 8080;
  podCIDR = "10.42.0.0/16";
  keyFile = config.age.secrets.llama-api-keys.path;
  gpuUnits = [
    "nvidia-power-cap.service"
    "gpu-fan-curve.service"
    "gen9-t4-ocsd.service"
  ];
in
{
  # One bare key per line, not CSV: albedo, Paperless, Mealie (the same keys as in oort-cloud's apps/llm).
  age.secrets.llama-api-keys.file = ../../secrets/llama-api-keys.age;

  services.llama-cpp = {
    enable = true;
    package = import ./llama-package.nix {
      inherit pkgs;
      src = inputs.p100-series;
    };
    settings = {
      inherit host port;
      api-key-file = "%d/api-keys";
      models-preset = "${./models.ini}";
      models-max = 1;
      metrics = true;
      no-ui = true;
      offline = true;
    };
  };

  # Match the existing SSD volume group (disks.nix), without taking ownership
  # of the files or granting the service the old pod's UID.
  users.groups.llm-models.gid = 10001;

  # Model tests run as albedo from /mnt/models/bench, beside this configuration. They need to read the
  # production models and to free the GPU by stopping this one service.
  users.users.albedo.extraGroups = [ "llm-models" ];
  security.sudo.extraRules = [
    {
      users = [ "albedo" ];
      commands =
        map
          (action: {
            command = "/run/current-system/sw/bin/systemctl ${action} llama-cpp.service";
            options = [ "NOPASSWD" ];
          })
          [
            "start"
            "stop"
          ];
    }
  ];

  systemd.services.llama-cpp = {
    wants = [ "network-online.target" ];
    after = gpuUnits ++ [ "network-online.target" ];
    bindsTo = gpuUnits;
    unitConfig = {
      RequiresMountsFor = [ "/mnt/models/llm" ];
    };
    environment = {
      HOME = "/var/lib/llama-cpp";
      CUDA_CACHE_PATH = "/var/cache/llama-cpp/cuda";
    };
    # llama-server skips empty and comment lines and disables auth if no keys
    # remain. Validate the same credential snapshot the router will read.
    preStart = ''
      LC_ALL=C ${pkgs.gawk}/bin/awk '
        !/^[[:graph:]]+$/ || /^#/ || /,/ { invalid = 1 }
        END { exit (NR == 0 || invalid) }
      ' "$CREDENTIALS_DIRECTORY/api-keys" || {
        echo "Expected one API key per line in ${keyFile}" >&2
        exit 1
      }
      mkdir -p "$CUDA_CACHE_PATH"
    '';
    serviceConfig = {
      LoadCredential = "api-keys:${keyFile}";
      SupplementaryGroups = [
        "llm-models"
        "video"
        "render"
      ];
      ReadOnlyPaths = [ "/mnt/models/llm" ];
      # The benchmark volume shares GID 10001.
      InaccessiblePaths = [ "-/mnt/models/llm-bench" ];
      UMask = "0077";
      CacheDirectoryMode = "0700";
      StateDirectoryMode = "0700";
      # CUDA reads /proc/driver/nvidia and the router sizes memory via /proc/meminfo.
      ProcSubset = lib.mkForce "all";
      DevicePolicy = "closed";
      DeviceAllow = [
        "char-nvidiactl rw"
        "char-nvidia-caps rw"
        "char-nvidia-frontend rw"
        "char-nvidia-uvm rw"
      ];
      # The router's model workers communicate over loopback.
      IPAddressDeny = "any";
      IPAddressAllow = [
        "localhost"
        host
        podCIDR
      ];
    };
  };

  # Cilium preserves pod source addresses on connections to the node.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -p tcp -s ${podCIDR} -d ${host} --dport ${toString port} -j nixos-fw-accept
  '';

  environment.systemPackages = [
    (pkgs.writeShellScriptBin "llm-smoke" ''
      exec ${lib.getExe pkgs.python3} -I ${./llm-smoke.py} "$@"
    '')
  ];
}
