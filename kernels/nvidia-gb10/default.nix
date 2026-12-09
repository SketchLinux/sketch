# NVIDIA 7.3 kernel for the GB10 platform (DGX Spark and its OEM machines),
# from NVIDIA/NV-Kernels, with the DGX Spark configuration (config.nix).
# Used by sketch.kernel = "nvidia-gb10" (modules/nixos/kernel.nix), which
# adds the CachyOS ZFS through withZfs.
{
  lib,
  pkgs,
  withZfs,
}:
let
  # Tag Ubuntu-nvidia-7.3-7.3.0-1003.3_26.04.1 in NVIDIA/NV-Kernels.
  # Pin tags rather than branch heads: NVIDIA rewrites -next branches on release.
  nvidiaKernelVersion = "7.3.0";
  nvidiaKernelRev = "4bad1c1252a59874186ac06365ca9d3f8cabc709";
  nvidiaKernelHash = "sha256-YIpP8rFPLTv8/gK2zD/MXiQIH9mRjyqdR5jv+ekeiFw=";

  dgxKernelConfig = import ./config.nix { inherit lib; };

  # NVIDIA's config leaves modules uncompressed and signs them in modules_install;
  # skip stdenv's second strip pass so module signatures stay intact.
  keepModuleSignatures = old: {
    stripExclude = (old.stripExclude or [ ]) ++ [ "*.ko" ];
  };

  nvidiaKernel =
    (pkgs.buildLinux {
      src = pkgs.fetchFromGitHub {
        owner = "NVIDIA";
        repo = "NV-Kernels";
        rev = nvidiaKernelRev;
        hash = nvidiaKernelHash;
      };
      version = "${nvidiaKernelVersion}-nvidia";
      modDirVersion = nvidiaKernelVersion;
      # tools_128bit_types is omitted: Linux 7.3 already defines __u128 in
      # tools/include/linux/types.h.
      kernelPatches =
        (with pkgs.kernelPatches; [
          bridge_stp_helper
          request_key_helper
        ])
        ++ [
          {
            # generate-config.pl walks Kconfig top-to-bottom (`make config`):
            # ACPI_NFIT=m selects LIBNVDIMM=m before drivers/nvdimm/Kconfig is
            # reached, capping CXL_PMEM at m when drivers/cxl/Kconfig asks for
            # CXL_ACPI=y (`depends on CXL_PMEM || !CXL_PMEM`). Seed LIBNVDIMM=y
            # and DEV_DAX=y in defconfig so the forward dependency resolves to y.
            name = "arm64-defconfig-seed-nvdimm-dax-builtin";
            patch = pkgs.writeText "arm64-defconfig-seed-nvdimm-dax-builtin.patch" ''
              --- a/arch/arm64/configs/defconfig
              +++ b/arch/arm64/configs/defconfig
              @@ -1700,3 +1700,5 @@
               CONFIG_IOMMUFD_DRIVER=y
               CONFIG_IOMMUFD=y
               CONFIG_IOMMUFD_TEST=y
              +CONFIG_LIBNVDIMM=y
              +CONFIG_DEV_DAX=y
            '';
          }
        ];
      extraMeta.branch = lib.versions.majorMinor nvidiaKernelVersion;

      ignoreConfigErrors = true;

      structuredExtraConfig =
        dgxKernelConfig
        // (with lib.kernel; {
          USB_STORAGE = yes;
          USB_UAS = yes;
          OVERLAY_FS = yes;

          UEVENT_HELPER = no;
          UBUNTU_HOST = no;

          # Answer TCG_CRB=y explicitly before generate-config.pl walks TCG_ARM_CRB_FFA=y.
          TCG_CRB = yes;
        });
    }).overrideAttrs
      (
        old:
        keepModuleSignatures old
        // {
          # Scrub UBSAN source-path references to $dev from modules (before signing)
          # and from the uncompressed arm64 Image (avoids out <-> dev cycle).
          preInstall = (old.preInstall or "") + ''
            find "$buildRoot" -name '*.ko' -print0 \
              | xargs -0 -r ${pkgs.removeReferencesTo}/bin/remove-references-to -t "$dev"
          '';
          postFixup = (old.postFixup or "") + ''
            find "$out" -type f -print0 \
              | xargs -0 -r ${pkgs.removeReferencesTo}/bin/remove-references-to -t "$dev"
          '';
        }
      );

in
withZfs (
  final: old:
  keepModuleSignatures old
  // {
    preInstall = (old.preInstall or "") + ''
      find . -name '*.ko' -print0 \
        | xargs -0 -r ${pkgs.removeReferencesTo}/bin/remove-references-to -t ${final.kernel.dev}
    '';
  }
) (pkgs.linuxPackagesFor nvidiaKernel)
