# Storage: one encrypted ZFS pool "rpool" with an ephemeral root.
#
# The host chooses the disks and how the pool uses them (sketch.storage, see
# the zfs functions in lib/default.nix). The rest is fixed:
#
#   * Each disk: GPT -> [ ESP (vfat) | ZFS (rest) ]. Partition labels carry
#     the disk name (disk-<name>-ESP-<name>, disk-<name>-zfs-<name>), so no
#     two are the same. The ESP
#     of the first disk is /boot; the others are copies, kept the same after
#     every bootloader install, so the machine still boots without the first
#     disk.
#   * Pool: ashift=12, autotrim; datasets zstd, posixacl, xattr=sa, atime=off,
#     dedup=blake3, aes-256-gcm encryption with a passphrase. At creation the
#     passphrase is read from /tmp/zfs.key; after that the pool asks for it
#     at boot.
#   * Datasets:
#       local/root    /         rolled back to @blank on every boot
#       local/nix     /nix
#       safe/home     /home
#       safe/persist  /persist  state that must survive the rollback; add
#                               paths with environment.persistence."/persist"
#   * zrepl takes snapshots of safe/home and safe/persist every 15 minutes.
#     It keeps all of the last hour, then the number of hourly, daily and
#     weekly snapshots in sketch.snapshots.keep. Scrub and trim run weekly.
#
# A host can add datasets of its own under disko.devices.zpool.rpool.datasets.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    types
    mkOption
    concatLists
    imap0
    ;
  cfg = config.sketch.storage;
  keep = config.sketch.snapshots.keep;

  pool = "rpool";

  diskType = types.either (types.listOf types.str) (types.attrsOf types.str);

  vdevType = types.submodule {
    options = {
      mode = mkOption {
        type = types.enum [
          ""
          "mirror"
          "raidz1"
          "raidz2"
          "raidz3"
        ];
        description = ''"" for plain disks (a stripe), "mirror", or "raidz1" to "raidz3".'';
      };
      disks = mkOption {
        type = diskType;
        description = "The disks of this vdev, as a list or as name = path.";
      };
    };
  };

  # Every disk as { name, device, vdev }, in pool order. Disks given as a list
  # are named disk0, disk1, ... across the whole pool.
  disks =
    let
      step =
        acc: vdev:
        let
          entries =
            if builtins.isList vdev.disks then
              imap0 (i: device: {
                name = "disk${toString (acc.next + i)}";
                inherit device;
              }) vdev.disks
            else
              lib.mapAttrsToList (name: device: { inherit name device; }) vdev.disks;
        in
        {
          next = acc.next + (if builtins.isList vdev.disks then lib.length vdev.disks else 0);
          vdevs = acc.vdevs ++ [ (vdev // { disks = entries; }) ];
        };
    in
    lib.foldl' step {
      next = 0;
      vdevs = [ ];
    } cfg.vdevs;

  vdevs = disks.vdevs;
  allDisks = concatLists (map (v: v.disks) vdevs);

  espMount =
    i:
    if i == 0 then
      "/boot"
    else if i == 1 then
      "/boot-fallback"
    else
      "/boot-fallback${toString i}";
  fallbacks = lib.genList (i: espMount (i + 1)) (lib.length allDisks - 1);

  diskoMode = mode: if mode == "raidz1" then "raidz" else mode;

  minimum =
    mode:
    {
      "" = 1;
      mirror = 2;
      raidz1 = 3;
      raidz2 = 4;
      raidz3 = 5;
    }
    .${mode};

  names = map (d: d.name) allDisks;
  devices = map (d: d.device) allDisks;
  # The zrepl grid: all snapshots of the last hour, then one per hour, day and
  # week for as many as `keep` gives. A count of 0 leaves that interval out.
  grid = lib.concatStringsSep " | " (
    [ "1x1h(keep=all)" ]
    ++ lib.optional (keep.hourly > 0) "${toString keep.hourly}x1h"
    ++ lib.optional (keep.daily > 0) "${toString keep.daily}x1d"
    ++ lib.optional (keep.weekly > 0) "${toString keep.weekly}x7d"
  );

  duplicates = list: lib.unique (lib.filter (x: lib.count (y: y == x) list > 1) list);
in
{
  options.sketch.snapshots.keep =
    lib.mapAttrs
      (
        name: default:
        mkOption {
          type = types.int;
          inherit default;
          description = "How many ${name} snapshots of /home and /persist to keep, after the last hour.";
        }
      )
      {
        hourly = 24;
        daily = 14;
        weekly = 8;
      };

  options.sketch.storage = {
    vdevs = mkOption {
      type = types.listOf vdevType;
      default = [ ];
      example = lib.literalExpression ''sketch.lib.zfs.mirror [ "/dev/disk/by-id/nvme-A" "/dev/disk/by-id/nvme-B" ]'';
      description = ''
        The vdevs of the root pool. Set them with the functions of
        sketch.lib.zfs: `sketch.storage.vdevs = sketch.lib.zfs.single "/dev/disk/by-id/...";`
      '';
    };

    espSize = mkOption {
      type = types.str;
      default = "1G";
      description = "Size of the EFI system partition on each disk.";
    };
  };

  config = {
    assertions = [
      {
        assertion = vdevs != [ ];
        message = ''sketch.storage.vdevs: no disks. Set for example sketch.storage.vdevs = sketch.lib.zfs.single "/dev/disk/by-id/...";'';
      }
      {
        assertion = duplicates names == [ ];
        message = "sketch.storage: disk names used twice: ${toString (duplicates names)}";
      }
      {
        assertion = duplicates devices == [ ];
        message = "sketch.storage: disks used twice: ${toString (duplicates devices)}";
      }
    ]
    ++ map (v: {
      assertion = lib.length v.disks >= minimum v.mode;
      message = "sketch.storage: a ${
        if v.mode == "" then "stripe" else v.mode
      } vdev needs at least ${toString (minimum v.mode)} disks, not ${toString (lib.length v.disks)}.";
    }) vdevs
    ++ lib.mapAttrsToList (name: count: {
      assertion = count >= 0;
      message = "sketch.snapshots.keep.${name} must be 0 or more, not ${toString count}.";
    }) keep
    ++ map (d: {
      # The FAT volume label (ESP-<NAME>) has at most 11 characters.
      assertion = builtins.match "[a-z0-9][a-z0-9_-]{0,6}" d.name != null;
      message = "sketch.storage: the disk name \"${d.name}\" must be 1 to 7 characters from a-z, 0-9, _ and -.";
    }) allDisks;

    warnings =
      lib.optional (lib.length (lib.unique (map (v: v.mode) vdevs)) > 1)
        "sketch.storage.vdevs: the vdevs have different redundancy (${
          toString (map (v: if v.mode == "" then "stripe" else v.mode) vdevs)
        }); the pool is only as safe as its weakest vdev."
      ++ map (
        d:
        "sketch.storage: ${d.device} can name another disk after a reboot; use a path under /dev/disk/by-id."
      ) (lib.filter (d: !lib.hasPrefix "/dev/disk/by-" d.device) allDisks);

    disko.devices = {
      disk = lib.listToAttrs (
        imap0 (i: d: {
          inherit (d) name;
          value = {
            type = "disk";
            inherit (d) device;
            content = {
              type = "gpt";
              partitions = {
                ESP = {
                  name = "ESP-${d.name}";
                  size = cfg.espSize;
                  type = "EF00";
                  content = {
                    type = "filesystem";
                    format = "vfat";
                    mountpoint = espMount i;
                    # With several disks no ESP may stop the boot when its
                    # disk is gone.
                    mountOptions = [ "umask=0077" ] ++ lib.optional (lib.length allDisks > 1) "nofail";
                    extraArgs = [
                      "-n"
                      (lib.toUpper "ESP-${d.name}")
                    ];
                  };
                };
                zfs = {
                  name = "zfs-${d.name}";
                  size = "100%";
                  content = {
                    type = "zfs";
                    inherit pool;
                  };
                };
              };
            };
          };
        }) allDisks
      );

      zpool.${pool} = {
        type = "zpool";
        mode =
          if lib.length vdevs == 1 then
            diskoMode (lib.head vdevs).mode
          else
            {
              topology = {
                type = "topology";
                vdev = map (v: {
                  mode = diskoMode v.mode;
                  # The GPT label that disko gives the ZFS partition of each disk.
                  members = map (
                    d: "/dev/disk/by-partlabel/${config.disko.devices.disk.${d.name}.content.partitions.zfs.label}"
                  ) v.disks;
                }) vdevs;
              };
            };

        options = {
          ashift = "12";
          autotrim = "on";
        };

        rootFsOptions = {
          compression = "zstd";
          acltype = "posixacl";
          xattr = "sa";
          atime = "off";
          mountpoint = "none";
          dedup = "blake3";
          "com.sun:auto-snapshot" = "false";
          encryption = "aes-256-gcm";
          keyformat = "passphrase";
          keylocation = "file:///tmp/zfs.key";
        };
        postCreateHook = "zfs set keylocation=prompt ${pool}";

        datasets = {
          "local/root" = {
            type = "zfs_fs";
            mountpoint = "/";
            # Only once: disko runs the hook again when it formats again.
            postCreateHook = "zfs list -t snapshot ${pool}/local/root@blank >/dev/null 2>&1 || zfs snapshot ${pool}/local/root@blank";
          };
          "local/nix" = {
            type = "zfs_fs";
            mountpoint = "/nix";
          };
          "safe/home" = {
            type = "zfs_fs";
            mountpoint = "/home";
          };
          "safe/persist" = {
            type = "zfs_fs";
            mountpoint = "/persist";
          };
        };
      };
    };

    # Keep the other ESPs the same as /boot.
    # A copy whose disk is missing is skipped, so that a degraded machine can
    # still switch.
    boot.loader.systemd-boot.extraInstallCommands = lib.concatMapStrings (mount: ''
      if ${pkgs.util-linux}/bin/mountpoint -q ${mount}; then
        ${pkgs.rsync}/bin/rsync -a --delete /boot/EFI/ ${mount}/EFI/
        ${pkgs.rsync}/bin/rsync -a --delete /boot/loader/ ${mount}/loader/
      else
        echo "${mount} is not mounted; not copying the boot loader there" >&2
      fi
    '') fallbacks;

    # --- ZFS ---
    # networking.hostId must be set per machine: ZFS records it as the owner
    # of the pool.
    boot.supportedFilesystems.zfs = true;
    boot.zfs.requestEncryptionCredentials = true;
    # Import the root pool even when the host id that last used it differs,
    # for example after a live system had it open.
    boot.zfs.forceImportRoot = true;
    # The text above the passphrase field of the boot screen.
    sketch.plymouth.label = lib.mkDefault "PASSPHRASE FOR ${pool}";
    # On different days, so that the disks never scrub and trim at once.
    services.zfs.autoScrub = {
      enable = true;
      interval = "Sun *-*-* 02:00:00";
    };
    services.zfs.trim = {
      enable = true;
      interval = "Wed *-*-* 03:00:00";
    };

    # --- Ephemeral root: back to @blank on every boot, before / is mounted ---
    boot.initrd.systemd.services.rollback-root = {
      description = "Rollback ${pool}/local/root to its blank snapshot";
      wantedBy = [ "initrd.target" ];
      after = [ "zfs-import-${pool}.service" ];
      requires = [ "zfs-import-${pool}.service" ];
      before = [ "sysroot.mount" ];
      path = [ config.boot.zfs.package ];
      unitConfig.DefaultDependencies = "no";
      serviceConfig.Type = "oneshot";
      script = "zfs rollback -r ${pool}/local/root@blank";
    };

    # The bind mounts below need /persist early.
    fileSystems."/persist".neededForBoot = true;

    environment.persistence."/persist" = {
      enable = true;
      hideMounts = true;
      directories = [
        "/etc/nixos"
        "/etc/NetworkManager/system-connections"
        "/var/log"
        "/var/lib/nixos" # stable uid and gid allocations
        "/var/lib/bluetooth"
        "/var/lib/zrepl"
        "/var/lib/fcitx5"
        "/var/lib/containers" # rootful podman images (the honeypot)
      ];
      files = [ "/etc/machine-id" ];
    };

    # --- Snapshots: local only, no replication ---
    services.zrepl = {
      enable = true;
      settings.jobs = [
        {
          name = "snap_local";
          type = "snap";
          filesystems = {
            "${pool}/safe/home" = true;
            "${pool}/safe/persist" = true;
          };
          snapshotting = {
            type = "periodic";
            prefix = "zrepl_";
            interval = "15m";
          };
          pruning.keep = [
            # Snapshots made by hand are never pruned.
            {
              type = "regex";
              negate = true;
              regex = "^zrepl_";
            }
            {
              type = "grid";
              inherit grid;
              regex = "^zrepl_";
            }
          ];
        }
      ];
    };
  };
}
