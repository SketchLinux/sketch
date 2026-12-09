# The Sketch home, for every user: niri bindings, DankMaterialShell, the
# vicinae launcher, WezTerm, fish with atuin and starship, direnv, and the
# eye-break reminder. A user extends or overrides it with
# sketch.users.<name>.home.
{ inputs }:
{ ... }:
{
  # niri-flake's NixOS module adds its home-manager module to every user, so
  # it is not imported here.
  imports = [
    inputs.dms.homeModules.dank-material-shell
    inputs.dms.homeModules.niri
    inputs.vicinae.homeManagerModules.default

    ./niri.nix
    ./dms.nix
    ./wezterm.nix
    ./shell.nix
    ./direnv.nix
    ./vicinae.nix
    ./eye-break.nix
  ];

  programs.home-manager.enable = true;

  # Electron and Chromium applications use Wayland.
  home.sessionVariables.NIXOS_OZONE_WL = "1";
}
