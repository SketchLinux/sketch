# Functions for the flake of a Sketch system. A host module gets this set as
# `sketch.lib` (the `sketch` module argument that mkSystem adds).
{ inputs }:
let
  inherit (inputs.nixpkgs) lib;
  sketchModule = import ../modules/nixos { inherit inputs; };

  self = {
    # One NixOS system with Sketch. It adds the module argument `sketch`
    # (sketch.lib). To use nixosModules.default with lib.nixosSystem
    # instead, pass specialArgs.sketch = { inherit (sketch) lib; } yourself.
    # Every argument is optional:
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
          specialArgs = {
            sketch = {
              lib = self;
            };
          }
          // specialArgs;
          modules = [ sketchModule ] ++ modules;
        }
        // lib.optionalAttrs (system != null) { inherit system; }
      );

    # nixosConfigurations from a directory: each subdirectory with a
    # default.nix is one host, named after the directory; the default.nix is
    # the host module. The panel.nix next to it, which the Sketch Control
    # Panel writes, is imported too when it exists. A facter.json next to it
    # is the hardware report of the host (hardware.facter.reportPath), and
    # the nixos-hardware modules of its platform rules are imported.
    # The other arguments are those of mkSystem and apply to every host.
    mkHosts =
      dir: args:
      lib.mapAttrs
        (
          name: _:
          let
            panel = dir + "/${name}/panel.nix";
            facter = dir + "/${name}/facter.json";
          in
          self.mkSystem (
            args
            // {
              modules = [
                (dir + "/${name}")
                # comin switches to nixosConfigurations.<hostName>.
                { networking.hostName = lib.mkDefault name; }
              ]
              ++ lib.optional (builtins.pathExists panel) panel
              ++ lib.optionals (builtins.pathExists facter) (
                [ { hardware.facter.reportPath = lib.mkDefault facter; } ] ++ self.hardware.platformModules facter
              )
              ++ (args.modules or [ ]);
            }
          )
        )
        (
          lib.filterAttrs (
            name: type: type == "directory" && builtins.pathExists (dir + "/${name}/default.nix")
          ) (builtins.readDir dir)
        );

    # Values for `sketch.storage.vdevs`. A disk is a path under
    # /dev/disk/by-id. A list of disks names them disk0, disk1, ... in order;
    # an attribute set gives each disk a name of up to 7 characters, which
    # goes into the partition labels. The first disk holds /boot: the first
    # of the list, or the alphabetically first name of the attribute set.
    zfs = {
      # One disk.
      single =
        disk:
        assert lib.assertMsg
          (builtins.isString disk || (builtins.isAttrs disk && lib.length (lib.attrNames disk) == 1))
          "sketch.lib.zfs.single: give one disk, a path or { name = path; }; for several use stripe or mirror";
        [ (self.zfs.vdev.stripe (if builtins.isString disk then [ disk ] else disk)) ];

      # Several disks, no redundancy (RAID 0).
      stripe = disks: [ (self.zfs.vdev.stripe disks) ];

      # One mirror (RAID 1).
      mirror = disks: [ (self.zfs.vdev.mirror disks) ];

      # One RAID-Z vdev with 1, 2 or 3 parity disks.
      raidz = parity: disks: [ (self.zfs.vdev.raidz parity disks) ];

      # Several vdevs in one pool, for example two mirrors (RAID 10).
      pool = vdevs: vdevs;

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

    # The hardware rules of hardware/*.toml (lib/hardware.nix).
    hardware = import ./hardware.nix { inherit inputs; };

    # Values for one entry of `sketch.users`.
    admin = args: args // { role = "admin"; };
    guest = args: args // { role = "guest"; };
  };
in
self
