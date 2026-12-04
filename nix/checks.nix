# The flake's checks: the bats suite against the package (test/), and both modules evaluated on sample machines.
{
  pkgs,
  nixpkgs,
  home-manager,
  herdr-core,
  packages,
  nixosModule,
  homeModule,
  src,
}:
let
  inherit (pkgs) lib;

  # A home with karakuri on: its home-path holds the command and the aliases chosen, every one by default.
  homeWith =
    karakuri:
    (home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        homeModule
        {
          home = {
            username = "alice";
            homeDirectory = "/home/alice";
            stateVersion = "26.05";
          };
          programs.karakuri = {
            enable = true;
          }
          // karakuri;
        }
      ];
    }).activationPackage;
  hm = homeWith { };
  hmOneAlias = homeWith { aliases = [ "agent-slot" ]; };

  # The command and every alias in one bin/, as the tests run them.
  bin = pkgs.symlinkJoin {
    name = "karakuri-with-aliases";
    paths = [
      packages.karakuri
      packages.herdr-fanout
      packages.agent-slot
    ];
  };

  # A machine with the module, and the settings each option writes.
  nixosWith =
    settings:
    (nixpkgs.lib.nixosSystem {
      inherit (pkgs.stdenv.hostPlatform) system;
      modules = [
        nixosModule
        {
          system.stateVersion = "26.05";
          karakuri.resources = settings;
        }
      ];
    }).config;
  written = config: {
    appSlice = config.systemd.user.slices.app.sliceConfig or { };
    maxJobs = config.nix.settings.max-jobs;
    cores = config.nix.settings.cores;
    cpu = config.nix.daemonCPUSchedPolicy;
    ioClass = config.nix.daemonIOSchedClass;
    ioPriority = config.nix.daemonIOSchedPriority;
    unit = lib.filterAttrs (
      name: _:
      lib.elem name [
        "CPUWeight"
        "IOWeight"
        "MemoryHigh"
        "MemoryMax"
      ]
    ) config.systemd.services.nix-daemon.serviceConfig;
  };
  bare = nixosWith { };
  set = nixosWith {
    appSlice = {
      MemoryHigh = "3G";
      MemoryMax = "4G";
      CPUWeight = 40;
      IOWeight = 30;
    };
    nixDaemon = {
      maxJobs = 2;
      cores = 3;
      cpuSchedPolicy = "batch";
      ioSchedClass = "best-effort";
      ioSchedPriority = 6;
      unit = {
        CPUWeight = 20;
        MemoryHigh = "1G";
      };
    };
  };
  expected = {
    appSlice = {
      MemoryHigh = "3G";
      MemoryMax = "4G";
      CPUWeight = 40;
      IOWeight = 30;
    };
    maxJobs = 2;
    cores = 3;
    cpu = "batch";
    ioClass = "best-effort";
    ioPriority = 6;
    unit = {
      CPUWeight = 20;
      MemoryHigh = "1G";
    };
  };
  # Without settings, the module writes nothing: the machine is what it would be without it.
  without =
    written
      (nixpkgs.lib.nixosSystem {
        inherit (pkgs.stdenv.hostPlatform) system;
        modules = [ { system.stateVersion = "26.05"; } ];
      }).config;
in
{
  tests =
    pkgs.runCommand "karakuri-tests"
      {
        nativeBuildInputs = with pkgs; [
          bash
          bats
          coreutils
          findutils
          jq
          shellcheck
          util-linux
          herdr-core
        ];
        KARAKURI_BIN = "${bin}/bin";
      }
      ''
        cp -r ${src} src
        chmod -R u+w src
        cd src
        shellcheck karakuri.sh libexec/*.sh test/*.sh test/*.bats test/helpers.bash
        patchShebangs karakuri.sh libexec test
        bats test
        touch $out
      '';

  modules =
    pkgs.runCommand "karakuri-modules"
      {
        written = builtins.toJSON (written set);
        expected = builtins.toJSON expected;
        bare = builtins.toJSON (written bare);
        without = builtins.toJSON without;
      }
      ''
        [ "$written" = "$expected" ]
        [ "$bare" = "$without" ]
        bin=${hm}/home-path/bin
        for name in karakuri herdr-fanout agent-slot; do
          [ -x "$bin/$name" ]
        done
        $bin/karakuri --help >karakuri.txt
        grep -q '^Usage: karakuri <command>' karakuri.txt
        $bin/herdr-fanout --help >herdr-fanout.txt
        grep -q '^Usage: herdr-fanout ' herdr-fanout.txt
        one=${hmOneAlias}/home-path/bin
        [ -x "$one/karakuri" ] && [ -x "$one/agent-slot" ] && [ ! -e "$one/herdr-fanout" ]
        # The flake's alias packages hold their command alone.
        [ "$(ls ${packages.herdr-fanout}/bin)" = herdr-fanout ]
        [ "$(ls ${packages.agent-slot}/bin)" = agent-slot ]
        touch $out
      '';
}
