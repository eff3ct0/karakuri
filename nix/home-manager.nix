# karakuri's home-manager module, flake.nix's homeManagerModules.default: the `karakuri` command, with its aliases
# herdr-fanout and agent-slot, on the account's PATH. The agents that use it run as that account, and its slots live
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
in
{
  options.programs.karakuri = {
    enable = lib.mkEnableOption "karakuri, the agent layer on top of herdr (`karakuri fanout`, `karakuri slot`)";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.karakuri;
      defaultText = lib.literalExpression "karakuri.packages.\${system}.karakuri";
      description = "The karakuri package, with the aliases herdr-fanout and agent-slot.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];
  };
}
