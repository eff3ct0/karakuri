# karakuri: bin/karakuri, with its subcommands' scripts from libexec/, and the aliases herdr-fanout and agent-slot,
# which run `karakuri fanout` and `karakuri slot` under their own names (see karakuri.sh).
{
  lib,
  linkFarm,
  makeWrapper,
  runCommand,
  writeShellApplication,
  coreutils,
  gh,
  jq,
  util-linux,
}:
let
  # herdr-core and grove are not here: fanout takes the core on the PATH, and grove from the user's PATH.
  fanout = writeShellApplication {
    name = "fanout.sh";
    runtimeInputs = [
      coreutils
      gh
      jq
    ];
    text = builtins.readFile ../libexec/fanout.sh;
  };
  slot = writeShellApplication {
    name = "slot.sh";
    runtimeInputs = [
      coreutils
      util-linux # flock
    ];
    text = builtins.readFile ../libexec/slot.sh;
  };
  libexec = linkFarm "karakuri-libexec" {
    "fanout.sh" = lib.getExe fanout;
    "slot.sh" = lib.getExe slot;
  };
  karakuri = writeShellApplication {
    name = "karakuri";
    runtimeInputs = [ coreutils ];
    text = builtins.readFile ../karakuri.sh;
  };
in
runCommand "karakuri"
  {
    nativeBuildInputs = [ makeWrapper ];
    passthru = { inherit fanout slot; };
    meta = {
      description = "The agent layer on top of herdr: spreading tickets into herdr tabs, and a shared slot semaphore";
      license = lib.licenses.mit;
      mainProgram = "karakuri";
    };
  }
  ''
    makeWrapper ${lib.getExe karakuri} $out/bin/karakuri --set KARAKURI_LIBEXEC ${libexec}
    # The names agents used before karakuri; see README.md for how long they stay.
    makeWrapper $out/bin/karakuri $out/bin/herdr-fanout --set KARAKURI_PROG herdr-fanout --add-flags fanout
    makeWrapper $out/bin/karakuri $out/bin/agent-slot --set KARAKURI_PROG agent-slot --add-flags slot
  ''
