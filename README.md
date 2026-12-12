# Sketch Linux

An opinionated NixOS. Sketch decides the parts that make the system what it
is; your flake decides the machine: its disks, its users, and anything else
you want to add in plain Nix.

> **No warranty.** Installing Sketch Linux erases the disks you choose, and
> Sketch changes how your system stores, encrypts and rolls back data. It is
> provided "AS IS", without warranty of any kind. The authors are not liable
> for any damage, including loss of data, from using it. Keep backups that do
> not depend on the machine. See the licenses below.

**Fixed by Sketch**

- Kernel: one of the kernels Sketch builds (below), with the ZFS from the
  CachyOS source matched to it.
- Scheduler: sched_ext `scx_lavd` in Gaming mode.
- Storage: one encrypted ZFS pool, an ephemeral root rolled back to a blank
  snapshot on every boot, and `/persist` for the state that must survive.
  zrepl snapshots of `/home` and `/persist` every 15 minutes.
- Desktop: niri with DankMaterialShell, the DankGreeter login screen, the
  vicinae launcher, WezTerm, fcitx5, screenshots with annotation in Satty
  (`Print`, `Ctrl+Print`, `Alt+Print`), PipeWire, and the
  [Sketch Control Panel](https://github.com/SketchLinux/sketch-control-panel).
- Shell: fish with atuin and starship, direnv with nix-direnv.
- On by default, and you can turn them off: the
  [Sketch boot screen](https://github.com/SketchLinux/sketch-plymouth)
  (`sketch.plymouth.enable`), firmware updates with fwupd, and
  power-profiles-daemon and UPower on every machine.
- Security: nftables (inbound denied), AppArmor, systemd-oomd with zram,
  ananicy-cpp, key-only SSH with post-quantum key exchange, and a Cowrie
  honeypot on port 22.

**Chosen by you** (`sketch.*`)

| Option | Default | |
|---|---|---|
| `sketch.storage.vdevs` | — | disks and layout, from `sketch.lib.zfs` |
| `sketch.kernel` | see below | one of the kernels Sketch builds |
| `sketch.users` | — | accounts with a role, `admin` or `guest` |
| `sketch.packages` | `[ ]` | packages for every account |
| `sketch.mobile.enable` | `false` | lid and backlight of a machine with a battery |
| `sketch.timeZone` | `null` | `null` follows the location |
| `sketch.honeypot.enable` | `true` | Cowrie on port 22 |
| `sketch.ssh.port` | `5678` | the real SSH server |
| `sketch.u2f.enable` | `false` | security keys for login and sudo |
| `sketch.altype.enable` | `false` | [Altype](https://github.com/Cycatz/altype): help for the text you type, in the fcitx5 candidate window |
| `sketch.storage.usbUnlock.enable` | `false` | pool passphrase from a USB stick |
| `sketch.storage.espSize` | `"1G"` | |
| `sketch.keyboard.layout` | `"us"` | XKB layout: console, login screen, niri |
| `sketch.keyboard.variant` | `""` | XKB variant of the layout |
| `sketch.snapshots.keep` | `{ hourly = 24; daily = 14; weekly = 8; }` | snapshots to keep after the last hour; `0` keeps none of that kind |
| `sketch.vpn.killSwitch` | `false` | block traffic outside WireGuard, see below |
| `sketch.drivers.nonfree` | `false` | proprietary drivers of the hardware rules, see below |

Everything else is ordinary NixOS and home-manager. Lists and attribute
sets merge with Sketch; the locale and the boot loader settings are defaults
you can set. The fixed parts need `lib.mkForce`.

## Kernels

| `sketch.kernel` | |
|---|---|
| `cachyos-x86-64-v3` | x86_64 default: CachyOS, latest, ThinLTO, CPUs from about 2015 on |
| `cachyos-x86-64-v2` | the same for older CPUs |
| `cachyos-x86-64-v4` | the same for CPUs with AVX-512 |
| `cachyos-zen4` | the same tuned for AMD Zen 4 and Zen 5 |
| `upstream` | x86_64 and aarch64 (aarch64 default): the latest kernel of nixpkgs, for hardware the installer does not recognise |
| `nvidia-gb10` | NVIDIA's kernel for the GB10 platform (DGX Spark and its OEM machines) |
| `snapdragon-x` | upstream with the linux-sp11 patches for Snapdragon X tablets |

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

  sketch.storage.vdevs = sketch.lib.zfs.mirror [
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

The Sketch Control Panel writes the settings that you change in it into
`hosts/<name>/panel.nix`. `mkHosts` imports that file when it exists. With
`mkSystem`, import it yourself when it exists:
`imports = [ ./hardware.nix ] ++ lib.optional (builtins.pathExists ./panel.nix) ./panel.nix;`.
A flake sees only the files that git knows; the control panel adds a new
`panel.nix` with `git add --intent-to-add`.

Keep the flake in `/persist/etc/nixos` (at installation:
`/mnt/persist/etc/nixos`). It is bind-mounted at `/etc/nixos`; anything
written to `/mnt/etc/nixos` directly is on the root that is rolled back at
every boot.

## Storage

```nix
sketch.storage.vdevs = sketch.lib.zfs.single "/dev/disk/by-id/nvme-A";
sketch.storage.vdevs = sketch.lib.zfs.stripe [ a b ];      # RAID 0
sketch.storage.vdevs = sketch.lib.zfs.mirror [ a b ];      # RAID 1
sketch.storage.vdevs = sketch.lib.zfs.raidz 2 [ a b c d ]; # RAID-Z1 to Z3
sketch.storage.vdevs = sketch.lib.zfs.pool [               # RAID 10
  (sketch.lib.zfs.vdev.mirror [ a b ])
  (sketch.lib.zfs.vdev.mirror [ c d ])
];
```

Disks given as a list are named `disk0`, `disk1`, ... in order; an
attribute set names them yourself (up to 7 characters, used in the partition
labels `disk-<name>-ESP-<name>` and `disk-<name>-zfs-<name>`):
`sketch.lib.zfs.mirror { nvme0 = a; nvme1 = b; }`. The first disk (of the
list, or the alphabetically first name) holds `/boot`.

Every disk gets an EFI system partition. The others are copies of `/boot`,
updated after each bootloader install while their disk is present, and with
several disks no ESP is required for the boot. Whether the firmware starts
from a copy when the first disk is gone depends on the firmware: it must try
the removable-media path `EFI/BOOT/BOOT*.EFI` of the other disks.

The pool `rpool` is encrypted with a passphrase. At installation disko reads
it from `/tmp/zfs.key`; after that the machine asks for it at boot. Datasets:

| Dataset | Mount | |
|---|---|---|
| `local/root` | `/` | back to `@blank` on every boot |
| `local/nix` | `/nix` | |
| `safe/home` | `/home` | snapshots |
| `safe/persist` | `/persist` | snapshots; add paths with `environment.persistence."/persist"` |

Add datasets of your own under `disko.devices.zpool.rpool.datasets`.

zrepl keeps every snapshot of the last hour, then one per hour, day and week,
as many as `sketch.snapshots.keep` gives. Snapshots that you make yourself,
with a name that does not start with `zrepl_`, are never deleted.

## Hardware

With a [nixos-facter](https://github.com/nix-community/nixos-facter) report
of the machine (`sudo nixos-facter -o facter.json`), NixOS configures the
firmware, the initrd modules and the graphics from what is in the machine.
Put the report next to the host file instead of `hardware.nix`; `mkHosts`
uses `facter.json` there, and with `mkSystem` you set
`hardware.facter.reportPath = ./facter.json;`.

Sketch adds drivers and settings from the rules in [`hardware/`](hardware/README.md):
one rule per GPU (`graphics.toml`) and per NPU (`accelerators.toml`), and
rules for the machine model, vendor and chassis (`platforms.toml`), for
example the ASUS ROG services or the nixos-hardware module of a Framework
model. Rules for proprietary software, such as the NVIDIA driver, apply only
with `sketch.drivers.nonfree = true;`, unless the hardware has no free driver
(GB10). With an integrated GPU and an NVIDIA GPU, the NVIDIA GPU is set up
for PRIME offload: start a program on it with `nvidia-offload <program>`.
`config.sketch.drivers.selected` shows the rules that apply. A rule only
gives defaults: what the host sets, for example `hardware.nvidia.package`,
stays.

## VPN

WireGuard is the VPN of Sketch: import a configuration with NetworkManager,
`nmcli connection import type wireguard file wg0.conf`. With `sketch.vpn.killSwitch = true;` the firewall drops every
packet that leaves the machine outside the tunnel. These are not blocked, so
that the machine stays reachable and you can always repair the network:

- packets through a WireGuard interface, and to the endpoints of its peers
- loopback and the local networks: `10.0.0.0/8`, `172.16.0.0/12`,
  `192.168.0.0/16`, `169.254.0.0/16`, `fc00::/7`, `fe80::/10`, link-local
  multicast
- DHCP and IPv6 neighbor discovery
- replies to connections that other machines opened, for example SSH

The same rules apply to containers and VMs. To connect to an endpoint given
by a host name, the DNS server must be on the local network.

## Users

`admin` users get sudo, NetworkManager, the system controls of the control
panel, and Nix trust. `guest` users get none of these, an `AGENTS.md`
with house rules for coding agents, and a gnome-keyring Secret Service
(`guest-keyring`). Both get the Sketch home and a password hash from
`hashedPasswordFile` (default `/persist/secrets/<name>.hash`). Without the
file the account is locked, so write the hashes during the installation:

```sh
install -d -m 700 /mnt/persist/secrets
mkpasswd -m yescrypt | install -m 600 /dev/stdin /mnt/persist/secrets/alice.hash
mkpasswd -m yescrypt | install -m 600 /dev/stdin /mnt/persist/secrets/root.hash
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

## Installer image

```sh
nix build github:SketchLinux/sketch/dev#installer-image
```

builds a live ISO image for the system you build on (`x86_64-linux` or
`aarch64-linux`). It starts the Sketch installer full screen, as the user
`installer`, who has no sudo; only the installer helper runs as root. Push
Ctrl+Alt+F2 for a text console (the user `nixos`, with sudo); the power
button turns the machine off. The
image contains a complete Sketch system, the Sketch flake and its inputs, so
an installation needs no network. `nixosModules.installer` is the module of
the image.

## Checks

`nix flake check` evaluates example machines for every layout, for the
options above and for example hardware reports (`checks/reports`), makes sure wrong layouts and negative snapshot counts fail,
evaluates the installer image, and on x86_64 installs a RAID 10 of four disks in a VM
with disko, boots it, and checks the pool, the ESP copies, sshd, and that the
root is rolled back while `/persist` is kept.
On aarch64 a VM writes an encrypted pool with the ARM code of the ZFS patches
and reads it with the generic code, and the reverse.
A second x86_64 VM logs a user in to niri and checks that fcitx5 starts one
time on each boot and that Altype answers.

The install test of the image is not one of these checks, because the install
needs a network and a check has none. On x86_64,

```sh
nix run .#vm-install
```

boots the installer image in a VM with two blank disks, installs a mirror on
them, and then boots the installed disks to the login screen.

## Without mkSystem

`nixosModules.default` works with `lib.nixosSystem` too; pass
`specialArgs.sketch = { inherit (sketch) lib; }` so that host files can use
`sketch.lib`. A user's `home` module gets the arguments of
`home-manager.extraSpecialArgs`, which you set as usual.

## License

Sketch Linux is licensed under either of

- MIT license ([LICENSE-MIT](LICENSE-MIT))
- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE))

at your option. Both disclaim all warranties and limit the liability of the
authors (Apache-2.0 sections 7 and 8), including for loss of data.

Unless you explicitly state otherwise, any contribution intentionally
submitted for inclusion in the work by you, as defined in the Apache-2.0
license, shall be dual licensed as above, without any additional terms or
conditions.

### Third-party files

These files belong to other projects and keep their licenses:

| Path | License |
|---|---|
| `third_party/zfs-arm64-simd/` | patches to OpenZFS: CDDL-1.0, with files under Apache-2.0 and CC0-1.0 OR Apache-2.0; see its [LICENSE.md](third_party/zfs-arm64-simd/LICENSE.md) |
| `kernels/snapdragon-x/linux-surface-pro-11.patch` | patches to Linux from the linux-sp11 project: GPL-2.0-only |
| `kernels/nvidia-gb10/config.nix` | the configuration of NVIDIA's Linux kernel: GPL-2.0-only |

The kernels, ZFS and every other package that Sketch installs come from
their own projects under their own licenses.
