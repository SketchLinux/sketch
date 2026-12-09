# The kiosk of the live installer image: the installer (sketch.installer.package)
# full screen in cage on tty1, as the user `installer`, an ordinary user
# without sudo. That user may run one program as root: the installer helper
# (sketch.installer.helper), with `sudo -n <helper> ...`.
#
# cage runs in a logind session on seat0 and tty1 (PAM service "cage", with
# pam_systemd), so the user may turn off and restart the machine with
# `systemctl poweroff` and `systemctl reboot`: polkit allows that for an
# active local session.
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.sketch.installer;

  # The installer repository gives a package.nix for pkgs.callPackage. Its
  # `sketchFlake` is the flake that the helper builds the new system with:
  # the Sketch flake of this image.
  installerFile = "${inputs.sketch-installer}/package.nix";
  installer = pkgs.callPackage installerFile (
    lib.optionalAttrs (lib.functionArgs (import installerFile) ? sketchFlake) {
      sketchFlake = "${inputs.self}";
    }
  );

  # Shown while the installer repository has no package.
  placeholder = pkgs.writeShellApplication {
    name = "sketch-installer";
    runtimeInputs = [ pkgs.foot ];
    text = ''
      exec foot --fullscreen sh -c '
        echo "This image does not contain the Sketch installer."
        echo
        echo "For a text console, push Ctrl+Alt+F2."
        echo "To turn off the machine, push Enter."
        read -r _
        systemctl poweroff
      '
    '';
  };
in
{
  options.sketch.installer = {
    package = lib.mkOption {
      type = lib.types.package;
      default = if builtins.pathExists installerFile then installer else placeholder;
      defaultText = lib.literalMD ''
        `package.nix` of the sketch-installer input, with the Sketch flake of
        the image as `sketchFlake`; a message that the installer is missing
        when that file does not exist
      '';
      description = "The installer program. Its executable is `bin/sketch-installer`.";
    };

    helper = lib.mkOption {
      type = lib.types.path;
      default = "${cfg.package}/bin/sketch-installer-helper";
      defaultText = lib.literalExpression ''"''${config.sketch.installer.package}/bin/sketch-installer-helper"'';
      description = ''
        The program that the installer runs as root, with sudo. It is the only
        program that the user of the installer may run as root.
      '';
    };
  };

  config = {
    users.users.installer = {
      isNormalUser = true;
      description = "Sketch installer";
    };

    # Only the helper, with any arguments: the helper checks them.
    security.sudo.extraRules = [
      {
        users = [ "installer" ];
        commands = [
          {
            command = toString cfg.helper;
            options = [ "NOPASSWD" ];
          }
        ];
      }
    ];

    services.cage = {
      enable = true;
      user = "installer";
      program = lib.getExe' cfg.package "sketch-installer";
    };
    # Start the installer again when it stops.
    systemd.services.cage-tty1.serviceConfig.Restart = "always";

    hardware.graphics.enable = true;
    fonts.enableDefaultPackages = true;
  };
}
