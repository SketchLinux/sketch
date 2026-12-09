# Boot loader, firmware, locale, and nix-ld.
{ ... }:
{
  # systemd-boot on UEFI. A 1G ESP and large kernels: keep 5 generations.
  boot.loader.systemd-boot = {
    enable = true;
    configurationLimit = 5;
  };
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.efi.efiSysMountPoint = "/boot";

  hardware.enableRedistributableFirmware = true;

  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "us";

  # Run unpatched dynamically linked binaries, for example the server that
  # VS Code Remote-SSH copies into ~/.vscode-server.
  programs.nix-ld.enable = true;
}
