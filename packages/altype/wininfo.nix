# libwininfo: the C API of wininfo (which window is active). The fcitx5
# module of Altype links the static library.
{
  lib,
  stdenv,
  cargo,
  python3,
  rustc,
  rustPlatform,
  src,
  cargoDeps,
}:
stdenv.mkDerivation {
  pname = "wininfo";
  version = "0.4.1";
  inherit src cargoDeps;

  nativeBuildInputs = [
    cargo
    python3
    rustc
    rustPlatform.cargoSetupHook
  ];

  # The script of the project builds the library and writes wininfo.pc with
  # the system libraries that a static link needs.
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    python3 tools/install_capi.py --prefix $out --libdir $out/lib
    runHook postInstall
  '';

  meta = {
    description = "Which window is active, on any desktop (C API)";
    homepage = "https://github.com/Cycatz/wininfo";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
