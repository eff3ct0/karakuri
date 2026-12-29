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
  # The person the agents work for, as a resumed hitl tab names them (@user@ in fanout.sh); home-manager's
  # programs.karakuri.userName sets it.
  userName ? "the person you work for",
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
    text = builtins.replaceStrings [ "@user@" ] [ (lib.escapeShellArg userName) ] (
      builtins.readFile ../libexec/fanout.sh
    );
  };
  # resume runs fanout.sh beside it in libexec/, after waiting for GitHub.
  resume = writeShellApplication {
    name = "resume.sh";
    runtimeInputs = [
      coreutils
      gh
    ];
    text = builtins.readFile ../libexec/resume.sh;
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
  # A Claude Code hook: it never fails Claude, so no errexit, nounset or pipefail (exit 2 from UserPromptSubmit would
  # block the prompt). herdr-core is the declared core, as fanout's is.
  sessionLabel = writeShellApplication {
    name = "session-label.sh";
    runtimeInputs = [
      coreutils
      jq
      herdr-core
    ];
    bashOptions = [ ];
    text = builtins.readFile ../libexec/session-label.sh;
  };
  # msg finds its addressee and sends through the declared core, as fanout does.
  msg = writeShellApplication {
    name = "msg.sh";
    runtimeInputs = [
      coreutils
      jq
      herdr-core
    ];
    text = builtins.readFile ../libexec/msg.sh;
  };
  # done checks its working tree with git and ends its terminal through the declared core; it runs msg.sh and
  # fanout.sh from the folder karakuri gives it.
  done = writeShellApplication {
    name = "done.sh";
    runtimeInputs = [
      coreutils
      git
      jq
      herdr-core
    ];
    text = builtins.readFile ../libexec/done.sh;
  };
  # handoff checks a role tab's working tree with git, starts the new agent and ends its own terminal through the
  # declared core, as done does; it runs msg.sh and fanout.sh (for a role's task) from the folder karakuri gives it.
  handoff = writeShellApplication {
    name = "handoff.sh";
    runtimeInputs = [
      coreutils
      git
      jq
      herdr-core
    ];
    text = builtins.readFile ../libexec/handoff.sh;
  };
  libexec = linkFarm "karakuri-libexec" {
    "done.sh" = lib.getExe done;
    "fanout.sh" = lib.getExe fanout;
    "handoff.sh" = lib.getExe handoff;
    "msg.sh" = lib.getExe msg;
    "resume.sh" = lib.getExe resume;
    "slot.sh" = lib.getExe slot;
    "trust-clone.sh" = lib.getExe trust-clone;
    "session-label.sh" = lib.getExe sessionLabel;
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
    passthru = {
      inherit
        done
        fanout
        handoff
        msg
        resume
        sessionLabel
        slot
        trust-clone
        userName
        ;
    };
    meta = {
      description = "The agent layer on top of herdr: spreading tickets into herdr tabs by role and resuming them, messages between agents, agents ending their own tabs or handing their work to a fresh session, a shared slot semaphore, and starting agents past their trust dialog";
      license = lib.licenses.mit;
      mainProgram = "karakuri";
    };
  }
  ''
    makeWrapper ${lib.getExe karakuri} $out/bin/karakuri --set KARAKURI_LIBEXEC ${libexec}
  ''
