# sched_ext, fixed by the distribution: scx_lavd in its Gaming mode. The
# Sketch Control Panel can switch the scheduler and the mode at run time.
{ pkgs, lib, ... }:
let
  # The libbpf sources bundled with libbpf-sys have their own minimal
  # linux/types.h without __u128, which the arm64 signal context header of
  # glibc needs. Remove this when nixpkgs builds scx.rustscheds for aarch64.
  u128Header = pkgs.writeText "u128.h" ''
    typedef unsigned __int128 __u128;
  '';
  rustscheds = pkgs.scx.rustscheds.overrideAttrs (old: {
    env = old.env // {
      LIBBPF_SYS_EXTRA_CFLAGS = "-include ${u128Header}";
    };
  });
in
{
  services.scx-loader = {
    enable = true;
    schedsPackages = lib.mkIf pkgs.stdenv.hostPlatform.isAarch64 [ rustscheds ];
    config = {
      default_sched = "scx_lavd";
      default_mode = "Gaming";
    };
  };
}
