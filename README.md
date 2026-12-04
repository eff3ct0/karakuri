# karakuri

The agent layer on top of [herdr](https://herdr.dev/): how coding agents on one machine share the work and the
machine. herdr hosts the terminals and the agents; karakuri adds what is ours, so that herdr stays vanilla and
replaceable. The name is the Edo-period mechanical automata, からくり.

## What it has today

- **`karakuri fanout <map>`**: one herdr tab per ticket on a GitHub map's frontier (its open sub-issues with no open
  blocker and no assignee), each with an agent on its ticket, claimed first. It writes the space and the named tabs
  into herdr-core's `herdr-app` document, so the Herdr app shows them without doing anything, and it opens no more
  agents than `--max-agents` leaves room for. `karakuri fanout --help` has the rest.
- **`karakuri slot run [-l <label>] -- <cmd>`**: waits for one of the machine's slots and runs a heavy job holding
  it (`flock`, freed by the kernel when the job ends, however it ends); `karakuri slot status` shows who holds each.
  The capacity is a number in `~/.local/state/agent-slots/capacity` (4 when missing), which whoever watches the
  machine may change while jobs run.
- **Resource bounds** (NixOS module): settings for the user managers' `app.slice`, where herdr-core's terminals and
  rootless Docker run, and for the nix-daemon, whose builds run outside it.

## On a machine

`flake.nix`:

```nix
inputs.karakuri = {
  url = "github:eff3ct0/karakuri";
  inputs.nixpkgs.follows = "nixpkgs";
  inputs.nixpkgs-unstable.follows = "nixpkgs-unstable";
  inputs.home-manager.follows = "home-manager";
};
```

The NixOS configuration:

```nix
{ inputs, ... }:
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

  # The account the agents run as: `karakuri`, and by default both aliases.
  home-manager.users.<account> = {
    imports = [ inputs.karakuri.homeManagerModules.default ];
    programs.karakuri.enable = true;
  };
}
```

An alias can go elsewhere instead, such as on every account's PATH:

```nix
home-manager.users.<account>.programs.karakuri.aliases = [ "agent-slot" ];
environment.systemPackages = [ inputs.karakuri.packages.${pkgs.stdenv.hostPlatform.system}.herdr-fanout ];
```

`karakuri fanout` also needs `herdr-core`, `gh` (logged in) and `grove` on the account's PATH; karakuri brings none of
them.

## The old names

`herdr-fanout` and `agent-slot` are aliases of `karakuri fanout` and `karakuri slot`, packages of their own that print
their own names, so running agents, the briefs they hand on and the instructions that name them keep working. They stay until the agents'
instructions and role templates, which move here next, name `karakuri fanout` and `karakuri slot`, and for two weeks
after that change is applied, so that briefs written before it have finished. Their removal is a pull request of its
own. Until then, `karakuri fanout`'s default prompt keeps telling agents to take a slot with `agent-slot run`.
