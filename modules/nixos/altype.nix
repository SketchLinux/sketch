# Altype (sketch.altype.enable): inline help for the text you type or select,
# in the candidate window of fcitx5. Alt+/ opens the list of plugins; a
# plugin is a language model, a command or a dictionary. Each user sets the
# plugins in ~/.config/altype/config.yaml. Altype sends no text until the
# user presses its key.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  altype = pkgs.callPackage ../../packages/altype { };
in
{
  options.sketch.altype.enable = lib.mkEnableOption "Altype, inline help for text through fcitx5";

  config = lib.mkIf config.sketch.altype.enable {
    i18n.inputMethod.fcitx5.addons = [ altype.fcitx5-altype ];
    environment.systemPackages = [ altype.altype ];

    # The daemon that the fcitx5 module talks to. Plugins are programs of
    # the user, so the daemon gets the PATH of a login.
    systemd.user.services.altype = {
      description = "Altype daemon";
      wantedBy = [ "default.target" ];
      environment.PATH = lib.mkForce "/run/wrappers/bin:%h/.nix-profile/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin";
      serviceConfig = {
        ExecStart = "${lib.getExe altype.altype} serve -v";
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
  };
}
