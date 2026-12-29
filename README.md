# karakuri

The agent layer on top of [herdr](https://herdr.dev/): how coding agents on one machine share the work and the
machine. herdr hosts the terminals and the agents; karakuri adds what is ours, so that herdr stays vanilla and
replaceable. The name is the Edo-period mechanical automata, からくり.

## What it has today

- **`karakuri fanout [<effort>]`**: spreads an effort's prepared work, a GitHub map's frontier (its open sub-issues
  with no open blocker and no assignee), into herdr tabs in the effort's own space: one tab per ticket that has a
  role, named `#<n> <title>`, each ticket claimed first and its role's herdr-core template started on it (`hitl`,
  `researcher` or `implementer`, from its `wayfinder:<type>` or `ready-for-agent` label). It labels each terminal
  `karakuri.effort`, `karakuri.ticket`, `karakuri.role` and, given `--prompt`, `karakuri.prompt`, so that run with no
  arguments from one of the effort's tabs it refills the effort, and it writes the space and the named tabs into
  herdr-core's `herdr-app` document, so the Herdr app shows them without doing anything. `researcher` and
  `implementer` start only while fewer than `--max-working` agents are working, no role opens past the
  `--max-agents` sessions alive, and every run first brings back the lost Claude sessions of your own tabs, then sweeps
  the tabs of closed tickets whose agent has been quiet for an hour, then resumes its effort's lost agents as
  `karakuri resume` does. Before the tickets, outside both caps, it starts the effort's **orchestrator** (the tab
  `orchestrator` of the effort's space, the agent you talk to for the effort) when the effort has no live one, and the
  machine's **resources agent** (the tab `resources` of the space `karakuri`) when none is live; neither while the one
  it just resumed has yet to come up. The working roles tell their orchestrator through `karakuri msg` when they
  finish, and it refills the effort; with none live, they refill it themselves. `karakuri fanout --help` has the rest.
- **`karakuri resume`**: brings back the agents of the role tabs that a reboot (a restart of herdr-core) or a killed
  agent left as a bare shell, in every effort. It types the role's own command with `--resume <session>` (the
  session `karakuri trust-clone` pinned and labelled) and one line saying what happened into that shell, so the tab,
  its address and its place in the app stay as they were. Only tabs whose ticket is open and still assigned to you
  come back, `hitl` ones without limit and the others within `--max-working`; a bare shell whose ticket is closed or
  no longer yours is ended. A tab that cannot come back (no role or session recorded, a role that is not Claude Code,
  a folder that is gone, an agent that exits at once or sits silent at a screen) gets the label
  `karakuri.stuck=<cause>` and one comment on its ticket (a comment GitHub refuses is posted by a later run), and its
  ticket stays claimed for you to decide. Orchestrator tabs come back while their effort is open, the resources tab
  always, both without limit; an orchestrator's comment goes on its effort, and the resources agent gets none. It
  waits up to 15 minutes for GitHub
  first. Before that wait, and again after it, it brings back the Claude sessions of your own tabs (the tabs you
  opened), which `karakuri session-label` labels: one lost while idle is only offered, its resume command left on its
  zsh prompt for your Enter, so that no idle Claude starts again on its own; after the wait, one lost during a turn is
  resumed in its shell, told what happened, at most once per boot. One that cannot come back is labelled
  `karakuri.claude.stuck=<cause>` and offered, never tried again. `karakuri resume --help` has the rest.
- **`karakuri slot run [-l <label>] -- <cmd>`**: waits for one of the machine's slots and runs a heavy job holding
  it (`flock`, freed by the kernel when the job ends, however it ends); `karakuri slot status` shows who holds each.
  The capacity is a number in `~/.local/state/agent-slots/capacity` (4 when missing), which whoever watches the
  machine may change while jobs run.
- **`karakuri msg <orchestrator|resources|<terminal>> <text>`**: from an agent's herdr terminal, a message to the
  orchestrator of its effort (or of its space), to the machine's resources agent, or to a terminal, prefixed with
  `[from <space>/<tab> <role>]`. It finds them by their labels (`karakuri.role`, `karakuri.effort`, `herdr.space`), and
  sends only to a live agent: with none, it says so, sends nothing and exits 3.
- **`karakuri done [<report>]`**: an agent's last step once its work is done. It refuses while the git working tree it
  runs in has anything uncommitted or unpushed; then it tells the orchestrator of the agent's effort through
  `karakuri msg` (with none live, it refills the effort itself with `karakuri fanout`), takes the agent's tab out of
  the `herdr-app` document and ends its terminal, so finished agents leave the list. The resources agent never runs it.
  The role templates end with it; the sweep of closed tickets' quiet tabs stays for agents that die or forget.
- **`karakuri handoff <summary file> [--name <tab name>]`**: an agent near the end of its context window hands its
  work to a fresh Claude session in a new herdr tab, placed right after its own in its space and started in its
  folder, whose first message is the summary file's content (read by the command, never through a shell). From an own
  tab, the caller stays open and the new tab runs `karakuri trust-clone claude`, on the `--model` the caller's Claude
  was started with and with `--dangerously-skip-permissions` when the caller's session runs with it
  (`karakuri.claude.proc`, `karakuri.claude.bypass`). From a role tab, the new tab runs the role's template, its task
  being what `karakuri fanout` gives that role (`karakuri fanout --task`: the ticket's skill, the slot rule and the
  standing words; an orchestrator's effort and words) followed by the summary, and takes over `karakuri.role`,
  `.ticket`, `.effort` and `.prompt`, the
  effort's orchestrator is told (`<ticket>: handed off to <tab> (<terminal>)`), and the caller ends and leaves the
  `herdr-app` document as with `karakuri done`, so that fanout and resume see one tab per ticket; it refuses, as
  `karakuri done` does, while the caller's working tree has anything uncommitted or unpushed. The new tab is named
  `--name`, else the caller's tab name followed by ` →`; an orchestrator's and the resources agent's keep the name
  their role is known by. A terminal with an hc parent (a critic, a helper its parent waits on) never hands off.
- **`karakuri trust-clone <agent command…>`**: starts an agent past its trust dialog. In a clone
  `~/git/<owner>/<repo>`, or one of its worktrees, it trusts the clone for `claude` (merging the clone's
  `hasTrustDialogAccepted` into Claude Code's global file, under Claude's own lock) or for `codex` (a `-c` table on its
  command line), then `exec`s the command. In a herdr-core terminal, a new Claude session gets an id of its own, which
  labels the terminal (`karakuri.claude.session`) so the session can be resumed. `KARAKURI_GIT_ROOT` moves the root;
  `karakuri trust-clone --help` has the rest. A clone is trusted the first time an agent starts there through it,
  without anyone reviewing its `.claude/` settings, hooks or MCP servers: it is meant for clones of your own work.
- **The declared herdr-core** (home-manager module, `programs.karakuri.core.enable`): upstream's own release binary,
  pinned by its release's manifest, on the account's PATH, and a user unit that starts it at boot and moves an older
  running core onto it after a bump, keeping every terminal. See [The declared herdr-core](#the-declared-herdr-core).
- **Role templates** (home-manager module, `programs.karakuri.roles.enable`): `hitl`, `researcher`, `implementer`,
  `critic-codex`, `critic-claude`, `orchestrator` (the agent a person talks to for one effort) and `resources` (the one
  agent that watches the machine, which orchestrators ask before they spread) in `~/.config/herdr-core/templates/`,
  which `hc templates` lists. `karakuri fanout` starts the first three on tickets, and the orchestrator and the
  resources agent. A change's author starts its critic from the other model vendor's template, as its `hc` child;
  the critic runs the checks and writes its verdict, prose and one JSON object, to a file.
- **The resume at boot** (home-manager module, `programs.karakuri.resume.enable`): the user unit `karakuri-resume`,
  which runs `karakuri resume` right after the `herdr-core` unit. `journalctl --user -u karakuri-resume -b` shows
  what it did.
- **The agents' section** (`programs.karakuri.agentsDoc`, read-only): the `## karakuri` text for the machine to put
  into its agents' instructions: what herdr-core and `hc` are, when and how to spread prepared work with
  `karakuri fanout`, what to do after spreading, the orchestrators, the resources agent, `karakuri msg` and
  `karakuri handoff`, what to do without herdr, and the helpers an agent may start.
- **`karakuri session-label`**: a Claude Code hook that keeps each herdr terminal labelled with the Claude session
  in its foreground (`karakuri.claude.session`, its folder, its bypass flag, whether a turn is in progress, and which
  process runs it), and clears those labels when the person ends Claude (`/exit`, Ctrl-C or Ctrl-D). A terminal that
  keeps them while that process is gone held a Claude that was lost to a reboot or a kill. It acts only for the
  terminal's own interactive Claude, never starts a herdr-core, and never fails Claude. The NixOS module runs it.
- **Resource bounds** (NixOS module): settings for the user managers' `app.slice`, where herdr-core's terminals and
  rootless Docker run, and for the nix-daemon, whose builds run outside it.

## On a machine

`flake.nix`:

```nix
inputs.karakuri = {
  url = "github:eff3ct0/karakuri";
  inputs.nixpkgs.follows = "nixpkgs";
  inputs.nixpkgs-unstable.follows = "nixpkgs-unstable"; # only its tests' Claude Code
  inputs.home-manager.follows = "home-manager";
};
```

The NixOS configuration:

```nix
{ inputs, pkgs, ... }:
{
  imports = [ inputs.karakuri.nixosModules.default ];

  # Each setting is the machine's own; unset, the module writes nothing.
  karakuri.resources = {
    appSlice = {
      MemoryHigh = "12G";
      MemoryMax = "16G";
      CPUWeight = 50;
      IOWeight = 50;
    };
    nixDaemon = {
      maxJobs = 4;
      cores = 4;
      cpuSchedPolicy = "batch";
      ioSchedClass = "best-effort";
      ioSchedPriority = 7;
      unit = {
        CPUWeight = 50;
        IOWeight = 50;
        MemoryHigh = "10G"; # throttles builds; a MemoryMax would kill them
      };
    };
  };

  # karakuri session-label on every Claude Code session, as /etc/claude-code/managed-settings.d/karakuri.json.
  karakuri.claudeCode.sessionLabels.enable = true;

  # The account the agents run as: `karakuri`, and by default both aliases; the declared herdr-core, started at boot.
  home-manager.users.<account> = {
    imports = [ inputs.karakuri.homeManagerModules.default ];
    programs.karakuri = {
      enable = true;
      core.enable = true;
      # The person the agents work for, as the templates, the section and a resumed hitl tab name them.
      userName = "Alice";
      roles.enable = true;
      # Bring back the role tabs' agents at boot.
      resume.enable = true;
    };
    # The section goes where the machine keeps its agents' instructions, for instance grove's:
    # programs.grove.extraAgentsDoc = lib.mkAfter config.home-manager.users.<account>.programs.karakuri.agentsDoc;
  };
  # The declared core on every PATH too, so that the Herdr app's ssh line finds it first.
  environment.systemPackages = [ inputs.karakuri.packages.${pkgs.stdenv.hostPlatform.system}.herdr-core ];
}
```

An alias can go elsewhere instead, such as on every account's PATH:

```nix
home-manager.users.<account>.programs.karakuri.aliases = [ "agent-slot" ];
environment.systemPackages = [
  # Built from the account's karakuri (finalPackage), so that a hitl tab it resumes names the person too.
  (inputs.karakuri.packages.${pkgs.stdenv.hostPlatform.system}.herdr-fanout.override {
    karakuri = config.home-manager.users.<account>.programs.karakuri.finalPackage;
  })
];
```

`karakuri fanout` also needs `gh` (logged in) and `grove` on the account's PATH; karakuri brings neither. It brings
herdr-core: `karakuri fanout` and `karakuri trust-clone` run the declared core, whether or not `core.enable` is set.
The role templates `karakuri fanout` starts are written by `roles.enable`.

## The declared herdr-core

The **declared core** is the herdr-core this flake pins: the package `herdr-core`, upstream's static release binary
(byte-identical to the one herdr's installer downloads), with `bin/herdr-core` and `bin/hc`. The **installer's copy**
is the `~/.local/bin/herdr-core` (and `hc` beside it) that herdr's installer wrote, and that the Herdr app's Update
button rewrites.

- **The pin** is the release's own manifest, `https://releases.herdr.dev/core/<version>/manifest.json`, kept verbatim
  as `nix/herdr-core/manifest.json`; `nix/herdr-core/package.nix` reads the version and the system's archive URL and
  SHA-256 from it.
- **`programs.karakuri.core.enable`** puts it in the account's packages and writes the user unit `herdr-core`: a
  oneshot that stays active, wanted by `default.target`, so the account's user manager (with lingering, at boot) runs
  `herdr-core server start` and then `herdr-core update --version <pinned version>`, both through `zsh -c`, so the
  core gets the variables an ssh login gives it. The core itself runs in its own transient units, as when the app
  starts it over ssh, and the app's `connect` adopts it. The first line leaves a running core alone; the second
  moves an older running core onto the declared one, keeping every terminal, and does nothing when the running core
  is that version or newer. home-manager's activation restarts the unit when the package changes (`systemd.user.startServices`,
  on by default), which is how a bump reaches a running core. The unit has no `ExecStop`: stopping or restarting it never stops the core.
- **On every PATH**: put the package in the machine's `environment.systemPackages` too. The app's ssh line runs
  `command -v herdr-core` first and falls back to `~/.local/bin/herdr-core`, and a non-interactive ssh session's PATH
  has the system's profile and the account's, not `~/.local/bin`.

### Never press Update for this machine

In the Herdr app, **never press Settings → Machines → Update for a machine whose core is declared.** The button shows
whenever that machine's core is older than the laptop's, which happens for a while after each release, since the
laptop's own core updates itself. It writes the installer's copy into `~/.local/bin` and restarts the core from there,
racing the declared core on the PATH: either may come back, and a newer core left running may write state an older
declared core then has to start on after a reboot. Within one protocol generation an older machine keeps working; a
new generation is followed by bumping the pin, not by the button.

### Removing the installer's copy, once

After the first switch with `core.enable`, on the machine, as the account:

1. `hc server status`: if it does not report `installed_by: "nix"` (a pin at the running version does not restart the
   core), run `herdr-core server restart` from the PATH first: a planned restart, which keeps every terminal.
2. `rm ~/.local/bin/herdr-core ~/.local/bin/hc`. karakuri does not manage `~/.local/bin`.
3. `systemctl --user status herdr-core` shows the unit active (exited). At the next reboot the core is up before any
   laptop connects.

### Bumping the pin

Replace `nix/herdr-core/manifest.json` whole with the new release's manifest (`core/latest.json` names the newest),
never with one older than a core a consuming machine runs: saved state only moves forward, and an older core must not
start on state a newer one wrote. `nix flake check` then builds the core and runs `karakuri fanout`'s test against it.
A machine gets the bump by moving its `karakuri` input.

### The nightly bump

Every night `.github/workflows/update-herdr-core.yml` moves the pin to herdr's latest release and pushes it to this
repo's `main` with no pull request, only if `nix flake check` passes with it, so that a consuming machine follows the
laptop's core within a night or two. It runs at 22:00 UTC, before a consuming configuration's own nightly update of its
inputs; that update is the second gate, since it moves the `karakuri` input only when the machine builds with it.

- **The script**, `nix/herdr-core/update.sh`, is the same one a person or an agent runs by hand. It reads
  `core/latest.json` and moves only forward: a release older than the pin is ignored, and the pin's own version
  changes nothing. A newer release has its manifest, `core/<version>/manifest.json`, written over the pin verbatim,
  and the commit message printed on stdout.
- **By hand**, from a checkout: `nix develop -c nix/herdr-core/update.sh > message`; if it printed something,
  `nix flake check`, then `git commit -F message nix/herdr-core/manifest.json`. `workflow_dispatch` runs the workflow
  at any time: `gh workflow run update-herdr-core.yml -R eff3ct0/karakuri`.
- **The commits** on `main` are `herdr-core <version>`, with the release's notes as the body, rebased onto `main`
  before the push.
- **A new protocol generation** is followed like any release, never held back: a machine held back would be cut off
  once the laptop's app moves to it. The commit's subject names it, `herdr-core <version> (protocol generation <n>)`:
  that day, update the Herdr app on the laptop, so that it speaks the generation the machines' cores move to that
  night.

## The old names

`herdr-fanout` and `agent-slot` are aliases of `karakuri fanout` and `karakuri slot`, packages of their own that print
their own names, so running agents, the briefs they hand on and the instructions that name them keep working.
`karakuri fanout`'s default prompt, the agents' instructions and the role templates now name `karakuri fanout` and
`karakuri slot`; the aliases stay for two weeks after a machine applies that change, so that briefs written before it
have finished. Their removal is a pull request of its own.
