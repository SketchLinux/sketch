# Checks: example machines for the layouts, roles and options evaluate to a
# system, mkHosts imports the panel.nix of a host, wrong settings fail with
# the Sketch assertion, the installer image evaluates, and (x86_64) a VM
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

  # The derivation of a package, without building it.
  evaluates =
    name: package:
    pkgs.runCommand "sketch-eval-${name}" { } ''
      echo ${builtins.unsafeDiscardStringContext package.drvPath} > $out
    '';

  toplevel = storage: extra: (host storage extra).config.system.build.toplevel;

  # A failed assertion stops the evaluation.
  rejects =
    name: storage: extra:
    let
      result = builtins.tryEval (builtins.deepSeq (toplevel storage extra).drvPath true);
    in
    assert lib.assertMsg (!result.success) "${name} was accepted";
    pkgs.runCommand "sketch-reject-${name}" { } "touch $out";

  # A single-disk machine with the options of `extra`; `test` gets its
  # configuration and must hold.
  option =
    name: extra: test:
    let
      inherit (host layouts.single extra) config;
    in
    assert lib.assertMsg (test config) "the option check ${name} failed";
    evaluates name config.system.build.toplevel;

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
// lib.mapAttrs' (
  name: storage: lib.nameValuePair "eval-${name}" (evaluates name (toplevel storage { }))
) layouts
// {
  eval-keyboard =
    option "keyboard"
      {
        sketch.keyboard = {
          layout = "de";
          variant = "nodeadkeys";
        };
      }
      (
        config:
        config.console.useXkbConfig
        && config.home-manager.users.alice.programs.niri.settings.input.keyboard.xkb.layout == "de"
      );
  eval-snapshots =
    option "snapshots"
      {
        sketch.snapshots.keep = {
          hourly = 48;
          daily = 0;
          weekly = 52;
        };
      }
      (
        config:
        (lib.elemAt (lib.head config.services.zrepl.settings.jobs).pruning.keep 1).grid
        == "1x1h(keep=all) | 48x1h | 52x7d"
      );
  eval-kill-switch = option "kill-switch" { sketch.vpn.killSwitch = true; } (
    config: config.networking.nftables.tables ? sketch-vpn-kill-switch
  );
  # mkHosts imports panel.nix when the host directory has one.
  eval-hosts =
    let
      hosts = self.lib.mkHosts ./hosts { modules = [ { nixpkgs.hostPlatform = system; } ]; };
      killSwitch = name: hosts.${name}.config.networking.nftables.tables ? sketch-vpn-kill-switch;
    in
    assert lib.assertMsg (killSwitch "panel") "mkHosts did not import hosts/panel/panel.nix";
    assert lib.assertMsg (!killSwitch "plain") "the host without panel.nix has the kill switch";
    evaluates "hosts" (
      pkgs.linkFarm "sketch-hosts" {
        panel = hosts.panel.config.system.build.toplevel;
        plain = hosts.plain.config.system.build.toplevel;
      }
    );
  eval-installer-image = evaluates "installer-image" self.packages.${system}.installer-image;

  reject-negative-snapshots = rejects "negative-snapshots" layouts.single {
    sketch.snapshots.keep.daily = -1;
  };
  reject-mirror-one-disk = rejects "mirror-one-disk" (zfs: zfs.mirror [ (disk 0) ]) { };
  reject-raidz2-three-disks = rejects "raidz2-three-disks" (
    zfs:
    zfs.raidz 2 (
      map disk [
        0
        1
        2
      ]
    )
  ) { };
  reject-same-disk = rejects "same-disk" (
    zfs:
    zfs.stripe [
      (disk 0)
      (disk 0)
    ]
  ) { };
  reject-no-disk = rejects "no-disk" (zfs: [ ]) { };
}
