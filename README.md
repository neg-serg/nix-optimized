# nix-optimized

The evaluation-speedup work for the Nix that runs `/etc/nixos`: a patched
upstream Nix and a PGO build of Determinate Nix. Both were developed inside the
host tree (`packages/nix-eval-patched`, `packages/nix-det-pgo`) and moved here so
the patch stacks, the PGO machinery and their measurements live with the code
they describe.

## Packages

| package | what it is | measured on trantor |
| --- | --- | --- |
| `nix-eval-patched` | nixpkgs' Nix rebuilt with the full patch stack: upstream #16244 plus the nine evaluation speedups, with `doCheck` on | -14 % median wall time on the toplevel `drvPath` eval, identical `drvPath` (8.2 s vs 9.7 s) |
| `nix-det-pgo` | Determinate Nix 3.23.3 rebuilt with profile-guided optimisation and the five patches its tree accepts | -14.9 % (8.59 s vs 7.32 s, 6 interleaved rounds); keeps `lazy-trees` by construction |

`nix-det-pgo` is the one that reaches `nix.package` on the host (through
`features.nix.pgoNix.enable`), because it is still Determinate's tree and keeps
the settings the running system relies on. `nix-eval-patched` is a measurement
and candidate artifact: it is upstream Nix and does not know `lazy-trees`, so a
switch would change how the daemon handles flake inputs.

The PGO cycle lives in `nix-det-pgo/package.nix`: an instrumented build, a
training run over `nix-det-pgo/workload.nix` (instantiate-only: a slice of
nixpkgs plus two NixOS release closures), then a `-fprofile-use` build. The
profile is generated inside the derivation, so no counter data or hash needs
upkeep. It costs about 12 minutes per Determinate version.

## Using it

```nix
inputs.nix-optimized.url = "github:neg-serg/nix-optimized";
inputs.nix-optimized.inputs.nixpkgs.follows = "nixpkgs";
inputs.nix-optimized.inputs.nix-src.follows = "nix-src";
```

The packages are plain `callPackage` functions, so a consumer builds them
against its own package set (that is what the host does — it needs the same
`nixVersions` and the same `nix-src` the system ships):

```nix
nix-eval-patched = final.callPackage (inputs.nix-optimized + "/nix-eval-patched/package.nix") { };
nix-det-pgo = final.callPackage (inputs.nix-optimized + "/nix-det-pgo/package.nix") {
  inherit (inputs) nix-src;
};
```

`nix-det-pgo` takes `nix-src` explicitly rather than a whole `inputs` set, so
the dependency is visible at the call site.

## Checks and CI

```console
$ nix flake check -L     # applies both patch stacks to the pinned sources
$ nix build --dry-run .#nix-eval-patched .#nix-det-pgo
```

`nix flake check` builds `checks.patch-stack` and `checks.determinate-patches`:
each applies the package's own `passthru.patchFiles` to the source it is cut
against (`nixVersions.nix_2_35.src`, the pinned `nix-src`). That is the part
that silently rots when nixpkgs or Determinate moves — a stale stack now fails
in a minute instead of at the end of a 12-minute build.

CI runs those checks and a `--dry-run` build of both packages. The full builds
are not in CI: they take minutes each and the functional test suite wants a real
daemon, so the acceptance runs (and the A/B numbers above) are host-side.

## Host-specific parts

- `scripts/dev/nix-memo-diff.sh` compares `drvPath` and canonical derivation
  closures with `eval-memo` on and off. It requires an explicit `--corpus FILE`
  or both `--flake REF` and `--attr PATH`; the checked-in corpus deliberately
  targets the trantor toplevel and two nixpkgs leaves.
- `nix-eval-patched/smoke.sh` is the acceptance matrix the package was taken
  with. It talks to the running `nix-daemon` and compares against
  `/etc/nixos`, so it is a host tool, not a portable test.
- The patch stacks are cut against specific upstream revisions: `nix-eval-patched`
  against 2.35 plus #16244, `nix-det-pgo` against Determinate 3.23.3. Both
  package headers carry the bump checklist.
- `nix-det-pgo` pins Determinate's libgit2 and bdwgc forks by commit, because
  the tree needs APIs that upstream releases do not carry.

## License

MIT — see [LICENSE](LICENSE).
