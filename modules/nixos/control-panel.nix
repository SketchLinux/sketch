# Sketch Control Panel: system sheets, backups, scheduler and power controls,
# and computer use over MCP (services.sketch-control-panel.mcp.users).
# Backup targets: services.sketch-backup.targets.<name>.
{ config, lib, ... }:
{
  services.sketch-control-panel = {
    enable = true;
    # Admins use the system controls without a password in their own session.
    panel.controlUsers = lib.attrNames (lib.filterAttrs (_: u: u.role == "admin") config.sketch.users);
  };
}
