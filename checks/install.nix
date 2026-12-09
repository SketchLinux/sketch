# The whole install, as a user does it: the installer image (with the test
# driver's instrumentation added) boots under UEFI with two blank NVMe disks,
# the real installer engine installs a mirror on them through the root
# helper (sketch-install-auto, which fills the same sheets as the screens
# and runs the same steps), and the disks then boot on their own: the
# passphrase screen asks for the pool, and the login screen comes up.
#
# The build sandbox has no network, so `nix build` of this check tests the
# install from the stick alone. To test it as a user with a network does,
# run the driver outside the sandbox:
#
#   nix build .#checks.x86_64-linux.vm-install.driver
#   ./result/bin/nixos-test-driver
{
  self,
  pkgs,
}:
let
  inherit (pkgs) lib;
  qemu-common = import "${pkgs.path}/nixos/lib/qemu-common.nix" { inherit (pkgs) lib stdenv; };
  qemu = qemu-common.qemuBinary pkgs.qemu_test;

  image = self.nixosConfigurations."installer-${pkgs.stdenv.hostPlatform.system}".extendModules {
    modules = [ "${pkgs.path}/nixos/modules/testing/test-instrumentation.nix" ];
  };
  iso =
    let
      dir = image.config.system.build.isoImage;
    in
    "${dir}/iso/${image.config.image.fileName}";
  installer = image.config.sketch.installer.package;

  answers = builtins.toJSON {
    host = "sketchvm";
    full_name = "Test Operator";
    user = "tester";
    password = "test password 1946";
    passphrase = "test passphrase 1946";
    disks = [
      "/dev/disk/by-id/nvme-QEMU_NVMe_Ctrl_SKETCH0001"
      "/dev/disk/by-id/nvme-QEMU_NVMe_Ctrl_SKETCH0002"
    ];
  };

  # Two NVMe disks with serial numbers, so that they have /dev/disk/by-id
  # names, and UEFI with variables of its own.
  flags =
    dir:
    lib.concatStringsSep " " [
      "-m 8192 -smp 4"
      "-drive if=pflash,format=raw,unit=0,readonly=on,file=${pkgs.OVMF.firmware}"
      "-drive if=pflash,format=raw,unit=1,file=${dir}/vars.fd"
      "-drive file=${dir}/d0.qcow2,if=none,id=d0 -device nvme,drive=d0,serial=SKETCH0001"
      "-drive file=${dir}/d1.qcow2,if=none,id=d1 -device nvme,drive=d1,serial=SKETCH0002"
      "-netdev user,id=net0 -device virtio-net-pci,netdev=net0"
      "-vga none -device virtio-vga"
    ];
in
pkgs.testers.runNixOSTest {
  name = "sketch-install";
  nodes = { };
  enableOCR = true;
  globalTimeout = 7200;
  testScript = ''
    import base64
    import subprocess
    import tempfile

    work = tempfile.mkdtemp(prefix="sketch-install-")
    for d in ("d0", "d1"):
        subprocess.run(["${pkgs.qemu_test}/bin/qemu-img", "create", "-q", "-f", "qcow2", f"{work}/{d}.qcow2", "40G"], check=True)
    subprocess.run(["install", "-m", "644", "${pkgs.OVMF.variables}", f"{work}/vars.fd"], check=True)

    flags = "${flags "WORK"}".replace("WORK", work)

    with subtest("the installer image boots and installs on the two disks"):
        live = create_machine(f"${qemu} {flags} -cdrom ${iso}", name="live")
        live.start()
        live.wait_for_unit("cage-tty1.service")
        live.wait_until_succeeds("test -e /dev/disk/by-id/nvme-QEMU_NVMe_Ctrl_SKETCH0002")
        # A VM booted from the image does not share the host's store.
        answers = base64.b64encode(${builtins.toJSON answers}.encode()).decode()
        live.succeed(f"echo {answers} | base64 -d > /tmp/answers.json")
        live.succeed(
            "runuser -u installer -- ${installer}/bin/sketch-install-auto /tmp/answers.json /tmp/install.log >&2",
            timeout=5400,
        )
        live.shutdown()

    with subtest("the installed disks boot: passphrase, then login"):
        disks = create_machine(f"${qemu} {flags}", name="installed")
        disks.start(allow_reboot=True)
        disks.wait_for_text("(?i)passphrase", timeout=600)
        disks.screenshot("passphrase")
        disks.send_chars("test passphrase 1946\n")
        disks.sleep(90)
        disks.screenshot("after-passphrase")
        # A text console, to see what the graphical login did.
        disks.send_key("ctrl-alt-f2")
        disks.wait_for_text("(?i)login", timeout=300)
        disks.send_chars("tester\n")
        disks.sleep(3)
        disks.send_chars("test password 1946\n")
        disks.sleep(10)
        disks.send_chars("clear; systemctl --failed --no-pager; journalctl -b -p err --no-pager | tail -n 25\n")
        disks.sleep(10)
        disks.screenshot("errors")
        disks.send_chars("clear; journalctl -b -u greetd --no-pager | tail -n 40\n")
        disks.sleep(10)
        disks.screenshot("greetd")
  '';
}
