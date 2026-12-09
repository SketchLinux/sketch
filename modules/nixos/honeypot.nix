# Cowrie SSH honeypot on port 22 (sketch.honeypot.enable, on by default).
# Scanners get a fake shell; Cowrie logs the session, the passwords tried and
# the files fetched, in /persist/cowrie/var. The real sshd is on
# sketch.ssh.port.
#
# Cowrie is not in nixpkgs; it runs from its upstream image under podman,
# pinned by digest. The image store persists (storage.nix), so it is pulled
# once.
#
# What attackers leave (logs, tty recordings, downloads) goes to its own
# dataset, rpool/safe/cowrie at /persist/cowrie: an 8G quota keeps it from
# filling the pool, and zrepl does not snapshot it. disko creates it at
# installation; on a machine installed before, create it once (the mount is
# nofail, so until then Cowrie writes to the plain directory):
#   sudo systemctl stop podman-cowrie
#   sudo mv /persist/cowrie /persist/cowrie.old
#   sudo zfs create -o mountpoint=legacy -o quota=8G -o dedup=off rpool/safe/cowrie
#   sudo mkdir /persist/cowrie && sudo mount -t zfs rpool/safe/cowrie /persist/cowrie
#   sudo cp -a /persist/cowrie.old/. /persist/cowrie/ && sudo rm -rf /persist/cowrie.old
#   sudo systemctl start podman-cowrie
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.sketch.honeypot.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Run the Cowrie SSH honeypot on port 22.";
  };

  config = lib.mkIf config.sketch.honeypot.enable {
    disko.devices.zpool.rpool.datasets."safe/cowrie" = {
      type = "zfs_fs";
      mountpoint = "/persist/cowrie";
      mountOptions = [ "nofail" ];
      options = {
        mountpoint = "legacy";
        quota = "8G";
        dedup = "off";
      };
    };

    virtualisation.oci-containers = {
      backend = "podman";
      containers.cowrie = {
        # cowrie/cowrie 3.0.12, multi-arch index digest. Change tag and digest
        # together: podman manifest inspect docker.io/cowrie/cowrie:<tag>
        image = "docker.io/cowrie/cowrie@sha256:3e4ce75576e4dffc3397ae3ad8dbb00afa00fe826b1531fea50d4fd9728326e1";
        ports = [ "22:2222" ];
        volumes = [ "/persist/cowrie/var:/cowrie/cowrie-git/var" ];
        # Cowrie runs on the defaults of the image. To change them, add
        # "/persist/cowrie/etc:/cowrie/cowrie-git/etc" and put a cowrie.cfg
        # owned by uid 999 in that directory.
      };
    };

    # The empty bind mount hides the var/ tree of the image, and Cowrie does
    # not make the directories it writes to; uid 999 is the image's.
    systemd.tmpfiles.rules = [
      "d /persist/cowrie                          0755 root root - -"
      "d /persist/cowrie/var                      0750 999  999  - -"
      "d /persist/cowrie/var/lib/cowrie           0750 999  999  - -"
      "d /persist/cowrie/var/lib/cowrie/tty       0750 999  999  - -"
      "d /persist/cowrie/var/lib/cowrie/downloads 0750 999  999  - -"
      "d /persist/cowrie/var/log/cowrie           0750 999  999  - -"
      "d /persist/cowrie/var/run                  0750 999  999  - -"
    ];

    # The dataset mount is nofail, so local-fs.target does not wait for it:
    # start after it, and make Cowrie's directories on whatever is mounted
    # there (the image's uid 999 owns them).
    systemd.services.podman-cowrie = {
      wants = [ "persist-cowrie.mount" ];
      after = [ "persist-cowrie.mount" ];
      preStart = lib.mkBefore ''
        for dir in var var/lib/cowrie var/lib/cowrie/tty var/lib/cowrie/downloads var/log/cowrie var/run; do
          ${pkgs.coreutils}/bin/install -d -o 999 -g 999 -m 0750 /persist/cowrie/$dir
        done
      '';
    };

    networking.firewall.allowedTCPPorts = [ 22 ];
  };
}
