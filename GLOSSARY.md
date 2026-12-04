# karakuri

The words karakuri's commands and documents use.

**Map**:
A GitHub issue whose sub-issues are the tickets of one effort; any parent issue works.

**Frontier**:
A map's open sub-issues with no open blocker (GitHub's native blocking) and no assignee, in the map's order: what
`karakuri fanout` opens tabs for.

**Claim**:
Assigning a ticket to oneself before its agent starts, so that a second run, by anyone, skips it. A ticket whose agent
did not start is unclaimed again.

**Space** and **tab**:
herdr's: a space groups tabs, and a tab shows terminals. `karakuri fanout` makes them by labelling each agent's
terminal (`herdr.space`, `herdr.tab`) and naming them in herdr-core's `herdr-app` document.

**Slot**:
One of the machine's places for a heavy job (a build, a test suite, a container), held as an `flock` for as long as
the job runs.
_Avoid_: lock (the file behind a slot)

**Capacity**:
How many slots the machine has: the number in the slot folder's `capacity` file, 4 when it is missing.

**Alias**:
An old command name kept for a while, which runs a karakuri subcommand and prints the old name: `herdr-fanout`,
`agent-slot`.
