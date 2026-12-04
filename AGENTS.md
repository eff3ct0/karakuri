# karakuri

The agent layer on top of herdr: what makes coding agents on one machine work together, apart from herdr itself,
which stays vanilla. Today it is a bash command, `karakuri` (`karakuri.sh`), with two subcommands in `libexec/`:
`karakuri fanout` (`fanout.sh`), which spreads a map's frontier into herdr tabs, one agent per ticket, and
`karakuri slot` (`slot.sh`), the shared semaphore agents take before a heavy job; and a Nix flake (`nix/`) with its
packages (`karakuri`, and the aliases `herdr-fanout` and `agent-slot`, each a package of its own), a home-manager
module that puts the command and the aliases chosen on an account's PATH (`nix/home-manager.nix`) and a NixOS
module with the machine-wide bounds that keep agents behind the machine's own services (`nix/nixos.nix`: the user
managers' `app.slice` and the nix-daemon). `README.md` says how a machine uses it, and `GLOSSARY.md` holds the
vocabulary.

The role templates, the herdr instructions for agents, the declared herdr-core and the resume of tabs after a reboot
are meant to land here next; each change implements a GitHub issue, read it before changing behaviour.

## Related repos

- Depends on: `eff3ct0/assay`, whose devenv module (the devenv input `assay`) runs this repo's checks.
- Used by: NixOS and home-manager configurations, through `nixosModules.default`, `homeManagerModules.default` and the
  packages (`karakuri`, `herdr-fanout`, `agent-slot`). They are named generically on purpose: karakuri is public, and the configurations that use it may be
  private. What they rely on:
  - the modules' options: `programs.karakuri.{enable,package,aliases}`, and `karakuri.resources.appSlice` and
    `karakuri.resources.nixDaemon.{maxJobs,cores,cpuSchedPolicy,ioSchedClass,ioSchedPriority,unit}`, each of which
    writes nothing while unset;
  - the commands `karakuri fanout` and `karakuri slot`, and the aliases `herdr-fanout` and `agent-slot`, which print
    their own names: their options, output, exit codes, the herdr labels and the `herdr-app` document they write, the
    `gh` claims, the slot folder (`~/.local/state/agent-slots`, `AGENT_SLOT_DIR`), its `capacity` file and
    `AGENT_SLOT_HELD`;
  - `herdr-core` and `grove` on the PATH of whoever runs `karakuri fanout`: karakuri brings neither.
- It drives herdr-core (its CLI and its `herdr-app` document) and `gh`, which are not repos of ours.

## Run

- `nix run . -- <command>`, or `./karakuri.sh <command>` from this checkout, with jq, gh, flock and herdr-core on the
  PATH (`nix develop` brings them).
- Try `karakuri fanout` without touching anything: `--dry-run`. Try `karakuri slot` without the machine's slots:
  `AGENT_SLOT_DIR=$(mktemp -d) ./karakuri.sh slot status`.
- `nix build .#karakuri` builds the command; `nix build .#herdr-fanout .#agent-slot` the aliases.

## Test

- `devenv test`: what CI runs (`.github/workflows/check.yml`): assay's checks, among them shellcheck and shfmt over
  every shell file, nixfmt, statix, deadnix, `nix flake check`, and `bats test` under kcov with coverage of the
  branch's new lines. While working, `devenv shell -- assay check [--fast] [<check>...]`.
- `nix develop -c bats test`: the suite from this checkout.
  - `test/cli.bats`: the subcommands, and the aliases under their own names.
  - `test/fanout.bats` runs `test/fanout.sh`, which runs `libexec/fanout.sh` against a real herdr-core (the one on the
    PATH, nixos-unstable's) started in scratch folders, with fake `gh`, `grove` and agent. It never touches a live
    core: it aborts unless the core's socket is under its scratch folder.
  - `test/slot.bats` runs `test/slot.sh` with `AGENT_SLOT_DIR` in a scratch folder, once as `karakuri slot` and once
    as `agent-slot`.
  - New behaviour gets a case there; a fake grows with any new `gh` or herdr-core call.
- `nix flake check`: the suite against the built packages (`KARAKURI_BIN`), shellcheck, and both modules evaluated on
  sample machines (`nix/checks.nix`): each option writes its setting, with none set the machine is as without the
  module, and the account gets the aliases it chose.

Keep everything generic: no machine names, people, secrets or absolute paths outside test fixtures. A machine's values
(its bounds, its account) live in its own configuration.
