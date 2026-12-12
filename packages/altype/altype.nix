# The Altype daemon and its command line (`altype`, `altype-llm`).
{
  lib,
  buildPythonApplication,
  hatchling,
  icu4py,
  openai,
  pywininfo,
  pyyaml,
  regex,
  src,
  version,
}:
buildPythonApplication {
  pname = "altype";
  inherit src version;
  pyproject = true;

  build-system = [ hatchling ];
  dependencies = [
    icu4py
    openai
    pywininfo
    pyyaml
    regex
  ];

  makeWrapperArgs = [
    "--prefix"
    "LD_LIBRARY_PATH"
    ":"
    pywininfo.runtimeLibraryPath
  ];

  pythonImportsCheck = [ "altype" ];

  meta = {
    description = "Inline help for the text you type or select, in any application";
    homepage = "https://github.com/Cycatz/altype";
    license = lib.licenses.mit;
    mainProgram = "altype";
    platforms = lib.platforms.linux;
  };
}
