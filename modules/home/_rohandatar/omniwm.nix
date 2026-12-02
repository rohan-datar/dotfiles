{
  # OmniWM (nixpkgs `omniwm`) via home-manager's programs.omniwm: installs the
  # app and runs it from a launchd agent at login. The release is Developer ID
  # signed, so its macOS permissions survive updates without nix-codesign.
  programs.omniwm = {
    enable = true;
    settings = ./omniwm-settings.toml;
  };
}
