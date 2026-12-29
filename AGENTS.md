# karakuri

The agent layer on top of herdr: what makes coding agents on one machine work together, apart from herdr itself,
which stays vanilla. Today it is a bash command, `karakuri` (`karakuri.sh`), with eight subcommands in `libexec/`:
`karakuri fanout` (`fanout.sh`), which spreads an effort's prepared work into herdr tabs, one role per ticket, after
the effort's orchestrator and the machine's resources agent when they are not live,
`karakuri resume` (`resume.sh`, which runs `fanout.sh --own-offers`, then `fanout.sh --resume`: fanout's own resume
step), which brings back the agents a reboot or a killed process left as bare shells in those tabs and the Claude
sessions of a person's own tabs, `karakuri slot` (`slot.sh`), the shared semaphore agents take before a heavy job, `karakuri msg` (`msg.sh`), which
sends a message to an effort's orchestrator, the machine's resources agent or another agent's terminal, `karakuri done`
(`done.sh`), an agent's last step, which tells its orchestrator and ends its own terminal and tab, `karakuri handoff`
(`handoff.sh`), which hands an agent's work to a fresh Claude session in a new tab, `karakuri session-label`
(`session-label.sh`), the Claude Code hook that labels a herdr terminal with the Claude session it runs, and `karakuri trust-clone`
(`trust-clone.sh`), which starts an agent past its trust dialog and pins a new Claude session to its herdr-core
terminal; and a Nix flake (`nix/`) with its
packages (`karakuri`, the aliases `herdr-fanout` and `agent-slot`, each a package of its own, and `herdr-core`, the
declared core: upstream's release binary pinned by its release's manifest, `nix/herdr-core/`), a home-manager module
that puts the command and the aliases chosen on an account's PATH, with `core.enable` the declared core and the
user unit that starts it at boot, and with `resume.enable` the user unit that runs `karakuri resume` after it
(`nix/home-manager.nix`), and a NixOS module with the machine-wide bounds that keep
agents behind the machine's own services (`nix/nixos.nix`: the user managers' `app.slice` and the nix-daemon), and the
Claude Code managed-settings drop-in that runs `karakuri session-label`. The
agents' text is in `share/`: the role templates (`share/templates/<role>.md`: `hitl`, `researcher` and
`implementer`, which `karakuri fanout` starts, the two critics, `orchestrator` and `resources`), which the
home-manager module writes into
herdr-core's templates folder, and the `## karakuri` section of the agents' instructions (`share/agents.md`), which it
exposes for the machine to place; both name the person the agents work for as `@user@`. `README.md` says how a
machine uses it, and `GLOSSARY.md` holds the vocabulary.

The rest of the agent layer is meant to land here next; each change implements
a GitHub issue, read it before changing behaviour.

## Related repos

- Depends on: `eff3ct0/assay`, whose devenv module (the devenv input `assay`) runs this repo's checks.
- Used by: NixOS and home-manager configurations, through `nixosModules.default`, `homeManagerModules.default` and the
  packages (`karakuri`, `herdr-fanout`, `agent-slot`, `herdr-core`). They are named generically on purpose: karakuri is public, and the configurations that use it may be
  private. What they rely on:
  - the modules' options: `programs.karakuri.{enable,package,aliases,userName,roles.enable,resume.enable}`,
    `programs.karakuri.core.{enable,package}`, the read-only `programs.karakuri.agentsDoc` and
    `programs.karakuri.finalPackage`, and
    `karakuri.resources.appSlice` and
    `karakuri.resources.nixDaemon.{maxJobs,cores,cpuSchedPolicy,ioSchedClass,ioSchedPriority,unit}`, and
    `karakuri.claudeCode.sessionLabels.{enable,package}`, each of which writes nothing while unset or false; the last
    writes `/etc/claude-code/managed-settings.d/karakuri.json`, which runs `karakuri session-label` on
    `SessionStart`, `UserPromptSubmit`, `Stop`, `StopFailure` and `SessionEnd`;
  - the labels `karakuri session-label` writes on its terminal (`karakuri.claude.session`, `.cwd`, `.bypass`,
    `.turn`, `.proc`) and those it removes (`karakuri.claude.offered`, `karakuri.claude.stuck`); and what the own-tab
    pass of `karakuri resume` and `karakuri fanout` does with them: the labels it writes (`karakuri.claude.offered`,
    `.resumed`, `.stuck`, `.turn=resuming`, `herdr.seen`), the line it puts on a zsh prompt (`print -z`) or types
    into the shell (` cd <folder> && claude [--dangerously-skip-permissions] --resume <session> [<message>]`), and
    its report lines;
  - `karakuri msg`: its exit codes (3 when no addressee is live, 1 for any other failure), the labels it reads
    (`karakuri.role`, `karakuri.effort`, `herdr.space`, `herdr.tab`) and the prefix it sends
    (`[from <space>/<tab> <role>]`);
  - `karakuri done [<report>]`: its refusals (the `resources` role; anything uncommitted, or commits on no remote, in
    the git working tree it runs in) and exit codes, the labels it reads (`karakuri.role`, `karakuri.effort`,
    `karakuri.ticket`), the message it sends through `karakuri msg orchestrator` (`<ticket>: done, <report>`), the
    refill it runs with none live (`karakuri fanout` with no arguments), and that it takes its terminal out of the
    `herdr-app` document and ends and removes it;
  - `karakuri handoff <summary file> [--name <tab name>]`: its refusals (a terminal with an hc parent; a role tab's
    working tree with anything uncommitted, or commits on no remote; a role with no herdr-core template; an empty or
    unreadable summary, or one over 100000 bytes) and exit codes (2 on misuse, 1 for any other failure), the labels it
    reads (`herdr.space`, `karakuri.claude.bypass`, `karakuri.claude.proc`,
    `karakuri.role`, `.ticket`, `.effort`, `.prompt`) and writes on the new terminal (`herdr.space`, `herdr.tab`,
    `herdr.seen`, and a role tab's `karakuri.*` four, which it takes off the caller), the command an own tab's new
    terminal runs (`karakuri trust-clone claude [--model <model>] [--dangerously-skip-permissions] -- <summary>`), a role
    tab's first task (what `karakuri fanout --task` prints for the caller, a line saying a session handed off, the
    summary), the new tab's place
    and name in the `herdr-app` document (right after the caller's, `--name` or the caller's name with ` →`, an
    orchestrator's and the resources agent's keeping theirs), the
    message it sends through `karakuri msg orchestrator` (`<ticket>: handed off to <tab> (<terminal>)`), its output
    (`handed off to <space> / <tab> (<terminal>)` first), and that a role tab's caller then leaves the document and
    ends as with `karakuri done`;
  - `karakuri fanout --task <terminal>`: the task fanout gives the role of a terminal it started, built from its
    labels as fanout builds it, which `karakuri handoff` puts before a role's summary;
  - the commands `karakuri fanout`, `karakuri resume` and `karakuri slot`, and the aliases `herdr-fanout` and
    `agent-slot`, which print their own names: their options, output, exit codes, the labels they write (herdr's
    `herdr.space`, `herdr.tab` and `herdr.seen`, and `karakuri.effort`, `karakuri.ticket`, `karakuri.role`,
    `karakuri.prompt`, `karakuri.stuck` and `karakuri.stuck.comment`), the `herdr-app` document, the `gh` claims and the comments on tickets
    whose tab cannot come back, the line typed into a recovery shell (`cd <folder> && exec <role command> --resume
    <session> <message>`, the message naming the person as the package's `userName`, or `KARAKURI_USER_NAME`), the
    user unit `karakuri-resume`, the role templates `karakuri fanout` starts by name (`hitl`, `researcher`,
    `implementer`, and outside its caps `orchestrator` and `resources`), the tabs `orchestrator` (in the effort's
    space) and `resources` (in the space `karakuri`), its lock (`$XDG_RUNTIME_DIR/karakuri-fanout.lock`), the slot folder
    (`~/.local/state/agent-slots`, `AGENT_SLOT_DIR`), its `capacity` file and `AGENT_SLOT_HELD`;
  - `karakuri trust-clone <agent command…>`: the clones it trusts (`<root>/<owner>/<repo>` and their worktrees, the
    root being `KARAKURI_GIT_ROOT` or `~/git`), the entry it merges into Claude Code's global file
    (`$CLAUDE_CONFIG_DIR/.claude.json`, else `~/.claude.json`) under Claude's lock, the `-c` it gives `codex`, the
    terminal label `karakuri.claude.session` and the `--session-id` it gives a new Claude session, and that it `exec`s
    the command;
  - the declared core: the package `herdr-core` (`bin/herdr-core` and `bin/hc`, at the version of
    `nix/herdr-core/manifest.json`), and the user unit `herdr-core` that `programs.karakuri.core.enable` writes. A
    core bump is a new manifest here, which a machine gets by moving its `karakuri` input; the manifest is never
    older than any core a consuming machine runs, since saved state only moves forward;
  - the role templates' names (`hitl`, `researcher`, `implementer`, `critic-codex`, `critic-claude`, `orchestrator`,
    `resources`), their `command`
    lines and bodies, and the section's text, which a machine's own checks may hold;
  - `grove` on the PATH of whoever runs `karakuri fanout`. karakuri brings herdr-core: `karakuri fanout`,
    `karakuri msg`, `karakuri done`, `karakuri handoff`, `karakuri trust-clone` and `karakuri session-label` run the declared core, a runtime input of their scripts.
- It drives herdr-core (its CLI and its `herdr-app` document) and `gh`, and is driven by Claude Code (its hook input,
  `CLAUDE_PID`, `CLAUDE_CODE_ENTRYPOINT` and its managed-settings drop-ins), none of them repos of ours, and packages
  herdr-core's release binary from `releases.herdr.dev`. `karakuri trust-clone` writes into Claude Code's global file
  through Claude's own lock (`<file>.lock`, a directory, stale after 10 s): an undocumented protocol, which
  `test/trust-clone.sh` checks against the Claude Code of the `nixpkgs-unstable` input.

## Run

- `nix run . -- <command>`, or `./karakuri.sh <command>` from this checkout, with jq, gh, flock and herdr-core on the
  PATH (`nix develop` brings them).
- Try `karakuri fanout` without touching anything: `--dry-run`. Try `karakuri slot` without the machine's slots:
  `AGENT_SLOT_DIR=$(mktemp -d) ./karakuri.sh slot status`. `karakuri trust-clone` writes the account's real Claude
  Code file: try it with `CLAUDE_CONFIG_DIR` and `KARAKURI_GIT_ROOT` in scratch folders, as its test does.
- `nix build .#karakuri` builds the command; `nix build .#herdr-fanout .#agent-slot` the aliases; `nix build
  .#herdr-core` the declared core.
- Bump the declared core: `nix develop -c nix/herdr-core/update.sh`, which moves the pin only forward; README.md,
  "The declared herdr-core". `.github/workflows/update-herdr-core.yml` runs it every night and pushes the bump,
  `herdr-core <version>`, straight to `main` once `nix flake check` passes with it.

## Test

- `devenv test`: what CI runs (`.github/workflows/check.yml`): assay's checks, among them shellcheck and shfmt over
  every shell file, nixfmt, statix, deadnix, `nix flake check`, and `bats test` under kcov with coverage of the
  branch's new lines. While working, `devenv shell -- assay check [--fast] [<check>...]`.
- `nix develop -c bats test`: the suite from this checkout.
  - `test/cli.bats`: the subcommands, and the aliases under their own names.
  - `test/fanout.bats` runs `test/fanout.sh`, which runs `libexec/fanout.sh` against a real herdr-core (the one on the
    PATH: the declared core, which `nix develop`, devenv and `nix flake check` put there) started in scratch folders,
    with fake `gh`, `grove`, role templates and agents, the orchestrator and the resources agent among them, and runs
    `libexec/msg.sh` between the tabs it starts. It never touches a live core: it aborts unless the core's socket is
    under its scratch folder.
  - `test/resume.bats` runs `test/resume.sh`, which runs `libexec/resume.sh` and `libexec/fanout.sh` the same way
    across a restart of that scratch core and a killed agent, orchestrators and the resources agent included, with
    fake `gh`, `claude`, `codex` and `karakuri trust-clone`. `KARAKURI_RESUME_WATCH` shortens the 60 s a resumed agent has to report.
  - `test/session-label.bats` runs `test/session-label.sh`: a stand-in `claude` runs the hook inside the terminals
    of a real herdr-core started in scratch folders, as `test/fanout.sh` starts it, for each event and each way
    Claude ends. Under kcov, the hook's trace goes through a file, since the core's terminals do not inherit kcov's
    pipe.
  - `test/own-tabs.bats` runs `test/own-tabs.sh`, which runs `libexec/resume.sh` and `libexec/fanout.sh` the same
    way, with a fake `gh`, on own tabs in zsh where the stand-in `claude` (`test/standin-claude.sh`, which
    `test/session-label.sh` uses too) runs the real hook: Claudes lost by SIGKILL or a restart of the core, one
    suspended with Ctrl+Z, GitHub down (for `karakuri resume` and for a `karakuri fanout` run), and a label the
    core refuses to write (through a stand-in `herdr-core` first on the scripts' PATH). The own tabs' shell is zsh, on the PATH of the suite.
  - `test/msg.bats` runs `test/msg.sh`, which runs `libexec/msg.sh` against a real herdr-core started in scratch
    folders, as `test/fanout.sh` starts it, with stand-in agents that report a status to the core as agents do.
  - `test/done.bats` runs `test/done.sh`, which runs `libexec/done.sh` against a real herdr-core started in scratch
    folders, the same way, with the real `libexec/msg.sh` beside it, a stand-in for `libexec/fanout.sh` that records
    the refills, and scratch git repos for the working trees it checks.
  - `test/handoff.bats` runs `test/handoff.sh`, which runs `libexec/handoff.sh` against a real herdr-core started in
    scratch folders, the same way, with the real `libexec/msg.sh` and `libexec/fanout.sh` beside it (a fake `gh` for
    the effort fanout reads to build a role's task), an hc child it must refuse, a stand-in `karakuri` that an own tab's
    new terminal runs (it records its arguments, so the summary is checked byte for byte), stand-in role templates and
    agents, and a scratch git repo for the working tree a role tab checks. `KARAKURI_HANDOFF_WATCH` shortens the 60 s
    a new own-tab agent has to report.
  - `test/slot.bats` runs `test/slot.sh` with `AGENT_SLOT_DIR` in a scratch folder, once as `karakuri slot` and once
    as `agent-slot`.
  - `test/trust-clone.bats` runs `test/trust-clone.sh` through `karakuri trust-clone`, with a scratch root, clone,
    worktree and `CLAUDE_CONFIG_DIR`, fake `claude` and `codex`, and a real herdr-core started in scratch folders as
    fanout's test does. Its last cases run the real Claude Code on the PATH (unfree: the `nixpkgs-unstable` input's in
    `nix develop` and `nix flake check`, devenv's nixpkgs' in `devenv test`): it starts in the Nix build sandbox without network or login, and herdr-core
    reports whether it stopped at the trust dialog; the test's header says more.
  - `test/herdr-core-update.bats`: `nix/herdr-core/update.sh` against fake releases (`file://` URLs) and a copy of
    the pin.
  - New behaviour gets a case there; a fake grows with any new `gh` or herdr-core call.
- `nix flake check`: the suite against the built packages (`KARAKURI_BIN`), shellcheck, and both modules evaluated on
  sample machines (`nix/checks.nix`): each option writes its setting, with none set the machine is as without the
  module, the account gets the aliases it chose, `core.enable` and `resume.enable` write their units exactly,
  the core being the manifest's version, and the templates and the section are rendered with the name given
  (`share/`'s text has its check there, not in bats).

Keep everything generic: no machine names, people, secrets or absolute paths outside test fixtures. A machine's values
(its bounds, its account) live in its own configuration.
