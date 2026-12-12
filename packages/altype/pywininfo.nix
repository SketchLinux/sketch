# The Python binding of wininfo. The Altype daemon uses it when the fcitx5
# module does not name the window.
{
  lib,
  buildPythonPackage,
  rustPlatform,
  wayland,
  src,
  cargoDeps,
}:
buildPythonPackage {
  pname = "pywininfo";
  version = "0.4.1";
  pyproject = true;
  inherit src cargoDeps;

  buildAndTestSubdir = "crates/wininfo-python";

  nativeBuildInputs = [
    rustPlatform.cargoSetupHook
    rustPlatform.maturinBuildHook
  ];

  pythonImportsCheck = [ "wininfo" ];

  passthru = {
    # wininfo loads libwayland-client at run time.
    runtimeLibraryPath = lib.makeLibraryPath [ wayland ];
  };

  meta = {
    description = "Which window is active, on any desktop (Python binding)";
    homepage = "https://github.com/Cycatz/wininfo";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
