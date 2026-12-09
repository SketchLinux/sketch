# License of the ZFS patches

These patches change OpenZFS (https://github.com/openzfs/zfs). They are not
covered by the MIT or Apache-2.0 license of the rest of Sketch Linux.

Each patch, and the code it adds to OpenZFS, is under the
**Common Development and Distribution License, version 1.0 (CDDL-1.0)**,
the license of OpenZFS, except for these files, which keep the license in
their own header:

| Patch | File it adds or changes | License | Origin |
|---|---|---|---|
| 0006 | `module/icp/asm-aarch64/modes/aesv8-gcm-armv8.S` (new) | Apache-2.0, Copyright (c) 2022 ARM Inc. | BoringSSL, generated from ARM's `aesv8-gcm-armv8.pl` |
| 0006 | `module/icp/asm-aarch64/modes/ghashv8-armx.S` (extended) | Apache-2.0 | OpenSSL, as already in OpenZFS |
| 0008 | `module/icp/asm-aarch64/blake3/b3_aarch64_sve2.S` (new) | CC0-1.0 OR Apache-2.0 | compiler output from the BLAKE3 reference code, v1.8.9 |

Authors:

| Patch | Author | Source |
|---|---|---|
| 0001, 0005-0008 | Schrodinger ZHU Yifan | written for Sketch Linux |
| 0002-0004 | MorganaFuture | openzfs/zfs#18743 (under review upstream) |
| 0009 | Walter McKelvie | OpenZFS commit b7cddd96f |

The CDDL-1.0 text: https://opensource.org/license/cddl-1-0
The Apache-2.0 text: ../../LICENSE-APACHE
The CC0-1.0 text: https://creativecommons.org/publicdomain/zero/1.0/legalcode

Patch 0008 is an experiment: it is used only on a CPU with SVE2. default.nix
lists the kernel parameters that switch every patched implementation back to
the generic code.

THE PATCHES ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND. They change
the encryption and checksum code of the file system that holds your data;
see the warranty notice in ../../README.md.
