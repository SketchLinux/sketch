# The Sketch system. The distribution fixes the kernel, the scheduler, the
# storage layout and the desktop; a host chooses its disks, users and a few
# options under `sketch.*`, and can add any NixOS configuration of its own.
{ inputs }:
{ ... }:
{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.impermanence.nixosModules.impermanence
    inputs.home-manager.nixosModules.home-manager
    inputs.niri.nixosModules.niri
    inputs.dms.nixosModules.dank-material-shell
    inputs.sketch-control-panel.nixosModules.default
    inputs.comin.nixosModules.comin
    # The boot screen; sketch.plymouth.enable = false turns it off.
    inputs.sketch-plymouth.nixosModules.default

    (import ./kernel.nix { inherit inputs; })
    (import ./hardware.nix { inherit inputs; })
    ./scheduler.nix
    ./storage.nix
    ./usb-unlock.nix
    ./base.nix
    (import ./nix.nix { inherit inputs; })
    ./hardening.nix
    ./network.nix
    ./vpn.nix
    ./ssh.nix
    ./honeypot.nix
    (import ./desktop.nix { inherit inputs; })
    ./altype.nix
    ./fonts.nix
    (import ./users.nix { inherit inputs; })
    ./mobile.nix
    ./time.nix
    ./packages.nix
    ./control-panel.nix
    ./gitops.nix
  ];
}
