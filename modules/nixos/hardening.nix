# Hardening and resource management: nftables firewall (default deny
# inbound), ananicy-cpp with the CachyOS rules, systemd-oomd with zram,
# AppArmor, and the pkexec wrapper.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.sketch.u2f.enable = lib.mkEnableOption ''
    U2F security keys for login and sudo (pam_u2f; keys in
    ~/.config/Yubico/u2f_keys). A key or the password is enough'';

  config = {
    networking.nftables.enable = true;
    networking.firewall.enable = true;

    services.ananicy = {
      enable = true;
      package = pkgs.ananicy-cpp;
      rulesProvider = pkgs.ananicy-rules-cachyos;
    };

    # Stop runaway processes before the kernel OOM killer does; zram gives
    # oomd swap pressure to act on.
    systemd.oomd = {
      enable = true;
      enableRootSlice = true;
      enableSystemSlice = true;
      enableUserSlices = true;
    };
    zramSwap = {
      enable = true;
      memoryPercent = 50;
    };

    security.apparmor = {
      enable = true;
      enableCache = true;
    };
    environment.systemPackages = [ pkgs.apparmor-utils ];

    security.pam.u2f.enable = lib.mkIf config.sketch.u2f.enable true;
    security.pam.services = lib.mkIf config.sketch.u2f.enable {
      login.u2fAuth = true;
      sudo.u2fAuth = true;
    };

    # The setuid pkexec wrapper, for running a command as root yourself. The
    # polkit agent of DMS handles the prompts of applications.
    security.polkit.enablePkexecWrapper = true;
  };
}
