{
  config,
  lib,
  pkgs,
  inputs,
  self,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) system;
  paneru = config.home-manager.users.rohandatar.services.paneru;
in
{
  imports = [
    ./user.nix
    self.modules.darwin.rohandatar
    self.modules.darwin.graphical
    self.modules.darwin.pallas-access # albedo VM may SSH in as rohandatar (owner, 2026-11-22)
  ];

  environment.pathsToLink = [ "/libexec" ];

  homebrew = {
    enable = true;

    brews = [
      "xcode-build-server"
    ];

    casks = [
      "beeper"
      "omnidisksweeper"
      "windows-app"
      "vorssaint"
    ];
  };

  networking = {
    hostName = "Rohans-MacBook";
    localHostName = "Rohans-MacBook";
    computerName = "Rohans-MacBook";
  };

  environment.variables = {
    LC_ALL = "en_US.UTF-8";
    FLAKE = "/Users/rohandatar/nix";
    NH_FLAKE = "/Users/rohandatar/nix";
  };

  launchd.agents.vicinae = {
    serviceConfig = {
      Program = "/Applications/Nix Apps/Vicinae.app/Contents/MacOS/vicinae-cli";
      ProgramArguments = [
        "${pkgs.vicinae}/bin/vicinae"
        "server"
      ];
      RunAtLoad = true;
      KeepAlive = {
        Crashed = true;
        SuccessfulExit = false;
      };
      ProcessType = "Interactive";
    };
  };

  # Remote Login for albedo
  services.openssh = {
    enable = true;
    extraConfig = ''
      PasswordAuthentication no
      KbdInteractiveAuthentication no
    '';
  };

  services.lorri.enable = true;
  services.emacs = {
    enable = true;
    package = inputs.editorconfig.packages.${system}.rdmacs;
  };

  # OmniWM pauses window management unless "Displays have separate Spaces"
  # is on (the macOS default); pin it so it can't drift.
  system.defaults.spaces.spans-displays = false;

  launchd.user.agents.emacs.serviceConfig.Program =
    "/Applications/Nix Apps/Emacs.app/Contents/MacOS/Emacs";

  # paneru is a bare binary run by a home-manager agent: give it a stable
  # signed copy. The store path in the environment makes home-manager restart
  # the agent when paneru is updated. Only active while paneru is imported
  # (modules/home/_rohandatar/default.nix); OmniWM needs none of this.
  nix-codesign.programs.paneru = lib.mkIf paneru.enable {
    source = lib.getExe paneru.finalPackage;
    identifier = "com.github.karinushka.paneru";
  };
  home-manager.users.rohandatar.launchd.agents.paneru.config = lib.mkIf paneru.enable {
    Program = lib.mkForce config.nix-codesign.programs.paneru.path;
    EnvironmentVariables.NIX_CODESIGN_SOURCE = config.nix-codesign.programs.paneru.source;
  };

  services.netbird.enable = true;
  # The netbird UI in nixpkgs is broken on darwin and the brew
  # version defaults to /var/run/netbird.sock, while the nix-darwin
  # services uses /var/run/netbird/sock, so we symlink them on startup
  launchd.daemons.netbird-sock-link = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/ln"
        "-sf"
        "/var/run/netbird/sock"
        "/var/run/netbird.sock"
      ];
      RunAtLoad = true;
    };
  };

  environment.systemPackages = builtins.attrValues {
    inherit (pkgs)
      mkalias
      iina
      vicinae
      appcleaner
      container
      ;
    emacs = inputs.editorconfig.packages.${system}.rdmacs;
    texlive = inputs.editorconfig.packages.${system}.texliveCombined;
  };

  # $ darwin-rebuild changelog
  system.stateVersion = 5;

  nixpkgs.hostPlatform = "aarch64-darwin";
}
