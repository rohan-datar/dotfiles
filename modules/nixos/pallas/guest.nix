{ inputs, self, ... }:
{
  # The albedo host itself (ADR 0012), imported by the KubeVirt VM (hosts/pallas, ADR 0017).
  # Hypervisor, disks, networking and backup stay in hosts/pallas.
  flake.modules.nixos.pallas-guest =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      albedo = inputs.albedo.packages.${pkgs.stdenv.hostPlatform.system}.albedo;
      home = config.users.users.rdatar.home;
      albedoHome = "${home}/.albedo";
      # Same PATH shape as upstream's Home Manager unit: system profile only (no HM here).
      servicePath = lib.makeBinPath [
        config.nix.package
        "/run/current-system/sw"
      ];
      unitEnv = [
        "ALBEDO_HOME=${albedoHome}"
        "PATH=${servicePath}"
      ];
    in
    {
      imports = [
        inputs.home-manager.nixosModules.home-manager
        self.modules.nixos.rdatar # owner account + SSH keys (owner-approved, 2026-11-22)
        self.modules.nixos.rex
        self.modules.generic.ssh-known-hosts
        self.modules.nixos.sshd-algorithms
      ];

      options.pallas.webAllow = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        description = ''
          Networks albedo-web serves (`--allow`, repeated): it binds this machine's address
          inside each and accepts only clients from them.
        '';
      };

      config = {
        networking.hostName = "pallas";

        # Local names (luna.lan, sol.lan) come from the router's DNS; never fall back to
        # public resolvers, which can't answer them.
        services.resolved.settings.Resolve.FallbackDNS = [ "" ];

        # Manage shared coding skills and sync Org notes like on the workstations.
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          users.rdatar = {
            imports = [
              self.modules.homeManager.coding-agent-skills
              self.modules.homeManager.org-notes-sync
            ];
            services.org-notes-sync = {
              enable = true;
              hostId = "pallas";
              initialSource = "path2"; # Storage Box is authoritative for the first run
              scheduleOffsetMinutes = 7; # Mac :00, desktop :05
              sshKeyFile = "${home}/.ssh/org-storage-box"; # VM's own key, owner-authorized
            };
            home.stateVersion = "25.11";
          };
        };

        services.openssh = {
          enable = true;
          # Host keys live under /var/lib/ssh, carried over from the retired microVM at the
          # 2026-12-19 cut-over, so clients keep one known host key.
          hostKeys = [
            {
              path = "/var/lib/ssh/ssh_host_ed25519_key";
              type = "ed25519";
            }
            {
              path = "/var/lib/ssh/ssh_host_mldsa44_ed25519_key";
              type = "mldsa44-ed25519";
            }
            {
              path = "/var/lib/ssh/ssh_host_ecdsa_nistp384_key";
              type = "ecdsa";
              bits = 384;
            }
          ];
          settings = {
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
          };
        };

        # Inside the VM the owner account may be a trusted Nix user: the guest kernel is
        # the boundary, not this setting (ADR 0012 threat model).
        nix.settings = {
          experimental-features = [
            "nix-command"
            "flakes"
          ];
          trusted-users = [ "@wheel" ];
        };
        # Root inside its own VM is intended (owner, 2026-11-22): the guest kernel is the
        # boundary. The account has no password, so sudo must not ask for one.
        security.sudo.wheelNeedsPassword = false;

        environment.systemPackages = [
          albedo
          inputs.editorconfig.packages.${pkgs.stdenv.hostPlatform.system}.nvim-minimal
          pkgs.git
          pkgs.openssh
          pkgs.ripgrep
          pkgs.sqlite
          pkgs.rsync
          self.packages.${pkgs.stdenv.hostPlatform.system}.road-runner
          pkgs.just
          # Remote kernels and session moves stage albedo's Python env with the host
          # interpreter; without one uv downloads a generic CPython NixOS can't run.
          pkgs.python311
          # Homelab operations from agent sessions (read-only cluster access, PR workflows):
          pkgs.kubectl # ~/.kube/config = albedo-readonly ServiceAccount (oort-cloud PR #15)
          pkgs.fluxcd # flux get/logs/tree (reads only, with that identity)
          pkgs.k9s
          pkgs.gh # PRs as the pallas-agent App (token from ~/.config/albedo/gh-agent-token)
          pkgs.openssl # gh-agent-token signs the App JWT
          pkgs.curl
          pkgs.jq
          pkgs.yq-go
          pkgs.crane # image digests from registries
          pkgs.sops # encrypt-only here: pallas is not a SOPS recipient
          pkgs.age
          pkgs.pkl # render oort-cloud (CI pins the same 0.32.x)
          pkgs.go # pin-policy tests
          pkgs.actionlint
          # Gemini models for albedo, which runs Google's unmodified CLI as a coding agent over
          # ACP (`agy acp`). Sign in once with `agy login --no-browser`.
          pkgs.antigravity-cli
        ];

        # Generic Linux binaries (uv-managed tools, prebuilt CLIs) run inside this VM.
        programs.nix-ld.enable = true;

        zramSwap.enable = true;

        # Long-lived user services without an interactive login.
        users.users.rdatar.linger = true;

        # The units log into ALBEDO_HOME; on a fresh /home it must exist before they start,
        # or systemd fails at the STDOUT step (status 209).
        systemd.tmpfiles.rules = [ "d ${albedoHome} 0700 rdatar users -" ];

        # Mirrors upstream nix/home-manager/module.nix (albedo 96aeaa8): the CLI recognises
        # the stable albedo.service name for lifecycle operations.
        systemd.user.services.albedo = {
          description = "albedo daemon";
          unitConfig = {
            ConditionUser = "rdatar";
            StartLimitIntervalSec = 60;
            StartLimitBurst = 5;
          };
          serviceConfig = {
            Type = "exec";
            ExecStart = "${albedo}/bin/albedo daemon --serve";
            Environment = unitEnv ++ [
              # Outside an SSH session agy tries a desktop keyring, then a legacy file name, and
              # misses the token `agy login` saved (google-antigravity/antigravity-cli#2802).
              "AGY_CLI_FORCE_FILE_TOKEN_STORAGE=true"
            ];
            KillMode = "process";
            Restart = "on-failure";
            RestartSec = 3;
            RestartPreventExitStatus = "75 78";
            TimeoutStopSec = 45;
            StandardOutput = "append:${albedoHome}/daemon.log";
            StandardError = "append:${albedoHome}/daemon.log";
          };
          wantedBy = [ "default.target" ];
        };

        # Upstream's web unit plus --public-url, which `albedo web --save` cannot persist.
        systemd.user.services.albedo-web = {
          description = "Albedo web gateway";
          after = [ "albedo.service" ];
          unitConfig.ConditionUser = "rdatar";
          serviceConfig = {
            Type = "exec";
            ExecStart = lib.concatStringsSep " " (
              [
                "${albedo}/bin/albedo-web"
                "--foreground"
                "--service"
                "--no-open"
                "--port 4317"
              ]
              ++ map (network: "--allow ${network}") config.pallas.webAllow
              ++ [ "--public-url https://ai.rdatar.com" ]
            );
            Environment = unitEnv;
            KillMode = "process";
            Restart = "on-failure";
            RestartSec = 3;
            StandardOutput = "append:${albedoHome}/web.log";
            StandardError = "append:${albedoHome}/web.log";
          };
          wantedBy = [ "default.target" ];
        };

        time.timeZone = "America/Chicago";
      };
    };
}
