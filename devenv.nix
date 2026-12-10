{ pkgs, ... }:
{
  languages.shell.enable = true;
  languages.nix.enable = true;

  # What the bats suite (test/) runs: the declared herdr-core for `karakuri fanout`'s test, as in the flake's checks,
  # jq, flock for `karakuri slot`, and curl for the core's bump (nix/herdr-core/update.sh).
  packages = [
    (pkgs.callPackage ./nix/herdr-core/package.nix { })
    pkgs.curl
    pkgs.jq
    pkgs.util-linux
  ];
}
