# Stable code signatures for Nix-installed macOS apps and launchd programs.
#
# macOS remembers privacy permissions (Accessibility, Screen Recording, ...)
# against an app's designated requirement. Nix output is ad-hoc signed, so
# that requirement is the binary's hash and every rebuild that touches a
# binary or wrapper looks like a new app. This module re-signs the installed
# copies with a self-signed certificate that lives only on this machine
# (generated on first activation in `stateDir`), turning the requirement
# into `identifier X and certificate leaf = H"..."`, which survives rebuilds.
#
# Covered automatically: ad-hoc/unsigned bundles in /Applications/Nix Apps
# and in home-manager's copyApps directory. Apps signed by a real developer
# are left alone. Bare binaries that launchd runs go in `programs`, which
# copies them to a stable path; point the job's `Program` at `.path`.
_: {
  flake.modules.darwin.codesign =
    {
      config,
      options,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.nix-codesign;
      script = pkgs.writeShellScript "nix-codesign" (builtins.readFile ./codesign.sh);
      run = lib.escapeShellArgs [
        "/usr/bin/env"
        "NIX_CODESIGN_STATE_DIR=${cfg.stateDir}"
        "NIX_CODESIGN_IDENTITY=${cfg.identity}"
        # LaunchServices registrations are per user; refresh the primary user's.
        "NIX_CODESIGN_USER=${config.system.primaryUser}"
        "${script}"
      ];

      homeManagerAppDirs = lib.optionals (cfg.signHomeManagerApps && options ? home-manager) (
        lib.mapAttrsToList (user: hm: {
          dir = "${hm.home.homeDirectory}/${hm.targets.darwin.copyApps.directory}";
          owner = user;
        }) (lib.filterAttrs (_: hm: hm.targets.darwin.copyApps.enable or false) config.home-manager.users)
      );
    in
    {
      options.nix-codesign = {
        identity = lib.mkOption {
          type = lib.types.str;
          default = "nix-codesign";
          description = "Common name of the self-signed code-signing certificate.";
        };

        stateDir = lib.mkOption {
          type = lib.types.str;
          default = "/var/db/nix-codesign";
          description = ''
            Root-only directory holding the signing keychain and its password.
            Deleting it creates a new identity, which also resets permissions.
          '';
        };

        appDirectories = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ "/Applications/Nix Apps" ];
          description = "System app directories whose ad-hoc signed bundles are re-signed.";
        };

        signHomeManagerApps = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Also re-sign apps home-manager copies into each user's copyApps directory.";
        };

        programDir = lib.mkOption {
          type = lib.types.str;
          default = "/opt/nix-codesign/bin";
          description = "Where signed copies of `programs` are installed.";
        };

        programs = lib.mkOption {
          default = { };
          description = ''
            Standalone executables (not inside an app bundle) to copy to a
            stable path and sign, typically ones a launchd agent runs. Set the
            agent's `Program` to `config.nix-codesign.programs.<name>.path`.
          '';
          type = lib.types.attrsOf (
            lib.types.submodule (
              { name, ... }:
              {
                options = {
                  source = lib.mkOption {
                    type = lib.types.str;
                    description = "Executable to copy, e.g. `lib.getExe pkg`.";
                  };
                  identifier = lib.mkOption {
                    type = lib.types.str;
                    default = "org.nixos.nix-codesign.${name}";
                    description = "Code-signing identifier";
                  };
                  path = lib.mkOption {
                    type = lib.types.str;
                    readOnly = true;
                    default = "${cfg.programDir}/${name}";
                    description = "Stable path of the signed copy.";
                  };
                };
              }
            )
          );
        };
      };

      config = {
        # Runs right after nix-darwin copies /Applications/Nix Apps (which
        # resets the copies to their ad-hoc signatures) and before launchd
        # jobs are (re)loaded, so agents start from signed binaries.
        system.activationScripts.applications.text = lib.mkAfter ''
          echo "signing Nix apps with a stable identity..." >&2
          if ${run} ensure-identity; then
            ${lib.concatMapStrings (dir: ''
              ${run} sign-apps ${lib.escapeShellArg dir} || true
            '') cfg.appDirectories}
            ${lib.concatStrings (
              lib.mapAttrsToList (_: p: ''
                ${run} sign-program ${
                  lib.escapeShellArgs [
                    p.source
                    p.path
                    p.identifier
                  ]
                } || true
              '') cfg.programs
            )}
            ${run} prune-programs ${
              lib.escapeShellArgs ([ cfg.programDir ] ++ lib.attrNames cfg.programs)
            } || true
          else
            echo "nix-codesign: warning: could not set up the signing identity; apps keep ad-hoc signatures" >&2
          fi
        '';

        # home-manager copies its apps during postActivation; sign them after.
        system.activationScripts.postActivation.text = lib.mkIf (homeManagerAppDirs != [ ]) (
          lib.mkAfter ''
            echo "signing home-manager apps with a stable identity..." >&2
            if ${run} ensure-identity; then
              ${lib.concatMapStrings (d: ''
                ${run} sign-apps ${
                  lib.escapeShellArgs [
                    d.dir
                    d.owner
                  ]
                } || true
              '') homeManagerAppDirs}
            fi
          ''
        );
      };
    };
}
