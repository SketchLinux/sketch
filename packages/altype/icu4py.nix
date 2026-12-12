# Python bindings to ICU4C; not in nixpkgs.
{
  lib,
  buildPythonPackage,
  fetchFromGitHub,
  icu,
  setuptools,
  typing-extensions,
}:
buildPythonPackage rec {
  pname = "icu4py";
  version = "1.2.0";
  pyproject = true;

  # The source archive on PyPI lacks a header file.
  src = fetchFromGitHub {
    owner = "adamchainz";
    repo = "icu4py";
    tag = version;
    hash = "sha256-cs8qXzRqLa9HGvhtoygK/r1t387jElkU+yG7wgST3qQ=";
  };

  build-system = [ setuptools ];
  buildInputs = [ icu ];
  dependencies = [ typing-extensions ];

  pythonImportsCheck = [ "icu4py.breakers" ];

  meta = {
    description = "Python bindings to the ICU library";
    homepage = "https://github.com/adamchainz/icu4py";
    license = lib.licenses.mit;
  };
}
