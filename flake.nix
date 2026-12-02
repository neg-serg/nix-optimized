{
  description = "nix-optimized — evaluation-speedup patches and a PGO build for Nix 2.35 and Determinate Nix";

  inputs = {
    # Pinned to the revision /etc/nixos runs, so a standalone build here and the
    # host build resolve to the same derivations. A consumer overrides it with
    # `inputs.nix-optimized.inputs.nixpkgs.follows = "nixpkgs"` (the host does).
    nixpkgs.url = "github:NixOS/nixpkgs/113c61690ba6e41a3ad5d24e97c0e34f87667543";

    # Determinate's own tree. The host keeps the same input and makes this flake
    # follow it: `inputs.nix-optimized.inputs.nix-src.follows = "nix-src"`.
    nix-src = {
      url = "github:DeterminateSystems/nix-src/74d688aa7b83ee1894ac1881eb3421b4c3fe3677";
      inputs.nixpkgs.follows = "nixpkgs";
      # nix-src's other nixpkgs pins are fixtures of Nix's own test suite, not
      # build inputs: point them at the system pin so the lock carries no extra
      # snapshots.
      inputs.nixpkgs-23-11.follows = "nixpkgs";
      inputs.nixpkgs-regression.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      nix-src,
    }:
    let
      systems = [ "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;

      # The packages are plain `callPackage` functions, so a consumer builds them
      # against its own package set: the host calls
      # `final.callPackage (inputs.nix-optimized + "/nix-det-pgo/package.nix")`.
      mkPackages =
        pkgs:
        let
          inherit (pkgs) callPackage;
        in
        {
          nix-eval-patched = callPackage ./nix-eval-patched/package.nix { };
          nix-det-pgo = callPackage ./nix-det-pgo/package.nix { inherit nix-src; };
        };
    in
    {
      packages = forAllSystems (system: mkPackages nixpkgs.legacyPackages.${system});

      # The full builds are minutes long (the PGO cycle is two instrumented
      # builds, two training runs and a profile-use build) and the functional
      # suites want a real daemon, so CI here proves the part that can silently
      # rot: each patch stack still applies to the source it is cut against.
      # `passthru.patchFiles` is the package's own list, so the checks cannot
      # drift from what the package builds.
      checks = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          packages = mkPackages pkgs;
          patched =
            name: src:
            pkgs.applyPatches {
              inherit name src;
              patches = packages.${name}.passthru.patchFiles;
            };
        in
        {
          patch-stack = patched "nix-eval-patched" pkgs.nixVersions.nix_2_35.src;
          determinate-patches = patched "nix-det-pgo" nix-src.outPath;
        }
      );

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-rfc-style);
    };
}
