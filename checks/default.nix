# Checks: example machines for the layouts, roles and options evaluate to a
# system, mkHosts imports the panel.nix of a host, wrong settings fail with
# the Sketch assertion, the installer image evaluates, and (x86_64) a VM
# installs a two-disk mirror with disko, boots it, and checks the rollback of
# the root.
{
  self,
  system,
  pkgs,
}:
let
  inherit (pkgs) lib;

  host =
    storage: extra:
    self.lib.mkSystem {
      modules = [
        (
          { sketch, ... }:
          {
            nixpkgs.hostPlatform = system;
            networking.hostName = "check";
            networking.hostId = "8425e349";
            sketch.storage.vdevs = storage sketch.lib.zfs;
            sketch.users = {
              alice = sketch.lib.admin { keys = [ "ssh-mldsa44-ed25519 AAAA" ]; };
              bob = sketch.lib.guest { };
            };
            system.stateVersion = "26.11";
          }
        )
        extra
      ];
    };

  disk = n: "/dev/disk/by-id/nvme-check-${toString n}";

  layouts = {
    single = zfs: zfs.single (disk 0);
    stripe =
      zfs:
      zfs.stripe [
        (disk 0)
        (disk 1)
      ];
    mirror =
      zfs:
      zfs.mirror [
        (disk 0)
        (disk 1)
      ];
    raidz2 =
      zfs:
      zfs.raidz 2 (
        map disk [
          0
          1
          2
          3
        ]
      );
    raid10 =
      zfs:
      zfs.pool [
        (zfs.vdev.mirror [
          (disk 0)
          (disk 1)
        ])
        (zfs.vdev.mirror [
          (disk 2)
          (disk 3)
        ])
      ];
    named =
      zfs:
      zfs.mirror {
        nvme0 = disk 0;
        nvme1 = disk 1;
      };
  };

  # The derivation of a package, without building it.
  evaluates =
    name: package:
    pkgs.runCommand "sketch-eval-${name}" { } ''
      echo ${builtins.unsafeDiscardStringContext package.drvPath} > $out
    '';

  toplevel = storage: extra: (host storage extra).config.system.build.toplevel;

  # A failed assertion stops the evaluation.
  rejects =
    name: storage: extra:
    let
      result = builtins.tryEval (builtins.deepSeq (toplevel storage extra).drvPath true);
    in
    assert lib.assertMsg (!result.success) "${name} was accepted";
    pkgs.runCommand "sketch-reject-${name}" { } "touch $out";

  # A single-disk machine with the options of `extra`; `test` gets its
  # configuration and must hold.
  option =
    name: extra: test:
    let
      inherit (host layouts.single extra) config;
    in
    assert lib.assertMsg (test config) "the option check ${name} failed";
    evaluates name config.system.build.toplevel;

  # A single-disk machine with the hardware report checks/reports/<name>.json,
  # for the system of the report.
  hardware =
    name: extra: test:
    let
      report = ./reports/${name}.json;
    in
    {
      inherit (builtins.fromJSON (builtins.readFile report)) system;
      check = option "hardware-${name}" {
        imports = [
          { hardware.facter.reportPath = report; }
          extra
        ];
      } test;
    };

  # The rules chosen for the devices of a kind (graphics, accelerators), sorted.
  chosen =
    config: kind: lib.sort lib.lessThan (map (e: e.rule) config.sketch.drivers.selected.${kind});
  platforms = config: lib.sort lib.lessThan config.sketch.drivers.selected.platforms;

  # Hardware rules from nixos-facter reports. Each runs on the system of its
  # report.
  hardwareChecks = {
    eval-hardware-desktop-free = hardware "desktop-nvidia-amd" { } (
      config:
      chosen config "graphics" == [
        "amdgpu"
        "nouveau"
      ]
      && lib.elem [ "nvidia-open" ] (map (e: e.nonfreeAvailable) config.sketch.drivers.selected.graphics)
      && platforms config == [ ]
      && !lib.elem "nvidia" config.services.xserver.videoDrivers
      && !config.services.hardware.bolt.enable
    );
    eval-hardware-desktop-nonfree = hardware "desktop-nvidia-amd" { sketch.drivers.nonfree = true; } (
      config:
      chosen config "graphics" == [
        "amdgpu"
        "nvidia-open"
      ]
      && config.hardware.nvidia.open
      && !config.hardware.nvidia.prime.offload.enable
    );
    eval-hardware-intel-laptop = hardware "laptop-intel-npu" { sketch.drivers.nonfree = true; } (
      config:
      chosen config "graphics" == [
        "intel-media-driver"
        "nvidia-open"
      ]
      && chosen config "accelerators" == [ "intel-npu" ]
      && config.hardware.cpu.intel.npu.enable
      && config.hardware.cpu.intel.updateMicrocode
      && config.hardware.nvidia.prime.offload.enable
      && config.hardware.nvidia.prime.intelBusId == "PCI:0@0:2:0"
      && config.hardware.nvidia.prime.nvidiaBusId == "PCI:1@0:0:0"
    );
    eval-hardware-snapdragon = hardware "snapdragon" { } (
      config:
      chosen config "graphics" == [ "freedreno" ]
      && chosen config "accelerators" == [ "qcom-fastrpc" ]
      && (lib.head config.sketch.drivers.selected.accelerators).nonfreeAvailable == [ "qcom-ai-runtime" ]
      && lib.elem "msm" config.boot.initrd.kernelModules
    );
    eval-hardware-rog-flow = hardware "rog-flow-strix-halo" { } (
      config:
      platforms config == [
        "asus-rog"
        "strix-halo-display"
        "tablet"
      ]
      && chosen config "graphics" == [ "amdgpu-apu" ]
      && chosen config "accelerators" == [ "amd-xdna" ]
      && lib.elem "amdgpu.dcdebugmask=0x600" config.boot.kernelParams
      && config.services.asusd.enable
      && config.hardware.cpu.amd.updateMicrocode
      && config.hardware.sensor.iio.enable
    );
    # A report of a virtual machine: devices that are not PCI devices
    # (monitor, keyboard, network interface) carry hwinfo's own classes,
    # from 0x100 on, which are not PCI classes.
    eval-hardware-qemu-vm = hardware "qemu-vm" { } (
      config:
      platforms config == [ ]
      && chosen config "graphics" == [ ]
      # NetworkManager configures the interfaces; the report adds no dhcpcd.
      && config.networking.interfaces == { }
      && !(config.systemd.services ? dhcpcd)
    );
    eval-hardware-usb4 = hardware "laptop-usb4" { } (
      config:
      platforms config == [ "usb4" ]
      && config.services.hardware.bolt.enable
      && chosen config "graphics" == [ "intel-media-driver" ]
    );
    # A rule sets only defaults: the NVIDIA package of the host stays.
    eval-hardware-host-nvidia-package =
      hardware "desktop-nvidia-amd"
        (
          { config, ... }:
          {
            sketch.drivers.nonfree = true;
            hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
          }
        )
        (
          config:
          chosen config "graphics" == [
            "amdgpu"
            "nvidia-open"
          ]
          &&
            config.hardware.nvidia.package.version
            == config.boot.kernelPackages.nvidiaPackages.legacy_580.version
          &&
            config.hardware.nvidia.package.version
            != config.boot.kernelPackages.nvidiaPackages.production.version
        );
    # The GB10 rule applies without sketch.drivers.nonfree and leaves the
    # NVIDIA package to the platform module (here: the default of nixpkgs).
    eval-hardware-gb10 =
      let
        report = ./reports/gb10.json;
        machine = host layouts.single { hardware.facter.reportPath = report; };
        inherit (machine) config options;
      in
      assert lib.assertMsg (
        chosen config "graphics" == [ "nvidia-gb10" ]
        && lib.elem "nvidia" config.services.xserver.videoDrivers
        && options.hardware.nvidia.package.highestPrio == (lib.mkOptionDefault null).priority
      ) "the option check hardware-gb10 failed";
      {
        inherit (builtins.fromJSON (builtins.readFile report)) system;
        check = evaluates "hardware-gb10" config.system.build.toplevel;
      };
    # mkHosts reads the facter.json of the host and imports the nixos-hardware
    # module of its platform rule.
    eval-hardware-framework-13 =
      let
        report = ./hardware-hosts/framework-13/facter.json;
        inherit (self.lib.mkHosts ./hardware-hosts { modules = [ { nixpkgs.hostPlatform = system; } ]; })
          framework-13
          ;
        inherit (framework-13) config;
      in
      assert lib.assertMsg (
        platforms config == [ "framework-13-ai-300" ]
        && chosen config "accelerators" == [ "amd-xdna" ]
        && framework-13.options.hardware ? framework
      ) "the option check hardware-framework-13 failed";
      {
        inherit (builtins.fromJSON (builtins.readFile report)) system;
        check = evaluates "hardware-framework-13" config.system.build.toplevel;
      };
  };

  # The kiosk of the installer image in a VM: cage runs in an active local
  # logind session of the user installer on seat0, and sudo lets that user
  # run the helper and nothing else.
  kiosk = pkgs.testers.runNixOSTest {
    name = "sketch-installer-kiosk";
    nodes.machine =
      { pkgs, ... }:
      {
        imports = [
          (import ../modules/installer/kiosk.nix {
            inputs = self.inputs // {
              inherit self;
            };
          })
        ];
        sketch.installer.helper = pkgs.writeShellScript "sketch-installer-helper" "id -u";
        virtualisation.memorySize = 1024;
      };
    testScript =
      { nodes, ... }:
      ''
        import json

        machine.wait_for_unit("cage-tty1.service")
        machine.wait_until_succeeds("loginctl list-sessions --no-legend | grep -w installer")

        # The user manager of installer has a session of its own (class
        # "manager"); the kiosk is the session on tty1.
        sessions = [
            s
            for s in json.loads(machine.succeed("loginctl list-sessions --json=short"))
            if s["user"] == "installer" and s.get("tty") == "tty1"
        ]
        assert len(sessions) == 1, f"expected one kiosk session, found {sessions}"
        session = sessions[0]["session"]
        for key, value in [("Active", "yes"), ("Remote", "no"), ("Seat", "seat0")]:
            found = machine.succeed(f"loginctl show-session {session} -p {key} --value").strip()
            assert found == value, f"{key}={found}, expected {value}"
        machine.succeed(
            "test \"$(runuser -u installer -- sudo -n ${nodes.machine.sketch.installer.helper})\" = 0"
        )
        machine.fail("runuser -u installer -- sudo -n true")
      '';
  };

  # Install a RAID 10 (two mirrors) on four virtual disks, boot, and reboot
  # once. The pool key stays in a file that the test puts into the initrd, so
  # that no prompt waits.
  vm = self.inputs.disko.lib.testLib.makeDiskoTest {
    inherit pkgs;
    name = "sketch-raid10";
    extendModules =
      (host layouts.raid10 {
        sketch.honeypot.enable = false; # its image needs the network
        # disko's test library adds this only when it builds the system
        # itself, not for extendModules.
        boot.initrd.secrets."/tmp/secret.key" = pkgs.writeText "secret.key" "secretsecret";
      }).extendModules;
    disko-config = {
      disko.devices = lib.recursiveUpdate (host layouts.raid10 { }).config.disko.devices {
        zpool.rpool.rootFsOptions.keylocation = "file:///tmp/secret.key";
        zpool.rpool.postCreateHook = "";
      };
    };
    extraInstallerConfig.networking.hostId = "8425e349";
    extraTestScript = ''
      machine.succeed("test $(zpool status rpool | grep -c mirror-) = 2")
      machine.succeed("mountpoint /boot && mountpoint /boot-fallback && mountpoint /boot-fallback3")
      machine.succeed("test -e /boot-fallback3/EFI/systemd/systemd-bootx64.efi")
      machine.succeed("id alice && id bob")
      machine.wait_for_unit("sshd.service")
      machine.wait_for_open_port(5678)
      machine.succeed("systemctl is-active scx_loader.service || systemctl is-active scx-loader.service")
      machine.succeed("touch /etc/sketch-marker /persist/sketch-marker")
      machine.shutdown()
      machine.start()
      machine.wait_for_unit("local-fs.target")
      machine.fail("test -e /etc/sketch-marker")
      machine.succeed("test -e /persist/sketch-marker")
      machine.succeed("test -s /etc/machine-id")
    '';
  };
  # The desktop on one disk, with a graphics device: alice is logged in to
  # niri without the login screen. fcitx5 starts one time on each of three
  # boots and owns its D-Bus name, and the Altype module is loaded and its
  # daemon answers. The panel starts a nested workspace, which runs the niri
  # of the system and has an X11 display and the programs of the session
  # PATH; after the stop, no process and no directory of it stay.
  # home-manager does not run in this VM (it has no Nix
  # daemon that works), so niri has its default configuration here;
  # eval-desktop checks the configuration of Sketch.
  desktop =
    let
      qemu-common = import "${pkgs.path}/nixos/lib/qemu-common.nix" { inherit (pkgs) lib stdenv; };
      qemu = qemu-common.qemuBinary pkgs.qemu_test;
      altypeConfig = pkgs.writeText "altype-config.yaml" ''
        plugins:
          upper:
            title: UPPERCASE
            pipe: "tr a-z A-Z"
      '';
      system = host layouts.single (
        { config, ... }:
        {
          sketch.honeypot.enable = false; # its image needs the network
          sketch.altype.enable = true;
          services.greetd.settings.initial_session = {
            user = "alice";
            command = "${config.programs.niri.package}/bin/niri-session";
          };
          boot.initrd.secrets."/tmp/secret.key" = pkgs.writeText "secret.key" "secretsecret";
        }
      );
    in
    self.inputs.disko.lib.testLib.makeDiskoTest {
      inherit pkgs;
      name = "sketch-desktop";
      inherit (system) extendModules;
      disko-config = {
        disko.devices = lib.recursiveUpdate (host layouts.single { }).config.disko.devices {
          zpool.rpool.rootFsOptions.keylocation = "file:///tmp/secret.key";
          zpool.rpool.postCreateHook = "";
        };
      };
      extraInstallerConfig.networking.hostId = "8425e349";
      extraTestScript = ''
        machine.shutdown()

        # The machine of the disko test has 1 GiB and no graphics device.
        start_command = shlex.split("${qemu}") + [
            "-m", "6144", "-smp", "4",
            "-virtfs", "local,path=/nix/store,security_model=none,mount_tag=nix-store",
            *disks(machines[0], 1),
            "-drive", "if=pflash,format=raw,unit=0,readonly=on,file=${pkgs.OVMF.firmware}",
            "-drive", "if=pflash,format=raw,unit=1,readonly=on,file=${pkgs.OVMF.variables}",
            "-vga", "none", "-device", "virtio-gpu-pci",
        ]
        desktop = create_machine(start_command=" ".join(start_command), name="desktop")

        def alice(command):
            return (
                "runuser -u alice -- env XDG_RUNTIME_DIR=/run/user/$(id -u alice) "
                + "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u alice)/bus "
                + command
            )

        for boot in range(3):
            desktop.start()
            desktop.wait_until_succeeds(
                alice("systemctl --user is-active xdg-desktop-autostart.target"), timeout=600
            )
            # The wrapper of nixpkgs gives the process this name.
            fcitx5 = "pgrep -u alice -x '[.]fcitx5-wrapped'"
            desktop.wait_until_succeeds(fcitx5, timeout=300)
            desktop.wait_until_succeeds(alice("busctl --user status org.fcitx.Fcitx5"), timeout=120)
            desktop.sleep(15)
            count = desktop.succeed(fcitx5 + " -c").strip()
            assert count == "1", f"boot {boot}: {count} fcitx5 processes"
            desktop.succeed(alice("busctl --user status org.fcitx.Fcitx5"))
            desktop.fail("journalctl -b _UID=$(id -u alice) | grep 'Unable to request dbus name'")
            if boot < 2:
                desktop.shutdown()

        with subtest("Altype"):
            desktop.succeed("journalctl -b _UID=$(id -u alice) | grep 'Loaded addon altype'")
            desktop.succeed(alice("systemctl --user is-active altype.service"))
            desktop.succeed("test -S /run/user/$(id -u alice)/altype.sock")
            desktop.succeed(
                alice("env ALTYPE_CONFIG=${altypeConfig} altype try 'hello there' -p upper")
                + " | grep 'HELLO THERE'"
            )

        with subtest("Nested workspace"):
            import json

            desktop.wait_until_succeeds(
                alice("systemctl --user is-active sketch-control-panel.service"), timeout=120
            )
            workspace = json.loads(desktop.succeed(alice("sketchctl start --nested --json")))
            runtime = workspace["xdg_runtime_dir"]
            niri = desktop.succeed(f"readlink /proc/{workspace['compositor_pid']}/exe").strip()
            assert niri.startswith("${system.config.programs.niri.package}/"), niri
            assert workspace.get("x11_display"), workspace
            # A program of the system profile, found with the PATH of the session.
            desktop.succeed(
                alice("sketchctl nested exec -- niri msg action spawn -- sh -c ")
                + f"'command -v wezterm > {runtime}/found'"
            )
            desktop.wait_until_succeeds(f"grep -q /bin/wezterm {runtime}/found", timeout=30)
            desktop.succeed(alice("sketchctl nested stop " + workspace["session_id"]))
            desktop.succeed(f"test ! -e {runtime}")
            desktop.fail(f"grep -lsz 'XDG_RUNTIME_DIR={runtime}' /proc/[0-9]*/environ")
      '';
    };

  # The icon theme of DankMaterialShell (modules/home/icons.nix): Papirus is
  # chosen while no theme is chosen, and nothing else is touched.
  icon-theme =
    let
      choose = import ../modules/home/choose-icon-theme.nix { inherit pkgs; };
      papirus = pkgs.papirus-icon-theme;
    in
    pkgs.runCommand "sketch-icon-theme" { nativeBuildInputs = [ pkgs.jq ]; } ''
      set -eu
      run() { ${lib.getExe choose} "$1"; }

      echo '{"iconThemeDark":"System Default","iconThemeLight":"System Default","bar":1}' > unset.json
      run unset.json
      jq -e '.iconThemePerMode and .iconThemeLight == "Papirus-Light"
        and .iconThemeDark == "Papirus-Dark" and .bar == 1' unset.json

      echo '{"bar":1}' > absent.json
      run absent.json
      jq -e '.iconThemeLight == "Papirus-Light"' absent.json

      echo '{"iconThemeDark":"kora","iconThemeLight":"System Default"}' > chosen.json
      cp chosen.json chosen.before
      run chosen.json
      cmp chosen.json chosen.before

      run missing.json
      test ! -e missing.json

      echo '{"bar":1}' > target.json
      ln -s target.json linked.json
      run linked.json
      jq -e 'has("iconThemeLight") | not' target.json

      echo 'not json' > broken.json
      run broken.json
      test "$(cat broken.json)" = "not json"

      # The tray names that showed placeholders resolve in the themes chosen.
      for theme in Papirus-Light Papirus-Dark; do
        for name in steam_tray_mono keepassxc-monochrome-light input-keyboard-symbolic \
          org.telegram.desktop-attention-symbolic; do
          test -n "$(find -L ${papirus}/share/icons/$theme ${papirus}/share/icons/Papirus \
            -name "$name.*" | head -1)" || { echo "$theme lacks $name"; exit 1; }
        done
      done
      touch $out
    '';
in
lib.optionalAttrs pkgs.stdenv.hostPlatform.isx86_64 {
  vm-raid10 = vm;
  vm-installer-kiosk = kiosk;
  vm-desktop = desktop;
  inherit icon-theme;
}
// lib.optionalAttrs pkgs.stdenv.hostPlatform.isAarch64 {
  vm-zfs-arm = import ./zfs-arm.nix { inherit self pkgs; };
}
// lib.mapAttrs (_: c: c.check) (lib.filterAttrs (_: c: c.system == system) hardwareChecks)
// lib.mapAttrs' (
  name: storage: lib.nameValuePair "eval-${name}" (evaluates name (toplevel storage { }))
) layouts
// {
  eval-keyboard =
    option "keyboard"
      {
        sketch.keyboard = {
          layout = "de";
          variant = "nodeadkeys";
        };
      }
      (
        config:
        config.console.useXkbConfig
        && config.home-manager.users.alice.programs.niri.settings.input.keyboard.xkb.layout == "de"
      );
  # A nested workspace of the panel runs the niri of the desktop and the
  # xwayland-satellite that agrees with it.
  eval-panel-nested = option "panel-nested" { } (
    config:
    let
      inherit (config.systemd.user.services.sketch-control-panel) environment;
    in
    environment.SKETCH_NIRI_BIN == "${config.programs.niri.package}/bin/niri"
    &&
      environment.SKETCH_XWAYLAND_SATELLITE_BIN
      == config.home-manager.users.alice.programs.niri.settings.xwayland-satellite.path
  );
  eval-snapshots =
    option "snapshots"
      {
        sketch.snapshots.keep = {
          hourly = 48;
          daily = 0;
          weekly = 52;
        };
      }
      (
        config:
        (lib.elemAt (lib.head config.services.zrepl.settings.jobs).pruning.keep 1).grid
        == "1x1h(keep=all) | 48x1h | 52x7d"
      );
  # niri does not start fcitx5 a second time, and the screenshot keys start
  # the Satty script.
  eval-desktop = option "desktop" { } (
    config:
    let
      niri = config.home-manager.users.alice.programs.niri.settings;
      command = key: lib.head niri.binds.${key}.action.spawn;
    in
    !lib.any (program: lib.any (lib.hasInfix "fcitx5") program.command) niri.spawn-at-startup
    && lib.all (key: lib.hasSuffix "/bin/sketch-screenshot" (command key)) [
      "Print"
      "Ctrl+Print"
      "Alt+Print"
    ]
  );
  eval-altype = option "altype" { sketch.altype.enable = true; } (
    config: config.systemd.user.services.altype.wantedBy == [ "default.target" ]
  );
  eval-kill-switch = option "kill-switch" { sketch.vpn.killSwitch = true; } (
    config: config.networking.nftables.tables ? sketch-vpn-kill-switch
  );
  # mkHosts imports panel.nix when the host directory has one.
  eval-hosts =
    let
      hosts = self.lib.mkHosts ./hosts { modules = [ { nixpkgs.hostPlatform = system; } ]; };
      killSwitch = name: hosts.${name}.config.networking.nftables.tables ? sketch-vpn-kill-switch;
    in
    assert lib.assertMsg (killSwitch "panel") "mkHosts did not import hosts/panel/panel.nix";
    assert lib.assertMsg (!killSwitch "plain") "the host without panel.nix has the kill switch";
    evaluates "hosts" (
      pkgs.linkFarm "sketch-hosts" {
        panel = hosts.panel.config.system.build.toplevel;
        plain = hosts.plain.config.system.build.toplevel;
      }
    );
  # The installer runs as an ordinary user, who may run only the helper as
  # root.
  # Defaults of every machine, which a host can turn off.
  eval-defaults = option "defaults" { } (
    config:
    config.services.fwupd.enable
    && config.services.power-profiles-daemon.enable
    && config.services.upower.enable
    && config.boot.plymouth.enable
    && config.boot.plymouth.theme == "sketch"
  );
  eval-defaults-off =
    option "defaults-off"
      {
        services.fwupd.enable = false;
        services.power-profiles-daemon.enable = false;
        sketch.plymouth.enable = false;
      }
      (
        config:
        !config.services.fwupd.enable
        && !config.services.power-profiles-daemon.enable
        && !config.boot.plymouth.enable
      );
  eval-installer-image =
    let
      inherit (self.nixosConfigurations."installer-${system}") config;
      rules = lib.filter (r: lib.elem "installer" (r.users or [ ])) config.security.sudo.extraRules;
      cage = config.systemd.services.cage-tty1.serviceConfig;
    in
    assert lib.assertMsg (
      config.services.cage.user == "installer"
      && !lib.elem "wheel" config.users.users.installer.extraGroups
      &&
        map (c: c.command) (lib.concatMap (r: r.commands) rules) == [
          (toString config.sketch.installer.helper)
        ]
    ) "the installer user has more than the helper";
    # A logind session on tty1, so that polkit lets the user power off.
    assert lib.assertMsg (
      cage.TTYPath == "/dev/tty1"
      && cage.PAMName == "cage"
      && config.security.pam.services.cage.rules.session.systemd.enable
    ) "the kiosk does not run in a logind session on tty1";
    evaluates "installer-image" self.packages.${system}.installer-image;

  reject-negative-snapshots = rejects "negative-snapshots" layouts.single {
    sketch.snapshots.keep.daily = -1;
  };
  reject-mirror-one-disk = rejects "mirror-one-disk" (zfs: zfs.mirror [ (disk 0) ]) { };
  reject-raidz2-three-disks = rejects "raidz2-three-disks" (
    zfs:
    zfs.raidz 2 (
      map disk [
        0
        1
        2
      ]
    )
  ) { };
  reject-same-disk = rejects "same-disk" (
    zfs:
    zfs.stripe [
      (disk 0)
      (disk 0)
    ]
  ) { };
  reject-no-disk = rejects "no-disk" (zfs: [ ]) { };
}
