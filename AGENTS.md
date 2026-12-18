# AGENTS.md

Guidance for coding agents working in this repository.

## Overview

This repository is a NixOS and nix-darwin flake managing seven hosts across Linux and macOS, built on `flake-parts`, `easy-hosts`, `home-manager`, and `nix-wrapper-modules`.

## Key commands

```bash
# List all workflows (default recipe)
just

# Format all files (nixfmt, shfmt, stylua, deadnix, statix, keep-sorted, just)
just fmt

# Evaluate the flake without building (catches syntax and type errors)
just check

# Rebuild and switch the current system
just rebuild

# Commit all repo changes with a standardized message
just commit

# Format, check (warn), rebuild, and commit
just switch

# Pull, update the lock, check (require), then switch
just update

# Garbage-collect and optimise the store, keeping N generations (default 3)
just clean

# Build a specific host without switching
nix build .#nixosConfigurations.home-desktop.config.system.build.toplevel
nix build .#nixosConfigurations.europa.config.system.build.toplevel
nix build .#darwinConfigurations.Rohans-MacBook.config.system.build.toplevel
```

## Architecture

### Flake entry point

`flake.nix` delegates to `flake-parts` via `inputs.import-tree ./modules` and imports `inputs.nix-wrapper-modules.flakeModules.wrappers` separately. Every non-underscored `.nix` file under `modules/` is discovered automatically as a `flake-parts` module. Underscore-prefixed directories are skipped and imported explicitly. Features are exposed as aspects under `flake.modules.<class>.<name>`. Discovery registers definitions; host and umbrella imports activate them.

The modules in `modules/flake/` configure the flake itself:
- `args.nix`: output systems and `perSystem` `pkgs` configuration.
- `formatter.nix`: `treefmt` with `nixfmt`, `deadnix`, `statix`, `shfmt`, `shellcheck`, `stylua`, `keep-sorted`, and `just`.
- `modules.nix`: enables the `flake.modules.*` namespace.
- `wrappers.nix`: excludes Linux-only wrappers (`niri`, `noctalia`) on Darwin.

Workflows live in the root `Justfile`.

### Host management (`easy-hosts`)

Hosts are defined in `modules/hosts.nix` with their class and architecture:

| Host | Class | Arch | Role |
| --- | --- | --- | --- |
| `home-desktop` | nixos | x86_64 | Desktop (Niri/Noctalia, NVIDIA) |
| `Rohans-MacBook` | darwin | aarch64 | MacBook (OmniWM, Homebrew) |
| `io` | nixos | x86_64 | k3s bootstrap control plane, etcd backups (no home-manager) |
| `ceres` | nixos | x86_64 | ZFS storage, SMB/NFS/iSCSI, tainted k3s control plane (no home-manager) |
| `callisto` | nixos | x86_64 | Home Assistant VM, Gatus, speedtest, k3s control plane (no home-manager) |
| `europa` | nixos | x86_64 | k3s worker, Warpgate recovery bastion, watchdog (no home-manager) |
| `ganymede` | nixos | x86_64 | k3s GPU worker (Tesla P100), `pallas` microVM, backups (no home-manager) |

`pallas` (the albedo VM) is also defined outside easy-hosts as `nixosConfigurations.pallas` (`modules/nixos/pallas/kubevirt.nix`, KubeVirt guest, ADR 0017); `modules/nixos/pallas/guest.nix` holds what it shares with the ganymede microVM.

`perClass` applies `self.modules.<class>.default`, and `shared` applies `self.modules.generic.shared`. Each host directory (`hosts/{name}/`) holds `default.nix`, `hardware-configuration.nix`, and `disks.nix` or `user.nix` as needed. Everything else is opted into by importing aspects (such as `self.modules.nixos.graphical` or `self.modules.nixos.rdatar`).

### Module hierarchy

```text
modules/
  meta.nix          flake.meta.defaults (default programs)
  topology.nix      typed flake.meta.topology (shared host addresses, gateway, identity, media paths)
  infrastructure/   cross-host relationships: NAS/media storage and controller/media monitoring
  hosts.nix         easy-hosts configuration
  home-manager.nix  flake.modules.{nixos,darwin}.home-manager aspect (graphical umbrellas only)
  users/            OS account aspects (rdatar, rohandatar, pallas-access)
  shared/           generic.shared aspect applied to all hosts (base, nixpkgs, variables)
  nixos/            NixOS aspects (hardware, graphical, server, k3s, albedo-ops, host services)
  darwin/           macOS aspects (system prefs, homebrew, codesign, packages)
  home/             Home Manager aspects; per-user configs in _{username}/ (plain HM modules)
  wrapped/          nix-wrapper-modules definitions for CLI and desktop tools
  flake/            flake-parts configuration (args, formatter, modules, wrappers)
```

### Aspects

Features are organized as aspects under `flake.modules.<class>.<name>`. Enablement is import-based: there are no custom enable flags, and importing an aspect enables it. Custom metadata options live at the flake level in `flake.meta.defaults` (`modules/meta.nix`) and `flake.meta.topology` (`modules/topology.nix`). Aspect files capture these through the outer `flake-parts` `config`; plain host modules read `self.meta.topology`.

Keep shared addresses and identity naming in `modules/topology.nix`. `modules/infrastructure/media-storage.nix` owns the media export and mount paths and defines both `nas-nfs` and `media-storage`; hosts import their side explicitly. Inventory data does not enable services. Keep interface names, prefix lengths, and hardware policy host-local, and never read another host's evaluated `nixosConfigurations` to obtain shared facts.

`modules/infrastructure/media-monitoring.nix` owns the direct-probe list (`media-probes`, imported by `gatus`), probing k3s media apps through Cilium's `gateway/internal` VIP (`10.10.2.20`) without OPNsense Caddy or Authelia forward auth. Public auth checks stay separate; preserve endpoint ordering when changing Gatus.

The NixOS `graphical` umbrella does not choose a compositor: `home-desktop` explicitly imports `niri-desktop`. Keep display scaling and workstation DRM workarounds host-local, and keep NVIDIA settings in `nvidia`. NAS host ID, pool, and boot policy live in `hosts/ceres/default.nix`. `callisto` imports generic `libvirt` plus its plain `haos.nix` module for guest USB passthrough, shutdown behavior, and domain definition.

### Home Manager integration

Home Manager is a graphical-host concern. `flake.modules.<class>.home-manager` (in `modules/home-manager.nix`) is imported by the `graphical` umbrella aspects with `useGlobalPkgs = true` and `useUserPackages = true`. Server hosts have no Home Manager. All hosts receive wrapped CLI tools (`modules/wrapped/`) through the shared `base` aspects; `server` adds administrative tools, minimal Neovim/Helix, and wrapped `direnv`. Per-user configs live in `modules/home/_{username}/` (underscore-prefixed so `import-tree` skips them), exposed as `flake.modules.homeManager.{username}` by `modules/home/users.nix` and attached in each graphical host's `user.nix`. The `flake-parts` definitions in `modules/home/_internal/` are registered by `modules/home/default.nix`, separately from its default aspect selection.

### Secrets

Secrets are encrypted with Ragenix under `secrets/`. Never commit plaintext secrets.

## Conventions

- **Formatter**: Run `just fmt` before committing. `just switch` runs it automatically.
- **keep-sorted**: Lists between `# keep-sorted start` and `# keep-sorted end` are sorted by the formatter.
- **Module pattern**: Define `flake.modules.<class>.<name>` aspects. Keep OS and Home Manager `pkgs`, `config`, and `osConfig` inside the aspect body. Capture outer `flake-parts` `config` only to read `flake.meta.defaults` or `flake.meta.topology`.
- **Conditional config**: Gate features by import, not flags. Put graphical-only settings in aspects imported by the `graphical` umbrellas. Use `_class` checks for NixOS vs Darwin differences when one file defines both classes, and `pkgs.stdenv.hostPlatform` checks inside Home Manager modules.
- **CI**: Pushes trigger `nix flake check` on Linux and macOS runners; all six NixOS host closures build on `main` and publish to the signed Storage Box binary cache. Pull requests are checked by `.github/workflows/pin-policy.yml`. The flake lock updates on a Tue/Thu schedule with auto-merge after checks pass.
