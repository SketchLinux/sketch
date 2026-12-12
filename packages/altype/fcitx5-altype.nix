# The fcitx5 module of Altype, with its two themes for the candidate window.
{
  lib,
  stdenv,
  cmake,
  kdePackages,
  fcitx5,
  json_c,
  libffi,
  pkg-config,
  wayland,
  wininfo,
  src,
  version,
}:
stdenv.mkDerivation {
  pname = "fcitx5-altype";
  inherit src version;

  sourceRoot = "${src.name}/fcitx5-altype";

  nativeBuildInputs = [
    cmake
    kdePackages.extra-cmake-modules
    pkg-config
  ];
  buildInputs = [
    fcitx5
    json_c
    libffi
    wayland
    wininfo
  ];

  postInstall = ''
    mkdir -p $out/share/fcitx5/themes
    cp -r ../../themes/. $out/share/fcitx5/themes/
  '';

  meta = {
    description = "Altype module for fcitx5";
    homepage = "https://github.com/Cycatz/altype";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
