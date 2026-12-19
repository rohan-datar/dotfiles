{
  programs.omniwm.enable = true;

  xdg.configFile."omniwm/settings.luau" = {
    source = ./omniwm-settings.luau;
    force = true;
  };
}
