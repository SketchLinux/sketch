# ARM SIMD for OpenZFS 2.4.4 on Linux 6.2 and later, as a patch series.
#
#   0001      kfpu_begin() and kfpu_end() save and restore the FP/SIMD
#             registers themselves. Without it, ZFS uses no SIMD code on arm64,
#             because the kernel exports kernel_neon_begin() to GPL modules
#             only. This turns on the ARM code that ZFS already has for
#             BLAKE3, SHA-2, Fletcher-4 and RAID-Z.
#   0002-0004 AES and GHASH with the ARMv8 Crypto Extensions, one block at a
#             time (openzfs/zfs#18743).
#   0005      The ARM implementations in the crypto_test program.
#   0006      AES-GCM for many blocks in one call (assembly from BoringSSL).
#   0007      2.4.4 only: no toolchain test for the ARMv8 features.
#   0008      BLAKE3 with the SVE2 XAR instruction (implementation "sve2").
#             It is used only on a CPU with SVE2. Assembly is compiler
#             output from the BLAKE3 reference code.
#   0009      Upstream fix (OpenZFS b7cddd96f): SHA-256 with the ARMv8
#             instructions was not offered on CPUs that also have SHA-512.
#
# Use: zfs.overrideAttrs (old: { patches = (old.patches or [ ]) ++ import ./.; })
# for the user-space package and for the kernel module.
#
# To go back to the generic code without a rebuild, give the kernel these
# parameters:
#   zfs.icp_aes_impl=generic zfs.icp_gcm_impl=generic zfs.zfs_blake3_impl=generic
[
  ./0001-Linux-arm64-save-and-restore-the-FP-SIMD-registers-i.patch
  ./0002-icp-add-ARMv8-Crypto-Extensions-feature-detection.patch
  ./0003-icp-add-ARMv8-Crypto-Extensions-AES-implementation.patch
  ./0004-icp-add-ARMv8-PMULL-GHASH-implementation.patch
  ./0005-crypto_test-add-the-ARMv8-AES-and-GCM-implementation.patch
  ./0006-icp-AES-GCM-for-ARMv8-in-the-chunked-code-path.patch
  ./0007-icp-2.4.4-do-not-test-the-toolchain-for-the-ARMv8-fe.patch
  ./0008-EXPERIMENT-icp-BLAKE3-with-the-SVE2-XAR-instruction.patch
  ./0009-Linux-fix-zfs_sha256_available-on-ARM-CPUs-that-also.patch
]
