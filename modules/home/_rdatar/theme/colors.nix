{
  inputs,
  options,
  ...
}:
{
  imports = [
    inputs.catppuccin.homeModules.catppuccin
  ];

  home.pointerCursor.enable = true;

  catppuccin = {
    autoEnable = true;
    enable = true;
    sources = options.catppuccin.sources.default;

    flavor = "mocha";
    accent = "blue";

    cursors = {
      enable = true;
      accent = "dark";
    };

    gtk.icon.enable = true;
    zed.icons.enable = true;
    firefox.enable = true;
    kvantum.enable = true;
    starship.enable = false;
    waybar.enable = false;
    eza.enable = false;
    fzf.enable = false;
  };
}
