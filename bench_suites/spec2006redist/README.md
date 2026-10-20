# SPEC CPU2006 redistributable sources as a bench.py suite

The SPEC CPU2006 programs that build from the redistributable sources,
[miyuki/spec-cpu2006-redist](https://github.com/miyuki/spec-cpu2006-redist),
as an external suite of `scripts/bench.py`, without llvm-test-suite or a
SPEC license. The flake fetches the sources at a pinned revision; none of
them are in this repository, only the CMake description of how to build and
run them and the reference outputs, which the sources do not include.

| Program | Inputs (test / train / ref) | Output compared |
|---|---|---|
| 403.gcc | cccp / integrate / 166, 200, c-typeck, cp-decl, expr, expr2, g23, s04, scilab | the assembly it writes (references zstd-compressed) |
| 445.gobmk | 7 / 8 / 5 GTP command files | what it prints |
| 456.hmmer | bombesin / leng100 / retro | what it prints |
| 462.libquantum | 33 5 / 143 25 / 1397 8 | what it prints |

Left out:

- 400.perlbench: the redistributable sources hold its data, but not SPEC's
  modified perl, nor `checkspam.pl` or any test, train or ref input; perl
  5.8.7 from `original/` would be another program.
- 456.hmmer's first ref input, `nph3.hmm` searched in the `swiss41`
  database: the database is missing. Its other inputs are SPEC's, in
  `Docs/datasets` under the names `*.hmX`/`*.hmY`.
- 436.cactusADM, 465.tonto, 481.wrf: Fortran (cactusADM mixed C and
  Fortran), which the llparse flow does not compile.
- 401.bzip2, 482.sphinx3, 483.xalancbmk and the others exist only as the
  original upstream sources, without SPEC's changes and inputs.

## Using it with bench.py

The flake's `benchmark` package is the build directory bench.py takes:

```sh
python scripts/bench.py --external-flake spec=bench_suites/spec2006redist
python scripts/bench.py --external spec=$(nix build --no-link \
  --print-out-paths "path:$PWD/bench_suites/spec2006redist#benchmark")
```

It joins two parts, so that the workload never depends on a compiler:

- `sources`: `compile_commands.json`, configured with clang, relocated (the
  `directory` is `.`, object paths are relative, the compiler is named by
  its name). The sources and headers it names are in the fetched store path.
- `workload`: one lit-style test per program, run type and input,
  `BENCHMARK/RUNTYPE.INPUT.test`, with its run directory (links to the inputs
  in the fetched store path) and the references.

Workloads are named `spec/445.gobmk/test.capture` and so on. CMake emits
`BENCH: timed = false` in test inputs, which check the programs, and
`BENCH: skipped = "ref input: run explicitly"` in ref inputs. Train inputs
use the timed default. Name a ref input to run it; `ref.` selects all.
No `bench.toml` is required.

## The development shell

`nix develop path:$PWD` in this directory gives clang and gcc of the pinned
nixpkgs, CMake, Ninja, zstd, diffutils and Python, sets
`SPEC2006_REDIST_ROOT` to the fetched sources and disables the hardening
of Nix's compiler wrappers (`_FORTIFY_SOURCE` breaks 403.gcc's old
declarations). `nix build path:$PWD#versions` prints the versions. To
configure a build directory by hand, programs and tests together:

```sh
cmake -G Ninja -DCMAKE_C_COMPILER=clang -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
  -DSPEC2006_REDIST_ROOT=$SPEC2006_REDIST_ROOT -S . -B build/clang
ninja -C build/clang
python scripts/bench.py --external spec=bench_suites/spec2006redist/build/clang
```

Such a directory has `build.ninja`, so bench.py builds the native programs
before running; their tests name the references of this directory.

## References

The references are what the programs print or write, made by
`regen-references` in the shell, in this directory: it builds the programs
with clang -O2 (`build/clang`), runs every input twice, requires the same
output both times and writes it to `reference/`, then builds them with gcc
-O2 (`build/gcc`) and checks every input against them. `check.py BUILD`
checks a build directory alone; `--cc`, `--cflags`, `--runs`, `--update`
and filters are in `check.py --help`.

The committed references were made this way in the shell of the locked
nixpkgs (nixos-26.05 at `f3a73bcf`, clang 21.1.8, gcc 15.3.0).

All comparisons are exact `diff`s, no tolerances. SPEC compared 456.hmmer
with relative and absolute tolerances, and llvm-test-suite does too, but
every program printed the same bytes on every input with clang and gcc at
-O0, -O2 and -O3 with `-march=native` (fused multiply-adds in libquantum),
and clang with `-ffp-contract=fast`, as `check.py --cc ... --cflags=...`
shows. A program whose
output does depend on the compiler shows up as a WRONG result in bench.py,
not hidden by a tolerance.
