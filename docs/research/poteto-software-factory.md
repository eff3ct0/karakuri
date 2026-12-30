# What poteto's "software factory" would add to ours

Research done on 2026-12-30 for p3rkins, who asked, after seeing a tweet and a YouTube video:

> no se si puedes hacer delegar una investigacion profunda y ver que cosas aportarian valor a nuestra factoria de
> software agentica

The question: which parts of Lauren Tan's (@poteto) setup would add value to eff3ct's agentic software factory on
hefesto (karakuri on herdr, assay, grove, nixos-config), and which parts it already covers.

**Method.** Primary sources only: the repos' READMEs, skills and code, read through `gh api` at the commits named
below, and the talk's own video and transcript. The tweet is a secondary write-up. It was checked against those
sources claim by claim (section 1.1). This is a findings document. It changes no code.

| Source                                                                                    | Commit read                                           |
| ----------------------------------------------------------------------------------------- | ----------------------------------------------------- |
| [cursor/plugins](https://github.com/cursor/plugins) (`pstack/`, version 0.15.51)          | `af458a9b16b38f5777f6961c27cd628910380dfa`            |
| [poteto/noodle](https://github.com/poteto/noodle)                                         | `82d2921c52370f23f29086de81ccfb600939c037`            |
| [poteto/how](https://github.com/poteto/how)                                               | `b1ef42969ea7a2bb50aa26c2480274828a0385e7`            |
| [poteto/verification-skill-example](https://github.com/poteto/verification-skill-example) | `d5abe70d0d8c671672b6cef4069363f26c488feb`            |
| [poteto/brainmaxxing](https://github.com/poteto/brainmaxxing)                             | `ec4d8e43dee639d6f5d94aed3ca16af7b298ecfc`            |
| [antithesishq/bombadil](https://github.com/antithesishq/bombadil) (release v0.9.0)        | `7e3056c32f31b85a186230ad52d779778df79b29`            |
| [microsoft/playwright](https://github.com/microsoft/playwright) (release v1.66.1)         | `0b42939eb4c6c2a6920eebefa130c29e52f411a2`            |
| Ours: karakuri, assay, grove, nixos-config, fixco                                         | `28fb5e8`, `7f05a4e`, `138281f`, `b32d12e`, `b19420a` |

Below, `PSTACK` stands for
`https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack`.

## 1. What poteto's setup actually is

### 1.1 Where the tweet's claims come from

**The YouTube video p3rkins linked is not poteto's.**
[Qphq64YoMC8](https://www.youtube.com/watch?v=Qphq64YoMC8) is "Construí una Software Factory y esto es lo que hace de
verdad" by the channel BettaTech (uploaded 2026-12-20, 21:54). Its title, description and Spanish auto-captions were
fetched with `yt-dlp`. The presenter built a proof of concept for his own academy, with these parts:

- Signals from Linear's backlog and PostHog errors, normalised into one `signal` type.
- An agent triages each signal into a Linear ticket labelled `fábrica`, and a human accepts or cancels it.
- Accepting a ticket makes an agent write the spec (Orca, his orchestrator, polls Linear on a cron).
- Approving the spec makes agents split it into sub-issues and implement each in its own worktree, then open PRs that
  a human reviews and merges.

At 00:00 he names "Orca o Herder" (herdr) as examples of agent orchestrators. His conclusion (20:00–21:00) is that a
factory needs a team able to maintain it and very high engineering standards, so "las software factory no son para
todos". The video's description links the real primary source:

**The talk.** "All Code Is Slop (Except Mine) — Lauren Tan, SpaceXSI", AI Engineer channel, uploaded 2026-11-14
([O_zcc6Xl12g](https://www.youtube.com/watch?v=O_zcc6Xl12g)). Its English captions and the event's transcript page
with slide descriptions
([ai.engineer](https://ai.engineer/talks/O_zcc6Xl12g-all-code-is-slop-except-mine)) were read. poteto works on Grok
Bot at SpaceX SI (00:00). Grok Bot is an Electron agent client (13:30–15:00) and an "outer loop" with connectors,
routines and Cursor cloud agents and Projects (16:00).

Claim by claim:

| Tweet claim                                                                                           | What the primary source says                                                                                                                                                                                                              | Verdict                                                                                  |
| ----------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| Team PRs/month 809 → 10,926, June to October                                                          | Slide at 13:30: 809, 1,784, 4,203, 5,648, 10,926 (June–Oct). Spoken: "11,000 pull requests".                                                                                                                                              | Verified                                                                                 |
| Contributors 15 → 227                                                                                 | Slide at 13:52: 15, 48, 95, 163, 227 (June–Oct). Spoken: "about 227 people" in October.                                                                                                                                                   | Verified                                                                                 |
| poteto's PRs 685 → 3,127                                                                              | Slide at 0:47: monthly bars 68, 254, 352, 685, 1,113, 2,401, 2,732, 3,127 (March–Oct), so June 685, October 3,127. Spoken: "3,000 pull requests".                                                                                         | Verified                                                                                 |
| Revert rate 1/200                                                                                     | Spoken at 14:01: reverts "steady at about half a percent", relative to volume.                                                                                                                                                            | Verified (team-wide, not hers alone)                                                     |
| Lint rules 7 → 167                                                                                    | Slide at 9:28: a staircase 7, 17, 38, 90, 139, 149, 157, 167 (July to Nov 1), footer "lint against it or categorically eliminate the problem".                                                                                            | Roughly: counts corrections encoded as lint rules **or** redesigns, not lint rules alone |
| Comments 65,824 → 1,227                                                                               | Slide at 8:18: 65,824 on July 31, 1,227 at the talk. "ban 99% of comments".                                                                                                                                                               | Verified                                                                                 |
| 183 timers in 5 weeks                                                                                 | Slide at 7:27: fix on Sep 9, copied to a shared module Oct 3, 183 timers by Oct 17. This happened at Cursor.                                                                                                                              | Verified (about 5.5 weeks)                                                               |
| "Matcha", the manager bot that only assigns work                                                      | Not in the talk, the slides, pstack, or noodle (`gh search code` for `matcha` finds nothing).                                                                                                                                             | **Unverified**                                                                           |
| A 5-stage board (plan → dev → verifying → your decision → merged)                                     | Not found in any source read.                                                                                                                                                                                                             | **Unverified**                                                                           |
| "7 steps", "7 open-source repos"                                                                      | The talk has no 7 steps. It never names noodle, how, brainmaxxing or Playwright. Bombadil and pstack are named. Playwright and Bombadil are not poteto's.                                                                                 | The tweeter's framing                                                                    |
| pstack has 60 skills, `/poteto-mode` has 22 playbooks                                                 | `pstack/skills/` holds 60 skills (36, plus 24 `principle-*`). `poteto-mode/playbooks/` holds 22.                                                                                                                                          | Verified                                                                                 |
| `/setup-pstack` "picks the model and sets the budget"                                                 | Writes a per-role model rule with a reasoning budget (large/medium/small) ([`PSTACK/skills/setup-pstack/SKILL.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/setup-pstack/SKILL.md)). | Verified. It sets reasoning effort, not a money budget                                   |
| Overnight prompt "land the stack even if ci flakes"                                                   | It is an example prompt in the pstack README. It routes to the Shipping playbook, which says "Green CI and an approving bot review are not verdicts" and lands only PRs with an independent `PASS` (see 1.3).                             | Quoted correctly, but "merge even if CI fails" misreads it                               |
| Three hard conditions (login and payments wait for you, one bug one PR, no screen recording no merge) | Not found as such. `poteto-mode` pauses only for "force-push to shared branches, deploys, data deletion, customer messages".                                                                                                              | **Unverified**                                                                           |
| "Grok Bot team"                                                                                       | Real: poteto's team at SpaceX SI (talk 0:00, slides).                                                                                                                                                                                     | Verified                                                                                 |

### 1.2 The talk: the trust pyramid ([O_zcc6Xl12g](https://www.youtube.com/watch?v=O_zcc6Xl12g))

The talk's argument is about trust, not throughput:

- **An inverted pyramid of where to spend effort** (2:03). Most at the top: code and architecture, then lint rules,
  types, compilers and tests ("deterministic"). Then runtime and formal verification. Least: prose (rules, skills,
  AGENTS.md).
- **Code is the agent's biggest input, and agents copy it** (3:00–4:24). "Whenever you're correcting your agent,
  think about how you can make that a deterministic check instead of adding another line to your rules or your
  agents.md". Workarounds spread "like weeds".
- **Dune**, their Electron framework (5:00). `useEffect` is banned in product code. Renderer/main imports are banned
  by directory and a dependency-graph analyser.
- **Comments are liabilities** (8:18). Agents write comments to justify workarounds. Comments cannot be enforced, so
  lint messages tell the agent to fix the root cause instead.
- **Verification is "the most important step"** (9:38). Review has "shrunk into looking at verification artifacts":
  videos, screenshots, diagrams, formal verification.
  - Runtime verification skills with a **feature map**, "a site map of all of the features … from the user's point of
    view", plus custom CLIs that agents reuse (10:02).
  - TLA+ for notifications across devices, Lean for their virtualisation library (10:50).
  - Bombadil for property-based UI testing (11:30).
  - Most of her tokens go to verification. She quotes Cindy Sridharan's figure of 70% (11:51).
- **Results** (13:32): the numbers in 1.1, plus daily stable releases and a faster client.
- **Order of work** (15:11): "before you jump into building out a software factory … whenever you correct your agent,
  try and do it by improving your codebase first … make sure that your verification story is really strong … if your
  inner coding loop produces slop, then automating that loop just produces more slop".
- **Auto-merge** (16:01): when Grok Bot cuts a release, it starts a Cursor project that fuzzes the build, opens fix
  PRs "and it's going to auto merge it". She justifies this by "our codebase is good enough that pull requests tend to
  just be good by default".

### 1.3 pstack ([cursor/plugins `pstack/`](https://github.com/cursor/plugins/tree/af458a9b16b38f5777f6961c27cd628910380dfa/pstack))

An MIT plugin by Lauren Tan for Cursor, also installable in Claude Code (`/plugin install pstack@cursor-plugins`).
Third-party marketplaces have auto-update off by default
([`PSTACK/README.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/README.md)).
Claude Code gets a generated copy with an adapter that maps Cursor names
([`PSTACK/docs/harness/claude-code.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/docs/harness/claude-code.md)).
The parts that matter here:

- **`/poteto-mode`**
  ([`skills/poteto-mode/SKILL.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/SKILL.md)).
  - It matches a task to one of 22 playbooks and copies the steps into a todo list.
  - It runs other skills as steps need them, and names the principles that shaped each decision.
  - Autonomy: reversible work and "external actions (team chat, ticket updates, kicking off evals)" proceed without
    asking. It "always pause[s] for irreversible writes: force-push to shared branches, deploys, data deletion,
    customer messages". "going to bed" is a session override that means keep going.
  - Models: code and judgment default to Opus 5.5 xhigh. Review panels are Fable 5.2, Opus 5.5 and Gemini 4 Neon, and
    "a second opinion is the same prompt on another vendor's model". Fix rounds and retries go to fresh subagents.
- **`worker.md`**
  ([link](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/worker.md)).
  Every spawned agent's kickoff starts with "Read <path>/worker.md". It says "The bar in your kickoff is the whole bar.
  Add no check, gate, sign-off or review round above it" and "Never call a tool that shows a person a question". It
  also fixes a PR body shape.
- **Verification and landing**
  ([guide ch. 6](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/docs/guide/06-verify-and-ship.md)).
  - [`/create-verification-skill`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/create-verification-skill/SKILL.md)
    interviews the repo and writes `verify-<app>/`. It has Launch, Doctor, Drive, Evidence, Cleanup and Helpers
    sections, and a `features/` map with four H2s per feature. It must prove itself once end to end, and the evidence
    must survive cleanup.
  - `/maintain-verification-skill` runs daily. It ends `clean`, `changed` (one PR, confined to the skill) or
    `blocked`, and never edits product code.
  - `/create-formal-verification-skill` picks TLA+, a code verifier or a proof. It shows the property failing on a
    broken variant.
  - `/statechart` draws a TLA+ model or a Lean proof as Mermaid for non-engineers.
- **Shipping**
  ([`playbooks/shipping.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/shipping.md)).
  - One fresh verifier per PR runs the change "the way a user would" and posts `PASS`, `PASS+NOTES` or `FAIL`. "Only
    a verdict from an agent that did not write the code counts".
  - It lands only the contiguous verified run from the bottom of a stack.
  - It compares `git patch-id` at the verdict's SHA with the current head before trusting an older verdict, because "a
    chain rebase moves every PR above it to a new SHA without failing any check".
- **Autopilot**
  ([`autopilot-full.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/autopilot-full.md),
  [`autopilot-stack.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/autopilot-stack.md)).
  - One owner agent per PR, and a swarm of fresh verifiers at the code-ready head.
  - A rebase or minor fix gets one verifier. "Green CI alone never authorizes a merge".
  - Gates that are loosened need a countersign. "Never give or bypass an approval the forge enforces".
  - An hourly `/loop` audits stuck agents by their side effects.
  - Autopilot-stack is the same thing "without the merge": the operator lands it.
- **Babysit** ([`babysit.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/babysit.md)).
  It drives a PR to merge-ready, through conflicts, then threads, then CI. It "never merges, even with everything
  green".
- **Overnight**
  ([guide ch. 7](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/docs/guide/07-overnight.md)).
  - "Earn the trust before the loop": four preconditions.
  - A contract with a goal, a checkable finish condition, permissions and an escape hatch. "a duration is not a finish
    condition".
  - `/show-me-your-work` keeps a `decisions.tsv` trail. A reviewer from another model family reads it in the morning.
  - `/ketchup` lists the decisions waiting on you.
  - Cursor Projects give "one coordinator agent", which "doesn't write code", with subagents in the cloud.
- **Lessons into structure.**
  - [`/correct`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/correct/SKILL.md)
    mines commits, reverts and review comments for mistake classes ("A class counts once it has happened twice").
    It fixes each class at the highest level (architecture, types, lint, test, docs last), and proves each check
    fails on a real past mistake. It keeps a rule → enforcer table.
  - `/no-prose` deletes agent-facing prose that fails a blinded ablation.
  - `/no-comments` hands the comments to a read-only reviewer, "Comment Sicko".
  - `/reflect` turns a session into skill edits after approval.
- **Automations.** The dormant "benny" pack triages Slack reports, then reproduces and fixes confirmed bugs. "Every
  stage can stop the line" and "every stage hands over evidence"
  ([guide ch. 7](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/docs/guide/07-overnight.md#let-loops-start-themselves)).
  It needs Cursor automations, so it is Cursor-only.
- **`/make-bot-ui`**
  ([link](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/make-bot-ui/SKILL.md)).
  It builds a local page whose buttons POST to a Grok Bot webhook routine (`api2.cursor.sh`). It binds to
  `0.0.0.0` and puts the page on Tailscale, installing it with `curl … | sudo sh` when it is missing.
- **Not shipped in pstack**: `control-ui`, `control-cli` and `/deslop`, which live in `cursor-team-kit`. Several steps
  need Cursor-only features (Bugbot, automations, cloud agents, Projects, `/loop`). In Claude Code they are skipped
  "with a one-line note".

### 1.4 noodle ([poteto/noodle](https://github.com/poteto/noodle))

A Go orchestrator, "skill-based agent orchestration"
([intro](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/docs/introduction.md)).

- Skills declare a prose `schedule:`. A scheduler _agent_ reads a JSON snapshot ("mise": backlog, active agents,
  capacity, history) and writes orders with stages ([scheduling](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/docs/concepts/scheduling.md)).
- Each stage runs in its own git worktree, locally or on Sprites cloud VMs, and its work enters a serialised merge
  queue to main.
- Three modes: `auto` (schedule, dispatch and merge with no human), `supervised` (human merges) and `manual`, "a trust
  dial" ([modes](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/docs/concepts/modes.md)).
- Last commit 2026-03-19. Its examples name `claude-opus-4-6` and `gpt-5.4`. It is dormant next to pstack, which was
  last changed 2026-12-04.

### 1.5 how ([poteto/how](https://github.com/poteto/how))

A single Cursor skill: `/how` explains a subsystem (Overview, Key Concepts, How It Works, Where Things Live, Gotchas).
Complex questions fan out to 2–4 explorer subagents and a synthesis agent, and an optional critique mode uses critics
on several models ([README](https://github.com/poteto/how/blob/b1ef42969ea7a2bb50aa26c2480274828a0385e7/README.md)).
One commit, 2026-04-14. A newer copy ships inside pstack.

### 1.6 verification-skill-example ([poteto/verification-skill-example](https://github.com/poteto/verification-skill-example))

A "heavily fictionalized" sample (its README calls itself a "Private reference", though the repo is public). It holds
`.cursor/skills/verify-atlas/SKILL.md` and about 30 feature files under `references/features/`. Each file answers
"what exists, how a user reaches it, how to drive it with the harness, what usually lies". `README.md` is a top-to-bottom
sweep order. "Driver scripts are intentionally omitted"
([README](https://github.com/poteto/verification-skill-example/blob/d5abe70d0d8c671672b6cef4069363f26c488feb/README.md)).
It is the shape, not a tool.

### 1.7 Playwright ([microsoft/playwright](https://github.com/microsoft/playwright))

Browser automation and testing for Chromium, Firefox and WebKit. Playwright Test records video per test with the
`video` option (`on`, `retain-on-failure`, `on-first-retry`)
([docs/src/videos.md](https://github.com/microsoft/playwright/blob/0b42939eb4c6c2a6920eebefa130c29e52f411a2/docs/src/videos.md)).
In the setup, Playwright is the driver a verification skill uses to click through the app and record proof.

### 1.8 Bombadil ([antithesishq/bombadil](https://github.com/antithesishq/bombadil))

Property-based testing "for web and terminal UIs", MIT, v0.9.0 (2026-12-17)
([manual intro](https://github.com/antithesishq/bombadil/blob/7e3056c32f31b85a186230ad52d779778df79b29/docs/manual/src/01-introduction.md)).

- You write a TypeScript spec of properties and action generators, or use its defaults.
- It drives anything that uses the DOM (over CDP; WebDriver BiDi is experimental), or any program on a terminal. It
  checks every property at each state.
- Traces can be inspected, replayed with `--reproduce` and shrunk. Shrinking is "experimental"
  ([workflows](https://github.com/antithesishq/bombadil/blob/7e3056c32f31b85a186230ad52d779778df79b29/docs/manual/src/04-workflows.md)).
- Install: a Nix flake (`nix run github:antithesishq/bombadil/v<version>`), npm, Docker, or a GitHub Action.

### 1.9 brainmaxxing ([poteto/brainmaxxing](https://github.com/poteto/brainmaxxing))

"Stupid simple persistent memory for Claude Code"
([README](https://github.com/poteto/brainmaxxing/blob/ec4d8e43dee639d6f5d94aed3ca16af7b298ecfc/README.md)).

- A `brain/` Markdown vault (Obsidian-compatible) that a SessionStart hook injects. It starts with 16 principles.
- `/reflect` writes lessons to the vault, `/meditate` prunes it and updates skills, and `/ruminate` mines past
  conversations ("Corrections you gave, preferences you repeated").
- It also has `/plan` and `/review`.
- Last commit 2026-02-27. noodle documents it as its optional "self-learning" add-on.

## 2. Comparison with eff3ct's factory

"Ours" names the file that holds the behaviour. Paths are relative to `~/git/eff3ct0/` unless they say otherwise.

| poteto's idea or tool                                                                                             | What we already have                                                                                                                                                                                                                                                                                                                                                     | Gap                                                                                                                                                                                                                             |
| ----------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| A coordinator that writes no code ("Matcha" per the tweet; Cursor Project coordinator in pstack ch. 7)            | karakuri's `orchestrator` role: "You work no ticket yourself" (`karakuri/share/templates/orchestrator.md`)                                                                                                                                                                                                                                                               | None                                                                                                                                                                                                                            |
| One agent per job                                                                                                 | `hitl`, `researcher`, `implementer`, `critic-codex`/`critic-claude`, `orchestrator`, `resources` (`karakuri/share/templates/`); role table in `karakuri/GLOSSARY.md`                                                                                                                                                                                                     | No intake role (user reports, errors → tickets) and no cleanup role                                                                                                                                                             |
| noodle's loop: scheduler agent, worktree per task, serialised merge queue, `auto` mode                            | `karakuri fanout` over a GitHub map's frontier, claims, refill (`karakuri/libexec/fanout.sh`); `grove wt new agent/<topic>` (`grove/README.md`); "p3rkins decides on PRs and merges" (`~/git/CLAUDE.md`)                                                                                                                                                                 | None worth taking. Ours is deterministic (labels, frontier), where noodle's scheduler is an LLM reading prose. We are deliberately `supervised`                                                                                 |
| Concurrency caps (noodle `max_concurrency`)                                                                       | `karakuri slot`, `--max-working`/`--max-agents`, the `resources` agent watching memory pressure, `app.slice` and nix-daemon bounds (`nixos-config/sandbox/hefesto/karakuri.nix`)                                                                                                                                                                                         | Ours is stronger                                                                                                                                                                                                                |
| Context-window handoff, pause and pickup (pstack `pause-safely`, `session-pickup`)                                | `karakuri handoff`, `karakuri resume` after reboots, the "Resume test" task document (`nixos-config/sandbox/hefesto/agent-critic.nix`)                                                                                                                                                                                                                                   | Ours is stronger                                                                                                                                                                                                                |
| Rules reaching every spawned agent (`worker.md` on line 1 of every kickoff)                                       | `~/git/AGENTS.md`/`CLAUDE.md` loaded by every agent; role templates; the "Verbatim" rule                                                                                                                                                                                                                                                                                 | None                                                                                                                                                                                                                            |
| Playbooks per task type (bug fix "repro first", perf with `/benchmark-checklist`, refactor "pin behaviour first") | wayfinder ticket types; `mattpocock-skills:tdd`, `:diagnosing-bugs`, `:prototype`                                                                                                                                                                                                                                                                                        | Small: no perf playbook with a number-vetting checklist                                                                                                                                                                         |
| Correction → deterministic check (talk 3:00; `/correct`; `principle-encode-lessons-in-structure`)                 | `assay-rule` skill with the same ladder (`assay/skills/assay-rule/SKILL.md`); `assay rule new`; machine guard rules with `deny`/`allow` examples tested by `lib.rulesCheck` (`assay/README.md`; 15 rules in `nixos-config/modules/server/agents.nix` and `nixos-config/home/git-workspace.nix`); the instruction "Turn every correction into a rule" (`~/git/CLAUDE.md`) | Covered, and ahead on machine-level guards. Missing: **mining history** for repeated corrections that never became rules (`/correct`, `/ruminate`)                                                                              |
| Delete old examples when adding a rule (talk 15:00)                                                               | assay-rule "Existing occurrences are cleaned in the same commit as the rule"                                                                                                                                                                                                                                                                                             | None                                                                                                                                                                                                                            |
| Architecture constraints (Dune's directory bans)                                                                  | ladder step 4, boundary tools such as import-linter (`assay/skills/assay-rule/SKILL.md`)                                                                                                                                                                                                                                                                                 | Mechanism exists; whether it is used is per repo                                                                                                                                                                                |
| Ban 99% of comments (`/no-comments`, 65,824 → 1,227)                                                              | assay's `suppressions` check only (`assay/README.md`)                                                                                                                                                                                                                                                                                                                    | Deliberate gap: our sandbox pieces _require_ header comments (`reason`, `project`, `added`)                                                                                                                                     |
| Runtime verification skill plus feature map (`/create-verification-skill`, verification-skill-example)            | Nothing. The critic's "Done" check runs commands (`agent-critic.nix`), but no repo has a driver for its UI. fixco's Next.js frontend has no test script (`fixco/frontend/package.json`)                                                                                                                                                                                  | **Large**, for fixco                                                                                                                                                                                                            |
| Playwright walk-through with video as review evidence                                                             | Nothing                                                                                                                                                                                                                                                                                                                                                                  | **Large**, for fixco                                                                                                                                                                                                            |
| Bombadil property-based UI fuzzing                                                                                | `assay-property` for code-level properties (Hypothesis, TLA+, Lean) (`assay/skills/assay-property/SKILL.md`)                                                                                                                                                                                                                                                             | No UI-level properties                                                                                                                                                                                                          |
| Formal verification (TLA+, Lean; `/create-formal-verification-skill`)                                             | assay's opt-in `tla` and `lean` checks, with vectors, axiom audit and theorem-statement tracking (`assay/README.md`)                                                                                                                                                                                                                                                     | Ours is stronger. Missing `/statechart`-style pictures for humans                                                                                                                                                               |
| Verifier independent of the author; verdict per patch (Shipping, Autopilot swarm)                                 | One critic on the other vendor (`critic-codex`/`critic-claude`), four checks including Differential, a verdict JSON as a git note under `refs/notes/critic` (`agent-critic.nix`, `karakuri/share/templates/critic-codex.md`)                                                                                                                                             | Two gaps. (a) Verdicts are tied to a commit SHA, not a patch. Rebases, and main's Monday rewrite (`nixos-config/AGENTS.md`, "Main's history"), leave the notes on dead SHAs. (b) No "live lane" that drives the running product |
| Babysit a PR to green, never merge                                                                                | The `steward` skill in hefesto's Claude Code ("Claude is told never to merge it")                                                                                                                                                                                                                                                                                        | None                                                                                                                                                                                                                            |
| Overnight unattended runs with a finish condition                                                                 | Efforts run unattended (implementer/researcher tabs), refill, resume at boot (`karakuri/README.md`)                                                                                                                                                                                                                                                                      | None                                                                                                                                                                                                                            |
| Decision trail plus morning catch-up (`/show-me-your-work`, `/ketchup`)                                           | Task document, tracker comments, orchestrator reports on the effort (`orchestrator.md`)                                                                                                                                                                                                                                                                                  | Small                                                                                                                                                                                                                           |
| Auto-merge ("land the stack even if ci flakes"; release fuzz → auto-merged fixes, talk 16:01)                     | Bot merges only where a check gates it: `flake.lock: update` (merged only when hefesto builds), karakuri's nightly `herdr-core` bump (after `nix flake check`), fixco's `deploy-hefesto`. Agents never merge                                                                                                                                                             | Deliberate non-adoption (section 3)                                                                                                                                                                                             |
| Event-driven intake (benny pack; BettaTech's signals → triage tickets)                                            | None. "A run nobody talks to (`claude -p`, CI, timers) leaves prepared work where it is" (`~/git/CLAUDE.md`)                                                                                                                                                                                                                                                             | Medium: nothing turns errors or CI failures into tickets                                                                                                                                                                        |
| Memory vault (brainmaxxing)                                                                                       | Claude Code auto-memory (`~/.claude/projects/*/memory/MEMORY.md`), assay rules, GLOSSARY/ADR per repo                                                                                                                                                                                                                                                                    | Do not adopt (section 3)                                                                                                                                                                                                        |
| Measuring the factory (PRs/month, revert rate)                                                                    | `assay collect` with the hits log into SQLite and Grafana (`assay/README.md`; `nixos-config/checks/options/hefesto/66-assay-metrics.nix`); `assay collect` reading verdicts is open as eff3ct0/assay#37                                                                                                                                                                  | No revert rate, no critic pass/fail rate yet                                                                                                                                                                                    |
| `/how`, `/why`, `/recall`                                                                                         | Explore subagents, `mattpocock-skills:research`, `GLOSSARY.md` and `docs/adr/`                                                                                                                                                                                                                                                                                           | Small: no "why from PR history" skill                                                                                                                                                                                           |
| `/make-bot-ui` (Grok Bot webhook buttons)                                                                         | The Herdr app on laptop and phone                                                                                                                                                                                                                                                                                                                                        | Not applicable                                                                                                                                                                                                                  |

## 3. Recommendations, ranked by value for us

Effort is agent working time: S is under a day, M is 1–3 days, L is more. Each recommendation would be its own
wayfinder ticket or issue. None is started by this document.

### 1. A verification skill and feature map for fixco, driven by Playwright

- **What.** Follow `/create-verification-skill`'s shape, without installing pstack. The skill goes in
  `fixco/.claude/skills/verify-fixco/`. It has Launch (the stack in rootless Docker on loopback, seeded from a
  throwaway database), Doctor, Drive (Playwright, video on), Evidence (screenshots and video kept outside the
  worktree's cleanup), Cleanup, and `features/` for the Spanish user flows (facturas, gastos, nóminas, modelos 303 and
  130).
- **Why first.** fixco is our only user-facing app. Its frontend has no tests. Its releases reach hefesto through
  `deploy-hefesto` with no human step. The talk's own claim is that review moves from reading code to checking
  artifacts only once agents can drive the product.
- **Effort.** M (skill, five features, the end-to-end self-proof). Then S per feature.
- **Risk.**
  - On NixOS, use Playwright's browsers from nixpkgs (`playwright-driver.browsers`) through fixco's devenv. Its own
    browser download may not run. Pin the npm package to the nixpkgs version.
  - Auth and test users (Supabase) may need secrets, which only p3rkins can give.
  - Feature maps drift, so give the skill a maintenance pass.
- **Lands in.** `eff3ct0/fixco` (skill, Playwright dev dependency in its devenv).

### 2. A "Live" check for the critic, with artifacts as evidence

- **What.** Add a fifth critic check. When the repo has a verification skill or a runnable surface, the critic drives
  the behaviour the diff touches, parent against head. It attaches the evidence (screenshot or video paths, terminal
  transcripts) to the verdict, and the PR links it.
- **Why.** p3rkins then reviews a short video and a verdict instead of reading code line by line. This is the tweet's
  step 4, without its auto-merge. Today "Done" can pass by reading when nothing runs.
- **Effort.** S for the rule text and templates. M once artifacts are stored and linked (see question 2).
- **Risk.** Longer critic runs. The 15-minute cap already marks slow checks "unrun". Flaky UI runs could fail good
  changes, so Bombadil-style calibration (rerun before calling a failure) helps.
- **Lands in.** `eff3ct0/nixos-config` (`sandbox/hefesto/agent-critic.nix`, the Critic item),
  `eff3ct0/karakuri` (`share/templates/critic-*.md`), and later a field in assay's verdict schema (eff3ct0/assay#37).

### 3. Bind critic verdicts to the patch, not the commit

- **What.** Record `git patch-id --stable` of `base..head` in the verdict JSON. Add a small check that says whether a
  branch's current patch still matches a verdict's. This is pstack's Shipping step 3.
- **Why.** Our notes under `refs/notes/critic` hang on commit SHAs. Two things orphan them: a `git pull --rebase` onto
  rewritten main, and every Monday's `compact-lock-updates` rewrite. "Was this exact change reviewed?" then has no
  answer. Cheap, and it makes the verdict trail trustworthy for #6.
- **Effort.** S.
- **Risk.** Low. Patch-id ignores whitespace and line numbers, which is the point.
- **Lands in.** `eff3ct0/assay` (verdict schema, with #37), `eff3ct0/nixos-config` (Critic item), `eff3ct0/karakuri`
  (critic templates).

### 4. Mine corrections that never became rules

- **What.** A periodic, read-only job that mines `/correct` and `/ruminate` sources without the prose vault. It reads
  the account's Claude Code transcripts (`~/.claude/projects/*/*.jsonl`), PR review comments and reverts, and
  clusters repeated corrections. A class counts at two occurrences, as `/correct` counts it. It checks each class
  against the guard rule list and the repos' assay rules, and files one issue per class that has no enforcing rule,
  quoting the corrections verbatim.
- **Why.** "Turn every correction into a rule" depends on the agent noticing in the moment. This catches the misses,
  and it feeds assay's existing ladder.
- **Effort.** M.
- **Risk.** Noise. Privacy: transcripts stay local and only issue text leaves the machine, so p3rkins should approve
  what is quoted. Run in a slot.
- **Lands in.** `eff3ct0/assay` (beside the collector, or as a skill), with a user timer in `eff3ct0/nixos-config`'s
  sandbox. It files issues only and spreads nothing, as the rule for unattended runs requires.

### 5. Bombadil fuzzing of fixco, after #1

- **What.** `bombadil browser test` against a local fixco seeded from a copy of the data, with the default properties
  (no uncaught exceptions, console errors or failed requests) and a few domain properties. Example: a quarter's
  "to set aside" figure is never negative, and matches the backend's Modelo 303 and 130 results.
- **Process.** Run it on demand or before a release, in a `karakuri slot`. Each shrunk trace becomes an issue with its
  `--reproduce` command, for an effort to work. Fixes go through the normal critic, and p3rkins merges.
- **Why.** It finds the paths nobody scripted, the talk's 11:30 claim, at low cost once #1 has a launchable instance.
- **Effort.** S–M on top of #1.
- **Risk.** v0.9.0, and shrinking is experimental. False positives from third-party scripts. Never point it at the
  live instance.
- **Lands in.** `eff3ct0/fixco`.

### 6. Measure the factory: revert rate and critic outcomes

- **What.** Extend `assay collect` (eff3ct0/assay#37) to record reverts per landed change and critic verdicts per
  check, and show them on the existing Grafana dashboard.
- **Why.** poteto's case rests on numbers ("revert rate … about half a percent"). We cannot say whether our critic
  catches anything, or which check fails most. This is pstack's "explain the number" principle.
- **Effort.** M.
- **Risk.** Low. Small numbers on a one-person team, so read trends, not rates.
- **Lands in.** `eff3ct0/assay`.

### 7. Smaller borrowings (each S, take them when they come up)

- **A perf playbook with `/benchmark-checklist`'s seven questions**, as a skill or a section of an existing one.
  Example: "What limits the number, and why isn't it double?". It lands where perf work happens.
- **`/statechart`-style Mermaid from a repo's TLA+ model**, for when a model exists and a human must review the
  behaviour. It lands in `eff3ct0/assay`, as a section of `assay-property`.
- **A decision trail for long unattended tickets** (`decisions.tsv` rows: time, decision, reason, evidence, result).
  It could go on the ticket rather than a file. It lands in the `implementer` template.

### What we should NOT adopt

- **Overnight auto-merge** ("land the stack even if ci flakes. i want everything merged by morning"; fuzz → fix →
  auto-merge at release).
  - `nixos-config`'s `main` is applied to hefesto every night at 04:00 with nobody reviewing. An agent merge there
    changes the server unseen.
  - Our rule is "p3rkins decides on PRs and merges".
  - poteto earns auto-merge with 167 encoded corrections, daily releases and a team of 227. Even then, her own Shipping
    playbook never merges on CI alone: it needs an independent `PASS` per patch.
  - The safe subset is what we already do: bot merges gated by a check (`flake.lock: update`, the herdr-core bump,
    fixco's deploy digest). Autopilot-_stack_ ("without the merge") is the model that fits us.
- **noodle as our orchestrator.**
  - It duplicates karakuri.
  - It has been dormant since 2026-03-19.
  - Its scheduler is an LLM that reads prose `schedule:` fields. Ours is deterministic: map, frontier, labels, claims.
  - Its `auto` mode merges into main.
- **brainmaxxing's vault.**
  - It is prose, the bottom layer of poteto's own pyramid.
  - We already turn corrections into enforced rules, and Claude Code already has auto-memory.
  - A third memory store splits the truth and adds tokens to every session. `/ruminate`'s one good idea is #4.
- **Installing pstack wholesale.**
  - It is built for Cursor: cloud agents, Projects, Bugbot, automations, `/loop`, `cursor-team-kit`'s `control-ui`.
    In Claude Code those steps are skipped.
  - Several rules contradict ours:
    - `worker.md`'s "Add no check, gate, sign-off or review round above it" and "Never call a tool that shows a person
      a question".
    - `poteto-mode`'s "external actions … proceed without asking".
    - Its PR body shape.
    - The Shipping and Autopilot-full merge steps.
  - About 60 skills of prose also cost context.
  - Read its skills as reference and port single ideas through our own review.
- **`/make-bot-ui`.** It binds `0.0.0.0`, runs `curl … | sudo sh` and `sudo tailscale up`, and wakes a proprietary
  bot. That breaks our loopback-only, no-sudo and "exposure is p3rkins's decision" rules (`/etc/claude-code/CLAUDE.md`).
  The Herdr app already covers "wake an agent from the phone".
- **A blanket comment ban.** Our sandbox pieces require header comments, and many Nix comments carry decisions. A
  narrower rule, such as flagging comments that justify a workaround, is possible later through assay-rule if
  corrections show the need.
- **`/setup-pstack`-style model routing.** Our roles pin their models in the templates, and the critic's vendor is
  fixed on purpose. Gemini seats are not available to us.

## 4. Open questions for p3rkins

1. **fixco verification environment (#1, #5).** May an agent run a local fixco stack in rootless Docker on loopback,
   seeded from a scrubbed copy of the data? Does it need test users or a Supabase project, and so new secrets?
2. **Where evidence lives (#2).** Should critic artifacts (screenshots, short videos) be attached to the PR, kept under
   `$XDG_RUNTIME_DIR`, or stored somewhere durable? What size limit?
3. **Which gate for a live check (#2).** Should a failed live run block the critic's pass, or be reported only, given
   UI flakiness?
4. **Transcript mining (#4).** May a timer read `~/.claude/projects` transcripts and quote your corrections in GitHub
   issues? Should those issues be private to the repo concerned?
5. **Intake.** Do you want signals (fixco errors, failed CI on main, the nightly apply's failures) turned into tickets
   automatically, as BettaTech's video and pstack's benny pack do? If so, which signals? Under the current rule they
   would be filed, never spread.
6. **pstack as reference.** Is it fine to read and port ideas only, or do you want the plugin installed, pinned and
   declared through home-manager, for you to try by hand?
7. **The two unverified tweet claims** ("Matcha", the three hard conditions) may come from a source not found here,
   such as a post on X. Want them chased?
