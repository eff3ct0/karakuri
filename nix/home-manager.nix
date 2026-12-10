# karakuri's home-manager module, flake.nix's homeManagerModules.default: the `karakuri` command, and the aliases
# chosen from herdr-fanout and agent-slot, on the account's PATH. The agents that use it run as that account, and its slots live
# in the account's state folder (~/.local/state/agent-slots). With core.enable, the declared herdr-core too, started at
# boot by the user unit herdr-core.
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
  ];
}
