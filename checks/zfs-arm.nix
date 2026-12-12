# The ARM SIMD patches of ZFS (third_party/zfs-arm64-simd) in a VM: the
# module offers the ARMv8 implementations of AES, GCM and BLAKE3 and selects
# them, and an encrypted pool that one implementation writes is read and
# scrubbed with the other one. The generic C code is the reference.
{
  self,
  pkgs,
}:
# The kernel module adds an overlay, so the node makes its own package set.
(import "${pkgs.path}/nixos/lib" { }).runTest {
  hostPkgs = pkgs;
  name = "sketch-zfs-arm";
  nodes.machine = {
    imports = [ self.nixosModules.kernel ];
    nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
    sketch.kernel = "upstream";
    boot.supportedFilesystems = [ "zfs" ];
    networking.hostId = "8425e349";
    virtualisation.emptyDiskImages = [ 2048 ];
    virtualisation.memorySize = 4096;
    virtualisation.cores = 4;
  };
  testScript = ''
    parameters = "/sys/module/zfs/parameters"
    fast = {"icp_aes_impl": "armv8-ce", "icp_gcm_impl": "armv8", "zfs_blake3_impl": "sse41"}

    def select(impl):
        for name in fast:
            machine.succeed(f"echo {impl[name]} > {parameters}/{name}")
            machine.succeed(f"grep -F '[{impl[name]}]' {parameters}/{name}")

    def write(name, megabytes):
        machine.succeed(
            f"dd if=/dev/urandom of=/tank/{name} bs=1M count={megabytes} && "
            f"sha256sum /tank/{name} > /root/{name}.sha256 && sync"
        )

    def reimport():
        machine.succeed("zpool export tank && zpool import tank && zfs load-key tank && zfs mount tank")

    def verify(*names):
        for name in names:
            machine.succeed(f"sha256sum --check /root/{name}.sha256")
        machine.succeed("zpool scrub -w tank")
        machine.succeed("zpool status -x tank | grep -F 'is healthy'")

    machine.wait_for_unit("multi-user.target")
    machine.succeed("modprobe zfs")

    with subtest("the module saves the registers itself and offers the ARM code"):
        print(machine.succeed("cat /proc/spl/kstat/zfs/simd"))
        machine.succeed("grep -E 'kfpu_allowed[[:space:]]+1$' /proc/spl/kstat/zfs/simd")
        for name, impl in fast.items():
            machine.succeed(f"grep -Fw {impl} {parameters}/{name}")
        machine.succeed(f"grep -Fw pmull {parameters}/icp_gcm_impl")
        # "fastest" is the default, and it is not the generic code.
        machine.succeed(f"grep -F '[fastest]' {parameters}/icp_aes_impl {parameters}/icp_gcm_impl")
        print(machine.succeed("cat /proc/spl/kstat/zfs/chksum_bench"))

    generic = dict.fromkeys(fast, "generic")
    machine.succeed("echo 'test passphrase 1946' > /root/key")
    machine.succeed(
        "zpool create -O encryption=aes-256-gcm -O keyformat=passphrase -O keylocation=file:///root/key "
        "-O checksum=blake3 -O compression=off -O mountpoint=/tank tank /dev/vdb"
    )

    with subtest("written with the ARM code, read with the generic code"):
        select(fast)
        write("fast", 256)
        select(generic)
        reimport()
        verify("fast")

    with subtest("written with the generic code, read with the ARM code"):
        write("generic", 256)
        select(fast)
        reimport()
        verify("fast", "generic")

    with subtest("GHASH with PMULL and one AES block at a time"):
        select({**fast, "icp_gcm_impl": "pmull"})
        reimport()
        write("pmull", 64)
        select(generic)
        reimport()
        verify("fast", "generic", "pmull")

    with subtest("BLAKE3 with SVE2, on a CPU that has it"):
        if machine.succeed(f"grep -Fwc sve2 {parameters}/zfs_blake3_impl || true").strip() != "0":
            select({**generic, "zfs_blake3_impl": "sve2"})
            reimport()
            write("sve2", 64)
            select(generic)
            reimport()
            verify("fast", "generic", "pmull", "sve2")

    machine.fail("dmesg | grep -E 'Oops|Call trace|BUG:|Unable to handle'")
  '';
}
