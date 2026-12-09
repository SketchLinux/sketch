# Hardware rules

These tables tell Sketch which drivers and settings a machine needs. A
machine gets them from its nixos-facter report (`hardware.facter.reportPath`),
and the Sketch installer shows the same rules on its Kernel sheet.

| Table | Applies to | Rules that apply |
|---|---|---|
| `graphics.toml` | each GPU: PCI base class `03`, or a devicetree GPU | one per device |
| `accelerators.toml` | each NPU: PCI base class `11` or `12`, or a devicetree NPU | one per device |
| `platforms.toml` | the machine: SMBIOS model, chassis, PCI devices present | every rule that matches |

The format is the format of the installer, `docs/hardware-rules.md` in
[sketch-installer](https://github.com/SketchLinux/sketch-installer). Sketch
reads the same keys, and a few more that only Sketch uses (below). Unknown
keys are an error.

## Device rules: `graphics.toml` and `accelerators.toml`

| Key | | |
|---|---|---|
| `id` | required | the name of the rule |
| `sets` | required | what the rule sets up, in a few words |
| `match` | required | which devices the rule applies to |
| `free` | default `true` | `false` for a rule that installs proprietary software |
| `priority` | default `0` | the higher one wins |
| `required` | default `false` | the device works only with this rule |
| `package` | non-free rules | what is installed, in words |

`match`: every key that is set must match, and one of `vendor`, `devices`,
`class` or `compatible` must be set.

| Key | |
|---|---|
| `vendor` | PCI vendor ID, in hex (`"10de"`) |
| `devices` | PCI device IDs, in hex; any one of them |
| `device_min`, `device_max` | the lowest and highest PCI device ID, in hex, both included |
| `class` | prefixes of the hex class, subclass and programming interface (`"03"`, `"0302"`) |
| `compatible` | devicetree compatible strings, as globs (`"qcom,adreno*"`) |

The rule for a device: when the matching rule with the highest priority is
`required`, it applies. Otherwise, with `sketch.drivers.nonfree = true;`, the
highest non-free rule applies if one matches; else the highest free rule.

## Platform rules: `platforms.toml`

Platform rules are free; every rule that matches applies.

| Key | | |
|---|---|---|
| `id` | required | the name of the rule |
| `sets` | required | what the rule sets up, in a few words |
| `match` | required | which machines the rule applies to |
| `reason` | | why a workaround is necessary |
| `nixos_hardware` | | a module of nixos-hardware (`nixosModules.<name>`) |

`match`: every key that is set must match.

| Key | |
|---|---|
| `vendor` | a glob on the SMBIOS system manufacturer |
| `product` | a glob on the SMBIOS system product |
| `chassis` | SMBIOS chassis types, in lower case as the SMBIOS specification names them (`desktop`, `laptop`, `notebook`, `tablet`, `convertible`, `detachable`) |
| `pci` | PCI IDs as `vendor:device` in hex; any one of them present |
| `pci_class` | prefixes of the six-digit hex class, subclass and programming interface (`"0c0340"`, a USB4 host); a device of one of them present |

## Keys that only Sketch reads

| Key | Tables | |
|---|---|---|
| `settings` | all | NixOS option values, for example `hardware.graphics.enable = true` |
| `packages` | all | nixpkgs attribute names, for `environment.systemPackages` |
| `graphics_packages` | device rules | nixpkgs attribute names, for `hardware.graphics.extraPackages` |
| `nvidia_package` | device rules | a name in `nvidiaPackages` of the kernel, for `hardware.nvidia.package` |
| `integrated` | device rules | the GPU is part of the CPU; with an NVIDIA rule, Sketch sets up PRIME offload |

## Rules give defaults

A rule never replaces a choice of the host or of a hardware module. Every
single value that a rule sets (`settings`, `nvidia_package`) has priority
1100, weaker than `lib.mkDefault`: a value that the host sets, or that a
module sets with `lib.mkDefault` (for example a nixos-hardware module or the
DGX Spark module), wins. So the detection never changes a driver version
that the host or such a module chose, for example to an older one. Lists
(`boot.kernelModules`, `services.xserver.videoDrivers`, `packages`,
`graphics_packages`) are added to the lists of the host. The rule for GB10
gives no `nvidia_package`: the module of the platform chooses the driver.

## nixos-hardware modules

NixOS reads `imports` before it reads the report, so `sketch.lib.mkHosts`
imports the nixos-hardware modules of the platform rules from the
`facter.json` next to the host file. With `sketch.lib.mkSystem`, import them
yourself: `imports = sketch.lib.hardware.platformModules ./facter.json;`.
