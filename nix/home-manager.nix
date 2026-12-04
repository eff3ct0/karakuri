# karakuri's home-manager module, flake.nix's homeManagerModules.default: the `karakuri` command, and the aliases
# chosen from herdr-fanout and agent-slot, on the account's PATH. The agents that use it run as that account, and its slots live
# in the account's state folder (~/.local/state/agent-slots).
self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.karakuri;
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
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ] ++ map alias cfg.aliases;
  };
}
