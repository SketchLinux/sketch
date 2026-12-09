# NetworkManager. Wi-Fi profiles persist (storage.nix).
{ lib, ... }:
{
  networking.networkmanager.enable = true;

  # NetworkManager configures every interface. Without this, a hardware
  # report (hardware.facter.reportPath) turns on dhcpcd for each detected
  # interface as well, and two DHCP clients fight over the same link.
  hardware.facter.detected.dhcp.enable = lib.mkDefault false;
}
