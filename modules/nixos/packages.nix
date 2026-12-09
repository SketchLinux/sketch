# Command-line tools for every account. A host adds its own with
# sketch.packages (or environment.systemPackages); a user adds packages with
# sketch.users.<name>.packages.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.sketch.packages = lib.mkOption {
    type = lib.types.listOf lib.types.package;
    default = [ ];
    example = lib.literalExpression "with pkgs; [ texliveFull gh ]";
    description = "Packages for every account, in addition to the ones of Sketch.";
  };

  config.environment.systemPackages =
    (with pkgs; [
      git
      vim
      wget
      curl
      distrobox
      bubblewrap
      gnupg
      waypipe # Wayland applications over SSH
      tmux
      zellij
      fastfetch
      btop
      htop
      ripgrep
    ])
    ++ config.sketch.packages;
}
