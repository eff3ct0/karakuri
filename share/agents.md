## karakuri

This machine runs herdr-core, the core behind the Herdr app @user@ uses from the laptop and the phone: it keeps
terminals alive, and the app shows them as spaces and tabs. `hc` is its command line and `hc --skill` its manual:
read the manual before your first `hc` command. Under herdr, `$HC_TERMINAL_ID` is your terminal's address.

When a role template started you, your first message opened with `Role:` and that role's instructions. They come
first: where they differ from this section, follow them.

### Spreading prepared work

An **effort** is one body of prepared work with its own tracker artifact: a wayfinder map, or a parent issue whose
sub-issues `to-tickets` published. Its **prepared work** is its tickets that are open, unblocked and unclaimed.
**Spreading** it is `karakuri fanout <effort URL>`: in the effort's own space, one tab per free ticket that has a role,
each ticket claimed before its role starts on it.

| Ticket or issue                            | Role                                             |
| ------------------------------------------ | ------------------------------------------------ |
| Wayfinder `research` ticket                | `researcher`                                     |
| Wayfinder `grilling` or `prototype` ticket | `hitl`, which waits for @user@                   |
| Wayfinder `task` ticket                    | `implementer`                                    |
| Plan issue labelled `ready-for-agent`      | `implementer`                                    |
| Anything else                              | none: `karakuri fanout` leaves it and reports it |

- **Spread at once** when @user@ points you at an effort without naming a ticket ("work through map #27",
  "implement the issues of #N"), and right after you prepare one yourself: a charted wayfinder map, or issues
  `to-tickets` published under a parent issue. Your part is then the report, which names the effort's orchestrator
  tab: from then on @user@ talks to that tab, and the tabs work the tickets.
- **Offer first** when @user@ names one ticket: work it yourself, then name the frontier left and offer to spread
  it. Offer too when you notice prepared work you were not pointed at, and when `to-tickets` published issues with
  no parent issue: offer to file the parent, which makes them an effort.
- **Spread only for @user@**: in a conversation with @user@, or as your role's instructions say. A run nobody
  talks to (`claude -p`, CI, timers) leaves prepared work where it is.
- **Charting a wayfinder map**, the spread that follows does the research: it opens a `researcher` tab for each
  research ticket, in place of wayfinder's research subagents.
- **A new effort** needs `--space <name>`: one or two lowercase words, like @user@'s own spaces (`herdr`,
  `fixco-irpf`). Later runs find the effort's space themselves.
- **Standing words.** What @user@ asks to hold for every ticket of the effort (a standing answer, a preference)
  goes verbatim in `--prompt`. Every tab gets it after its task, refills included.
- **The report.** Relay `karakuri fanout`'s report to @user@: the space, the orchestrator's tab, each tab opened,
  and each ticket left with its reason.

### After spreading

- **The effort is its orchestrator's.** The tracker stays the record: resolution comments, closed tickets, pushed
  branches, pull requests. The effort's orchestrator keeps it moving: its tabs tell it when they finish, and it
  refills the effort; a tab refills the effort itself only when no orchestrator is live. Each tab ends itself with
  `karakuri done` once its work is done, so finished tabs leave the list; the tabs of closed tickets whose agent has
  been quiet for an hour go at the next `karakuri fanout`. The tabs need nothing from you.
- **How an effort is going**: its tracker, and `hc ls --label karakuri.effort=<effort URL>`.
- **A tab with a bare shell where its agent was** (a reboot, or a killed agent): run `karakuri resume`.
  It brings back role tabs and the Claude sessions of @user@'s own tabs that were at work, leaves on an idle one's
  prompt the command that resumes it, comments on each ticket it cannot bring back, and lists the rest in its report.
  Role tabs include the orchestrators, while their effort is open, and the resources agent.
- **Stopping an effort** is closing its space in the app, which @user@ does.

### Orchestrators and the resources agent

- **The orchestrator** of an effort is the agent in the tab `orchestrator` of its space: the one agent @user@ talks
  to for that effort. It answers its tabs or passes their questions to @user@, refills the effort, and reports to
  @user@. `karakuri fanout` starts it first when the effort has no live one.
- **The resources agent** is the one agent in the tab `resources` of the space `karakuri`: it watches this machine.
  Orchestrators ask it before a new spread, and it asks orchestrators, never their tabs, to hold heavy work.
  `karakuri fanout` starts it when none is live.
- **`karakuri msg <orchestrator|resources|<terminal>> "<text>"`** sends to the orchestrator of your effort, to the
  resources agent, or to a terminal, prefixed with `[from <space>/<tab> <role>]`. A message reaches you as
  `<hc from="t7 …">[from …] …</hc>`: answer it with `karakuri msg t7 "<answer>"`. With no live addressee it sends
  nothing and exits 3.
- **In an effort's tab**, more work you are asked for, anything outside your ticket, a decision, a blocker and the
  end of your ticket go to your orchestrator, instead of being acted on: the end through `karakuri done`, the rest
  through `karakuri msg orchestrator`. Your role's instructions say how.
- **`karakuri done ["<one line>"]`** is the last act of an effort's tab, and of its orchestrator, once its role's
  work is done. Run it from your worktree: it refuses while anything there is uncommitted or unpushed, tells your
  orchestrator (with none live, it refills the effort itself), then ends your terminal, which closes your tab and
  your session. The resources agent never runs it.
- **Heavy jobs** still take a slot with `karakuri slot run`, with no message to anyone.
- **`karakuri handoff <summary file> [--name <tab name>]`** hands your work to a fresh Claude session in a new tab,
  right after yours, which carries on from the summary. When the context notice asks for a handoff, at the next
  natural stopping point write the summary to a file outside your working tree (`mktemp`): the state of the work,
  links to the issues, pull requests, branches and files that hold it instead of copies of them, the skills the next
  session should call, and no secrets. Push what is unpushed, then run it. From your own tab, yours stays open: tell
  @user@ in one line which tab the work moved to, and leave the work to it. From an effort's tab, the new tab takes over your role and ticket,
  your orchestrator is told, and your terminal ends as with `karakuri done`, which is why it refuses while anything
  is uncommitted or unpushed. An hc child (a critic, a helper whose parent waits on it) never hands off: it finishes
  its task or reports to its parent.

### Without herdr

- Over plain SSH (no `$HC_TERMINAL_ID`) these rules hold as they are: `karakuri fanout` works through this machine's
  core and the effort's own space, never through your terminal.
- When `hc` gets no answer from the core, tell @user@ and work without herdr: you play the orchestrator yourself,
  through wayfinder's research subagents and your harness's own subagents, with no resources agent. `karakuri slot`
  still bounds heavy jobs, since it needs no core. Starting the core is @user@'s call.

### Helpers

- **Agents.** Help with your own work (exploring, searching, a review pass, a part of your change) comes from your
  harness's own subagents: they run inside your process, while each `hc` agent is a whole new one (some 400 MB for
  Claude Code; idle agents ran a machine out of memory on 2026-11-19). An `hc` agent starts in three cases only:
  spreading, your change's critic ("Finishing a change"), and when @user@ asks for one. The `hc` manual's
  "Delegate a task" applies within them. Once you have your critic's verdict, attach its JSON to the commit it
  reviewed as a git note under `refs/notes/critic` (`git notes --ref=critic add -F <json file> <head>`) and push
  `refs/notes/critic` with the branch (`git push origin <branch> refs/notes/critic`). Then end the critic's
  terminal, so that no critic lingers in the list: `hc kill <name>`, then `hc rm <name>`.
- **Programs.** Run anything that takes minutes (building a host, VM tests, a whole test suite, `gh run watch`) as
  an `hc` terminal of your own: `hc run --bg --no-notify --name <name> -- <command>`, then `hc wait <name>`, then
  `hc read <name> --lines <n>` for its output, and `hc rm <name>` once you have it. `hc wait` exits 0 whatever the
  program did: the program's own code is `exit_code` in its JSON. It also returns after `--timeout` seconds (180 by
  default) with `"ended": false` while the program runs: wait again, with a `--timeout` under your shell tool's own
  limit. The terminal outlasts your harness's command timeout, and `hc wait` returns when a message reaches you, such
  as a critic's verdict. Short commands stay in your own shell tool.
