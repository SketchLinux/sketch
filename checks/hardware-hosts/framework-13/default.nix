# A host with a facter.json, from which mkHosts imports the nixos-hardware
# module of the Framework Laptop 13.
{ sketch, ... }:
{
  networking.hostId = "8425e349";
  sketch.storage.vdevs = sketch.lib.zfs.single "/dev/disk/by-id/nvme-check-0";
  sketch.users.alice = sketch.lib.admin { };
  system.stateVersion = "26.11";
}
