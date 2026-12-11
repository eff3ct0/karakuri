{
  pkgs,
  lib,
  inputs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) system;
in
{
  languages.shell.enable = true;
  languages.nix.enable = true;

  # What the bats suite (test/) runs: the declared herdr-core for `karakuri fanout`'s and `karakuri trust-clone`'s
  # tests, as in the flake's checks; Claude Code (unfree) for trust-clone's, from devenv's nixpkgs; curl for the core's
  # bump (nix/herdr-core/update.sh); git and jq; flock and uuidgen; and zsh, the own tabs' shell in the own-tab pass's
  # test.
  packages = [
    (pkgs.callPackage ./nix/herdr-core/package.nix { })
    (import inputs.nixpkgs {
      inherit system;
      config.allowUnfreePredicate = pkg: lib.getName pkg == "claude-code";
    }).claude-code
    pkgs.curl
    pkgs.git
    pkgs.jq
    pkgs.util-linux
    pkgs.zsh
  ];
}
