# Rohan's Nix configuration

NixOS and nix-darwin flake managing seven hosts (two workstations and five homelab servers) with `flake-parts`, `easy-hosts`, `home-manager`, and `nix-wrapper-modules`.

## Hosts

| Host | OS | Arch | Role |
| --- | --- | --- | --- |
| `home-desktop` | NixOS | `x86_64-linux` | Workstation (Niri, Noctalia, NVIDIA) |
| `Rohans-MacBook` | nix-darwin | `aarch64-darwin` | MacBook (OmniWM, Homebrew) |
| `io` | NixOS | `x86_64-linux` | k3s bootstrap control plane, etcd backups |
| `ceres` | NixOS | `x86_64-linux` | ZFS NAS, SMB/NFS/iSCSI, k3s control plane (tainted) |
| `callisto` | NixOS | `x86_64-linux` | Home Assistant VM (`haos`), Gatus, speedtest, k3s control plane |
| `europa` | NixOS | `x86_64-linux` | k3s worker, Warpgate recovery bastion, callisto watchdog |
| `ganymede` | NixOS | `x86_64-linux` | k3s GPU worker (Tesla P100), `pallas` microVM, OneDev/NAS backups |

## Layout

- `flake.nix`: flake inputs and `flake-parts` entry point.
- `Justfile`: common workflows (`just fmt`, `just check`, `just rebuild`, `just switch`, `just update`, `just clean`, `just iso`).
- `hosts/`: per-host configuration, disks, and hardware modules.
- `modules/`: auto-discovered `flake-parts` modules organized as `flake.modules.<class>.<name>` aspects. Underscore-prefixed directories (`_internal/`, `_rdatar/`, `_rohandatar/`) are imported explicitly.
- `modules/wrapped/`: standalone wrapped tools (`fish`, `git`, `tmux`, `ghostty`, `niri`, `noctalia`, `direnv`, `starship`, `fzf`, `eza`).
- `secrets/`: Ragenix-encrypted `.age` files.
- `docs/ARCHITECTURE.md`: detailed module and aspect architecture.
