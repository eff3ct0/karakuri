{ pkgs, ... }:
{
  languages.shell.enable = true;
  languages.nix.enable = true;

  # What the bats suite (test/) runs: the declared herdr-core for `karakuri fanout`'s test, as in the flake's checks,
  # jq, and flock for `karakuri slot`.
  packages = [
    (pkgs.callPackage ./nix/herdr-core/package.nix { })
    pkgs.jq
    pkgs.util-linux
  ];
}
