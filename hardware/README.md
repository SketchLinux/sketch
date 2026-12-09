# Hardware rules

These tables tell Sketch which drivers and settings a machine needs. A
machine gets them from its nixos-facter report (`hardware.facter.reportPath`):

| Table | Applies to | Rules that apply |
|---|---|---|
| `graphics.toml` | each GPU | the matching rule with the highest priority |
| `accelerators.toml` | each NPU or other accelerator | the matching rule with the highest priority |
| `platforms.toml` | the machine (SMBIOS data) | in each `group`, the matching rule with the highest priority |

A rule with `free = false` applies only when the host sets
`sketch.drivers.nonfree = true`, or when the rule has `required = true`
(the hardware has no free driver). Otherwise the device gets the free rule
with the next priority, if one matches. Without a report, no rule applies.

## Fields of a rule

| Field | | |
|---|---|---|
| `id` | string | unique in the table |
| `description` | string | what the rule installs, for people |
| `priority` | integer | the higher one wins |
| `free` | boolean | `false` for proprietary software |
| `required` | boolean | default `false`; the rule applies even if `sketch.drivers.nonfree` is `false` |
| `group` | string | platforms only; default: the `id` |
| `integrated` | boolean | graphics only; default `false`; the GPU is part of the CPU (for PRIME offload) |
| `match` | table | see below; every key in it must match |
| `settings` | table | NixOS option values, for example `hardware.graphics.enable = true` |
| `packages` | list of strings | nixpkgs attribute names, for `environment.systemPackages` |
| `graphics_packages` | list of strings | nixpkgs attribute names, for `hardware.graphics.extraPackages` |
| `firmware` | list of strings | nixpkgs attribute names, for `hardware.firmware` |
| `nvidia_package` | string | a name in `nvidiaPackages` of the kernel, for `hardware.nvidia.package` |
| `nixos_hardware` | string | platforms only, free rules only: a module of nixos-hardware (`nixosModules.<name>`) |
| `quirks` | list of tables | each with a `reason` (string) and `settings`; for workarounds |

## Match keys

For a device (graphics, accelerators, and `has_device` of a platform):

| Key | | |
|---|---|---|
| `class` | list of strings | hexadecimal prefixes of the PCI class and subclass, for example `"03"` (display) or `"0380"` |
| `vendor` | integer | PCI vendor ID |
| `device` | list of integers | PCI device IDs |
| `device_ranges` | list of `[first, last]` | ranges of PCI device IDs, both included |
| `compatible` | list of strings | devicetree compatible strings, read from the `of:` module alias of the device |

For a machine (platforms):

| Key | | |
|---|---|---|
| `system_vendor` | list of strings | SMBIOS system manufacturer, equal to one of them |
| `product_name` | list of strings | SMBIOS system product, equal to one of them |
| `product_name_prefix` | list of strings | SMBIOS system product, starts with one of them |
| `board_name` | list of strings | SMBIOS board product, equal to one of them |
| `chassis_type` | list of integers | SMBIOS chassis type, for example 3 desktop, 10 notebook, 30 tablet, 31 convertible, 32 detachable |
| `has_device` | table | the machine has a device that matches this device match |

## nixos-hardware modules

NixOS reads `imports` before it reads the report, so `sketch.lib.mkHosts`
imports the nixos-hardware module of a platform rule from the `facter.json`
next to the host file. With `sketch.lib.mkSystem`, import them yourself:
`imports = sketch.lib.hardware.platformModules ./facter.json;`.
