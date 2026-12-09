# Icons: Papirus, with Adwaita and hicolor under it. Papirus has the
# monochrome tray icons that applications ask the bar for by name (Steam,
# Telegram, KeePassXC, input methods, ...); without a full theme the bar
# shows a placeholder for each of them.
#
# DankMaterialShell manages the icon theme itself (it sets GTK, Qt and
# gsettings) once one is chosen in its settings, and the bar switches between
# light and dark: Papirus-Light has dark tray icons for the light bar,
# Papirus-Dark light ones for the dark bar. The activation below chooses them
# in DMS's own settings file, which stays writable for the settings screen,
# and only while no icon theme is chosen there ("System Default"). A theme the
# user chose is never changed, and a settings file that DMS has not written
# yet is left alone: the next activation (the next switch or boot) sets it.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  settings = "${config.xdg.configHome}/dms/settings.json";
  choose = import ./choose-icon-theme.nix { inherit pkgs; };
in
{
  home.packages = [
    pkgs.papirus-icon-theme
    pkgs.adwaita-icon-theme
    pkgs.hicolor-icon-theme
  ];

  home.activation.sketchIconTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${lib.getExe choose} ${lib.escapeShellArg settings}
  '';
}
