{
  description = "karakuri: the agent layer on top of herdr, spreading tickets into herdr tabs and sharing a machine's capacity";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    # Only for the tests: Claude Code, whose recent releases nixos-26.05 lacks.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Only for the module checks; consumers bring their own home-manager.
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-unstable,
      home-manager,
    }:
    let
      # herdr-core, and so the machines karakuri serves, are Linux only.
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      # Only for the tests: Claude Code, unfree, the release nixpkgs-unstable locks, which trust-clone's test runs.
      # Machines that take karakuri's nixpkgs-unstable from their own run the same release.
      claudeCode =
        system:
        (import nixpkgs-unstable {
          inherit system;
          config.allowUnfreePredicate = pkg: nixpkgs.lib.getName pkg == "claude-code";
        }).claude-code;
    in
    {
      # karakuri, each alias (nix/aliases.nix) as a package of its own, and the declared herdr-core.
      packages = forAllSystems (
        pkgs:
        let
          herdr-core = pkgs.callPackage ./nix/herdr-core/package.nix { };
          karakuri = pkgs.callPackage ./nix/package.nix { inherit herdr-core; };
        in
        {
          inherit karakuri herdr-core;
          default = karakuri;
        }
        // builtins.mapAttrs (
          name: command: pkgs.callPackage ./nix/alias.nix { inherit karakuri name command; }
        ) (import ./nix/aliases.nix)
      );

      # The command and the aliases chosen on an account's PATH, and the declared herdr-core with its user unit.
      homeManagerModules.default = import ./nix/home-manager.nix self;

      # The machine-wide resource bounds for agents (the user managers' app.slice and the nix-daemon), and the Claude
      # Code hook that labels herdr terminals with their sessions.
      nixosModules.default = import ./nix/nixos.nix self;

      checks = forAllSystems (
        pkgs:
        let
          inherit (pkgs.stdenv.hostPlatform) system;
        in
        import ./nix/checks.nix {
          inherit pkgs nixpkgs home-manager;
          claude-code = claudeCode system;
          packages = self.packages.${system};
          nixosModule = self.nixosModules.default;
          homeModule = self.homeManagerModules.default;
          src = ./.;
        }
      );

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            bats
            curl
            git
            jq
            shellcheck
            util-linux
            zsh
            nixfmt
            self.packages.${pkgs.stdenv.hostPlatform.system}.herdr-core
            (claudeCode pkgs.stdenv.hostPlatform.system)
          ];
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
