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
  git,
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
      util-linux # flock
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
  # trust-clone labels its terminal through the declared core too.
  trust-clone = writeShellApplication {
    name = "trust-clone.sh";
    runtimeInputs = [
      coreutils
      git
      jq
      herdr-core
      util-linux # uuidgen
    ];
    text = builtins.readFile ../libexec/trust-clone.sh;
  };
  libexec = linkFarm "karakuri-libexec" {
    "fanout.sh" = lib.getExe fanout;
    "slot.sh" = lib.getExe slot;
    "trust-clone.sh" = lib.getExe trust-clone;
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
    passthru = { inherit fanout slot trust-clone; };
    meta = {
      description = "The agent layer on top of herdr: spreading tickets into herdr tabs by role, a shared slot semaphore, and starting agents past their trust dialog";
      license = lib.licenses.mit;
      mainProgram = "karakuri";
    };
  }
  ''
    makeWrapper ${lib.getExe karakuri} $out/bin/karakuri --set KARAKURI_LIBEXEC ${libexec}
  ''
