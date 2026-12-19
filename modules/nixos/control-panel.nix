# Sketch Control Panel: system sheets, backups, scheduler and power controls,
# and computer use over MCP (services.sketch-control-panel.mcp.users).
# Backup targets: services.sketch-backup.targets.<name>.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  services.sketch-control-panel = {
    enable = true;
    # A nested workspace runs the niri of the system (programs.niri.package,
    # the default of the panel). Its X11 programs need the
    # xwayland-satellite that agrees with that niri; see modules/home/niri.nix.
    nested.xwaylandSatellite = pkgs.xwayland-satellite-unstable;
    # Admins use the system controls without a password in their own session.
    panel.controlUsers = lib.attrNames (lib.filterAttrs (_: u: u.role == "admin") config.sketch.users);
  };

  # The panel starts minimized to the tray and registers its icon once, at
  # startup. DMS hosts the tray and reports ready only after the tray is up,
  # so start the panel after DMS; started before it, the panel has no icon and
  # cannot be opened.
  systemd.user.services.sketch-control-panel.after = [ "dms.service" ];
}
