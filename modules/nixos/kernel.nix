# The kernel, fixed by the distribution, with the ZFS that matches it.
#
#   x86_64   CachyOS, latest line, Clang ThinLTO, built for x86-64-v3 (every
#            x86 CPU from about 2015 on). The CPU-specific builds (zen4, ...)
#            are not used, because one image must run on every machine.
#   aarch64  The latest mainline kernel of nixpkgs; the CachyOS overlay builds
#            for x86_64 only.
#
# ZFS comes from the CachyOS ZFS source on both: it supports a new kernel
# before an OpenZFS release does, and nixpkgs marks its own ZFS broken until
# then. On aarch64 it gets the ARM SIMD patches (packages/zfs-arm64-simd).
#
# A machine that needs a vendor kernel can still set boot.kernelPackages with
# lib.mkForce in its own configuration; Sketch gives no option for it.
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cachyos = inputs.nix-cachyos-kernel;

  mainline = pkgs.linuxPackages_latest.extend (
    final: prev: {
      zfs_cachyos =
        (final.callPackage "${cachyos}/zfs-cachyos" {
          inherit (cachyos) inputs;
          variant = "linux-cachyos";
        }).overrideAttrs
          (old: {
            patches =
              (old.patches or [ ])
              ++ lib.optionals pkgs.stdenv.hostPlatform.isAarch64 (import ../../packages/zfs-arm64-simd);
          });
    }
  );
in
{
  # The pinned overlay gives the most binary cache hits.
  nixpkgs.overlays = [ cachyos.overlays.pinned ];

  boot.kernelPackages =
    if pkgs.stdenv.hostPlatform.isx86_64 then
      pkgs.cachyosKernels.linuxPackages-cachyos-latest-lto-x86_64-v3
    else
      mainline;

  boot.zfs.package = config.boot.kernelPackages.zfs_cachyos;
}
