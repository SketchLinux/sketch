# The kernel: one of the kernels Sketch builds (sketch.kernel), with the ZFS
# that matches it. The set is fixed by the distribution; a machine (or the
# installer, from the hardware it finds) picks the entry that fits.
#
#   x86_64 and aarch64
#     upstream           the latest kernel of nixpkgs, as upstream releases
#                        it: the choice for hardware that the installer does
#                        not recognise (the default on aarch64)
#   x86_64
#     cachyos-x86-64-v3  CachyOS, latest line, Clang ThinLTO, for every x86
#                        CPU from about 2015 on (the default)
#     cachyos-x86-64-v2  the same for older CPUs
#     cachyos-x86-64-v4  the same for CPUs with AVX-512
#     cachyos-zen4       the same tuned for AMD Zen 4 and Zen 5
#   aarch64
#     nvidia-gb10        NVIDIA's kernel for the GB10 platform (DGX Spark and
#                        its OEM machines), built from NVIDIA/NV-Kernels with
#                        the DGX Spark configuration
#     snapdragon-x       upstream with the linux-sp11 patch queue for
#                        Snapdragon X tablets (HID over SPI touch and pen,
#                        Surface controller, USB-C, sound)
#
# ZFS comes from the CachyOS ZFS source for every kernel: it supports a new
# kernel before an OpenZFS release does. On aarch64 it gets the ARM SIMD
# patches (third_party/zfs-arm64-simd).
#
# The kernel is set with priority 90, so the defaults of hardware modules
# (for example nixos-dgx-spark) do not replace it.
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cachyos = inputs.nix-cachyos-kernel;
  isAarch64 = pkgs.stdenv.hostPlatform.isAarch64;

  kernels = {
    x86_64-linux = [
      "upstream"
      "cachyos-x86-64-v2"
      "cachyos-x86-64-v3"
      "cachyos-x86-64-v4"
      "cachyos-zen4"
    ];
    aarch64-linux = [
      "upstream"
      "nvidia-gb10"
      "snapdragon-x"
    ];
  };
  system = pkgs.stdenv.hostPlatform.system;

  # The CachyOS ZFS source, for a kernel that is not a CachyOS one.
  withZfs =
    extra: kernelPackages:
    kernelPackages.extend (
      final: prev: {
        zfs_cachyos =
          (final.callPackage "${cachyos}/zfs-cachyos" {
            inherit (cachyos) inputs;
            variant = "linux-cachyos";
          }).overrideAttrs
            (
              old:
              {
                patches = (old.patches or [ ]) ++ lib.optionals isAarch64 (import ../../third_party/zfs-arm64-simd);
              }
              // extra final old
            );
      }
    );

  nvidia = import ../../kernels/nvidia-gb10 { inherit lib pkgs withZfs; };

  supported = kernels.${system} or [ ];
  unsupported = "sketch.kernel: ${config.sketch.kernel} is not built for ${system}. Choose one of: ${toString supported}.";

  kernelPackages =
    if !lib.elem config.sketch.kernel supported then
      throw unsupported
    else
      {
        cachyos-x86-64-v2 = pkgs.cachyosKernels.linuxPackages-cachyos-latest-lto-x86_64-v2;
        cachyos-x86-64-v3 = pkgs.cachyosKernels.linuxPackages-cachyos-latest-lto-x86_64-v3;
        cachyos-x86-64-v4 = pkgs.cachyosKernels.linuxPackages-cachyos-latest-lto-x86_64-v4;
        cachyos-zen4 = pkgs.cachyosKernels.linuxPackages-cachyos-latest-lto-zen4;
        upstream = withZfs (_: _: { }) pkgs.linuxPackages_latest;
        snapdragon-x = withZfs (_: _: { }) pkgs.linuxPackages_latest;
        nvidia-gb10 = nvidia;
      }
      .${config.sketch.kernel};
in
{
  options.sketch.kernel = lib.mkOption {
    type = lib.types.enum (lib.unique (kernels.x86_64-linux ++ kernels.aarch64-linux));
    default = if isAarch64 then "upstream" else "cachyos-x86-64-v3";
    defaultText = lib.literalExpression ''"cachyos-x86-64-v3" on x86_64, "upstream" on aarch64'';
    example = "cachyos-zen4";
    description = "The kernel of this machine, from the set that Sketch builds.";
  };

  config = {
    assertions = [
      {
        assertion = lib.elem config.sketch.kernel supported;
        message = unsupported;
      }
    ];

    # The pinned overlay gives the most binary cache hits.
    nixpkgs.overlays = [ cachyos.overlays.pinned ];

    boot.kernelPackages = lib.mkOverride 90 kernelPackages;
    # A machine that forces another kernel gets the ZFS of nixpkgs for it.
    boot.zfs.package = lib.mkDefault (
      config.boot.kernelPackages.zfs_cachyos
        or config.boot.kernelPackages.${pkgs.zfs.kernelModuleAttribute}
    );

    boot.kernelPatches = lib.mkIf (config.sketch.kernel == "snapdragon-x") [
      {
        # The patch queue of the linux-sp11 project (see the head of the
        # file). It is for the kernel version of the nixpkgs pin: check it with
        # every kernel update and drop what mainline has.
        name = "surface-pro-11";
        patch = ../../kernels/snapdragon-x/linux-surface-pro-11.patch;
        structuredExtraConfig = with lib.kernel; {
          SPI_HID = module;
          SPI_HID_OF = module;
        };
      }
    ];
  };
}
