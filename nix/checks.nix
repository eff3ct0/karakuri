# The flake's checks: the bats suite against the package (test/), and both modules evaluated on sample machines.
{
  pkgs,
  nixpkgs,
  home-manager,
  herdr-core,
  package,
  nixosModule,
  homeModule,
  src,
}:
let
  inherit (pkgs) lib;

  # A home with karakuri on: its home-path holds the command and the aliases.
  hm = home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    modules = [
      homeModule
      {
        home = {
          username = "alice";
          homeDirectory = "/home/alice";
          stateVersion = "26.05";
        };
        programs.karakuri.enable = true;
      }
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
        KARAKURI_BIN = "${package}/bin";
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
        bin=${hm.activationPackage}/home-path/bin
        for name in karakuri herdr-fanout agent-slot; do
          [ -x "$bin/$name" ]
        done
        { $bin/karakuri --help; } | grep -q '^Usage: karakuri <command>'
        touch $out
      '';
}
