# Drivers from the hardware rules (hardware/*.toml) for the devices in the
# nixos-facter report (hardware.facter.reportPath). The facter modules of
# NixOS configure the firmware, the initrd modules and the free graphics
# drivers from the same report. Without a report, nothing here applies.
#
# When an NVIDIA rule and a rule for an integrated GPU both apply, the NVIDIA
# GPU is set up for PRIME offload (`nvidia-offload <program>`).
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

  # The configuration of a rule, for every rule in the tables, so that the
  # set of options defined here does not depend on the report.
  ruleConfig =
    rule:
    lib.mkIf (lib.elem rule.key applied) (
      lib.mkMerge (
        [ rule.settings ]
        ++ map (q: q.settings) rule.quirks
        ++ lib.optional (rule.packages != [ ]) { environment.systemPackages = packagesOf rule.packages; }
        ++ lib.optional (rule.graphics_packages != [ ]) {
          hardware.graphics.extraPackages = packagesOf rule.graphics_packages;
        }
        ++ lib.optional (rule.firmware != [ ]) { hardware.firmware = packagesOf rule.firmware; }
        ++ lib.optional (rule.nvidia_package != null) {
          hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.${rule.nvidia_package};
        }
      )
    );

  withBusId = lib.filter (e: e.rule != null && e.device ? sysfs_bus_id) selection.graphics;
  nvidia = lib.filter (e: e.rule.nvidia_package != null) withBusId;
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
          platforms = lib.filter (id: id != null) (
            map (e: if e.rule == null then null else e.rule.id) selection.platforms
          );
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
          offload.enable = true;
          offload.enableOffloadCmd = true;
          nvidiaBusId = hardware.busId (lib.head nvidia).device.sysfs_bus_id;
          intelBusId = lib.mkIf (intel != null) (hardware.busId intel.device.sysfs_bus_id);
          amdgpuBusId = lib.mkIf (intel == null) (hardware.busId amd.device.sysfs_bus_id);
        };
      })
    ]
  );
}
