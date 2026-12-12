{
  description = "Sketch Linux: an opinionated NixOS on ZFS with an ephemeral root, niri, and the Sketch Control Panel";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Module-only flake: it has no nixpkgs input.
    impermanence.url = "github:nix-community/impermanence";

    # CachyOS kernels and the ZFS that matches them. Its nixpkgs is not
    # overridden, so that the kernels come from its binary cache.
    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";

    # niri. Its nixpkgs is not overridden, so that niri comes from niri.cachix.org.
    # The epireyn fork is maintained; the sodiboo flake is not.
    niri.url = "github:epireyn/niri-flake";

    dms = {
      url = "github:AvengeMedia/DankMaterialShell/stable";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The overlay builds against this nixpkgs, so that the launcher loads the
    # graphics driver of the system.
    vicinae.url = "github:vicinaehq/vicinae";

    # GitOps: the machine pulls its configuration repository and switches to it.
    comin = {
      url = "github:nlewo/comin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sketch-control-panel = {
      url = "github:SketchLinux/sketch-control-panel";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sketch-eye-saver = {
      url = "github:SketchLinux/sketch-eye-saver";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # Modules for single machine models, imported by the platform rules of
    # hardware/platforms.toml.
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The boot screen (Plymouth theme).
    sketch-plymouth = {
      url = "github:SketchLinux/sketch-plymouth";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The installer program of the live image. Its package.nix is built with
    # the nixpkgs of Sketch; without it the image shows a message instead.
    sketch-installer = {
      url = "github:SketchLinux/sketch-installer/main";
      flake = false;
    };
  };

  outputs =
    inputs@{ self, nixpkgs, ... }:
    let
      lib = import ./lib { inherit inputs; };
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      inherit lib;

      # Everything that makes a Sketch system. lib.mkSystem imports it.
      nixosModules.default = import ./modules/nixos { inherit inputs; };

      # The kernel set alone (sketch.kernel), for images such as an installer
      # that must boot the same kernel as the installed system.
      nixosModules.kernel = import ./modules/nixos/kernel.nix { inherit inputs; };

      # The live installer image (modules/installer).
      nixosModules.installer = import ./modules/installer { inherit inputs; };

      nixosConfigurations = nixpkgs.lib.genAttrs' systems (
        system:
        nixpkgs.lib.nameValuePair "installer-${system}" (
          nixpkgs.lib.nixosSystem {
            modules = [
              self.nixosModules.installer
              { nixpkgs.hostPlatform = system; }
            ];
          }
        )
      );

      packages = forAllSystems (system: {
        installer-image = self.nixosConfigurations."installer-${system}".config.system.build.isoImage;
      });

      # The install test of the image (checks/install.nix). It needs a
      # network, so it is a program and not a check.
      apps.x86_64-linux.vm-install =
        let
          test = import ./checks/install.nix {
            inherit self;
            pkgs = nixpkgs.legacyPackages.x86_64-linux;
          };
        in
        {
          type = "app";
          program = "${test.driver}/bin/nixos-test-driver";
          meta.description = "Install Sketch from the installer image in a VM, then boot the installed disks";
        };

      templates.default = {
        path = ./templates/default;
        description = "A Sketch Linux host";
        welcomeText = ''
          Edit hosts/example/default.nix: the host name, the host id, the disks
          and the users. Then put the output of
            nixos-generate-config --no-filesystems --show-hardware-config
          into hosts/example/hardware.nix.
        '';
      };

      checks = forAllSystems (
        system:
        import ./checks {
          inherit self system;
          pkgs = nixpkgs.legacyPackages.${system};
        }
      );

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-rfc-style);
    };
}
