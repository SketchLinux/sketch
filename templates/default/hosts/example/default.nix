# One machine. Everything here is ordinary NixOS; `sketch.*` holds the
# choices that Sketch leaves to you, and `sketch.lib` has helpers for them.
# The Sketch Control Panel writes its settings into ./panel.nix next to this
# file; mkHosts imports it when it exists. With sketch.lib.mkSystem, add
#   ++ lib.optional (builtins.pathExists ./panel.nix) ./panel.nix
# to the imports below.
{ pkgs, sketch, ... }:
{
  # Or, instead of hardware.nix, the report of nixos-facter in facter.json
  # (sudo nixos-facter -o facter.json); mkHosts uses it when it exists.
  imports = [ ./hardware.nix ];

  networking.hostName = "example";
  # 8 hex digits, different on every machine: head -c4 /dev/urandom | od -A none -t x4
  networking.hostId = "00000000";

  # Disks and their layout. All data on them is erased at installation.
  #   sketch.lib.zfs.single "/dev/disk/by-id/..."
  #   sketch.lib.zfs.mirror [ a b ]          sketch.lib.zfs.stripe [ a b ]
  #   sketch.lib.zfs.raidz 2 [ a b c d ]
  #   sketch.lib.zfs.pool [ (sketch.lib.zfs.vdev.mirror [ a b ]) (sketch.lib.zfs.vdev.mirror [ c d ]) ]
  sketch.storage.vdevs = sketch.lib.zfs.single "/dev/disk/by-id/nvme-CHANGE-ME";

  sketch.users = {
    alice = sketch.lib.admin {
      description = "Alice";
      keys = [ ]; # "ssh-mldsa44-ed25519 AAAA..." from ssh-keygen -t mldsa44-ed25519
      packages = [ ]; # for alice only
      home = { ... }: {
        # home-manager settings for alice, on top of the Sketch home.
      };
    };
    # guest = sketch.lib.guest { };
  };

  # Software for every account.
  sketch.packages = with pkgs; [ ];

  # The kernel, from the set Sketch builds (default: cachyos-x86-64-v3 on
  # x86_64, upstream on aarch64): upstream, cachyos-x86-64-v2/-v4,
  # cachyos-zen4, nvidia-gb10, snapdragon-x.
  # sketch.kernel = "cachyos-zen4";

  # sketch.mobile.enable = true;          # a machine with a battery
  # sketch.timeZone = "Europe/Berlin";    # default: follow the location
  # sketch.honeypot.enable = false;       # default: Cowrie on port 22
  # sketch.storage.usbUnlock.enable = true;

  # Keyboard of the console, the login screen and niri (default: us).
  # sketch.keyboard = { layout = "de"; variant = ""; };

  # Snapshots of /home and /persist to keep after the last hour.
  # sketch.snapshots.keep = { hourly = 24; daily = 14; weekly = 8; };

  # Block all traffic outside WireGuard; the local network stays reachable.
  # sketch.vpn.killSwitch = true;

  # Proprietary drivers for this hardware (hardware/*.toml in Sketch), for
  # example the NVIDIA driver.
  # sketch.drivers.nonfree = true;

  # Pull this repository and switch to it automatically:
  # services.comin = {
  #   enable = true;
  #   remotes = [ { name = "origin"; url = "https://github.com/you/machines"; branches.main.name = "main"; } ];
  # };

  system.stateVersion = "26.11";
}
