# Desktop: niri with DankMaterialShell, the DankGreeter login screen, fcitx5
# for Chinese input, portals, PipeWire, Bluetooth, power profiles, and
# rootless podman.
{ inputs }:
{ pkgs, lib, ... }:
{
  nixpkgs.overlays = [
    inputs.niri.overlays.niri
    inputs.vicinae.overlays.default
  ];

  # CJK input method (fcitx5 with Chinese and Rime), Wayland frontend. It
  # starts from its XDG autostart entry.
  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5 = {
      waylandFrontend = true;
      addons = with pkgs; [
        qt6Packages.fcitx5-chinese-addons
        fcitx5-gtk
        qt6Packages.fcitx5-configtool
        fcitx5-rime
      ];
    };
  };

  # niri at the system level, so that the greeter can start it.
  programs.niri.enable = true;
  programs.niri.package = pkgs.niri-unstable;

  services.displayManager.dux-greeter = {
    enable = true;
    compositor.name = "niri";

    # The default niri config of the greeter has a `debug {
    # keep-max-bpc-unchanged }` node that niri-unstable rejects, and greetd
    # then fails in a loop. With a config of our own the greeter leaves the
    # node out. This is the upstream default without that block.
    compositor.customConfig = ''
      hotkey-overlay {
          skip-at-startup
      }

      environment {
          DMS_RUN_GREETER "1"
      }

      gestures {
         hot-corners {
           off
         }
      }

      layout {
        background-color "#000000"
      }
    '';
  };

  # DMS has its own polkit agent.
  systemd.user.services.niri-flake-polkit.enable = false;

  # niri-flake turns on gnome-keyring. Sketch starts a Secret Service per user
  # instead (users.nix), so that a user can choose another one, such as
  # KeePassXC.
  services.gnome.gnome-keyring.enable = lib.mkForce false;

  hardware.graphics.enable = true;
  xdg.portal = {
    enable = true;
    # gtk: file chooser, settings, app chooser. gnome: screen cast and
    # screenshot through PipeWire, which screen capture under niri needs.
    extraPortals = [
      pkgs.xdg-desktop-portal-gtk
      pkgs.xdg-desktop-portal-gnome
    ];
    config.common = {
      default = [ "gtk" ];
      "org.freedesktop.impl.portal.ScreenCast" = [ "gnome" ];
      "org.freedesktop.impl.portal.Screenshot" = [ "gnome" ];
    };
  };

  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = pkgs.stdenv.hostPlatform.isx86_64;
    pulse.enable = true;
  };

  hardware.bluetooth.enable = true;

  # Power profiles and power state over D-Bus, for the Power sheet of the
  # control panel and for DMS, also on machines without a battery. Do not
  # also turn on tuned or TLP.
  services.power-profiles-daemon.enable = lib.mkDefault true;
  services.upower.enable = lib.mkDefault true;

  # Rootless podman, the backend of distrobox. Images go under ~/.local/share.
  virtualisation.podman.enable = true;
}
