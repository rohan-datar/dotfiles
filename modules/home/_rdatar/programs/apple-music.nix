{ pkgs, ... }:
let
  pwaBrowser = pkgs.lib.getExe pkgs.google-chrome;
in
{
  xdg.desktopEntries.appleMusic = {
    name = "Apple Music";
    exec = "${pwaBrowser} --app=https://music.apple.com/in/";
    icon = ../assets/icons8-apple-music-480.png;
  };
}
