# Boot loader, firmware, locale, and nix-ld. The locale, the keymap and the
# boot loader settings are defaults that a host can set.
{ lib, ... }:
{
  # systemd-boot on UEFI. A 1G ESP and large kernels: keep 5 generations.
  boot.loader.systemd-boot = {
    enable = true;
    configurationLimit = lib.mkDefault 5;
  };
  boot.loader.efi.canTouchEfiVariables = lib.mkDefault true;
  boot.loader.efi.efiSysMountPoint = "/boot";

  hardware.enableRedistributableFirmware = true;

  i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";
  console.keyMap = lib.mkDefault "us";

  # Run unpatched dynamically linked binaries, for example the server that
  # VS Code Remote-SSH copies into ~/.vscode-server.
  programs.nix-ld.enable = true;
}
