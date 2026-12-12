# Altype: inline help for the text you type or select, through fcitx5.
# https://github.com/Cycatz/altype
#
# The set has the daemon (`altype`), the fcitx5 module (`fcitx5-altype`) and
# the libraries that nixpkgs does not have.
{
  lib,
  callPackage,
  fetchFromGitHub,
  python3Packages,
  rustPlatform,
}:
let
  wininfoSrc = fetchFromGitHub {
    owner = "Cycatz";
    repo = "wininfo";
    tag = "v0.4.1";
    hash = "sha256-p/P6BkF2ifUzwO2KHegonrShTwRly6YdwAt8MiNcw2g=";
  };
  wininfoCargoDeps = rustPlatform.fetchCargoVendor {
    src = wininfoSrc;
    name = "wininfo-0.4.1-vendor";
    hash = "sha256-wzV5G4D8zveGTwd1Ue/727H7WsV8BS3bI9F79HuPPuY=";
  };

  src = fetchFromGitHub {
    owner = "Cycatz";
    repo = "altype";
    rev = "0f1ad40940c70fa7025fac0bf02581a05d6018c8";
    hash = "sha256-pfx5l234363jcVRnTIes+sbUkOHv8bW8icUxazQNcFc=";
  };
  version = "0.2.0-unstable-2026-12-11";
in
rec {
  wininfo = callPackage ./wininfo.nix {
    src = wininfoSrc;
    cargoDeps = wininfoCargoDeps;
  };
  pywininfo = python3Packages.callPackage ./pywininfo.nix {
    src = wininfoSrc;
    cargoDeps = wininfoCargoDeps;
  };
  icu4py = python3Packages.callPackage ./icu4py.nix { };

  altype = python3Packages.callPackage ./altype.nix {
    inherit
      src
      version
      icu4py
      pywininfo
      ;
  };
  fcitx5-altype = callPackage ./fcitx5-altype.nix { inherit src version wininfo; };
}
