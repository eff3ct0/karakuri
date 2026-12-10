# An alias: a command name agents used before karakuri, which runs a karakuri subcommand and prints its own name in
# the subcommand's messages (KARAKURI_PROG, see karakuri.sh). README.md says how long the aliases stay.
{
  lib,
  makeWrapper,
  runCommand,
  karakuri,
  name,
  command,
}:
runCommand name
  {
    nativeBuildInputs = [ makeWrapper ];
    # The karakuri it runs, so that a machine can tell which one (with whose name) an alias wraps.
    passthru = { inherit karakuri; };
    meta = {
      description = "`karakuri ${command}` under its former name, ${name}";
      license = lib.licenses.mit;
      mainProgram = name;
    };
  }
  ''
    makeWrapper ${lib.getExe karakuri} $out/bin/${name} --set KARAKURI_PROG ${name} --add-flags ${command}
  ''
