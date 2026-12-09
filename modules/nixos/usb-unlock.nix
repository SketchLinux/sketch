# Unlock rpool at boot from a USB key stick (sketch.storage.usbUnlock.enable),
# with a clean fallback to the normal console passphrase prompt when the stick is absent.
#
# Mechanism: zfs-import-rpool asks for the passphrase via systemd-ask-password
# (3 tries, see nixpkgs zfs module). This initrd service runs IN PARALLEL with
# the import — deliberately no ordering against it — waits briefly for a vfat
# filesystem labeled ZFSKEY, reads this host's passphrase from it, and answers the pending
# ask-password request over its agent socket (systemd-reply-password), exactly
# as if the passphrase had been typed. No stick / no file => the console
# prompt behaves as before; a stick with a WRONG passphrase burns 1 of the 3
# tries and the remaining 2 stay interactive.
#
# The stick carries the passphrase TPM-SEALED (systemd-creds, --with-key=tpm2):
# a credential file only decrypts on the TPM2 of the machine that sealed it, so
# a stolen or lost stick reveals nothing by itself. One stick serves several
# hosts: each host reads only the files that carry its own host name,
# /zfs-key-<hostName>.cred first, then the plain-text /zfs-passphrase-<hostName>
# (useful for a break-glass stick kept elsewhere).
# TPM caveat: a firmware update / secure-boot change can rotate the sealing
# PCRs — decryption then fails, boot falls back to the prompt, and the
# credential file needs re-encrypting (same command as below).
#
# Stick layout: ZFSKEY is a small vfat partition, found by label, so it can
# share the stick with other partitions (for example a Ventoy install made with
# reserved space at the end of the disk, ZFSKEY as partition 3).
#   mkfs.vfat -n ZFSKEY /dev/sdX3
# Then, on each host (the passphrase in /tmp/key, no trailing newline):
#   systemd-creds encrypt --with-key=tpm2 --name=zfs-key /tmp/key /tmp/zfs-key.cred
#   mount /dev/disk/by-label/ZFSKEY /mnt && cp /tmp/zfs-key.cred /mnt/zfs-key-$(hostname).cred
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.sketch.storage.usbUnlock.enable =
    lib.mkEnableOption "unlocking the root pool from a USB stick labelled ZFSKEY";

  config = lib.mkIf config.sketch.storage.usbUnlock.enable {
    sketch.plymouth.hint = lib.mkDefault "or insert the key stick";

    # USB mass storage (BOT and UAS) is autoloaded by udev; vfat and its
    # codepages must be force-loaded because nothing modprobes them for a manual
    # mount(2) in initrd.
    boot.initrd.availableKernelModules = [
      "usb_storage"
      "uas"
      "sd_mod"
    ];
    boot.initrd.kernelModules = [
      "vfat"
      "nls_cp437"
      "nls_iso8859-1"
      "nls_ascii" # kernel's FAT_DEFAULT_IOCHARSET — mount fails without it
    ];

    # TPM2 in stage 1: tpm-crb/tpm-tis kernel modules + tpm2-tss libraries
    # (systemd dlopens them by absolute store path, so systemd-creds works).
    boot.initrd.systemd.tpm2.enable = true;

    # mount/umount are already in the initrd's /bin (util-linux-minimal, wired
    # up by the systemd stage-1 module); the reply agent and creds tool are not.
    boot.initrd.systemd.extraBin = {
      systemd-reply-password = "${config.boot.initrd.systemd.package}/lib/systemd/systemd-reply-password";
      systemd-creds = "${config.boot.initrd.systemd.package}/bin/systemd-creds";
    };

    boot.initrd.systemd.services.zfs-usb-unlock =
      let
        host = config.networking.hostName;
      in
      {
        description = "Answer the rpool passphrase prompt from the ZFSKEY USB stick";
        wantedBy = [ "initrd.target" ];
        # Ordering only vs. udev (so the by-label symlink can appear) and shutdown;
        # NOT vs. zfs-import-rpool.service — that unit blocks on the prompt this
        # service answers, so any Before/After would deadlock or come too late.
        after = [ "systemd-udevd.service" ];
        before = [
          "initrd-switch-root.target"
          "shutdown.target"
        ];
        conflicts = [ "shutdown.target" ];
        unitConfig.DefaultDependencies = "no";
        serviceConfig.Type = "oneshot";
        script = ''
          dev=/dev/disk/by-label/ZFSKEY
          for _ in $(seq 100); do
            [ -e "$dev" ] && break
            sleep 0.1
          done
          if [ ! -e "$dev" ]; then
            echo "ZFSKEY stick not present; leaving the console prompt to it"
            exit 0
          fi

          mkdir -p /zfskey
          mount -t vfat -o ro "$dev" /zfskey || exit 0
          key=""
          if [ -e /zfskey/zfs-key-${host}.cred ]; then
            # Give the fTPM a moment to show up (tpm-crb loads via udev).
            for _ in $(seq 50); do
              [ -e /dev/tpmrm0 ] && break
              sleep 0.1
            done
            key=$(systemd-creds decrypt --name=zfs-key --tpm2-device=auto /zfskey/zfs-key-${host}.cred - 2>/dev/null) \
              || { key=""; echo "TPM decryption of zfs-key-${host}.cred failed"; }
          fi
          if [ -z "$key" ]; then
            key=$(cat /zfskey/zfs-passphrase-${host} 2>/dev/null) || key=""
          fi
          umount /zfskey
          if [ -z "$key" ]; then
            echo "ZFSKEY stick has no usable key for ${host}; leaving the console prompt"
            exit 0
          fi

          # Wait for the import unit's ask-password request (pool device discovery
          # can itself take up to 60s), then answer it over its agent socket.
          # Pure-shell parsing: the initrd has coreutils only — no grep/sed.
          for _ in $(seq 900); do
            for ask in /run/systemd/ask-password/ask.*; do
              [ -e "$ask" ] || continue
              socket="" match=""
              while IFS= read -r line; do
                case "$line" in
                  "Message=Enter key for rpool"*) match=1 ;;
                  Socket=*) socket=''${line#Socket=} ;;
                esac
              done < "$ask"
              [ -n "$match" ] && [ -n "$socket" ] || continue
              printf '%s' "$key" | systemd-reply-password 1 "$socket" || true
              echo "answered the rpool key prompt from the USB stick"
              exit 0
            done
            sleep 0.1
          done
          echo "no rpool key prompt appeared within 90s; giving up"
        '';
      };
  };
}
