# karakuri

The words karakuri's commands and documents use.

**Map**:
A GitHub issue whose sub-issues are the tickets of one effort; any parent issue works.

**Frontier**:
A map's open sub-issues with no open blocker (GitHub's native blocking) and no assignee, in the map's order: what
`karakuri fanout` opens tabs for.

**Effort**:
One body of prepared work: a map and its tickets. Its **prepared work** is its frontier.

**Role table**:
Which role works a ticket, from its label: `hitl` a wayfinder grilling or prototype ticket, with the person in its
tab; `researcher` a research ticket, and `implementer` a task ticket or a `ready-for-agent` issue, both unattended. A
ticket the table gives no role gets no tab.

**Spreading**:
Running `karakuri fanout <effort>`: one tab per frontier ticket that has a role, in the effort's own space.

**Refill**:
`karakuri fanout` with no arguments, run from one of an effort's tabs: it spreads what the effort's frontier holds by
then, with the words the first spread was given. The effort's orchestrator runs it once a tab tells it its ticket is
done; a tab runs it itself only when no orchestrator is live.

**Sweep**:
What every run of `karakuri fanout` (and `karakuri resume`) does first: the tabs of closed tickets whose agent has
been idle or done for an hour end and leave the `herdr-app` document, and so do recovery shells whose ticket is closed
or no longer assigned to you, at once. An orchestrator's ticket is its effort.

**Recovery shell**:
What herdr-core leaves in a kept terminal whose program is gone, after a restart of the core (a reboot) or a lost
process: the terminal keeps its address, labels, folder and tab, and runs a bare shell where the agent was.

**Resume**:
Bringing a role tab's agent back into its recovery shell, on the Claude session it had (`karakuri resume`, and the
first step of every `karakuri fanout` run for its effort). A tab that cannot come back is **stuck**: its ticket gets
one comment and stays claimed, and its terminal the label `karakuri.stuck` (with `karakuri.stuck.comment=pending`
until that comment is posted: every later run tries it again).

**Own tab**:
A herdr tab a person opened, not karakuri: no `karakuri.ticket` or `karakuri.role` label. `karakuri session-label`
labels the Claude session it runs (`karakuri.claude.*`); one lost to a reboot or a kill comes back through the
**own-tab pass**, the first step of `karakuri resume` and of every `karakuri fanout` run: resumed when it was lost
during a turn, **offered** when it was lost while idle (its resume command left on its zsh prompt, unrun), and
**stuck** (`karakuri.claude.stuck`) when it cannot come back.

**Claim**:
Assigning a ticket to oneself before its agent starts, so that a second run, by anyone, skips it. A ticket whose agent
did not start is unclaimed again.

**Space** and **tab**:
herdr's: a space groups tabs, and a tab shows terminals. `karakuri fanout` makes them by labelling each agent's
terminal (`herdr.space`, `herdr.tab`) and naming them in herdr-core's `herdr-app` document.

**Effort**:
One body of prepared work with its own tracker artifact (a map): the tickets its tabs work, in its own herdr space.
Its terminals carry it in the label `karakuri.effort`.

**Role**:
What an agent started by karakuri does, from its template in `share/templates/`, and the label `karakuri.role` on its
terminal: `orchestrator`, `resources`, or a working role.

**Orchestrator**:
The agent of one effort that a person talks to: it keeps the effort moving, answers its workers or passes their
questions on, and asks the resources agent before it spreads. One per effort, in the tab `orchestrator` of the
effort's space, which `karakuri fanout` starts first when the effort has no live one.

**Resources agent**:
The one agent of a machine that watches its memory, pressure and slots, answers orchestrators' requests for capacity
and asks them, never workers, to hold heavy work. In the tab `resources` of the space `karakuri`, which
`karakuri fanout` starts when none is live.

**Outside the caps**:
The orchestrators and the resources agent: `karakuri fanout` and `karakuri resume` start them past `--max-agents` and
`--max-working`, and count them against neither.

**Live agent**:
A live herdr-core terminal whose agent reports a status to the core; not the bare shell left in a terminal once its
agent exits. Only a live agent gets a `karakuri msg`.

**Done**:
An agent's last step, `karakuri done`: once its work counts as done, and nothing in its working tree is uncommitted or
unpushed, it tells its orchestrator and ends its own terminal, which closes its tab and ends its session.

**Handoff**:
An agent's move to a fresh session before its context window runs out, `karakuri handoff`: it writes a summary of its
work, and a new Claude session in a new tab, right after its own, carries on from it. A role tab's handoff hands over
its role, ticket and task and ends the old terminal, as done does; an own tab stays open. An hc child never hands off.

**Slot**:
One of the machine's places for a heavy job (a build, a test suite, a container), held as an `flock` for as long as
the job runs.
_Avoid_: lock (the file behind a slot)

**Capacity**:
How many slots the machine has: the number in the slot folder's `capacity` file, 4 when it is missing.

**Role** and **template**:
A role is a kind of agent karakuri starts with its own instructions; its template is the herdr-core file
(`~/.config/herdr-core/templates/<role>.md`) with the command that starts it and, as its body, the instructions,
which open the agent's first message with `Role:`.

**Critic**:
The agent that checks a finished change for its author: a role (`critic-codex`, `critic-claude`) on the other model
vendor's harness, started by the author as its `hc` child. It writes a **verdict**: pass, fail, not applicable or
unrun for each check, with evidence, in prose and as one JSON object, which the author keeps as a git note under
`refs/notes/critic`.

**Alias**:
An old command name kept for a while, which runs a karakuri subcommand and prints the old name: `herdr-fanout`,
`agent-slot`.

**Declared core**:
The herdr-core this flake pins and a machine installs: upstream's release binary, at the version of its release's
manifest (`nix/herdr-core/manifest.json`).

**Installer's copy**:
The `~/.local/bin/herdr-core` (and `hc` beside it) that herdr's installer wrote and the Herdr app's Update button
rewrites; removed by hand once a machine runs the declared core.

**Clone**:
A repository's main checkout under the root, `<root>/<owner>/<repo>` (`~/git` by default). A worktree belongs to the
clone its git common folder lies in, which is how Claude Code and Codex key their trust.

**Trust**:
An agent's record that a clone may run without its trust dialog: `projects["<clone>"].hasTrustDialogAccepted` in
Claude Code's global file, or a `projects` table with `trust_level = "trusted"` for Codex.

**Pinned session**:
A Claude session started with an id `karakuri trust-clone` chose and wrote on its herdr-core terminal
(`karakuri.claude.session`), so that it can be resumed by id rather than by folder.
