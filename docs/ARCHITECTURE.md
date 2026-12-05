# Configuration architecture

This repository uses the dendritic `flake-parts` layout. Discovered files under `modules/` are `flake-parts` modules, and features are exposed as aspects under `flake.modules.<class>.<name>`. Underscore-prefixed directories are skipped by automatic discovery and imported explicitly.

## Flake structure

`flake.nix` uses `flake-parts` and `import-tree` to discover every non-underscored `.nix` file under `modules/`:

```nix
{
  outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } {
    imports = [
      (inputs.import-tree ./modules)
      inputs.nix-wrapper-modules.flakeModules.wrappers
    ];
  };
}
```

`modules/flake/` is discovered by the same import tree. `nix-wrapper-modules` is imported separately. Discovery only registers aspect definitions; host and umbrella imports select which aspects are active.

## Host management with easy-hosts

Hosts are declared in `modules/hosts.nix`:

```nix
config.easy-hosts = {
  hosts = {
    home-desktop = { class = "nixos"; };
    Rohans-MacBook = { arch = "aarch64"; class = "darwin"; };
    europa = { class = "nixos"; };
    ceres = { class = "nixos"; };
    callisto = { class = "nixos"; };
    io = { class = "nixos"; };
    ganymede = { class = "nixos"; };
  };
};
```

`easy-hosts` applies `self.modules.<class>.default` and `self.modules.generic.shared` to every host. Each host directory name matches `networking.hostName`, so `just switch` and `nixos-rebuild --flake .` select the right configuration automatically.

## Module system

Automatically discovered modules use the `flake-parts` module interface. Files in underscore-prefixed directories are imported explicitly and may be plain Home Manager modules.

### Flake configuration (`modules/flake/`)

- `args.nix`: output systems (`x86_64-darwin` excluded) and `perSystem` `pkgs`.
- `formatter.nix`: `treefmt` configuration.
- `modules.nix`: enables the `flake.modules.*` namespace.
- `wrappers.nix`: excludes Linux-only wrapper packages (`niri`, `noctalia`) on Darwin.

Workflows (`fmt`, `check`, `rebuild`, `commit`, `switch`, `update`, `clean`, `iso`, `install`) live in the root `Justfile`.

### Flake-level metadata

- `modules/meta.nix` defines `flake.meta.defaults` for default program names.
- `modules/topology.nix` defines `flake.meta.topology` for shared host LAN addresses (including `pallas` and external `homeassistant`), the OPNsense gateway, the k3s API VIP, identity provider endpoints, and media storage paths.

Aspects capture `config.flake.meta.topology` in an outer `let` before an inner OS or Home Manager module binds its own `config`. Plain host modules read `self.meta.topology`. No host evaluates another host's `nixosConfigurations` to read shared facts.

### Cross-host relationships (`modules/infrastructure/`)

`media-storage.nix` owns the media export path and mount point and defines both sides of the NFS relationship:

- `flake.modules.nixos.nas-nfs`: NAS LAN NFSv4 exports and source-IP firewall rules for k3s nodes, imported by `ceres`.
- `flake.modules.nixos.media-storage`: client NFSv4.2 mount, imported by `europa`.

`media-monitoring.nix` owns the direct media liveness probes (`flake.modules.nixos.media-probes`, imported by `gatus` on `callisto`), targeting Cilium's `gateway/internal` VIP (`10.10.2.20`). Public auth and certificate checks remain separate. Gatus uses `mkBefore` and `mkAfter` around these endpoints to preserve display order.

Keep repeated cross-host facts in `topology.nix` and co-locate both sides of a relationship when helpful. Keep interface names, prefix lengths, hardware configuration, and application policy host-local.

### Class-specific aspects (`modules/nixos/` and `modules/darwin/`)

Each file contributes one or more aspects under `flake.modules.nixos.*` or `flake.modules.darwin.*`. Hosts import the aspects they need.

- The NixOS `graphical` umbrella supplies the shared graphical environment without choosing a compositor. `home-desktop` imports `niri-desktop` for Niri, Noctalia, and its greeter. Generic Wayland variables stay in `wayland`, NVIDIA settings stay in `nvidia`, and display scaling and DRM workarounds stay in `hosts/home-desktop/default.nix`.
- Both graphical umbrellas import `modules/ai.nix`, which installs `omp`, `prime-agent`, and `albedo`.
- All five homelab servers import `server`, `metrics-agent`, `auto-upgrade`, `albedo-ops`, and `mail`, plus their role-specific k3s and host aspects (`controller/`, `ganymede/`, `io/`, `media-server/`, `nas/`).
- `modules/darwin/codesign.nix` provides stable ad-hoc/certificate code signing for macOS binaries that need persistent TCC permissions across Nix updates.

### Host-local hardware and guests

`hosts/ceres/default.nix` owns its ZFS `hostId`, existing `data-pool` import, and bootloader choices; `nas-zfs` only provides ZFS support and scrub/trim maintenance.

`callisto` imports generic `libvirt` plus `hosts/callisto/haos.nix`, which owns USB passthrough blacklisting, shutdown behavior, and the `haos-domain` service backed by `hosts/callisto/haos.xml`.

`ganymede` imports `pallas-vm`, which runs the persistent `albedo` microVM (`10.10.1.16`) bridged onto `br0`, plus `gpu-metrics` and `ocsd-thermal-bridge` for its Tesla P100.

### Home Manager aspects (`modules/home/`)

Files under `modules/home/_internal/` expose Home Manager aspects (`flake.modules.homeManager.<name>`). Because `import-tree` skips this directory, `modules/home/default.nix` imports their definitions explicitly and selects the common set for `flake.modules.homeManager.default`. Optional aspects such as `neovim-full` and `org-notes-sync` are selected in each graphical host's `user.nix`.

Home Manager is only enabled on graphical hosts (`modules/home-manager.nix`, imported by the `graphical` umbrellas with `useGlobalPkgs = true` and `useUserPackages = true`). Server hosts have no Home Manager. All hosts get wrapped CLI tools (`modules/wrapped/`) via `modules/base.nix`; `server` adds minimal editors and wrapped `direnv`.

Per-user configs live in `modules/home/_{username}/` as plain Home Manager modules, exposed by `modules/home/users.nix` as `flake.modules.homeManager.rdatar` and `flake.modules.homeManager.rohandatar`.

### Shared modules (`modules/shared/` and `modules/users/`)

`modules/shared/default.nix` defines `flake.modules.generic.shared`, which dispatches to `base`, `nixpkgs`, and `variables` based on `_class`. OS user accounts live in `modules/users/` (`rdatar`, `rohandatar`, `pallas-access`) and are imported explicitly by hosts.

## Secrets

Secrets are encrypted with Ragenix in `secrets/` with recipient keys declared in `secrets/secrets.nix`. Never commit plaintext secrets.

## Key files

- `flake.nix`: flake inputs and entry point.
- `Justfile`: build, switch, update, and formatting recipes.
- `modules/hosts.nix`: host declarations and `easy-hosts` configuration.
- `modules/flake/`: `flake-parts` configuration (`args`, `formatter`, `modules`, `wrappers`).
- `modules/meta.nix` and `modules/topology.nix`: flake-level metadata and LAN inventory.
- `modules/nixos/`: NixOS aspects.
- `modules/darwin/`: macOS aspects.
- `modules/home/`: Home Manager aspects and per-user modules.
- `modules/wrapped/`: wrapped packages via `nix-wrapper-modules`.
- `modules/shared/`: class-agnostic shared dispatch.
- `hosts/{hostname}/`: per-host configuration.
- `secrets/`: Ragenix-encrypted secrets.
