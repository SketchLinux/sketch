# Drivers from the hardware rules (hardware/*.toml) for the devices in the
# nixos-facter report (hardware.facter.reportPath). The facter modules of
# NixOS configure the firmware, the initrd modules and the free graphics
# drivers from the same report. Without a report, nothing here applies.
#
# When an NVIDIA rule and a rule for an integrated GPU both apply, the NVIDIA
# GPU is set up for PRIME offload (`nvidia-offload <program>`).
#
# A rule never replaces a choice of the host or of another module: each
# single value it sets has priority 1100, weaker than lib.mkDefault (1000), so
# the host and the defaults of other modules (for example a nixos-hardware
# module) win. Its lists (kernel modules, packages, video drivers) are added
# to the lists of the host.
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  hardware = import ../../lib/hardware.nix { inherit inputs; };
  cfg = config.sketch.drivers;

  selection = hardware.select {
    inherit (config.hardware.facter) report;
    inherit (cfg) nonfree;
  };
  applied = map (r: r.key) selection.rules;

  packagesOf = map (name: lib.getAttrFromPath (lib.splitString "." name) pkgs);

  ruleDefault = lib.mkOverride 1100;

  # Every value that is not a list at the priority of a rule. A list stays a
  # normal definition: lists merge, so it adds to the lists of the host, while
  # a list of lower priority would be dropped as soon as any module defines
  # the option.
  defaults = lib.mapAttrs (
    _: value:
    if builtins.isAttrs value then
      defaults value
    else if builtins.isList value then
      value
    else
      ruleDefault value
  );

  # The configuration of a rule, for every rule in the tables, so that the
  # set of options defined here does not depend on the report.
  ruleConfig =
    rule:
    lib.mkIf (lib.elem rule.key applied) (
      lib.mkMerge (
        [ (defaults rule.settings) ]
        ++ lib.optional (rule.packages != [ ]) { environment.systemPackages = packagesOf rule.packages; }
        ++ lib.optional (rule.graphics_packages != [ ]) {
          hardware.graphics.extraPackages = packagesOf rule.graphics_packages;
        }
        ++ lib.optional (rule.nvidia_package != null) {
          hardware.nvidia.package =
            ruleDefault
              config.boot.kernelPackages.nvidiaPackages.${rule.nvidia_package};
        }
      )
    );

  withBusId = lib.filter (e: e.rule != null && e.device ? sysfs_bus_id) selection.graphics;
  nvidia = lib.filter (
    e: lib.elem "nvidia" (e.rule.settings.services.xserver.videoDrivers or [ ])
  ) withBusId;
  integrated = lib.filter (e: e.rule.integrated) withBusId;
  vendorOf =
    e:
    let
      vendor = e.device.vendor or null;
    in
    if builtins.isAttrs vendor then vendor.value or null else null;
  integratedOf = vendor: lib.findFirst (e: vendorOf e == vendor) null integrated;
  intel = integratedOf 32902; # 0x8086
  amd = integratedOf 4098; # 0x1002
  prime = nvidia != [ ] && (intel != null || amd != null);
in
{
  options.sketch.drivers = {
    nonfree = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Use the proprietary drivers of the hardware rules (hardware/*.toml)
        that match this machine, for example the NVIDIA driver. A rule that
        the hardware needs (`required`, for example for GB10) applies also
        when this is false.
      '';
    };

    selected = lib.mkOption {
      readOnly = true;
      type = lib.types.attrsOf lib.types.anything;
      default =
        let
          entries = map (e: {
            inherit (e) id;
            rule = if e.rule == null then null else e.rule.id;
            nonfreeAvailable = map (r: r.id) e.nonfreeAvailable;
          });
        in
        {
          graphics = entries selection.graphics;
          accelerators = entries selection.accelerators;
          platforms = map (r: r.id) selection.platforms;
        };
      defaultText = lib.literalMD "the rules chosen from `hardware.facter.report`";
      description = "The hardware rules that apply to this machine, per device and for the machine.";
    };
  };

  config = lib.mkMerge (
    map ruleConfig (
      hardware.tables.graphics ++ hardware.tables.accelerators ++ hardware.tables.platforms
    )
    ++ [
      (lib.mkIf prime {
        hardware.nvidia.prime = {
          # The NVIDIA module of nixpkgs sets offload.enable with
          # lib.mkDefault; this is stronger than that, and weaker than a
          # setting of the host.
          offload.enable = lib.mkOverride 900 true;
          offload.enableOffloadCmd = ruleDefault true;
          nvidiaBusId = ruleDefault (hardware.busId (lib.head nvidia).device.sysfs_bus_id);
        };
      })
      (lib.mkIf (prime && intel != null) {
        hardware.nvidia.prime.intelBusId = ruleDefault (hardware.busId intel.device.sysfs_bus_id);
      })
      (lib.mkIf (prime && intel == null) {
        hardware.nvidia.prime.amdgpuBusId = ruleDefault (hardware.busId amd.device.sysfs_bus_id);
      })
    ]
  );
}
