# Eye-break reminder: a Quickshell config that covers the screens every 20
# minutes with a short guided eye exercise. Timings are the properties at the
# top of ./eye-break/Session.qml.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  shell = ./eye-break;
in
{
  systemd.user.services.eye-break = {
    Unit = {
      Description = "Eye break reminder";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${lib.getExe pkgs.quickshell} --path ${shell}";
      Environment = [
        # niri msg (focused output) and pw-play (chime).
        "PATH=${
          lib.makeBinPath [
            config.programs.niri.package
            pkgs.pipewire
          ]
        }"
        "EYE_BREAK_CHIME=${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/complete.oga"
      ];
      Restart = "on-failure";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # eye-break start | skip | snooze | pause | status
  home.packages = [
    (pkgs.writeShellScriptBin "eye-break" ''
      exec ${lib.getExe pkgs.quickshell} --path ${shell} ipc call break "$@"
    '')
  ];
}
