# Sketch Linux

An opinionated NixOS. Sketch decides the parts that make the system what it
is; your flake decides the machine: its disks, its users, and anything else
you want to add in plain Nix.

**Fixed by Sketch**

- Kernel: CachyOS (latest, ThinLTO, x86-64-v3) on x86_64; latest mainline on
  aarch64. ZFS from the CachyOS source, matched to the kernel.
- Scheduler: sched_ext `scx_lavd` in Gaming mode.
- Storage: one encrypted ZFS pool, an ephemeral root rolled back to a blank
  snapshot on every boot, and `/persist` for the state that must survive.
  zrepl snapshots of `/home` and `/persist` every 15 minutes.
- Desktop: niri with DankMaterialShell, the DankGreeter login screen, the
  vicinae launcher, WezTerm, fcitx5, PipeWire, and the
  [Sketch Control Panel](https://github.com/SketchLinux/sketch-control-panel).
- Shell: fish with atuin and starship, direnv with nix-direnv.
- Security: nftables (inbound denied), AppArmor, systemd-oomd with zram,
  ananicy-cpp, key-only SSH with post-quantum key exchange, and a Cowrie
  honeypot on port 22.

**Chosen by you** (`sketch.*`)

| Option | Default | |
|---|---|---|
| `sketch.storage` | — | disks and layout, from `sketch.lib.zfs` |
| `sketch.users` | — | accounts with a role, `admin` or `guest` |
| `sketch.packages` | `[ ]` | packages for every account |
| `sketch.mobile.enable` | `false` | battery, lid, power profiles |
| `sketch.timeZone` | `null` | `null` follows the location |
| `sketch.honeypot.enable` | `true` | Cowrie on port 22 |
| `sketch.ssh.port` | `5678` | the real SSH server |
| `sketch.u2f.enable` | `false` | security keys for login and sudo |
| `sketch.storage.usbUnlock.enable` | `false` | pool passphrase from a USB stick |
| `sketch.storage.espSize` | `"1G"` | |

Everything else is ordinary NixOS and home-manager, and merges with Sketch.

## Start

```sh
nix flake init -t github:SketchLinux/sketch/dev
```

A host is a directory under `hosts/`:

```nix
{ pkgs, sketch, ... }:
{
  imports = [ ./hardware.nix ];   # nixos-generate-config --no-filesystems --show-hardware-config

  networking.hostName = "atlas";
  networking.hostId = "8425e349"; # head -c4 /dev/urandom | od -A none -t x4

  sketch.storage = sketch.lib.zfs.mirror [
    "/dev/disk/by-id/nvme-A"
    "/dev/disk/by-id/nvme-B"
  ];

  sketch.users = {
    alice = sketch.lib.admin {
      keys = [ "ssh-mldsa44-ed25519 AAAA..." ];
      packages = with pkgs; [ obs-studio ];
      home = { ... }: {
        programs.git.settings.user.name = "Alice";
        programs.niri.settings.binds."Mod+B".action.spawn = "firefox";
      };
    };
    bob = sketch.lib.guest { };
  };

  sketch.packages = with pkgs; [ gh ];
  programs.steam.enable = true;

  system.stateVersion = "26.11";
}
```

and the flake turns every directory into a system:

```nix
outputs = inputs@{ sketch, ... }: {
  nixosConfigurations = sketch.lib.mkHosts ./hosts { specialArgs = { inherit inputs; }; };
};
```

`sketch.lib.mkSystem { modules = [ ... ]; }` builds a single system instead.

## Storage

```nix
sketch.storage = sketch.lib.zfs.single "/dev/disk/by-id/nvme-A";
sketch.storage = sketch.lib.zfs.stripe [ a b ];            # RAID 0
sketch.storage = sketch.lib.zfs.mirror [ a b ];            # RAID 1
sketch.storage = sketch.lib.zfs.raidz 2 [ a b c d ];       # RAID-Z1 to Z3
sketch.storage = sketch.lib.zfs.pool [                     # RAID 10
  (sketch.lib.zfs.vdev.mirror [ a b ])
  (sketch.lib.zfs.vdev.mirror [ c d ])
];
```

Disks given as a list are named `disk0`, `disk1`, ...; an attribute set
names them yourself (up to 7 characters, used in the partition labels):
`sketch.lib.zfs.mirror { nvme0 = a; nvme1 = b; }`.

Every disk gets an EFI system partition. The first is `/boot`; the others
are kept the same after each bootloader install, so the machine boots
without the first disk.

The pool `rpool` is encrypted with a passphrase. At installation disko reads
it from `/tmp/zfs.key`; after that the machine asks for it at boot. Datasets:

| Dataset | Mount | |
|---|---|---|
| `local/root` | `/` | back to `@blank` on every boot |
| `local/nix` | `/nix` | |
| `safe/home` | `/home` | snapshots |
| `safe/persist` | `/persist` | snapshots; add paths with `environment.persistence."/persist"` |

Add datasets of your own under `disko.devices.zpool.rpool.datasets`.

## Users

`admin` users get sudo, NetworkManager, the system controls of the control
panel, and Nix trust. `guest` users get none of these, and an `AGENTS.md`
with house rules for coding agents. Both get the Sketch home, a gnome-keyring
Secret Service (`keyring.enable = false` to bring your own), and a password
hash from `/persist/secrets/<name>.hash`:

```sh
mkpasswd -m yescrypt | sudo tee /persist/secrets/alice.hash >/dev/null
```

SSH keys: use ML-DSA-44 + Ed25519 (`ssh-keygen -t mldsa44-ed25519`). Sketch
warns about plain `ssh-ed25519` keys.

## Updates with comin

Sketch includes [comin](https://github.com/nlewo/comin). With it, each
machine pulls your repository and switches to its own configuration:

```nix
services.comin = {
  enable = true;
  remotes = [ { name = "origin"; url = "https://github.com/you/machines"; branches.main.name = "main"; } ];
};
```

## Checks

`nix flake check` evaluates example machines for every layout, makes sure
wrong layouts fail, and on x86_64 installs a two-disk mirror in a VM, boots
it, and checks that the root is rolled back and `/persist` is kept.

## License

MIT
