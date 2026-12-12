# niri configuration (niri-flake's programs.niri.settings).
#
# The bindings are all here (the DMS preset bindings are off in dms.nix), so
# Mod+Space is the vicinae launcher. DMS starts as a systemd user service
# (dms.nix), not from niri, and fcitx5 starts from its XDG autostart entry:
# a second start from niri races with that one, and the loser has no D-Bus
# name. A user adds bindings and startup programs in
# sketch.users.<name>.home, for example
#   programs.niri.settings.binds."Mod+B".action.spawn = "firefox";
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  # Height of the drop-down terminal, in percent of the monitor.
  dropdownHeight = "50";

  brightnessStepAll = pkgs.writeShellApplication {
    name = "brightness-step-all";
    runtimeInputs = [
      pkgs.brightnessctl
      pkgs.coreutils
      pkgs.util-linux
    ];
    text = ''
      case "''${1:-}" in
        up) delta="5%+" ;;
        down) delta="5%-" ;;
        *) echo "Usage: brightness-step-all up|down" >&2; exit 2 ;;
      esac

      exec 9>"$XDG_RUNTIME_DIR/brightness-step.lock"
      flock 9

      brightnessctl -m -l -c backlight | cut -d, -f1 | while read -r dev; do
        brightnessctl -e4 -d "$dev" set "$delta" >/dev/null
      done
    '';
  };

  # Drop-down terminal: one floating WezTerm window with its own app id, as
  # wide as the monitor, that slides down from the top edge. niri cannot hide a
  # window, so to hide is to close: the session is in the "dropdown" domain of
  # WezTerm (wezterm.nix) and its programs continue without a window.
  dropdownTerminal = pkgs.writeShellApplication {
    name = "dropdown-terminal";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
      pkgs.util-linux
      config.programs.niri.package
    ];
    text = ''
      # Ignore a key press while the last one is in work.
      exec 9> "$XDG_RUNTIME_DIR/dropdown-terminal.lock"
      flock --nonblock 9 || exit 0

      find_window() {
        niri msg --json windows | jq 'first(.[] | select(.app_id == "dropdown"))'
      }

      # Set the size and wait until the window has it. WezTerm does not take
      # the size that niri gives to a new window, and it sets its own size
      # again when it attaches to the session.
      resize() {
        local output width height stable=0
        output=$(niri msg --json focused-output)
        width=$(jq '.logical.width' <<< "$output")
        height=$(jq '.logical.height * ${dropdownHeight} / 100 | floor' <<< "$output")
        for _ in $(seq 100); do
          if [[ $(find_window | jq --compact-output '.layout.window_size') == "[$width,$height]" ]]; then
            stable=$((stable + 1))
            [[ $stable -lt 3 ]] || return 0
          else
            stable=0
            niri msg action set-window-width --id "$id" "$width"
            niri msg action set-window-height --id "$id" "$height"
          fi
          sleep 0.02
        done
      }

      # niri limits a position above the screen to the highest one it permits.
      slide() {
        niri msg action move-floating-window --id "$id" -x 0 -y "$1"
      }

      window=$(find_window)
      if [[ -z "$window" ]]; then
        # The window hangs from the top edge, so the tab bar is at the bottom,
        # where the prompt is.
        niri msg action spawn -- ${lib.getExe config.programs.wezterm.package} \
          --config tab_bar_at_bottom=true \
          --config 'window_decorations="NONE"' \
          connect dropdown --class dropdown
        # The window shows this title until it is attached to the session.
        for _ in $(seq 250); do
          window=$(find_window)
          [[ -n "$window" && $(jq --raw-output '.title' <<< "$window") != "wezterm: Connecting..." ]] && break
          sleep 0.02
        done
        [[ -n "$window" ]] || exit 1
        id=$(jq '.id' <<< "$window")
        resize
        slide 0
        exit
      fi
      id=$(jq '.id' <<< "$window")

      if [[ $(jq '.is_focused' <<< "$window") == true ]]; then
        slide -10000
        sleep 0.25
        niri msg action close-window --id "$id"
        for _ in $(seq 100); do
          [[ -z $(find_window) ]] && break
          sleep 0.02
        done
        exit
      fi

      # The window is open on a different workspace or monitor.
      workspaces=$(niri msg --json workspaces)
      target=$(jq 'first(.[] | select(.is_focused))' <<< "$workspaces")
      niri msg action move-window-to-monitor --id "$id" "$(jq --raw-output '.output' <<< "$target")"
      niri msg action move-window-to-workspace --window-id "$id" --focus false "$(jq '.idx' <<< "$target")"
      niri msg action focus-window --id "$id"
      resize
      slide 0
    '';
  };

  # Screenshot into Satty: niri takes the picture, Satty opens it for
  # annotation. Enter copies the result, Ctrl+S saves it to the folder of
  # the niri screenshots.
  screenshot = pkgs.writeShellApplication {
    name = "sketch-screenshot";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.satty
      pkgs.wl-clipboard
      pkgs.xdg-user-dirs
      config.programs.niri.package
    ];
    text = ''
      case "''${1:-}" in
        region) action=screenshot ;;
        screen) action=screenshot-screen ;;
        window) action=screenshot-window ;;
        *) echo "Usage: sketch-screenshot region|screen|window" >&2; exit 2 ;;
      esac

      dir=$(mktemp --directory --tmpdir="$XDG_RUNTIME_DIR" sketch-screenshot.XXXXXX)
      trap 'rm -rf "$dir"' EXIT
      file="$dir/screenshot.png"

      niri msg action "$action" --path "$file"

      # niri writes the file after the selection. Wait for it, and stop
      # when the selection is cancelled (no file after two minutes).
      size=-1
      for _ in $(seq 1200); do
        if [[ -s "$file" ]]; then
          now=$(stat --format=%s "$file")
          [[ "$now" == "$size" ]] && break
          size=$now
        fi
        sleep 0.1
      done
      [[ -s "$file" ]] || exit 0

      satty --filename "$file" \
        --output-filename "$(xdg-user-dir PICTURES)/Screenshots/Screenshot from %Y-%m-%d %H-%M-%S.png" \
        --copy-command wl-copy \
        --actions-on-enter save-to-clipboard \
        --actions-on-enter exit \
        --early-exit save
    '';
  };
in
{
  programs.niri.package = pkgs.niri-unstable;

  programs.niri.settings = {
    # niri-flake now defaults this to null (unset); DMS's niri module reads it
    # as a Boolean. false is niri's own default and niri-flake's old one.
    layout.border.enable = false;

    prefer-no-csd = true;

    # sketch.keyboard. Without it niri reads the layout from systemd-localed,
    # which is us.
    input.keyboard.xkb =
      let
        keyboard = osConfig.sketch.keyboard;
      in
      lib.mkIf (keyboard.layout != "us" || keyboard.variant != "") {
        layout = lib.mkDefault keyboard.layout;
        variant = lib.mkIf (keyboard.variant != "") (lib.mkDefault keyboard.variant);
      };

    # XWayland via niri's built-in xwayland-satellite integration: niri spawns
    # and supervises the satellite, assigns the DISPLAY, and propagates it to
    # spawned children AND the systemd-user / D-Bus activation environment. That
    # is what the old manual `spawn-at-startup` + `environment.DISPLAY = ":12"`
    # approach could NOT do (it only reached niri's direct children), which is
    # why DISPLAY wasn't set automatically. Needs unstable niri + unstable
    # xwayland-satellite (both from niri-flake).
    xwayland-satellite = {
      enable = true;
      path = pkgs.lib.getExe pkgs.xwayland-satellite-unstable;
    };

    environment = {
      # Hint toolkits toward the Wayland/fcitx5 path.
      QT_QPA_PLATFORM = "wayland";
      GDK_BACKEND = "wayland";
    };

    # Lid switch: DPMS-blank ALL monitors (incl. external) on close, wake them
    # on open. On battery logind still suspends (sketch.mobile.enable);
    # this matters on AC/docked where logind ignores the lid.
    switch-events = {
      lid-close.action.spawn = [
        "niri"
        "msg"
        "action"
        "power-off-monitors"
      ];
      lid-open.action.spawn = [
        "niri"
        "msg"
        "action"
        "power-on-monitors"
      ];
    };

    window-rules = [
      {
        matches = [ { app-id = "^dropdown$"; } ];
        open-floating = true;
        # Above the screen: the window opens there and then slides down.
        default-floating-position = {
          x = 0;
          y = -10000;
          relative-to = "top";
        };
        # Square corners at the screen edge.
        geometry-corner-radius = {
          top-left = 0.0;
          top-right = 0.0;
          bottom-right = 12.0;
          bottom-left = 12.0;
        };
        focus-ring.enable = false;
      }
    ];

    layer-rules = lib.optionals (osConfig.services.sketch-control-panel.enable or false) [
      osConfig.services.sketch-control-panel.niri.layerRuleSetting
    ];

    # Defaults: a user rebinds a key in sketch.users.<name>.home without
    # lib.mkForce.
    binds = lib.mapAttrs (_: lib.mkDefault) (
      with config.lib.niri.actions;
      {
        # ---- REQUIRED: vicinae launcher on Mod+Space ----
        "Mod+Space".action = spawn "vicinae" "vicinae://toggle";

        # Apps
        "Mod+Return".action = spawn "wezterm";
        "Mod+T".action = spawn "wezterm";
        "Mod+Escape".action = spawn (lib.getExe dropdownTerminal);

        # Window management
        "Mod+Q".action = close-window;
        "Mod+F".action = maximize-column;
        "Mod+Shift+F".action = fullscreen-window;
        "Mod+W".action = toggle-column-tabbed-display;

        # Resize (runtime finetuning of window/column sizes)
        "Mod+R".action = switch-preset-column-width;
        "Mod+Shift+R".action = switch-preset-window-height;
        "Mod+Ctrl+R".action = reset-window-height;
        "Mod+Ctrl+F".action = expand-column-to-available-width;
        "Mod+Minus".action = set-column-width "-10%";
        "Mod+Equal".action = set-column-width "+10%";
        "Mod+Shift+Minus".action = set-window-height "-10%";
        "Mod+Shift+Equal".action = set-window-height "+10%";

        # Focus
        "Mod+Left".action = focus-column-left;
        "Mod+Right".action = focus-column-right;
        "Mod+Up".action = focus-window-up;
        "Mod+Down".action = focus-window-down;
        "Mod+H".action = focus-column-left;
        "Mod+L".action = focus-column-right;
        "Mod+K".action = focus-window-up;
        "Mod+J".action = focus-window-down;

        # Move
        "Mod+Shift+Left".action = move-column-left;
        "Mod+Shift+Right".action = move-column-right;
        "Mod+Shift+Up".action = move-window-up;
        "Mod+Shift+Down".action = move-window-down;

        # Workspaces
        "Mod+1".action = focus-workspace 1;
        "Mod+2".action = focus-workspace 2;
        "Mod+3".action = focus-workspace 3;
        "Mod+4".action = focus-workspace 4;
        "Mod+5".action = focus-workspace 5;
        "Mod+6".action = focus-workspace 6;
        "Mod+7".action = focus-workspace 7;
        "Mod+8".action = focus-workspace 8;
        "Mod+9".action = focus-workspace 9;

        # Media / brightness keys
        "XF86AudioRaiseVolume".action = spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%+";
        "XF86AudioLowerVolume".action = spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%-";
        "XF86AudioMute".action = spawn "wpctl" "set-mute" "@DEFAULT_AUDIO_SINK@" "toggle";
        "XF86MonBrightnessUp".action = spawn "${brightnessStepAll}/bin/brightness-step-all" "up";
        "XF86MonBrightnessDown".action = spawn "${brightnessStepAll}/bin/brightness-step-all" "down";

        # Screenshot with annotation (Satty): a region, the screen, the window
        "Print".action = spawn (lib.getExe screenshot) "region";
        "Mod+Shift+S".action = spawn (lib.getExe screenshot) "region";
        "Ctrl+Print".action = spawn (lib.getExe screenshot) "screen";
        "Alt+Print".action = spawn (lib.getExe screenshot) "window";

        # Session
        "Mod+Shift+Slash".action = show-hotkey-overlay;
        "Mod+Shift+E".action = quit;
      }
    );
  };
}
