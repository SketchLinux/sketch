# Battery-powered machines (sketch.mobile.enable): lid and backlight. Power
# profiles and the battery state are on for every machine (desktop.nix).
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.sketch.mobile.enable = lib.mkEnableOption "the settings for a machine with a battery";

  config = lib.mkIf config.sketch.mobile.enable {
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
