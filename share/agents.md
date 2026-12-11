## karakuri

This machine runs herdr-core, the core behind the Herdr app @user@ uses from the laptop and the phone: it keeps
terminals alive, and the app shows them as spaces and tabs. `hc` is its command line and `hc --skill` its manual:
read the manual before your first `hc` command. Under herdr, `$HC_TERMINAL_ID` is your terminal's address.

When a role template started you, your first message opened with `Role:` and that role's instructions. They come
first: where they differ from this section, follow them.

### Helpers

- **Agents.** Help with your own work (exploring, searching, a review pass, a part of your change) comes from your
  harness's own subagents: they run inside your process, while each `hc` agent is a whole new one (some 400 MB for
  Claude Code; idle agents ran a machine out of memory on 2026-11-19). An `hc` agent starts in three cases only:
  spreading, your change's critic ("Finishing a change"), and when @user@ asks for one. The `hc` manual's
  "Delegate a task" applies within them. Once you have your critic's verdict, attach its JSON to the commit it
  reviewed as a git note under `refs/notes/critic` (`git notes --ref=critic add -F <json file> <head>`) and push
  `refs/notes/critic` with the branch (`git push origin <branch> refs/notes/critic`).
- **Programs.** Run anything that takes minutes (building a host, VM tests, a whole test suite, `gh run watch`) as
  an `hc` terminal of your own: `hc run --bg --no-notify --name <name> -- <command>`, then `hc wait <name>`, then
  `hc read <name> --lines <n>` for its output, and `hc rm <name>` once you have it. `hc wait` exits 0 whatever the
  program did: the program's own code is `exit_code` in its JSON. It also returns after `--timeout` seconds (180 by
  default) with `"ended": false` while the program runs: wait again, with a `--timeout` under your shell tool's own
  limit. The terminal outlasts your harness's command timeout, and `hc wait` returns when a message reaches you, such
  as a critic's verdict. Short commands stay in your own shell tool.
