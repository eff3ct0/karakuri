# karakuri's home-manager module, flake.nix's homeManagerModules.default: the `karakuri` command, and the aliases
# chosen from herdr-fanout and agent-slot, on the account's PATH. The agents that use it run as that account, and its slots live
# in the account's state folder (~/.local/state/agent-slots). With core.enable, the declared herdr-core too, started at
# boot by the user unit herdr-core. Also the role templates (share/templates/) in herdr-core's templates folder, and the
# `## karakuri` section of the agents' instructions (share/agents.md) for the machine to place, both naming the person
# the agents work for as userName, as does the line `karakuri resume` types into a hitl tab it brings back. With
# resume.enable, the user unit karakuri-resume, which runs `karakuri resume` at boot, after the herdr-core unit.
self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.karakuri;
  core = cfg.core.package;
  hc = lib.getExe' core "herdr-core";
  # zsh -c reads /etc/zshenv and ~/.zshenv: the core gets the variables an ssh login gives it, as when the Herdr app
  # starts it over ssh.
  inZsh = cmd: "${lib.getExe pkgs.zsh} -c ${lib.escapeShellArg "exec ${cmd}"}";
  # The package as installed: with userName, the one whose resume line names the person, when the package takes the
  # name (the flake's does).
  karakuri =
    if cfg.userName != null && cfg.package ? override then
      cfg.package.override { inherit (cfg) userName; }
    else
      cfg.package;
  aliases = import ./aliases.nix;
  alias =
    name:
    pkgs.callPackage ./alias.nix {
      inherit karakuri;
      inherit name;
      command = aliases.${name};
    };

  # share/'s text names the person as @user@.
  render = file: builtins.replaceStrings [ "@user@" ] [ cfg.userName ] (builtins.readFile file);
  templates =
    lib.mapAttrs'
      (file: _: {
        name = "herdr-core/templates/${file}";
        value.text = render (../share/templates + "/${file}");
      })
      (
        lib.filterAttrs (file: type: type == "regular" && lib.hasSuffix ".md" file) (
          builtins.readDir ../share/templates
        )
      );
in
{
  options.programs.karakuri = {
    enable = lib.mkEnableOption "karakuri, the agent layer on top of herdr (`karakuri fanout`, `karakuri slot`)";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.karakuri;
      defaultText = lib.literalExpression "karakuri.packages.\${system}.karakuri";
      description = ''
        The karakuri package; the aliases run its subcommands. With `userName` set, it is installed as
        `package.override { userName = …; }`, when it has an `override`, as the flake's does.
      '';
    };

    aliases = lib.mkOption {
      type = lib.types.listOf (lib.types.enum (lib.attrNames aliases));
      default = lib.attrNames aliases;
      defaultText = lib.literalExpression ''[ "agent-slot" "herdr-fanout" ]'';
      example = [ "agent-slot" ];
      description = ''
        The former command names put on the account's PATH beside `karakuri`. One left out can go elsewhere, such as
        the flake's package of the same name in a NixOS configuration's `environment.systemPackages`.
      '';
    };

    core = {
      enable = lib.mkEnableOption ''
        the declared herdr-core: the release this flake pins (`core.package`) on the account's PATH, and the user unit
        `herdr-core`, which starts the core at boot (with lingering) and moves an older running core onto this build,
        keeping its terminals. The unit has no ExecStop: stopping or restarting it never stops the core'';

      package = lib.mkOption {
        type = lib.types.package;
        default = self.packages.${pkgs.stdenv.hostPlatform.system}.herdr-core;
        defaultText = lib.literalExpression "karakuri.packages.\${system}.herdr-core";
        description = "The declared herdr-core: the release binary pinned by karakuri's `nix/herdr-core/manifest.json`.";
      };
    };

    userName = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "Alice";
      description = ''
        The name of the person the agents work for, as the role templates, `agentsDoc` and the line `karakuri resume`
        types into a hitl tab it brings back call them. Needed by `roles.enable` and `agentsDoc`; set alone, it writes
        nothing, and the package it installs has the name in that line.
      '';
    };

    roles.enable = lib.mkEnableOption ''
      karakuri's role templates in herdr-core's templates folder (`~/.config/herdr-core/templates/<role>.md`), which
      `hc templates` lists and `hc run` starts. Each template's command starts with `karakuri trust-clone`, so
      `karakuri` must be on the PATH herdr-core starts agents with, as `enable` puts it'';

    finalPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = karakuri;
      defaultText = lib.literalMD "`package`, with `userName` when it is set";
      description = ''
        The karakuri this module installs: `package`, built with `userName` when it is set. Read-only, for a machine
        that puts an alias elsewhere, such as `herdr-fanout.override { karakuri = finalPackage; }` on every PATH, so
        that the alias names the person too.
      '';
    };

    resume.enable = lib.mkEnableOption ''
      the user unit `karakuri-resume`, which runs `karakuri resume` at boot, right after the `herdr-core` unit of
      `core.enable`: it brings back the agents of the role tabs a reboot left as bare shells. It waits for GitHub first,
      so `gh` must be logged in for the account; and the line it types into each shell starts the role's command, so
      `karakuri` must be on the PATH of the account's shells, as `enable` puts it'';

    agentsDoc = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default =
        if cfg.userName == null then
          throw "programs.karakuri.agentsDoc: set programs.karakuri.userName, the name the section calls the person"
        else
          render ../share/agents.md;
      defaultText = lib.literalMD "the `## karakuri` section, with `@user@` replaced by `userName`";
      description = ''
        The `## karakuri` section of the agents' instructions: what herdr-core and `hc` are, that a role's instructions
        come first, and the helpers an agent may start. Read-only, and written nowhere by this module: the machine puts
        it into its agents' instructions, such as grove's `programs.grove.extraAgentsDoc`.
      '';
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      home.packages = [ karakuri ] ++ map alias cfg.aliases;
    })
    (lib.mkIf cfg.core.enable {
      home.packages = [ core ];
      systemd.user.services.herdr-core = {
        Unit = {
          Description = "Start herdr-core at boot and keep it on the declared build";
          # home-manager's activation restarts this unit when the package changes.
          X-Restart-Triggers = [ "${core}" ];
        };
        Service = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = [
            # Starts the core the way the app's ssh connect does: as the core's own transient units in the user
            # manager. A core already running is left alone.
            (inZsh "${hc} server start")
            # Moves an older running core onto this build, keeping its terminals; downloads nothing, and does nothing
            # when the running core is this version or newer.
            (inZsh "${hc} update --version ${core.version}")
          ];
        };
        Install.WantedBy = [ "default.target" ];
      };
    })
    (lib.mkIf cfg.roles.enable {
      assertions = [
        {
          assertion = cfg.userName != null;
          message = "programs.karakuri.roles.enable needs programs.karakuri.userName, the name the templates call the person.";
        }
      ];
      xdg.configFile = lib.mkIf (cfg.userName != null) templates;
    })
    (lib.mkIf cfg.resume.enable {
      assertions = [
        {
          assertion = cfg.core.enable;
          message = "programs.karakuri.resume.enable needs programs.karakuri.core.enable: its unit runs after the herdr-core unit, which that writes.";
        }
      ];
      systemd.user.services.karakuri-resume = {
        Unit = {
          Description = "Bring back the agents of karakuri's role tabs after a restart";
          After = [ "herdr-core.service" ];
          Requires = [ "herdr-core.service" ];
        };
        Service = {
          # Neither the boot nor a home-manager activation waits for it: it may wait up to 15 minutes for GitHub. No
          # restart trigger: a new karakuri does not need it to run again.
          Type = "exec";
          # In zsh, as the herdr-core unit: the variables an ssh login gives, which gh and the core's shells see.
          ExecStart = inZsh "${lib.getExe karakuri} resume";
        };
        Install.WantedBy = [ "default.target" ];
      };
    })
  ];
}
