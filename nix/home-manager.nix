# karakuri's home-manager module, flake.nix's homeManagerModules.default: the `karakuri` command, and the aliases
# chosen from herdr-fanout and agent-slot, on the account's PATH. The agents that use it run as that account, and its slots live
# in the account's state folder (~/.local/state/agent-slots). With core.enable, the declared herdr-core too, started at
# boot by the user unit herdr-core. Also the role templates (share/templates/) in herdr-core's templates folder, and the
# `## karakuri` section of the agents' instructions (share/agents.md) for the machine to place, both naming the person
# the agents work for as userName.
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
  aliases = import ./aliases.nix;
  alias =
    name:
    pkgs.callPackage ./alias.nix {
      karakuri = cfg.package;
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
      description = "The karakuri package; the aliases run its subcommands.";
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
        The name of the person the agents work for, as the role templates and `agentsDoc` call them. Needed by
        `roles.enable` and `agentsDoc`; set alone, it writes nothing.
      '';
    };

    roles.enable = lib.mkEnableOption ''
      karakuri's role templates in herdr-core's templates folder (`~/.config/herdr-core/templates/<role>.md`), which
      `hc templates` lists and `hc run` starts. Each template's command starts with `karakuri trust-clone`, so
      `karakuri` must be on the PATH herdr-core starts agents with, as `enable` puts it'';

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
      home.packages = [ cfg.package ] ++ map alias cfg.aliases;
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
  ];
}
