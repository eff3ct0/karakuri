{ pkgs, inputs, ... }:
{
  languages.shell.enable = true;
  languages.nix.enable = true;

  # What the bats suite (test/) runs: herdr-core for `karakuri fanout`'s test, from nixos-unstable as in the flake's
  # checks, jq, and flock for `karakuri slot`.
  packages = [
    inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.herdr-core
    pkgs.jq
    pkgs.util-linux
  ];
}
