# Checks: example machines for the layouts and roles evaluate to a system,
# wrong storage settings fail with the Sketch assertion, and (x86_64) a VM
# installs a two-disk mirror with disko, boots it, and checks the rollback of
# the root.
{
  self,
  system,
  pkgs,
}:
let
  inherit (pkgs) lib;

  host =
    storage: extra:
    self.lib.mkSystem {
      modules = [
        (
          { sketch, ... }:
          {
            nixpkgs.hostPlatform = system;
            networking.hostName = "check";
            networking.hostId = "8425e349";
            sketch.storage.vdevs = storage sketch.lib.zfs;
            sketch.users = {
              alice = sketch.lib.admin { keys = [ "ssh-mldsa44-ed25519 AAAA" ]; };
              bob = sketch.lib.guest { };
            };
            system.stateVersion = "26.11";
          }
        )
        extra
      ];
    };

  disk = n: "/dev/disk/by-id/nvme-check-${toString n}";

  layouts = {
    single = zfs: zfs.single (disk 0);
    stripe =
      zfs:
      zfs.stripe [
        (disk 0)
        (disk 1)
      ];
    mirror =
      zfs:
      zfs.mirror [
        (disk 0)
        (disk 1)
      ];
    raidz2 =
      zfs:
      zfs.raidz 2 (
        map disk [
          0
          1
          2
          3
        ]
      );
    raid10 =
      zfs:
      zfs.pool [
        (zfs.vdev.mirror [
          (disk 0)
          (disk 1)
        ])
        (zfs.vdev.mirror [
          (disk 2)
          (disk 3)
        ])
      ];
    named =
      zfs:
      zfs.mirror {
        nvme0 = disk 0;
        nvme1 = disk 1;
      };
  };

  # The derivation of the system, without building it.
  evaluates =
    name: storage:
    let
      toplevel = (host storage { }).config.system.build.toplevel;
    in
    pkgs.runCommand "sketch-eval-${name}" { } ''
      echo ${builtins.unsafeDiscardStringContext toplevel.drvPath} > $out
    '';

  # A failed assertion of sketch.storage stops the evaluation.
  rejects =
    name: storage:
    let
      result = builtins.tryEval (
        builtins.deepSeq (host storage { }).config.system.build.toplevel.drvPath true
      );
    in
    assert lib.assertMsg (!result.success) "storage layout ${name} was accepted";
    pkgs.runCommand "sketch-reject-${name}" { } "touch $out";

  # Install a RAID 10 (two mirrors) on four virtual disks, boot, and reboot
  # once. The pool key stays in a file that the test puts into the initrd, so
  # that no prompt waits.
  vm = self.inputs.disko.lib.testLib.makeDiskoTest {
    inherit pkgs;
    name = "sketch-raid10";
    extendModules =
      (host layouts.raid10 {
        sketch.honeypot.enable = false; # its image needs the network
        # disko's test library adds this only when it builds the system
        # itself, not for extendModules.
        boot.initrd.secrets."/tmp/secret.key" = pkgs.writeText "secret.key" "secretsecret";
      }).extendModules;
    disko-config = {
      disko.devices = lib.recursiveUpdate (host layouts.raid10 { }).config.disko.devices {
        zpool.rpool.rootFsOptions.keylocation = "file:///tmp/secret.key";
        zpool.rpool.postCreateHook = "";
      };
    };
    extraInstallerConfig.networking.hostId = "8425e349";
    extraTestScript = ''
      machine.succeed("test $(zpool status rpool | grep -c mirror-) = 2")
      machine.succeed("mountpoint /boot && mountpoint /boot-fallback && mountpoint /boot-fallback3")
      machine.succeed("test -e /boot-fallback3/EFI/systemd/systemd-bootx64.efi")
      machine.succeed("id alice && id bob")
      machine.wait_for_unit("sshd.service")
      machine.wait_for_open_port(5678)
      machine.succeed("systemctl is-active scx_loader.service || systemctl is-active scx-loader.service")
      machine.succeed("touch /etc/sketch-marker /persist/sketch-marker")
      machine.shutdown()
      machine.start()
      machine.wait_for_unit("local-fs.target")
      machine.fail("test -e /etc/sketch-marker")
      machine.succeed("test -e /persist/sketch-marker")
      machine.succeed("test -s /etc/machine-id")
    '';
  };
in
lib.optionalAttrs pkgs.stdenv.hostPlatform.isx86_64 { vm-raid10 = vm; }
// lib.mapAttrs' (name: storage: lib.nameValuePair "eval-${name}" (evaluates name storage)) layouts
// {
  reject-mirror-one-disk = rejects "mirror-one-disk" (zfs: zfs.mirror [ (disk 0) ]);
  reject-raidz2-three-disks = rejects "raidz2-three-disks" (
    zfs:
    zfs.raidz 2 (
      map disk [
        0
        1
        2
      ]
    )
  );
  reject-same-disk = rejects "same-disk" (
    zfs:
    zfs.stripe [
      (disk 0)
      (disk 0)
    ]
  );
  reject-no-disk = rejects "no-disk" (zfs: [ ]);
}
