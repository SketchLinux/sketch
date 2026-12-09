# Boot loader, firmware and its updates, locale, keyboard layout, and
# nix-ld. The locale and the boot loader settings are defaults that a host
# can set.
{ config, lib, ... }:
let
  keyboard = config.sketch.keyboard;
in
{
  options.sketch.keyboard = {
    layout = lib.mkOption {
      type = lib.types.str;
      default = "us";
      example = "de";
      description = ''
        The XKB keyboard layout, for the text console, the login screen and
        the niri session of every user.
      '';
    };
    variant = lib.mkOption {
      type = lib.types.str;
      default = "";
      example = "nodeadkeys";
      description = ''The XKB variant of the layout; "" for none.'';
    };
  };

  config = {
    # systemd-boot on UEFI. A 1G ESP and large kernels: keep 5 generations.
    boot.loader.systemd-boot = {
      enable = true;
      configurationLimit = lib.mkDefault 5;
    };
    boot.loader.efi.canTouchEfiVariables = lib.mkDefault true;
    boot.loader.efi.efiSysMountPoint = "/boot";

    hardware.enableRedistributableFirmware = true;
    # Firmware updates from LVFS (fwupdmgr).
    services.fwupd.enable = lib.mkDefault true;

    i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";

    # The login screen reads the layout from systemd-localed, which reads it
    # from services.xserver.xkb.
    services.xserver.xkb = {
      inherit (keyboard) layout variant;
    };
    # The console has a keymap of its own for "us"; for other layouts it is
    # made from the XKB layout.
    console.keyMap = lib.mkDefault "us";
    console.useXkbConfig = keyboard.layout != "us" || keyboard.variant != "";

    # Run unpatched dynamically linked binaries, for example the server that
    # VS Code Remote-SSH copies into ~/.vscode-server.
    programs.nix-ld.enable = true;
  };
}
