# karakuri: bin/karakuri, with its subcommands' scripts from libexec/. The aliases herdr-fanout and agent-slot are
# packages of their own (alias.nix), so that each can go where its command went before karakuri.
{
  lib,
  linkFarm,
  makeWrapper,
  runCommand,
  writeShellApplication,
  coreutils,
  gh,
  jq,
  herdr-core,
  util-linux,
}:
let
  # fanout runs the declared core (herdr-core/package.nix), the one a machine with programs.karakuri.core installs, so
  # the script and its test run the same binary. grove is not here: fanout takes it from the user's PATH.
  fanout = writeShellApplication {
    name = "fanout.sh";
    runtimeInputs = [
      coreutils
      gh
      jq
      herdr-core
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
  ''
