# The live installer image. It boots the Sketch kernel with ZFS and starts the
# installer (sketch.installer.package) full screen in cage on tty1, as the
# only program. The installer runs as the user `installer`, an ordinary user
# without sudo. That user may run one program as root: the installer helper
# (sketch.installer.helper), with `sudo -n <helper> ...`. The helper does
# the work that needs root (the hardware report, the disks, the install).
#
#   * tty2 to tty6 (Ctrl+Alt+F2 ...) have a text console, logged in as
#     nixos, the user of the NixOS installer, who may use sudo.
#   * The power button and `systemctl poweroff` on the console turn the
#     machine off; Ctrl+Alt+Delete restarts it.
#   * An installation needs no network: the image carries a complete Sketch
#     system (sketch.installer.system), the Sketch flake and all its inputs.
#     The flake registry names the Sketch flake `sketch` and its nixpkgs
#     `nixpkgs`.
#   * nixos-facter is on the image, for the hardware report of the machine.
{ inputs }:
{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) system;
  cfg = config.sketch.installer;

  # The installer repository gives a package.nix for pkgs.callPackage.
  installerFile = "${inputs.sketch-installer}/package.nix";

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

  # The source of a flake and of all its inputs, so that a flake that uses it
  # can be locked without a network.
  flakeSources =
    flake: [ flake.outPath ] ++ lib.concatMap flakeSources (lib.attrValues (flake.inputs or { }));

  sketchLib = import ../../lib { inherit inputs; };

  reference = sketchLib.mkSystem {
    modules = [
      {
        nixpkgs.hostPlatform = system;
        networking.hostName = "sketch";
        networking.hostId = "00000001";
        sketch.storage.vdevs = sketchLib.zfs.single "/dev/disk/by-id/sketch-installer-reference";
        sketch.users.user = sketchLib.admin { };
        system.stateVersion = config.system.nixos.release;
      }
    ];
  };
in
{
  imports = [
    "${modulesPath}/installer/cd-dvd/installation-cd-base.nix"
    (import ../nixos/kernel.nix { inherit inputs; })
  ];

  options.sketch.installer = {
    package = lib.mkOption {
      type = lib.types.package;
      default =
        if builtins.pathExists installerFile then pkgs.callPackage installerFile { } else placeholder;
      defaultText = lib.literalMD ''
        `package.nix` of the sketch-installer input; a message that the
        installer is missing when that file does not exist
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

    system = lib.mkOption {
      type = lib.types.unspecified;
      default = reference;
      defaultText = lib.literalMD "a Sketch system with the default options";
      description = ''
        A Sketch system (the result of `sketch.lib.mkSystem`) whose closure is
        on the image, so that an installation needs no network.
      '';
    };
  };

  config = {
    boot.supportedFilesystems.zfs = true;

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

    # disko formats the disks; nixos-facter writes the hardware report
    # (facter.json) for hardware.facter.reportPath.
    environment.systemPackages = [
      inputs.disko.packages.${system}.disko
      pkgs.nixos-facter
    ];

    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    nix.registry = {
      sketch.flake = inputs.self;
      nixpkgs.flake = inputs.nixpkgs;
    };

    isoImage.storeContents = [
      cfg.system.config.system.build.toplevel
      # Most small derivations of a new host (its /etc, its units) build
      # with the standard environment.
      pkgs.stdenv
    ]
    ++ lib.unique (flakeSources inputs.self);
  };
}
