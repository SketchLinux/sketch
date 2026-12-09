# Battery-powered machines (sketch.mobile.enable): power profiles, battery
# state, lid, backlight.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.sketch.mobile.enable = lib.mkEnableOption "the settings for a machine with a battery";

  config = lib.mkIf config.sketch.mobile.enable {
    # power-profiles-daemon; do not also turn on tuned or TLP.
    services.power-profiles-daemon.enable = true;
    # Battery state over D-Bus, for the DMS battery widget.
    services.upower.enable = true;

    services.logind.settings.Login = {
      HandleLidSwitch = "suspend";
      HandleLidSwitchExternalPower = "ignore";
    };

    environment.systemPackages = with pkgs; [
      powertop
      brightnessctl
    ];
  };
}
