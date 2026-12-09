# Functions for the flake of a Sketch system. A host module gets this set as
# `sketch.lib` (the `sketch` module argument that mkSystem adds).
{ inputs }:
let
  inherit (inputs.nixpkgs) lib;
  sketchModule = import ../modules/nixos { inherit inputs; };

  self = {
    # One NixOS system with Sketch. Every argument is optional:
    #   modules      your NixOS modules (the host file, hardware.nix, ...)
    #   specialArgs  extra module arguments, for example { inherit inputs; }
    #   system       only when no module sets nixpkgs.hostPlatform
    mkSystem =
      {
        modules ? [ ],
        specialArgs ? { },
        system ? null,
      }:
      lib.nixosSystem (
        {
          specialArgs = specialArgs // {
            sketch = {
              lib = self;
            };
          };
          modules = [ sketchModule ] ++ modules;
        }
        // lib.optionalAttrs (system != null) { inherit system; }
      );

    # nixosConfigurations from a directory: each subdirectory is one host,
    # named after the directory, and its default.nix is the host module.
    # The other arguments are those of mkSystem and apply to every host.
    mkHosts =
      dir: args:
      lib.mapAttrs (
        name: _:
        self.mkSystem (
          args
          // {
            modules = [ (dir + "/${name}") ] ++ (args.modules or [ ]);
          }
        )
      ) (lib.filterAttrs (_: type: type == "directory") (builtins.readDir dir));

    # Values for `sketch.storage`. A disk is a path under /dev/disk/by-id.
    # A list of disks names them disk0, disk1, ... in order; an attribute set
    # gives each disk a name of up to 7 characters, which goes into the
    # partition labels. The first disk holds /boot.
    zfs = {
      # One disk.
      single = disk: {
        vdevs = [ (self.zfs.vdev.stripe (if builtins.isString disk then [ disk ] else disk)) ];
      };

      # Several disks, no redundancy (RAID 0).
      stripe = disks: { vdevs = [ (self.zfs.vdev.stripe disks) ]; };

      # One mirror (RAID 1).
      mirror = disks: { vdevs = [ (self.zfs.vdev.mirror disks) ]; };

      # One RAID-Z vdev with 1, 2 or 3 parity disks.
      raidz = parity: disks: { vdevs = [ (self.zfs.vdev.raidz parity disks) ]; };

      # Several vdevs in one pool, for example two mirrors (RAID 10).
      pool = vdevs: { inherit vdevs; };

      vdev = {
        stripe = disks: {
          mode = "";
          inherit disks;
        };
        mirror = disks: {
          mode = "mirror";
          inherit disks;
        };
        raidz = parity: disks: {
          mode =
            assert lib.assertMsg (lib.elem parity [
              1
              2
              3
            ]) "sketch.lib.zfs.raidz: the parity must be 1, 2 or 3";
            "raidz${toString parity}";
          inherit disks;
        };
      };
    };

    # Values for one entry of `sketch.users`.
    admin = args: args // { role = "admin"; };
    guest = args: args // { role = "guest"; };
  };
in
self
