{
  description = "OrbStack NixOS Provisioning Tool";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    systems.url = "github:nix-systems/default";
  };

  outputs =
    inputs@{
      flake-parts,
      systems,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = import systems;

      # Partition development-only outputs (`checks`, `devShells`, `formatter`)
      # into `./dev`, keeping dev-only inputs (`devshell`, `document-skills`,
      # `pyproject-build-systems`, `pyproject-nix`, `treefmt-nix`, `uv2nix`)
      # out of the root `flake.lock` for downstream consumers.
      imports = [
        inputs.flake-parts.flakeModules.partitions
      ];

      partitionedAttrs = {
        checks = "dev";
        devShells = "dev";
        formatter = "dev";
      };

      partitions.dev = {
        extraInputsFlake = ./dev;
        module = {
          imports = [
            ./dev/flake-module.nix
          ];
        };
      };

      perSystem =
        { pkgs, ... }:
        {
          packages = rec {
            orbstack-machine-nixos-flakes = pkgs.callPackage ./nix/packages { };
            default = orbstack-machine-nixos-flakes;
          };
        };
    };
}
