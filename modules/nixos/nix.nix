# Nix: flakes, the public binary caches that the fixed parts of Sketch come
# from, weekly garbage collection.
#
# A host adds caches of its own with nix.settings.substituters and
# trusted-public-keys; these lists merge.
{ inputs }:
{ config, lib, ... }:
{
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
      "ca-derivations"
    ];
    trusted-users = [
      "root"
    ]
    ++ lib.attrNames (lib.filterAttrs (_: u: u.role == "admin") config.sketch.users);

    substituters = [
      "https://cache.nixos.org"
      "https://cache.lantian.pub/lantian" # CachyOS kernel and its ZFS
      "https://niri.cachix.org"
      "https://vicinae.cachix.org"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ="
      "niri.cachix.org-1:Wv0OmO7PsuocRKzfDoJ3mulSl7Z6oezYhGhR+3W2964="
      "vicinae.cachix.org-1:1kDrfienkGHPYbkpNj1mWTr7Fm1+zcenzgTizIcI3oc="
    ];
    connect-timeout = 5;
  };

  # Unfree packages are allowed; home-manager uses the same pkgs.
  nixpkgs.config.allowUnfree = true;

  # The configuration in /persist/etc/nixos belongs to a user, but
  # nixos-rebuild evaluates it as root, and git refuses a repository with
  # another owner unless it is marked safe. Root's ~/.gitconfig does not
  # survive a reboot, so this goes into /etc/gitconfig.
  environment.etc."gitconfig".text = ''
    [safe]
    	directory = /persist/etc/nixos
    	directory = /etc/nixos
  '';

  # `nix shell nixpkgs#...` uses the nixpkgs of the system.
  nix.registry.nixpkgs.flake = inputs.nixpkgs;
  nix.nixPath = [ "nixpkgs=${inputs.nixpkgs}" ];

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  nix.optimise.automatic = true;
}
