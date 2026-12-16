{
  lib,
  python3Packages,
}:
python3Packages.buildPythonApplication {
  pname = "orbstack-machine-nixos-flakes";
  version = "0.1.0";
  pyproject = true;

  src = lib.fileset.toSource {
    root = ../..;
    fileset = lib.fileset.unions [
      ../../orbstack-nix-config
      ../../pyproject.toml
      ../../scripts/bootstrap-nixos.sh
      ../../src
    ];
  };

  build-system = [
    python3Packages.hatchling
  ];

  postInstall = ''
    shareDir="$out/share/orbstack-machine-nixos-flakes"
    install -Dm755 scripts/bootstrap-nixos.sh "$shareDir/scripts/bootstrap-nixos.sh"
    cp -r orbstack-nix-config "$shareDir/orbstack-nix-config"
  '';

  makeWrapperArgs = [
    "--set-default"
    "ORBSTACK_MACHINE_NIXOS_FLAKES_ROOT"
    "${placeholder "out"}/share/orbstack-machine-nixos-flakes"
  ];

  doCheck = false;

  meta = {
    description = "Provision and maintain OrbStack Machines running NixOS with Flakes";
    mainProgram = "orbstack-machine-nixos-flakes";
  };
}
