# Users: sketch.users.<name>, each with a role.
#
#   admin  wheel (sudo), NetworkManager, video, audio; trusted by Nix; may
#          use the system controls of the control panel.
#   guest  no extra groups, so no sudo; polkit denies every NetworkManager
#          action, so no Wi-Fi switching or connecting either. Gets a short
#          AGENTS.md for coding agents in ~ (copied only when absent).
#
# Every user gets the Sketch home (modules/home) through home-manager, plus
# their own `packages` and `home` module, and fish as the login shell.
# Passwords: users.mutableUsers is false, and each hash is read from
# sketch.users.<name>.hashedPasswordFile, /persist/secrets/<name>.hash by
# default (root: /persist/secrets/root.hash). Without the file the account is
# locked, so write the hashes at installation, into /mnt/persist/secrets:
#   install -d -m 700 /mnt/persist/secrets
#   mkpasswd -m yescrypt | install -m 600 /dev/stdin /mnt/persist/secrets/<name>.hash
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) types mkOption;
  cfg = config.sketch.users;

  roleGroups = {
    admin = [
      "wheel"
      "networkmanager"
      "video"
      "audio"
    ];
    guest = [ ];
  };

  userType = types.submodule (
    { name, ... }:
    {
      options = {
        role = mkOption {
          type = types.enum [
            "admin"
            "guest"
          ];
          description = "admin or guest.";
        };
        uid = mkOption {
          type = types.nullOr types.int;
          default = null;
          description = "A fixed uid, so that it is the same on every machine.";
        };
        description = mkOption {
          type = types.str;
          default = name;
          description = "The full name of the account.";
        };
        hashedPasswordFile = mkOption {
          type = types.str;
          default = "/persist/secrets/${name}.hash";
          description = "File with the password hash, for example from sops-nix or agenix.";
        };
        keys = mkOption {
          type = types.listOf types.str;
          default = [ ];
          example = [ "ssh-mldsa44-ed25519 AAAA... user@host" ];
          description = "SSH public keys that may log in. Use ML-DSA-44 + Ed25519 keys (ssh-keygen -t mldsa44-ed25519).";
        };
        extraGroups = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "Groups in addition to those of the role.";
        };
        packages = mkOption {
          type = types.listOf types.package;
          default = [ ];
          description = "Packages for this user only, installed in the home-manager profile.";
        };
        home = mkOption {
          type = types.deferredModule;
          default = { };
          description = "A home-manager module for this user, merged with the Sketch home.";
        };
      };
    }
  );

  byRole = role: lib.attrNames (lib.filterAttrs (_: u: u.role == role) cfg);

  # Guests have no KeePassXC or other Secret Service of their own: they get
  # gnome-keyring, unlocked with a password made at the first start, so that
  # nobody types one. The password file is next to the keyring: this does not
  # protect the keyring from the account itself; it gives the account a
  # working Secret Service.
  keyring = pkgs.writeShellApplication {
    name = "guest-keyring";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      umask 077
      password="''${XDG_DATA_HOME:-$HOME/.local/share}/keyrings/login.password"
      if [ ! -s "$password" ]; then
        mkdir -p "$(dirname "$password")"
        head -c 32 /dev/urandom | base64 --wrap=0 > "$password"
      fi
      exec ${pkgs.gnome-keyring}/bin/gnome-keyring-daemon \
        --foreground --unlock --components=secrets < "$password"
    '';
  };
in
{
  options.sketch.users = mkOption {
    type = types.attrsOf userType;
    default = { };
    example = lib.literalExpression ''
      {
        alice = sketch.lib.admin { keys = [ "ssh-mldsa44-ed25519 AAAA..." ]; };
        bob = sketch.lib.guest { };
      }
    '';
    description = "The accounts of the machine.";
  };

  config = {
    assertions = [
      {
        assertion = !(cfg ? root);
        message = "sketch.users: root is not a user of sketch.users; its password hash is /persist/secrets/root.hash.";
      }
      {
        assertion = config.networking.hostId != "00000000";
        message = "networking.hostId: give this machine its own id: head -c4 /dev/urandom | od -A none -t x4";
      }
      {
        assertion = byRole "admin" != [ ];
        message = "sketch.users: give at least one user the role \"admin\" (sketch.lib.admin { }).";
      }
    ];

    warnings = lib.concatLists (
      lib.mapAttrsToList (
        name: u:
        map (
          _:
          "sketch.users.${name}.keys: an ssh-ed25519 key is not secure against a quantum computer; use ssh-keygen -t mldsa44-ed25519."
        ) (lib.filter (lib.hasPrefix "ssh-ed25519 ") u.keys)
      ) cfg
    );

    programs.fish.enable = true;

    users.mutableUsers = false;
    users.users = {
      root.hashedPasswordFile = "/persist/secrets/root.hash";
    }
    // lib.mapAttrs (
      name: u:
      {
        isNormalUser = true;
        inherit (u) description;
        extraGroups = roleGroups.${u.role} ++ u.extraGroups;
        shell = pkgs.fish;
        homeMode = "700";
        inherit (u) hashedPasswordFile;
        openssh.authorizedKeys.keys = u.keys;
        # Rootless podman (distrobox) needs sub-uid ranges.
        autoSubUidGidRange = true;
      }
      // lib.optionalAttrs (u.uid != null) { inherit (u) uid; }
    ) cfg;

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      # A file that home-manager takes over (for example a hand-written
      # ~/.config/niri/config.kdl) is renamed to *.backup instead of stopping
      # the activation.
      backupFileExtension = "backup";
      users = lib.mapAttrs (_: u: {
        imports = [
          (import ../home { inherit inputs; })
          u.home
        ];
        home.packages = u.packages;
        home.stateVersion = lib.mkDefault config.system.stateVersion;
      }) cfg;
    };

    # Secret Service for the guests. The package is used by store path only:
    # from the system profile, its D-Bus activation and autostart files would
    # start it for every user, also for those who run another Secret Service.
    systemd.user.services.guest-keyring = lib.mkIf (byRole "guest" != [ ]) {
      description = "Secret Service keyring for the guest accounts";
      wantedBy = [ "default.target" ];
      # "|" makes each line an alternative, so the unit starts for any of them.
      unitConfig.ConditionUser = map (name: "|${name}") (byRole "guest");
      serviceConfig = {
        Type = "dbus";
        BusName = "org.freedesktop.secrets";
        ExecStart = lib.getExe keyring;
        Restart = "on-failure";
      };
    };

    # NetworkManager lets every active local session control networking.
    # Guests may not: no switching Wi-Fi, no connecting or disconnecting.
    security.polkit.extraConfig = lib.mkIf (byRole "guest" != [ ]) ''
      polkit.addRule(function(action, subject) {
        if (action.id.indexOf("org.freedesktop.NetworkManager.") == 0 &&
            ${builtins.toJSON (byRole "guest")}.indexOf(subject.user) >= 0) {
          return polkit.Result.NO;
        }
      });
    '';

    systemd.tmpfiles.rules = map (
      name: "C /home/${name}/AGENTS.md 0644 ${name} users - ${./guest-AGENTS.md}"
    ) (byRole "guest");
  };
}
