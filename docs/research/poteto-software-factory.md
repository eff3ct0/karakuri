# What poteto's "software factory" would add to ours

Research done on 2026-12-30 for p3rkins. The first request, after a tweet and a YouTube video:

> no se si puedes hacer delegar una investigacion profunda y ver que cosas aportarian valor a nuestra factoria de
> software agentica

The correction after the first version of this document:

> abre un PR con la investigación cuando pase el crítico, no te quedes solo en fixco sino intenta generalizar la
> funcionalidad para poder empaquetarlo en todo nuestros mecanismo y que sirva para otros proyectos futuros, revisa
> las fuentes originales para indagar aun mas

So the question is: which parts of Lauren Tan's (@poteto) setup would add value to eff3ct's agentic software factory
on hefesto (karakuri on herdr, assay, grove, nixos-config), and which parts it already covers. Each valuable idea is
turned into a capability of one of our own mechanisms, so that every current and future project gets it. fixco is the
first adopter and the worked example, not the scope.

**Method.** Primary sources only, followed back to the source that owns each claim:

- the repos' READMEs, skills, playbooks and code, read through `gh api` at the commits below;
- the talk's video, its English captions, and the event's transcript page with slide text;
- Bombadil's manual and the agent skills its CLI bundles;
- Playwright's docs on video, traces, ARIA snapshots, its agent CLI and its test agents.

The tweet is a secondary write-up, checked claim by claim in 1.1. This is a findings document: it changes no code.
Opening the pull request is the author's job once the critic passes.

| Source                                                                                    | Commit read                                           |
| ----------------------------------------------------------------------------------------- | ----------------------------------------------------- |
| [cursor/plugins](https://github.com/cursor/plugins) (`pstack/`, version 0.15.51)          | `af458a9b16b38f5777f6961c27cd628910380dfa`            |
| [poteto/noodle](https://github.com/poteto/noodle)                                         | `82d2921c52370f23f29086de81ccfb600939c037`            |
| [poteto/how](https://github.com/poteto/how)                                               | `b1ef42969ea7a2bb50aa26c2480274828a0385e7`            |
| [poteto/verification-skill-example](https://github.com/poteto/verification-skill-example) | `d5abe70d0d8c671672b6cef4069363f26c488feb`            |
| [poteto/brainmaxxing](https://github.com/poteto/brainmaxxing)                             | `ec4d8e43dee639d6f5d94aed3ca16af7b298ecfc`            |
| [antithesishq/bombadil](https://github.com/antithesishq/bombadil) (release v0.9.0)        | `7e3056c32f31b85a186230ad52d779778df79b29`            |
| [microsoft/playwright](https://github.com/microsoft/playwright) (release v1.66.1)         | `0b42939eb4c6c2a6920eebefa130c29e52f411a2`            |
| Ours: karakuri, assay, grove, nixos-config, fixco                                         | `28fb5e8`, `32f20fe`, `138281f`, `b32d12e`, `33fa276` |

Links into pstack below use `PSTACK` for
`https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack`, written out in each link.

## 1. What poteto's setup actually is

### 1.1 Where the tweet's claims come from

**The YouTube video p3rkins linked is not poteto's.**
[Qphq64YoMC8](https://www.youtube.com/watch?v=Qphq64YoMC8) is "Construí una Software Factory y esto es lo que hace de
verdad" by the channel BettaTech (uploaded 2026-12-20, 21:54). Its title, description and Spanish auto-captions were
fetched with `yt-dlp`. The presenter built a proof of concept for his own academy:

- Signals from Linear's backlog and PostHog errors, normalised into one `signal` type.
- An agent triages each signal into a Linear ticket labelled `fábrica`, and a human accepts or cancels it.
- Accepting a ticket makes an agent write the spec (Orca, his orchestrator, polls Linear on a cron).
- Approving the spec makes agents split it into sub-issues and implement each in its own worktree, then open PRs that
  a human reviews and merges.

At 00:00 he names "Orca o Herder" (herdr) as examples of agent orchestrators. His conclusion (20:00–21:00) is that a
factory needs a team able to maintain it and very high engineering standards, so "las software factory no son para
todos". The video's description links the real primary source:

**The talk.** "All Code Is Slop (Except Mine) — Lauren Tan, SpaceXSI", AI Engineer channel, uploaded 2026-11-14
([O_zcc6Xl12g](https://www.youtube.com/watch?v=O_zcc6Xl12g)). Its English captions and the event's transcript page,
with slide text and an editorial summary
([ai.engineer](https://ai.engineer/talks/O_zcc6Xl12g-all-code-is-slop-except-mine)), were read. poteto works on Grok
Bot at SpaceX SI (00:00). Grok Bot is an Electron agent client (13:30–15:00) and a shared team bot, the "outer loop"
(16:06).

Claim by claim:

| Tweet claim                                                                                           | What the primary source says                                                                                                                                                                                                                                                                                                                                           | Verdict                                                                                          |
| ----------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| Team PRs/month 809 → 10,926, June to October                                                          | Slide at 13:30: 809, 1,784, 4,203, 5,648, 10,926 (June–Oct). Spoken: "11,000 pull requests".                                                                                                                                                                                                                                                                           | Verified                                                                                         |
| Contributors 15 → 227                                                                                 | Slide at 13:52: 15, 48, 95, 163, 227 (June–Oct). Spoken: "about 227 people" in October.                                                                                                                                                                                                                                                                                | Verified                                                                                         |
| poteto's PRs 685 → 3,127                                                                              | Slide at 0:47: monthly bars 68, 254, 352, 685, 1,113, 2,401, 2,732, 3,127 (March–Oct), so June 685, October 3,127. Spoken: "3,000 pull requests".                                                                                                                                                                                                                      | Verified                                                                                         |
| Revert rate 1/200                                                                                     | Spoken at 14:01: reverts "steady at about half a percent", relative to volume. The event's summary adds that this "measures reversions. A bug fixed in a subsequent PR would escape that count."                                                                                                                                                                       | Verified, team-wide. It undercounts bugs                                                         |
| Lint rules 7 → 167                                                                                    | Slide at 9:28: a staircase 7, 17, 38, 90, 139, 149, 157, 167 (July to Nov 1), footer "lint against it or categorically eliminate the problem".                                                                                                                                                                                                                         | Roughly: it counts corrections encoded as lint rules **or** redesigns                            |
| Comments 65,824 → 1,227                                                                               | Slide at 8:18: 65,824 on July 31, 1,227 at the talk. "ban 99% of comments".                                                                                                                                                                                                                                                                                            | Verified                                                                                         |
| 183 timers in 5 weeks                                                                                 | Slide at 7:27: fix on Sep 9, copied to a shared module Oct 3, 183 timers by Oct 17. This happened at Cursor.                                                                                                                                                                                                                                                           | Verified (about 5.5 weeks)                                                                       |
| "Matcha", the manager bot that only assigns work                                                      | Not in the talk, the slides, pstack, or noodle (`gh search code matcha` finds only `matchAll(` calls).                                                                                                                                                                                                                                                                 | **Unverified**                                                                                   |
| A 5-stage board (plan → dev → verifying → your decision → merged)                                     | Not found in any source read.                                                                                                                                                                                                                                                                                                                                          | **Unverified**                                                                                   |
| "7 steps", "7 open-source repos"                                                                      | The talk has no 7 steps. It names pstack, `/create-verification-skill`, `/create-formal-verification-skill`, `/statechart` and Bombadil, never noodle, how, brainmaxxing or Playwright. Playwright and Bombadil are not poteto's.                                                                                                                                      | The tweeter's framing                                                                            |
| pstack has 60 skills, `/poteto-mode` has 22 playbooks                                                 | `pstack/skills/` holds 60 skills (36, plus 24 `principle-*`). `poteto-mode/playbooks/` holds 22.                                                                                                                                                                                                                                                                       | Verified                                                                                         |
| `/setup-pstack` "picks the model and sets the budget"                                                 | Writes a per-role model rule with a reasoning budget (large/medium/small) ([`setup-pstack/SKILL.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/setup-pstack/SKILL.md)).                                                                                                                                            | Verified. It sets reasoning effort, not money                                                    |
| Overnight prompt "land the stack even if ci flakes"                                                   | An example prompt in the pstack README. Babysit says "Flake earns one fresh build" ([`babysit.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/babysit.md)). Shipping lands only PRs with an independent `PASS`: "Green CI and an approving bot review are not verdicts".                      | Quoted correctly. "Merge even if CI fails" misreads it: a flake gets one rerun                   |
| Three hard conditions (login and payments wait for you, one bug one PR, no screen recording no merge) | Nearest sources: Babysit "escalate billing, data, auth, and security"; `bugbot-triage.md` sends "security/privacy/data-related" findings to `ask`; `poteto-mode` always pauses for "force-push to shared branches, deploys, data deletion, customer messages"; Autopilot's live lane must pass before a verdict is clean. None states the three conditions as written. | **Partly sourced**: the auth/billing escalation exists, the other two are the tweeter's phrasing |
| "Grok Bot team"                                                                                       | Real: poteto's team at SpaceX SI (talk 0:00, slides).                                                                                                                                                                                                                                                                                                                  | Verified                                                                                         |

### 1.2 The talk: trust first, then a factory

From the captions and the slide text on the event page
([O_zcc6Xl12g](https://www.youtube.com/watch?v=O_zcc6Xl12g),
[transcript page](https://ai.engineer/talks/O_zcc6Xl12g-all-code-is-slop-except-mine)):

- **The loop to escape** (slides at 1:31 and 1:50). In the "low trust" loop, "agent writes slop code, human verifies
  it, issues found" ("most people get stuck here"). In the "high trust" loop, "agent verifies it" ("you want to be
  here").
- **The inverted pyramid** (2:03). Most effort goes to code and architecture, then to lint rules, types, compilers,
  tests and CI ("deterministic"). Then runtime and formal verification. Least goes to prose (rules, skills,
  AGENTS.md). Human review sits at the tip, where cost is highest.
- **Code is memory** (2:57–4:24). "Whenever you're correcting your agent, think about how you can make that a
  deterministic check instead of adding another line to your rules or your agents.md". "Each copy makes the next copy
  more likely."
- **Dune**, their Electron framework (5:00). `useEffect` is banned in product code and allowed in selected framework
  APIs. Renderer and main code sit in two named top-level directories, and a dependency-graph analyser and lint rules
  forbid imports between them, "even for types".
- **Comments are liabilities** (8:18). Agents write comments to justify workarounds. Comments cannot be enforced, so
  guidance moves into lint diagnostics that name the root-cause fix.
- **Verification is "the most important step"** (9:38). Review "shrunk into looking at verification artifacts":
  videos, screenshots, diagrams, formal verification.
  - Runtime verification (slide at 10:36): "feature map: what features exist, how users reach it, what proves it
    works", plus a CLI (`app aria-click --accessible-name "Settings"`, `app snapshot`, `app screenshot proof.png`):
    "drive the real app", "agent checks its own work". The CLI "is also testable" and "cuts down on token usage".
  - Formal verification (10:56): TLA+ to "model state machines and check that all states are correctly handled",
    Lean to "check implementation for bugs". "Certainly not a silver bullet."
  - Bombadil for property-based UI tests, which "caught a few UI bugs" (11:30).
- **Where the tokens go** (11:51–12:29). Cindy Sridharan's figures are 70% of daily tokens on verifying patches and
  20–30% on writing them. Her chart lists the techniques she needs "to trust agent generated code", among them unit,
  property-based, fuzz, mutation, contract, smoke, UI and acceptance tests before production, then canarying,
  feature flags and exception tracking at release.
- **Results** (13:32): the numbers in 1.1, daily stable releases, and a client that got faster on startup and typing.
  Window resizing (3.0 → 6.9 ms) and idle memory (488 → 545 MiB) got worse (slide at 14:35).
- **"Don't automate a bad loop"** (slide at 16:00): low trust, then high trust "after the poteto pyramid", then
  "factory": "trust enables scale", "automated trigger", "improve your loop before automating!"
- **The outer loop** (slide at 16:06): "feedback on X, linear ticket created, new slack msg, cron/schedule,
  datadog/sentry alert" go to a "shared Team Bot", which starts the inner loop.
- **Auto-merge** (16:01). When Grok Bot cuts a release, a Cursor project fuzzes the build like a user, opens fix PRs
  "and it's going to auto merge it". She justifies it with "our codebase is good enough that pull requests tend to
  just be good by default".

### 1.3 pstack ([cursor/plugins `pstack/`](https://github.com/cursor/plugins/tree/af458a9b16b38f5777f6961c27cd628910380dfa/pstack))

An MIT plugin by Lauren Tan for Cursor. It also installs in Claude Code (`/plugin install pstack@cursor-plugins`), with
auto-update off for third-party marketplaces
([README](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/README.md)), and
through a generated copy with an adapter that maps Cursor names
([`docs/harness/claude-code.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/docs/harness/claude-code.md)).
The skill files themselves, not only the README, say this:

**Routing and autonomy**
([`poteto-mode/SKILL.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/SKILL.md)).

- It matches a task to one of 22 playbooks and copies the steps into a todo list. It names the principles that shaped
  each decision.
- Reversible work and "external actions (team chat, ticket updates, kicking off evals)" proceed without asking. It
  "always pause[s] for irreversible writes: force-push to shared branches, deploys, data deletion, customer messages".
- "A second opinion is the same prompt on another vendor's model". Fix rounds and retries go to fresh subagents.
- Every spawned agent's kickoff starts with "Read <path>/worker.md"
  ([`worker.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/worker.md)).
  That file says "The bar in your kickoff is the whole bar. Add no check, gate, sign-off or review round above it" and
  "Never call a tool that shows a person a question".

**Build playbooks.**

- Bug fix: "Every shipped line traces to runtime evidence". Reproduce it yourself "on the matching surface via the
  control skill". "Stage the commits so the failing repro lands before the fix". The reply pastes "failing-then-passing
  repro output verbatim"
  ([`bug-fix.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/bug-fix.md)).
- Feature: "Verify on the matching surface. 'Inconclusive' or wrong-surface is not a pass"
  ([`feature.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/feature.md)).
- Visual parity: "No baseline, no parity claim". "No harness modifications, no baseline tampering". Verified "by image
  diff, not by eye"
  ([`visual-parity.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/visual-parity.md)).
- Autonomous run: a checkable exit predicate first, then "never relax the predicate to declare victory"
  ([`autonomous-run.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/autonomous-run.md)).
- Opening a PR: the body has `Why`, `What changed`, `Scope`, `Tradeoffs`, `Blast Radius`, `Verification`
  ([`opening-a-pr.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/opening-a-pr.md)).

**Verification skills.**

- [`create-verification-skill`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/create-verification-skill/SKILL.md)
  "interview[s] the repo, not the user":
  - It asks about surface, run, drive, observe and isolate. The driver is chosen "existing harnesses first", then
    "browser/CDP for web and Electron, a tmux/PTY harness for CLI/TUI, plain HTTP for services".
  - It writes `verify-<app>/` with Launch, Doctor, Drive, Evidence, Cleanup and Helpers sections.
  - Proof standards: "exercise the real user path, not internal setters or test-only endpoints"; "verify side
    effects"; "mocks only where a production boundary already isolates the external system".
  - Cleanup: "kill what you started", and proof artifacts survive the teardown.
  - It must run once end to end before handover, because "a generated skill that was never executed is a draft".
- The feature map contract
  ([example README](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/create-verification-skill/references/feature-map-example/README.md),
  [`create-note.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/create-verification-skill/references/feature-map-example/create-note.md)):
  - A README with baseline preconditions, driving conventions ("prefer ARIA roles and accessible names") and proof
    rules: "Do not report a skipped entry point as verified through a different path."
  - One file per feature with exactly four H2s: `Sub-features` (short IDs), `How to get to it (user POV)`,
    `Driving it with <harness>` (each action paired with an exact command and observable result), and `Gotchas`.
- [`maintain-verification-skill`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/maintain-verification-skill/SKILL.md):
  - One read-only source reader per feature, then one live pass over every feature.
  - Three invariants for the live pass: doctor before driving and after any surprise, evidence survives every cleanup,
    and nothing a drive started outlives it.
  - It ends `clean`, `changed` (one PR, confined to the skill's directory) or `blocked`. A broken app behaviour is "a
    product regression (report it, don't paper over it in docs)".
- [`create-formal-verification-skill`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/create-formal-verification-skill/SKILL.md):
  "Able to fail. A check that you have never seen fail proves nothing". It records "which files and functions each
  check covers, and the commit at which you last confirmed that the verification describes them", so drift is visible.

**The control-adapter contract**
([`automations/benny/.../control-adapter.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/automations/benny/skills/reproduce-and-fix-issues/references/control-adapter.md)).
benny's repro automation does not know any app. It requires one adapter per app with these capabilities:

- bring up (with stable app markers, telling the target from "a similar window, shell, or production instance");
- drive UI with real user actions only ("Do not set internal state … to create the symptom");
- drive mapped features and states, including reset for "a second independent repro attempt";
- read-only inspect, screenshot, recording "around the full repro path", and cleanup that "must not delete user work".

The adapter must "fail closed", report its capabilities first, "bound retries", keep "secrets out of logs and
artifacts" and "captures outside the repository". A nine-step setup check runs before the automation is enabled. The
repro rules add: "The exact discriminating symptom must appear twice through real UI interaction" and "No confirmed repro
means no authored fix"
([`reproduce-and-fix-issues/SKILL.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/automations/benny/skills/reproduce-and-fix-issues/SKILL.md)).

**Landing.**

- Shipping
  ([`shipping.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/shipping.md)):
  - One fresh verifier per PR runs the change "the way a user would", parent against head, and posts `PASS`,
    `PASS+NOTES` or `FAIL`. "Only a verdict from an agent that did not write the code counts".
  - It lands only the contiguous verified run from the bottom of a stack.
  - "A verdict covers a patch". It compares `git patch-id` at the verdict's SHA with the current head, because "a chain
    rebase moves every PR above it to a new SHA without failing any check".
- Autopilot-full
  ([`autopilot-full.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/autopilot-full.md)):
  - One owner per PR, and a swarm of verifiers at the code-ready head. "The verdict is not clean without the live lane".
  - "Block a PR only for a problem you can show".
  - A loosened gate needs a countersign: "the owner is the one who wants green".
  - Autopilot-stack says "Run the Autopilot-full playbook, but do not merge."
    ([`autopilot-stack.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/autopilot-stack.md)).
- Babysit says "Owner approval is a wait. Babysitting never authorizes merging." and "stop where the human's call
  begins"
  ([`babysit.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/babysit.md)).

**Lessons into structure.**

- [`/correct`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/correct/SKILL.md)
  mines "recent commits, reverts, review comments, agent instruction files" for mistake classes ("A class counts once
  it has happened twice").
  - It fixes each class at the highest level that works: architecture, types, lint, test, docs last.
  - It proves "each new check fails on a real past mistake", and keeps a table pairing each rule with what enforces it.
- [`/no-prose`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/no-prose/SKILL.md)
  replaces enforceable prose with checks, then drops survivors that fail a blinded ablation.
- The Eval playbook blinds candidates ("No `eval`, `test`, `judge` … in any directory, file, or prompt the candidate
  sees")
  ([`eval.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/poteto-mode/playbooks/eval.md)).

**Review helpers.**

- [`/interrogate`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/interrogate/SKILL.md):
  adversaries on several models try to break a change, and "a finding survives only when a run proves it".
- [`/blast-radius`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/blast-radius/SKILL.md):
  a ladder of certainty from "You said so. Worthless on its own" to "You reproduced it in the running app".
- [`/benchmark-checklist`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/benchmark-checklist/SKILL.md):
  seven questions before a number is reported, such as "Why not double?" and "Did it even happen?".
- [`/show-me-your-work`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/show-me-your-work/SKILL.md):
  a `decisions.tsv` trail with "Evidence is a pointer, not prose".
- [`/statechart`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/statechart/SKILL.md):
  draws a TLA+ model or a Lean proof as Mermaid.

**Not shipped in pstack**: `control-ui`, `control-cli` and `/deslop` live in `cursor-team-kit`. Several steps need
Cursor-only features (Bugbot, automations, cloud agents, Projects, `/loop`). In Claude Code they are skipped "with a
one-line note". `/make-bot-ui` builds a page that POSTs to a Grok Bot webhook, binds `0.0.0.0` and installs Tailscale
with `curl … | sudo sh`
([`make-bot-ui/SKILL.md`](https://github.com/cursor/plugins/blob/af458a9b16b38f5777f6961c27cd628910380dfa/pstack/skills/make-bot-ui/SKILL.md)).

### 1.4 verification-skill-example ([poteto/verification-skill-example](https://github.com/poteto/verification-skill-example))

A "heavily fictionalized" sample: `verify-atlas/SKILL.md` plus about 30 feature files. Its README calls the repo a
"Private reference", though it is public. "Driver scripts are intentionally omitted"
([README](https://github.com/poteto/verification-skill-example/blob/d5abe70d0d8c671672b6cef4069363f26c488feb/README.md)).
What [`SKILL.md`](https://github.com/poteto/verification-skill-example/blob/d5abe70d0d8c671672b6cef4069363f26c488feb/.cursor/skills/verify-atlas/SKILL.md)
adds to pstack's generator:

- **Checkout-isolated instances.** For an isolated checkout, "every command takes `--checkout` so the port and
  user-data-dir are derived for this tree". A connect without it "is refused". `doctor` reports "who owns the CDP port,
  watcher liveness, and build freshness".
- **A proof bar.** "Do not submit 'look, it opens' captures". "A video against a stale bundle is not evidence". "Show
  the trigger and the stable end state in the same recording." "Verify side effects, not just pixels".
- **A control CLI** grouped by inspection, navigation, interaction, performance (`trace`, `record`, `wait-settle`),
  streaming (`console`, `network-log`) and health (`doctor`, `cleanup`).
- **A sweep order.** "For broad regression sweeps, walk `references/features/README.md` top to bottom, then
  `multi-surface-journeys.md`"
  ([features README](https://github.com/poteto/verification-skill-example/blob/d5abe70d0d8c671672b6cef4069363f26c488feb/.cursor/skills/verify-atlas/references/features/README.md)).

### 1.5 how ([poteto/how](https://github.com/poteto/how))

A single skill
([`SKILL.md`](https://github.com/poteto/how/blob/b1ef42969ea7a2bb50aa26c2480274828a0385e7/skills/how/SKILL.md)).
"Explain" splits a complex question into 2–4 read-only explorer subagents, and an explainer reconciles their findings.
"Critique" adds critics on several models, scored against a rubric of abstraction fit, data model, boundary
discipline and more
([`critique-rubric.md`](https://github.com/poteto/how/blob/b1ef42969ea7a2bb50aa26c2480274828a0385e7/skills/how/references/critique-rubric.md)).
The skill says "Don't ask — explore and let the user redirect if you're off". One commit, 2026-04-14. A newer copy
ships inside pstack.

### 1.6 Playwright ([microsoft/playwright](https://github.com/microsoft/playwright))

What matters for agent verification, from its docs at the commit above:

- **`playwright-cli`**, "a command-line interface for browser automation designed for coding agents", bundled since
  1.59 as `npx playwright cli`
  ([getting-started-cli.md](https://github.com/microsoft/playwright/blob/0b42939eb4c6c2a6920eebefa130c29e52f411a2/docs/src/getting-started-cli.md)).
  - Commands act on element refs from ARIA snapshots (`snapshot`, `click e15`), or on `getByRole(…)` locators.
  - `video-start`, `video-chapter <title>`, `video-show-actions`, `video-stop`, `tracing-start` and `tracing-stop`.
  - Named sessions (`-s=name`) for several browsers at once.
  - `playwright-cli install --skills=claude` writes skills into `.claude/skills`.
  - It is preferred over the MCP server for coding agents because it avoids "loading large tool schemas and verbose
    accessibility trees into the model context".
- **Video** per test with `video: 'on' | 'retain-on-failure' | 'on-first-retry'`
  ([videos.md](https://github.com/microsoft/playwright/blob/0b42939eb4c6c2a6920eebefa130c29e52f411a2/docs/src/videos.md)).
- **Traces** opened with `npx playwright show-trace trace.zip`. The hosted viewer "loads the trace entirely in your
  browser and does not transmit any data externally"
  ([trace-viewer.md](https://github.com/microsoft/playwright/blob/0b42939eb4c6c2a6920eebefa130c29e52f411a2/docs/src/trace-viewer.md)).
- **ARIA snapshot assertions** (`toMatchAriaSnapshot`), a text form of what a screen shows
  ([aria-snapshots.md](https://github.com/microsoft/playwright/blob/0b42939eb4c6c2a6920eebefa130c29e52f411a2/docs/src/aria-snapshots.md)).
- **Test agents** "planner, generator and healer", installed with `npx playwright init-agents --loop=claude`. The planner
  writes a Markdown test plan, the generator turns it into tests, the healer "automatically repairs failing tests"
  ([test-agents-js.md](https://github.com/microsoft/playwright/blob/0b42939eb4c6c2a6920eebefa130c29e52f411a2/docs/src/test-agents-js.md)).
- On hefesto, nixpkgs has `playwright-driver` and `playwright-test` at 1.59.1 and `playwright-mcp` at 0.0.69 (`nix eval
  nixpkgs#playwright-driver.version`), behind upstream's 1.66.1.

### 1.7 Bombadil ([antithesishq/bombadil](https://github.com/antithesishq/bombadil))

Property-based testing "for user interfaces", MIT, v0.9.0 (2026-12-17)
([manual intro](https://github.com/antithesishq/bombadil/blob/7e3056c32f31b85a186230ad52d779778df79b29/docs/manual/src/01-introduction.md)):

- **Two drivers.** Anything "that uses the DOM", over CDP (WebDriver BiDi for Firefox and Ladybird is experimental),
  or "any program that reads from stdin and writes to a terminal, whether it's a traditional CLI, an interactive
  REPL, or a full TUI".
- **Zero-config defaults.** Without a spec it uses its defaults
  ([spec language](https://github.com/antithesishq/bombadil/blob/7e3056c32f31b85a186230ad52d779778df79b29/docs/manual/src/03-specification-language.md)).
  - Browser: "uncaught exceptions, unhandled promise rejections, error logs, HTTP 4xx and 5xx responses, and more".
  - Terminal: exit code 0 and no malformed UTF-8.
  - Extras such as `noResourceLeak` on heap, DOM nodes or event listeners.
- **Specs** are TypeScript properties built with temporal operators (`always`, `eventually`, `next`) and action
  generators.
- **Exit codes**: 0 finished (time limit included), 1 error, 2 "Property violation(s) detected"
  ([CLI reference](https://github.com/antithesishq/bombadil/blob/7e3056c32f31b85a186230ad52d779778df79b29/docs/manual/src/partials/cli-reference.md)).
- **Traces** can be inspected, replayed with `--reproduce`, and shrunk. Shrinking is "experimental" and starts by
  calibrating "the flakiness of reproducing the violation"
  ([workflows](https://github.com/antithesishq/bombadil/blob/7e3056c32f31b85a186230ad52d779778df79b29/docs/manual/src/04-workflows.md)).
- **Agent skills ship in the CLI** (`bombadil skill show fuzzing`, `investigating-failures`, `writing-specifications`).
  - "Prefer `fuzz` to find bugs", bounded by `--time-limit-fuzz` and `--time-limit-run`.
  - "Use a local or disposable environment. Random actions can submit forms, delete records, and make network
    requests". "Traces and screenshots can contain secrets"
    ([`fuzzing.md`](https://github.com/antithesishq/bombadil/blob/7e3056c32f31b85a186230ad52d779778df79b29/lib/bombadil-cli/src/skills/fuzzing.md)).
- **Install** through a Nix flake (`nix run github:antithesishq/bombadil/v<version>`), npm, Docker or a GitHub Action
  ([getting started](https://github.com/antithesishq/bombadil/blob/7e3056c32f31b85a186230ad52d779778df79b29/docs/manual/src/02-getting-started.md)).

### 1.8 noodle and brainmaxxing

- **noodle** ([poteto/noodle](https://github.com/poteto/noodle)) is a Go orchestrator.
  - Skills carry a prose `schedule:`. A scheduler agent reads a JSON snapshot and writes orders.
  - Each stage runs in a worktree, locally or on Sprites VMs, and merges through a serialised queue
    ([scheduling](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/docs/concepts/scheduling.md)).
  - Modes `auto`, `supervised` (a human merges) and `manual` are "a trust dial"
    ([modes](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/docs/concepts/modes.md)).
  - Last commit 2026-03-19, with examples on `claude-opus-4-6` and `gpt-5.4`.
- **brainmaxxing** ([poteto/brainmaxxing](https://github.com/poteto/brainmaxxing)) is a Markdown vault that a
  SessionStart hook injects.
  - `/reflect` writes lessons, `/meditate` prunes them, and `/ruminate` mines past conversations for "Corrections you
    gave, preferences you repeated"
    ([README](https://github.com/poteto/brainmaxxing/blob/ec4d8e43dee639d6f5d94aed3ca16af7b298ecfc/README.md)).
  - Last commit 2026-02-27.

## 2. Comparison with eff3ct's factory

"Ours" names the file that holds the behaviour. Paths are relative to `~/git/eff3ct0/` unless they say otherwise.
Section 3 turns the gaps into capabilities.

| poteto's idea or tool                                                             | What we already have                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            | Gap                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| --------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| A coordinator that writes no code                                                 | karakuri's `orchestrator` role: "You work no ticket yourself" (`karakuri/share/templates/orchestrator.md`)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | None                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| One agent per job                                                                 | `hitl`, `researcher`, `implementer`, `critic-codex`/`critic-claude`, `orchestrator`, `resources` (`karakuri/share/templates/`)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  | No intake role turning signals into tickets                                                                                                                                                                                                                                                                                                                                                                                                                          |
| noodle's loop (scheduler agent, worktrees, merge queue, `auto` mode)              | `karakuri fanout` over a GitHub map's frontier (`karakuri/libexec/fanout.sh`); `grove wt new` (`grove/README.md`); "p3rkins decides on PRs and merges" (`~/git/CLAUDE.md`)                                                                                                                                                                                                                                                                                                                                                                                                                                                      | None worth taking. Ours is deterministic, and deliberately `supervised`                                                                                                                                                                                                                                                                                                                                                                                              |
| Concurrency caps                                                                  | `karakuri slot`, `--max-working`, the `resources` agent, `app.slice` and nix-daemon bounds (`nixos-config/sandbox/hefesto/karakuri.nix`)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        | Ours is stronger                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| Pause, pickup, handoff                                                            | `karakuri handoff`, `karakuri resume` after reboots, the "Resume test" task document (`nixos-config/sandbox/hefesto/agent-critic.nix`)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | Ours is stronger                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| Rules reaching every agent (`worker.md`)                                          | `~/git/AGENTS.md` and `CLAUDE.md` for every agent, the role templates, the "Verbatim" rule                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | None                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Correction → deterministic check (`/correct`, talk 3:00)                          | `assay-rule` skill and its ladder (`assay/skills/assay-rule/SKILL.md`), `assay rule new`, guard rules with `deny`/`allow` examples tested by `lib.rulesCheck` (`assay/README.md`; 15 rules in `nixos-config/modules/server/agents.nix` and `nixos-config/home/git-workspace.nix`), "Turn every correction into a rule" (`~/git/CLAUDE.md`)                                                                                                                                                                                                                                                                                      | Covered, and ahead on machine-level guards. Missing: mining history for corrections that never became rules                                                                                                                                                                                                                                                                                                                                                          |
| Delete old examples with the rule                                                 | assay-rule: "Existing occurrences are cleaned in the same commit as the rule"                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | None                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Architecture constraints (Dune)                                                   | Ladder step 4, boundary tools such as import-linter                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             | Mechanism exists                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| Language checks for every project                                                 | assay's language table at `32f20fe`: Nix, bash, Python, Scala and TypeScript. TypeScript's turn on with `languages.javascript.enable`: `oxlint`, `knip` (fast); `oxlint-type-aware`, `vitest` with coverage of new code, `osv-scanner-typescript` (full); and a preset that seeds fast-check (`assay/README.md`, "Each language's checks"). The open eff3ct0/assay#67 adds Rust's checks, TypeScript preset 2, and an opt-in `mutation` check (cargo-mutants, StrykerJS) on new code. The `node` template enables `languages.javascript` (`nixos-config/templates/node/devenv.nix`), so new web projects get the TypeScript set | No browser or end-to-end check: `vitest` is a unit runner. fixco has not adopted assay: no `devenv.nix`; for its frontend, its CI runs `pnpm lint` (`next lint`), `pnpm build`, an API-schema freshness check and osv-scanner (for its backend, `cargo fmt`, `clippy`, `cargo test`, a PostgreSQL persistence contract, `cargo audit` and an RLS migration check); its frontend has no test runner (`fixco/.github/workflows/ci.yml`, `fixco/frontend/package.json`) |
| Comment ban                                                                       | assay's `suppressions` check                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    | Deliberate: sandbox pieces require header comments                                                                                                                                                                                                                                                                                                                                                                                                                   |
| Runtime verification: control adapter, feature map, proof bar, isolated instances | Nothing. The critic's "Done" check runs commands or reads (`agent-critic.nix`). karakuri's own tests drive real herdr-core terminals in scratch folders (`karakuri/test/fanout.sh`), a terminal driver we already own                                                                                                                                                                                                                                                                                                                                                                                                           | **Large, in every repo with a surface**: no contract, no driver, no map, no evidence convention                                                                                                                                                                                                                                                                                                                                                                      |
| Video, trace and ARIA evidence (Playwright)                                       | Nothing                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         | Large for web projects                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| Property-based UI and CLI exploration (Bombadil)                                  | `assay-property` for code-level properties (`assay/skills/assay-property/SKILL.md`), with fixed seeds for Hypothesis and, through TypeScript's preset, fast-check                                                                                                                                                                                                                                                                                                                                                                                                                                                               | No surface-level properties                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| Formal verification, with coverage records that show drift                        | assay's `tla` and `lean` checks. Lean has `-- assay: abstracts <path>` / `proved in` links checked both ways, vectors, an axiom audit, and theorem-statement changes in the header (`assay/README.md`)                                                                                                                                                                                                                                                                                                                                                                                                                          | Ours is stronger for Lean. TLA+ models have no `abstracts` links. No statechart pictures                                                                                                                                                                                                                                                                                                                                                                             |
| Independent verifier, verdict per patch, live lane (Shipping, Autopilot)          | One critic on the other vendor with Done, Resume, Verbatim, Differential, and a verdict JSON (`agent-critic.nix`, `karakuri/share/templates/critic-codex.md`) kept as a git note under `refs/notes/critic` (`karakuri/share/agents.md`, "Helpers"; `nixos-config/checks/options/hefesto/34-critic.nix`); `assay collect` reading verdicts is open as eff3ct0/assay#37                                                                                                                                                                                                                                                           | (a) Verdicts hang on a commit SHA, which a rebase orphans, such as a branch's rebase onto main after the Monday rewrite (`nixos-config/AGENTS.md`, "Main's history"). (b) No live lane. (c) No evidence artifacts                                                                                                                                                                                                                                                    |
| Bug fix "repro first", failing repro before the fix in history                    | `mattpocock-skills:tdd`, `:diagnosing-bugs`; `implementer` says to finish as "Finishing a change" says (`karakuri/share/templates/implementer.md`)                                                                                                                                                                                                                                                                                                                                                                                                                                                                              | The implementer has no repro-on-the-surface or evidence step                                                                                                                                                                                                                                                                                                                                                                                                         |
| Babysit a PR to green, never merge                                                | The `steward` skill in hefesto's Claude Code ("Claude is told never to merge it")                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               | None                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Decision trail, morning catch-up                                                  | Task document, tracker comments, orchestrator reports (`orchestrator.md`)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | Small                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| Auto-merge overnight, release fuzz → auto-merged fixes                            | Bot merges only behind a gate: `flake.lock: update` (when hefesto builds), karakuri's `herdr-core` bump (after `nix flake check`), fixco's `deploy-hefesto`. Agents never merge                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Deliberate non-adoption (section 3)                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| Outer loop: signals → tickets (talk 16:06, benny, BettaTech)                      | None. "A run nobody talks to (`claude -p`, CI, timers) leaves prepared work where it is" (`~/git/CLAUDE.md`)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    | Medium                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| Memory vault (brainmaxxing)                                                       | Claude Code auto-memory, assay rules, GLOSSARY/ADR per repo                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     | Do not adopt                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| Measuring the factory                                                             | `assay collect`, the hits log, Grafana (`assay/README.md`; `nixos-config/checks/options/hefesto/66-assay-metrics.nix`)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | No revert rate, no critic outcomes                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| New projects inherit the factory                                                  | `grove new -t <template>` from `nixos-config/templates/` (base, bash, nix, node, python, rust, scala). Every `devenv.yaml` imports `assay/devenv`, and the shared files stay identical (`nixos-config/checks/templates.nix`). `assay preset` writes each language's configuration                                                                                                                                                                                                                                                                                                                                               | The channel exists. It carries no verification capability yet                                                                                                                                                                                                                                                                                                                                                                                                        |
| `/make-bot-ui`                                                                    | The Herdr app on laptop and phone                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               | Not applicable                                                                                                                                                                                                                                                                                                                                                                                                                                                       |

## 3. Recommendations, generalised into our mechanisms

**How a new project gets a capability.** We already have a channel, and every recommendation below rides on it. Option
defaults in assay's devenv module (`assay/devenv/module.nix`) reach every repo that imports `assay/devenv`, which every
template does. A check that `requires` a file or option is skipped until the repo opts in, as `tla` and `lean` are
today. `assay preset` writes configuration the first time and merges later versions. The templates'
shared `AGENTS.md` (`nixos-config/templates/base/AGENTS.md`) tells every agent how to run and test. Skills ship from
assay (`assay/skills/`). Role behaviour ships from karakuri's templates (`karakuri/share/templates/`). Agent policy
ships from nixos-config (`sandbox/hefesto/agent-critic.nix`, `modules/server/agents.nix`).

So "packaged" below means: the mechanism, its default, and the line a new project needs, if any. Effort is agent
working time: S is under a day, M is 1–3 days, L is more. Each recommendation is its own ticket.

### 1. A verification contract in assay: drive the real surface, keep a feature map

The core of poteto's verification layer, generalised from pstack's verify skill, benny's control adapter and
verify-atlas, as an assay capability rather than one project's skill.

- **The option.** `assay.verify` in the devenv module:
  - `surface`: `browser`, `terminal` or `http`.
  - `up`, `doctor` and `down`: shell commands, as `assay.checks.<name>.exec` is today.
  - `url` for a browser or an HTTP service, or `command` for a terminal program.
  - `features`: the map's folder, `verify/features/` by default.

  Unset, nothing runs. This is the control-adapter contract cut to what a script can check: bring up, doctor, cleanup,
  with drive, inspect, screenshot and recording given by the driver.

- **The drivers come with the surface**, from the repo's nixpkgs, as assay brings each language's tools today:
  - `browser`: Playwright's `playwright-cli` (bundled since 1.59; nixpkgs has 1.59.1) with its browsers from
    `playwright-driver.browsers`.
  - `terminal`: herdr-core's `hc run`/`hc read`, which karakuri's tests already drive in scratch folders, or a PTY.
  - `http`: curl.
- **The map** keeps pstack's contract. A `README.md` holds preconditions, driving conventions and proof rules. Each
  feature file has the four H2s: `Sub-features`, `How to get to it (user POV)`, `Driving it with <driver>`,
  `Gotchas`. A front-matter line `covers: <globs>` records the code each feature exercises, as Lean's `abstracts`
  lines do.
- **The checks.**
  - `verify-map` (fast, on once the folder exists): the README indexes exactly the files present, each file has the
    four H2s in order, and every `covers` glob matches files git sees. This is pstack's "index hygiene", made
    deterministic.
  - In the header of `assay check` and in `assay new-code`'s JSON: the features whose `covers` match the change, listed
    and failing nothing, as theorem-statement changes are today. That list is what the critic and the implementer
    drive (#2, #5).
  - `verify-smoke` (full run, on once `up` is set): up, doctor, run every scripted journey, down. Then check that the
    evidence survives the cleanup, the step pstack makes its generator pass. Scripted journeys are Playwright specs (run by
    #6's check) or bats files beside a feature. Prose-only recipes stay for agents, following the pyramid's order: deterministic
    first.
- **Evidence** goes under `$ASSAY_DIR/verify/<head sha>/<feature>/` (outside the tree, as coverage reports already
  are): screenshots, an ARIA snapshot, a video with a chapter per step, the trace, and for a terminal the screen text
  and exit code. The proof bar comes from verify-atlas and pstack: the trigger and the end state in one recording, side
  effects read back, no internal setters.
- **The skill.** `assay-verify`, beside `assay-rule` and `assay-property`. It is pstack's create and maintain pair,
  rewritten in our terms:
  - interview the repo, not the person;
  - prove the contract once end to end before handover;
  - keep the map honest (`clean`, `changed` or `blocked`, and a broken behaviour is reported as a product bug, never
    hidden by a map edit).
- **How a new project gets it.**
  - The `node` template sets `assay.verify.surface = "browser"`. `bash` sets `terminal`. Others leave it unset.
  - `assay verify init`, or a `verify` preset, writes the README skeleton and one feature file from the template.
  - The base template's `AGENTS.md` gains a "Verify" line next to "Test".
  - Existing repos adopt it in a change of their own, as `docs/adoption.md` already says for assay.
- **First adopters.** fixco (browser; Spanish user flows such as facturas, gastos, nóminas, modelos 303 and 130), then
  karakuri and grove (terminal: `karakuri fanout --dry-run`, `grove wt ls` against scratch roots).
- **Effort.** L in total: M for the option, checks and drivers, M for the skill, S per adopter.
- **Risk.**
  - Browsers on NixOS: use nixpkgs' browsers and pin the npm package to nixpkgs' version, never Playwright's own
    download. This needs a prototype.
  - Fixtures and test accounts may need secrets only p3rkins can give.
  - Maps drift, which `covers` and the maintain pass address.
- **Lands in.** `eff3ct0/assay` (option, checks, skill), `eff3ct0/nixos-config` (`templates/`).

### 2. The critic gets a "Live" check, with evidence in the verdict

- **What.** A fifth check in the Critic item.
  - In a repo with `assay.verify`, the critic brings the surface up at the base and at the head.
  - It drives the features the change's `covers` list names, following each feature file, and the scripted journeys.
  - Each check's entry in the verdict carries artifact paths.
  - Without `assay.verify` it is `not applicable`, so nothing changes for repos that have not adopted it.
- **Rules carried over.**
  - "The verdict is not clean without the live lane" and "Inconclusive or wrong-surface is not a pass" (pstack).
  - "Show the trigger and the stable end state in the same recording" (verify-atlas).
  - A failure is reproduced twice before it counts (benny: "must appear twice"), so a flaky UI cannot fail a good
    change.
- **Why.** p3rkins reviews a short video and a verdict instead of reading every line: the tweet's step 4, without its
  auto-merge.
- **Packaged in.**
  - The Critic item in `nixos-config/sandbox/hefesto/agent-critic.nix`, which every agent on hefesto gets through
    `~/git/AGENTS.md`.
  - `karakuri/share/templates/critic-*.md`, which tell the critic how to run it.
  - An `artifacts` field in assay's verdict schema (eff3ct0/assay#37).
- **Effort.** S for the text. M with the schema field and artifact storage (see question 2).
- **Risk.** Longer critic runs. The existing 15-minute cap already marks slow checks "unrun".

### 3. Per-worktree instances from grove

- **What.** `grove wt env`, or variables grove writes into each worktree, give a stable identity per worktree: a
  name, a port base, and a scratch data folder derived from the worktree path. `assay.verify.up` uses them, for example
  `docker compose -p "$GROVE_WT_ID"` on `127.0.0.1:$GROVE_PORT`. `doctor` refuses an instance that this worktree did
  not start.
- **Why.** verify-atlas derives "the port and user-data-dir … for this tree" and refuses to drive another instance.
  We run several implementers at once, each in its own worktree. Without this they fight over ports and data, or
  drive each other's apps.
- **Packaged in.** `eff3ct0/grove` (command and variables, documented in its README and in the generated
  `~/git/AGENTS.md`). Every project gets it, because every worktree comes from grove.
- **Effort.** S–M.
- **Risk.** Low. Ports stay on loopback, as the machine policy requires.

### 4. Bind critic verdicts to the patch, not the commit

- **What.** Each verdict JSON records `git patch-id --stable` of `base..head`. `assay verdict check <branch>` says
  whether the branch's current patch still matches a verdict's. Shipping step 3 uses the same idea.
- **Why.** Our notes under `refs/notes/critic` hang on commit SHAs. A rebase orphans them, such as the `git pull --rebase` a
  branch needs after a Monday's `compact-lock-updates` rewrites main. "Was this exact change reviewed?" then has no answer. #2
  and #9 need that answer.
- **Packaged in.** `eff3ct0/assay` (schema with #37, subcommand), the Critic item, the critic templates. Every repo gets
  it with the critic.
- **Effort.** S.
- **Risk.** Low.

### 5. The implementer works from evidence: repro first, proof in the PR

- **What.** Steps in karakuri's `implementer` role, generic over any repo:
  - For a bug: reproduce it on the surface (`assay.verify` when the repo has it, otherwise the command a user runs)
    before changing code.
  - Land the failing repro, as a test or a scripted journey, before the fix in history.
  - Put the evidence paths in the PR's verification section.
  - "Inconclusive" is reported as inconclusive, never as a pass.
    These come from pstack's Bug fix and Feature playbooks.
- **Packaged in.** `karakuri/share/templates/implementer.md`, and the same steps for people's own sessions as a
  line in "Finishing a change" (`agent-critic.nix`).
- **Effort.** S.
- **Risk.** Slower tickets where nothing can be driven. The step falls back to "the command a user runs".

### 6. A browser-journey check beside assay's TypeScript set, and fixco's adoption

- **What assay already has.** At `32f20fe`, TypeScript's checks: `oxlint` and `knip` in the fast set, then
  `oxlint-type-aware`, `vitest` with coverage of new code and `osv-scanner-typescript`, plus a preset (pnpm's
  release-age cooldown, fast-check seeded through `vitest.setup.ts`). The `suppressions` check already reads
  Playwright's `test.skip(<condition>, "<why>")` (`assay/README.md`). The open eff3ct0/assay#67 adds Rust's checks,
  TypeScript preset 2 and an opt-in `mutation` check for Rust and TypeScript (cargo-mutants, StrykerJS over the
  change's lines: "A surviving mutant … fails the check"). That covers the mutation tests on Cindy Sridharan's chart.
- **What is missing.** A check for browser journeys. `vitest` runs unit tests, and nothing runs the scripted journeys
  of #1. Proposed: a full-run `playwright` check, on when `assay.verify.surface = "browser"` and a Playwright config
  exist. It runs `playwright test` against the `assay.verify` instance with `video: 'retain-on-failure'` and traces,
  writing under `$ASSAY_DIR`.
- **The first adopter.** fixco has not adopted assay: it has no `devenv.nix`. For its frontend, its CI runs `pnpm lint`
  (`next lint`), `pnpm build`, an API-schema freshness check and osv-scanner, and its frontend has no test runner;
  for its backend it runs `cargo fmt`, `clippy`, `cargo test`, a PostgreSQL persistence contract, `cargo audit` and an
  RLS migration check (`fixco/.github/workflows/ci.yml`, `fixco/frontend/package.json`). Its adoption, a change of its own as
  `assay/docs/adoption.md` says, comes before #1 and #2 can work there. It gets the TypeScript set for `frontend/`
  (`languages.javascript.directory`) now, and the Rust set for `backend/` once #67 lands.
- **Packaged in.** `eff3ct0/assay` (the check, beside TypeScript's in `devenv/languages/typescript.nix` or with #1's
  drivers). New web projects already get the TypeScript set through the `node` template, and the journey check with
  `assay.verify.surface`.
- **Effort.** S–M for the check. M for fixco's adoption, after #67.
- **Risk.** Browsers on NixOS, as in #1. fixco moves from ESLint (`next lint`) to oxlint, which may report new
  findings to clean up in the adoption change.

### 7. An opt-in `bombadil` check, and fuzz campaigns as slot jobs

- **What.** An opt-in assay check, like `tla`, that brings Bombadil from its flake:
  - It runs `bombadil <surface> test` against the `assay.verify` instance with the defaults, plus
    `verify/bombadil/spec.ts` when present, bounded by a time limit.
  - Exit 2 fails the check, and the trace path goes in the log.
  - Longer `bombadil … fuzz` campaigns are not a check. They run on demand in a `karakuri slot`, and each shrunk trace
    becomes an issue with its `--reproduce` command, for an effort to work and p3rkins to merge.
- **Why.** Zero-config properties (no uncaught exceptions, no 5xx, exit 0, no resource leaks) find the paths nobody
  scripted. The talk reports UI bugs caught this way, at low cost once #1 can bring a surface up.
- **Packaged in.** `eff3ct0/assay` (`assay.checks.bombadil.enable = true`, the drivers from #1). Any project with
  `assay.verify` turns it on with one line.
- **Effort.** S–M on top of #1.
- **Risk.** v0.9.0, and shrinking is experimental. False positives from third-party scripts. Never point it at a live
  instance or real data: its own skill warns that "random actions can submit forms, delete records".

### 8. Mine corrections that never became rules

- **What.** A read-only job that reads the account's Claude Code transcripts (`~/.claude/projects/*/*.jsonl`), PR
  review comments and reverts, and clusters repeated corrections. A class counts at two occurrences, as `/correct`
  counts it. It compares each class with the guard rule list and the repos' assay rules, and files one issue per
  class that has no enforcing rule, quoting the corrections verbatim.
- **Why.** "Turn every correction into a rule" depends on the agent noticing in the moment. This catches the misses,
  and it feeds assay's existing ladder.
- **Packaged in.** `eff3ct0/assay`, beside `assay collect` (same machine-level module, a user timer). It files issues
  only and spreads nothing, as the rule for unattended runs requires. It covers every repo under `collect.root`.
- **Effort.** M.
- **Risk.** Noise, and privacy: transcripts stay local, and only quoted text leaves the machine (question 4).

### 9. Measure the factory

- **What.** `assay collect` (eff3ct0/assay#37) records reverts per landed change, critic verdicts per check (with #4's
  patch binding), and how often the live check ran. The existing Grafana dashboard shows them.
- **Why.** poteto's case rests on numbers. Even hers undercounts: a fix in a later PR escapes the revert rate, as the
  event's summary notes. We cannot yet say whether our critic catches anything, or which check fails most.
- **Packaged in.** `eff3ct0/assay`. Every collected repo gets it.
- **Effort.** M.
- **Risk.** Small numbers on a one-person team: read trends, not rates.

### 10. An intake step for the outer loop

- **What.** A karakuri role or command that turns signals into tickets on a map, labelled for p3rkins to accept before
  anything spreads. Signals: a failed `check` on a default branch, a failed nightly apply, an app's error tracker,
  Bombadil findings from #7. This is BettaTech's "human accepts" gate and benny's "every stage can stop the line": a
  triage that can answer "expected behaviour", "duplicate" or "not reproduced", and attaches evidence.
- **Packaged in.** `eff3ct0/karakuri` (role template or `karakuri intake`). Signal sources are per machine, in
  nixos-config.
- **Effort.** M–L.
- **Risk.** Ticket noise. It must dedupe and prefer no ticket over a guessed one, as benny's triage says.

### 11. Smaller borrowings (each S)

- `/benchmark-checklist`'s seven questions as an assay skill, for any repo that reports a performance number.
- `abstracts` links for TLA+ models, as Lean has, plus a statechart picture of a model for a human reviewer. Both go in
  assay.
- A decision trail for long unattended tickets, as rows on the ticket rather than a file, in the `implementer` template.
- `playwright-cli install --skills=claude` output, vendored once after review into assay's `assay-verify` skill rather
  than installed per repo.

### What we should NOT adopt

- **Overnight auto-merge** ("land the stack even if ci flakes. i want everything merged by morning"; release fuzz →
  fix → auto-merge).
  - `nixos-config`'s `main` is applied to hefesto every night at 04:00 with nobody reviewing. An agent merge there
    changes the server unseen.
  - Our rule is "p3rkins decides on PRs and merges".
  - poteto earns auto-merge with 167 encoded corrections, daily releases and a team of 227. Even then, her own
    Shipping playbook never merges on CI alone, and Babysit gives a flake one rerun, not a pass.
  - Autopilot-_stack_ ("Run the Autopilot-full playbook, but do not merge.") is the model that fits us. The safe subset is what we already do: bot
    merges behind a gate.
- **noodle as our orchestrator.**
  - It duplicates karakuri.
  - It has been dormant since 2026-03-19.
  - Its scheduler is an LLM that reads prose `schedule:` fields. Ours is deterministic.
  - Its `auto` mode merges into main.
- **brainmaxxing's vault.**
  - It is prose, the bottom layer of poteto's own pyramid.
  - We already turn corrections into enforced rules, and Claude Code has auto-memory.
  - A third memory store splits the truth. `/ruminate`'s one good idea is #8.
- **Installing pstack wholesale.**
  - It is built for Cursor: cloud agents, Projects, Bugbot, automations, `/loop`, `cursor-team-kit`'s `control-ui`.
  - Several rules contradict ours:
    - `worker.md`'s "Add no check, gate, sign-off or review round above it" and "Never call a tool that shows a person
      a question";
    - `poteto-mode`'s "external actions … proceed without asking";
    - its PR body shape;
    - Shipping's and Autopilot-full's merge steps.
  - About 60 skills of prose also cost context.
  - Port single ideas, as section 3 does.
- **Playwright's healer agent** (it "automatically repairs failing tests"). A test that an agent edits until it passes
  is the "baseline tampering" that pstack's own Visual parity playbook forbids. A failing journey is a finding. A
  repair is a change that goes through the critic.
- **`/make-bot-ui`.** It binds `0.0.0.0`, runs `curl … | sudo sh` and `sudo tailscale up`, and wakes a proprietary
  bot. That breaks our loopback-only, no-sudo and "exposure is p3rkins's decision" rules (`/etc/claude-code/CLAUDE.md`).
- **A blanket comment ban.** Our sandbox pieces require header comments. A narrower assay rule is possible later if
  corrections show the need.
- **Per-role model routing (`/setup-pstack`).** Our roles pin their models, and the critic's vendor is fixed on
  purpose.

### Ranking at a glance

| Rank | Capability                                 | Packaged in                                                 | New projects get it by                                                                           | Effort |
| ---- | ------------------------------------------ | ----------------------------------------------------------- | ------------------------------------------------------------------------------------------------ | ------ |
| 1    | Verification contract and feature map      | assay (option, checks, skill), nixos-config templates       | the template's `assay.verify.surface`, `assay verify init`                                       | L      |
| 2    | Critic "Live" check with evidence          | `agent-critic.nix`, karakuri critic templates, assay schema | the critic every change already gets                                                             | S–M    |
| 3    | Per-worktree instances                     | grove                                                       | every worktree comes from grove                                                                  | S–M    |
| 4    | Verdicts bound to patches                  | assay schema and subcommand, critic item                    | the critic                                                                                       | S      |
| 5    | Implementer repro-first and evidence       | karakuri `implementer`, "Finishing a change"                | every effort's tabs                                                                              | S      |
| 6    | Browser-journey check; fixco adopts assay  | assay; fixco                                                | the `node` template already gets the TypeScript set; the check comes with `assay.verify.surface` | S–M    |
| 7    | Opt-in `bombadil` check and fuzz slot jobs | assay, karakuri slot                                        | one line once `assay.verify` is set                                                              | S–M    |
| 8    | Correction miner                           | assay (beside `assay collect`)                              | every repo under `collect.root`                                                                  | M      |
| 9    | Factory metrics                            | assay collect, Grafana                                      | every collected repo                                                                             | M      |
| 10   | Intake step                                | karakuri                                                    | per machine signals                                                                              | M–L    |

## 4. Open questions for p3rkins

1. **The contract's home (#1).** Should the verification contract live in assay, which every template already
   imports, or in a new repo? This document assumes assay, as its checks and skills already live there.
2. **Where evidence lives (#1, #2).** `$ASSAY_DIR` disappears with the worktree, and the critic's folder is removed
   after the verdict. Should screenshots and short videos go to the PR (GitHub has no API to upload attachments), an
   orphan `evidence` branch, or a folder on hefesto? What size limit?
3. **Live-check gate (#2).** Should a live failure that reproduces twice block the critic's pass, or only be
   reported?
4. **Transcript mining (#8).** May a timer read `~/.claude/projects` transcripts and quote your corrections in GitHub
   issues? Should they be issues in the repo concerned, private by default?
5. **Verification environments (#1, #3, #7).** May agents run each project's stack in rootless Docker on loopback,
   seeded from a scrubbed copy of the data? fixco may need test users or a Supabase project, so new secrets.
6. **Intake (#10).** Which signals should become tickets, and in which repo's tracker? Under the current rule they would
   be filed, never spread.
7. **Order.** Start with the cheap, independent pieces (#4, #5, #3) while #1 is designed, or design #1 first with fixco
   as the prototype?
8. **The two unverified tweet claims** ("Matcha", the five-stage board) may come from a source not found here, such
   as a post on X. Want them chased?
