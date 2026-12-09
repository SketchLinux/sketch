# Chooses Papirus-Light / Papirus-Dark as DankMaterialShell's icon themes in
# its settings file, while none is chosen there (see icons.nix).
# Usage: sketch-choose-icon-theme SETTINGS.json
{ pkgs }:
pkgs.writeShellApplication {
  name = "sketch-choose-icon-theme";
  runtimeInputs = [
    pkgs.jq
    pkgs.coreutils
  ];
  text = ''
    f="$1"
    # Only a file DMS wrote: not missing, not a link that home-manager manages.
    [ -f "$f" ] && [ ! -L "$f" ] || exit 0
    jq -e '
      (.iconThemeLight // "System Default") == "System Default"
      and (.iconThemeDark // "System Default") == "System Default"
    ' "$f" >/dev/null 2>&1 || exit 0
    tmp=$(mktemp "$f.XXXXXX")
    if jq '. + {
      iconThemePerMode: true,
      iconThemeLight: "Papirus-Light",
      iconThemeDark: "Papirus-Dark"
    }' "$f" >"$tmp"; then
      chmod --reference="$f" "$tmp"
      mv "$tmp" "$f"
    else
      rm -f "$tmp"
    fi
  '';
}
