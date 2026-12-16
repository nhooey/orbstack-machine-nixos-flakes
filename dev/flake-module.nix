{
  inputs,
  ...
}:
{
  imports = [
    inputs.devshell.flakeModule
    inputs.treefmt-nix.flakeModule
  ];

  perSystem =
    {
      pkgs,
      system,
      self',
      ...
    }:
    let
      python = pkgs.python3;

      # Load uv workspace from uv.lock
      workspace = inputs.uv2nix.lib.workspace.loadWorkspace { workspaceRoot = ../.; };

      # Create overlay from workspace
      overlay = workspace.mkPyprojectOverlay {
        sourcePreference = "wheel";
      };

      # Create base Python package set
      baseSet = pkgs.callPackage inputs.pyproject-nix.build.packages {
        inherit python;
      };

      # Apply overlays (build systems + workspace dependencies)
      pythonSet = baseSet.overrideScope (
        pkgs.lib.composeManyExtensions [
          inputs.pyproject-build-systems.overlays.default
          overlay
        ]
      );

      # Create virtual environment with all dependencies (including dev and test)
      pythonEnv = pythonSet.mkVirtualEnv "orbstack-machine-nixos-flakes-env" workspace.deps.all;
    in
    {
      treefmt = {
        projectRootFile = "flake.nix";
        programs.black.enable = true;
        programs.nixfmt.enable = true;
        settings.formatter.markdown-sentence-per-line = {
          command = pkgs.lib.getExe inputs.document-skills.packages.${system}.markdown-sentence-per-line;
          includes = [ "*.md" ];
        };
      };

      checks = {
        inherit (self'.packages) orbstack-machine-nixos-flakes;

        # The unit tests, which need no OrbStack. The integration tests in
        # `tests/integration/` create real machines, so they run only from the
        # dev shell.
        unit-tests =
          pkgs.runCommand "orbstack-machine-nixos-flakes-unit-tests"
            {
              nativeBuildInputs = [
                pythonEnv
                pkgs.bash
              ];
              src = pkgs.lib.fileset.toSource {
                root = ../.;
                fileset = pkgs.lib.fileset.unions [
                  ../orbstack-nix-config/flake.nix
                  ../pyproject.toml
                  ../scripts
                  ../src
                  ../tests
                ];
              };
              PYTHONDONTWRITEBYTECODE = "1";
            }
            ''
              cp -r "$src" source
              chmod -R u+w source
              cd source
              pytest tests/unit -p no:cacheprovider
              touch "$out"
            '';
      };

      # numtide/devshell installs its launcher as $DEVSHELL_DIR/bin/<name>,
      # so the name must not shadow `orbstack-machine-nixos-flakes`.
      devshells.default = {
        name = "orbstack-machine-nixos-flakes-dev";

        motd = ''
          {202}🚀 OrbStack NixOS Provisioning Development Environment{reset}
          $(type -p menu &>/dev/null && menu)
        '';

        packages = [
          # Python environment with all dependencies
          pythonEnv

          # uv for package management
          pkgs.uv

          # Tools for testing and development
          pkgs.nixos-rebuild
          pkgs.git
          pkgs.bash
        ];

        devshell.startup = {
          alias-ls = {
            text = "alias ls='ls --color=always'";
          };
          symlink-python-env = {
            text = ''
              # Create .venv symlink pointing to the Nix-provided Python environment
              NIX_TOOLS_DIR="$PRJ_ROOT/.nix"
              mkdir -p "$NIX_TOOLS_DIR"
              VENV_DIR="$NIX_TOOLS_DIR/venv"
              TARGET_ENV="${pythonEnv}"

              # Only recreate if it doesn't exist or points to the wrong location
              if [ ! -L "$VENV_DIR" ] || [ "$(readlink "$VENV_DIR")" != "$TARGET_ENV" ]; then
                echo "Symlinking Python environment to: '$VENV_DIR'"
                rm -f "$VENV_DIR"
                ln -s "$TARGET_ENV" "$VENV_DIR"
              fi
            '';
          };
        };

        commands = [
          {
            category = "app";
            name = "provision";
            help = "Create an OrbStack NixOS machine or rebuild one (create, nixos-rebuild)";
            command = ''PYTHONPATH="$PRJ_ROOT/src''${PYTHONPATH:+:$PYTHONPATH}" exec python -m orbstack_machine_nixos_flakes "$@"'';
          }
          {
            category = "code";
            name = "dev";
            help = "Run the tests, format, type-check or clean up test machines (dev --help)";
            command = ''exec python "$PRJ_ROOT/scripts/dev.py" "$@"'';
          }
        ];
      };
    };
}
