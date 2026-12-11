# karakuri's NixOS module, flake.nix's nixosModules.default: the machine-wide bounds that keep agents behind the
# services a machine is for, and karakuri's Claude Code hook. Agents' terminals (herdr-core's) and rootless containers
# run in each user manager's app.slice; the Nix builds they trigger run in the nix-daemon's own cgroup, outside it, so
# each gets its own bounds. Every option is empty, null or false by default, which writes nothing: the values are the
# machine's.
self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.karakuri.resources;
  labels = config.karakuri.claudeCode.sessionLabels;
  # The hook on each event it handles, as Claude Code's settings take hooks.
  hook = {
    type = "command";
    command = "${lib.getExe labels.package} session-label";
  };
  events = [
    "SessionStart"
    "UserPromptSubmit"
    "Stop"
    "StopFailure"
    "SessionEnd"
  ];
  inherit (lib) mkOption types;
  unitSettings = types.attrsOf (
    types.oneOf [
      types.bool
      types.int
      types.str
    ]
  );
in
{
  options.karakuri.resources = {
    appSlice = mkOption {
      type = unitSettings;
      default = { };
      example = {
        MemoryHigh = "12G";
        MemoryMax = "16G";
        CPUWeight = 50;
        IOWeight = 50;
      };
      description = ''
        Resource-control settings of the user managers' `app.slice`, where herdr-core's terminals and rootless Docker
        run (`systemd.user.slices.app.sliceConfig`). app.slice is systemd's own unit, so NixOS writes them as a
        drop-in on it.
      '';
    };

    nixDaemon = {
      maxJobs = mkOption {
        type = types.nullOr (types.either types.ints.positive (types.enum [ "auto" ]));
        default = null;
        example = 4;
        description = "How many builds the nix-daemon runs at once (`nix.settings.max-jobs`); null leaves it alone.";
      };

      cores = mkOption {
        type = types.nullOr types.ints.unsigned;
        default = null;
        example = 4;
        description = "The cores each build may use (`nix.settings.cores`, 0 for all); null leaves it alone.";
      };

      cpuSchedPolicy = mkOption {
        type = types.nullOr (
          types.enum [
            "other"
            "batch"
            "idle"
          ]
        );
        default = null;
        example = "batch";
        description = "The nix-daemon's CPU scheduling policy (`nix.daemonCPUSchedPolicy`); null leaves it alone.";
      };

      ioSchedClass = mkOption {
        type = types.nullOr (
          types.enum [
            "best-effort"
            "idle"
          ]
        );
        default = null;
        example = "best-effort";
        description = "The nix-daemon's IO scheduling class (`nix.daemonIOSchedClass`); null leaves it alone.";
      };

      ioSchedPriority = mkOption {
        type = types.nullOr (types.ints.between 0 7);
        default = null;
        example = 7;
        description = "The nix-daemon's IO priority within its class, 7 the lowest (`nix.daemonIOSchedPriority`); null leaves it alone.";
      };

      unit = mkOption {
        type = unitSettings;
        default = { };
        example = {
          CPUWeight = 50;
          IOWeight = 50;
          MemoryHigh = "10G";
        };
        description = ''
          Resource-control settings of the nix-daemon's service (`systemd.services.nix-daemon.serviceConfig`). A
          `MemoryHigh` throttles builds; a `MemoryMax` would kill them, and with them a system switch in progress.
        '';
      };
    };
  };

  options.karakuri.claudeCode.sessionLabels = {
    enable = lib.mkEnableOption ''
      karakuri's Claude Code hook (`karakuri session-label`), which keeps each herdr terminal labelled with the Claude
      session in its foreground (`karakuri.claude.*`), so that a session lost to a reboot or a killed process can be
      brought back. It is written as the managed-settings drop-in `/etc/claude-code/managed-settings.d/karakuri.json`,
      on SessionStart, UserPromptSubmit, Stop, StopFailure and SessionEnd, beside whatever
      `managed-settings.json` holds: Claude Code merges the drop-ins into it, and hooks from both add up
    '';

    package = mkOption {
      type = types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.karakuri;
      defaultText = lib.literalExpression "karakuri.packages.\${system}.karakuri";
      description = "The karakuri package whose `karakuri session-label` the drop-in runs.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf labels.enable {
      environment.etc."claude-code/managed-settings.d/karakuri.json".text = builtins.toJSON {
        hooks = lib.genAttrs events (_: [ { hooks = [ hook ]; } ]);
      };
    })
    (lib.mkIf (cfg.appSlice != { }) { systemd.user.slices.app.sliceConfig = cfg.appSlice; })
    (lib.mkIf (cfg.nixDaemon.maxJobs != null) { nix.settings.max-jobs = cfg.nixDaemon.maxJobs; })
    (lib.mkIf (cfg.nixDaemon.cores != null) { nix.settings.cores = cfg.nixDaemon.cores; })
    (lib.mkIf (cfg.nixDaemon.cpuSchedPolicy != null) {
      nix.daemonCPUSchedPolicy = cfg.nixDaemon.cpuSchedPolicy;
    })
    (lib.mkIf (cfg.nixDaemon.ioSchedClass != null) {
      nix.daemonIOSchedClass = cfg.nixDaemon.ioSchedClass;
    })
    (lib.mkIf (cfg.nixDaemon.ioSchedPriority != null) {
      nix.daemonIOSchedPriority = cfg.nixDaemon.ioSchedPriority;
    })
    (lib.mkIf (cfg.nixDaemon.unit != { }) {
      systemd.services.nix-daemon.serviceConfig = cfg.nixDaemon.unit;
    })
  ];
}
