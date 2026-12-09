# Replace with the output of
#   nixos-generate-config --no-filesystems --show-hardware-config
# (the disks and file systems come from sketch.storage).
{ lib, ... }:
{
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
