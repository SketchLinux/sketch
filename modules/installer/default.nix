# The live installer image. It boots the Sketch kernel with ZFS and starts the
# installer full screen as the only program (kiosk.nix): as the ordinary user
# `installer`, who may run only the installer helper as root. The helper does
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
    (import ./kiosk.nix { inherit inputs; })
  ];

  options.sketch.installer = {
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
