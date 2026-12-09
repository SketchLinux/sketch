# Desktop: niri with DankMaterialShell, the DankGreeter login screen, fcitx5
# for Chinese input, portals, PipeWire, Bluetooth, power profiles, and
# rootless podman.
#
# When the login screen cannot run (no 3D graphics, or niri or the greeter
# fails), a text login takes tty1, so that the screen never stays black.
{ inputs }:
{
  config,
  pkgs,
  lib,
  ...
}:
let
  # niri draws with OpenGL ES through GBM. A GPU without a 3D driver (such as
  # virtio-vga without 3D acceleration) still has a render node, but GBM then
  # gives only a software renderer or none, and niri shows nothing.
  checkGraphics = pkgs.writeShellScript "sketch-graphics-check" ''
    renderer=$(${pkgs.mesa-demos}/bin/eglinfo -B -p gbm 2>/dev/null | ${pkgs.gnugrep}/bin/grep -m1 '^OpenGL ES profile renderer:')
    echo "''${renderer:-No OpenGL ES renderer through GBM}"
    case $renderer in
      "" | *llvmpipe* | *softpipe*) exit 1 ;;
    esac
  '';

  # A login on the text console starts the login shell of the user.
  loginShell = pkgs.writeShellScript "sketch-login-shell" ''
    shell=$(${pkgs.getent}/bin/getent passwd "$(${pkgs.coreutils}/bin/id -un)" | ${pkgs.coreutils}/bin/cut -d: -f7)
    exec -a "-''${shell##*/}" "$shell"
  '';

  textGreeter = pkgs.writeShellScript "sketch-text-greeter" ''
    if ${config.systemd.package}/bin/systemctl is-failed --quiet sketch-graphics-check.service; then
      greeting="No 3D graphics found: the Sketch desktop needs a GPU. In a virtual machine, turn on 3D acceleration (virtio-vga-gl). You can log in here on the text console."
    else
      greeting="The graphical login screen did not start. You can log in here on the text console. To see why, run: journalctl -b -u greetd"
    fi
    exec ${lib.getExe pkgs.tuigreet} --time --asterisks --greeting "$greeting" --cmd ${loginShell}
  '';

  # The greetd settings of the login screen, with the text greeter and without
  # automatic login, which would start the desktop.
  textGreetdConfig = (pkgs.formats.toml { }).generate "greetd-text.toml" (
    lib.recursiveUpdate (removeAttrs config.services.greetd.settings [ "initial_session" ]) {
      default_session = {
        command = "${textGreeter}";
        user = "greeter";
      };
    }
  );
in
{
  nixpkgs.overlays = [
    inputs.niri.overlays.niri
    inputs.vicinae.overlays.default
  ];

  # CJK input method (fcitx5 with Chinese and Rime), Wayland frontend.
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

  # The login screen starts only when the graphics check passes. When the
  # check fails, or greetd fails because the greeter exits without a login
  # (niri did not start, or the greeter stopped), the text login starts on
  # the same VT.
  systemd.services.sketch-graphics-check = {
    description = "Check for the 3D graphics that the login screen needs";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # Wait until udev has handled the devices found at boot, so that a slow
      # GPU driver is not taken for a missing GPU.
      ExecStartPre = "${config.systemd.package}/bin/udevadm settle --timeout=10";
      ExecStart = checkGraphics;
    };
  };

  systemd.services.greetd = {
    requires = [ "sketch-graphics-check.service" ];
    after = [ "sketch-graphics-check.service" ];
    onFailure = [ "sketch-text-login.service" ];
  };

  systemd.services.sketch-text-login = {
    description = "Text login on tty1, used when the login screen cannot run";
    conflicts = [
      "greetd.service"
      "getty@tty1.service"
    ];
    after = [
      "getty@tty1.service"
      "systemd-user-sessions.service"
    ];
    serviceConfig = {
      ExecStart = "${lib.getExe config.services.greetd.package} --config ${textGreetdConfig}";
      Restart = "always";
      Type = "idle";
      # As the greetd service of NixOS for a text greeter.
      IgnoreSIGPIPE = false;
      SendSIGHUP = true;
      TimeoutStopSec = "30s";
      KeyringMode = "shared";
      StandardInput = "tty";
      StandardOutput = "tty";
      StandardError = "journal";
      TTYPath = "/dev/tty1";
      TTYReset = true;
      TTYVHangup = true;
      TTYVTDisallocate = true;
    };
    # Do not stop a running session on a switch.
    restartIfChanged = false;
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
