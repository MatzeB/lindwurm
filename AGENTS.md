# AGENTS.md — llparse Rust port

A Rust port of llparse, the Python project pinned as the submodule `python/`: LLVM IR to x86-64
assembly, pass by pass as Python does, with output equal to Python's at the pinned revision. This
file holds the workflow: commands, rules and traps. [README.md](README.md) describes the code,
[TODO.md](TODO.md) the current pin, its comparison state and the remaining work,
[TODO_PYTHON.md](TODO_PYTHON.md) the Python bugs found on the way.

## Commands

Run everything under `nix develop` (plain, never `nix develop path:.`, which copies `target/` and
`python/` into the Nix store). The Python side needs `python/.venv` (symlink a venv); the scripts
below run with `python/.venv/bin/python`.

```sh
nix develop -c cargo fmt                   # before every commit
nix develop -c cargo build                 # target/debug/cg_test, which the comparisons run
nix develop -c cargo test --release --no-fail-fast
nix develop -c cargo clippy --release --all-targets   # must stay free of warnings
```

Where a clippy lint does not fit (a type or parameter list as Python has it, a negated float
comparison that a NaN passes as in Python), allow it at the item with a comment saying why.

The first build generates the x86 tables (`build.rs`) and runs `make -C python generated-x86` for Python's own
tables; on a fresh checkout or after a pin move it can race, so build twice.

## Porting Python commits

- The pin moves forward one Python commit at a time: `git -C python checkout <sha>`, port, and
  commit with the pin staged (`git add python`, or `git update-index --cacheinfo
  160000,<full sha>,python` while resolving conflicts). The message is
  `Pin <short sha>: <Python subject>`.
- Commits that revise each other port as one (pinned at the last). Commits that change no output
  (documentation, benchmark logs, tooling for the Python side only) are not ported on their
  own; the next pin takes them along. Tests come along with the code they test.
- Refactorings change no output either, but are ported: renamed functions, types and options,
  moved or split modules, removed dead code and experiments. Mirror them on the Rust side where
  the Rust code has a counterpart, so that its names and layout keep following Python's; a pure
  refactoring gets its own pin like any other commit.
  Python now compiles AArch64. Rust is moving common code out of x86 in stages. TODO.md tracks
  the remaining target interfaces and AArch64 work.
- Options that change no default output may be skipped; small ones that steer a single pass, such
  as the register allocator's experiments, are worth porting.
- Output must equal Python's exactly. Rust copies the pinned Python even where it is wrong, until
  the fix is ported; note such bugs in TODO_PYTHON.md.
- TODO.md holds open work and the current comparison state only. Remove an item once it is done or
  decided; what is worth keeping of it, such as measurements and rejected alternatives, goes to
  doc/benchmark_log.md or the document of that part.
- Update the comparison state in TODO.md when a set of commits is done; the pinned revision itself
  is the submodule's and is not repeated there.

## Checks after a pin move

All must pass before pushing:

```sh
python/.venv/bin/python scripts/mi_check.py                      # the .mi tests with a RUN line
python/.venv/bin/python scripts/llvm2mir_compare.py WORKDIR --asm  # assembly of every test input
python/.venv/bin/python scripts/llvm2mir_compare.py WORKDIR --asm \
    --corpus ~/dev/llparse_bench_ll --sample 50 --seed S         # a few seeds of the corpus
python/.venv/bin/python scripts/regenerate_fixtures.py           # stored Python outputs of cargo test
nix develop -c python/.venv/bin/python scripts/generate_generic_mir_tables.py --check
nix develop -c cargo test --release --no-fail-fast
nix develop -c cargo clippy --release --all-targets
```

- When a pin changes register allocation, run the release compiler with
  [`--check-regalloc`](doc/regalloc_check.md) on every changed file in each affected mode.
  Compare the assembly with the unchecked compile and investigate any failure against Python.
- `llvm2mir_compare.py` caches Python's output in WORKDIR, keyed by the Python revision, and
  refuses a `target/debug/cg_test` older than the sources. `--stop-after=PASS` compares one stage.
- For corpus sweeps, use one WORKDIR and disjoint slices of one shuffle,
  `--sample 1000 --seed 1 --slice K` for K = 0, 1, ...: the slices share no file, and Python's
  output for a file compared before is reused. Separate `--seed`s overlap and each WORKDIR
  starts empty.
- The `--dwarf-dump` tests (`test/debuginfo/*_asm.mi`) assemble the output: `mi_check.py` takes the
  assembler from `$LLPARSE_AS` (GNU as, or `llvm-mc`), else the `llvm-mc` of the Python flake's pinned
  LLVM (`nix build python#bench-llvm23`). The `as` on macOS is clang's, which they cannot use.
- Keep the debug verification on for corpus samples; `LLPARSE_VERIFY=0` is for single known files.
  The known Python verifier failures are listed in TODO.md.
- `regenerate_fixtures.py` only rewrites fixtures where Rust and Python agree; a fixture it lists
  as differing is a port difference to fix.

## Finding a difference

- `scripts/bisect_stage.py FILE FUNCTION`: the first pass after which a function's MIR differs.
- `cg_test --stop-after=PASS --function=NAME` on both sides (`python/cg_test.py` from `python/`).
- Strength reduction: `LLPARSE_LSR_DEBUG=1 cg_test ...` against `scripts/lsr_debug_python.py ...`.
- Rewrite rules: `--rewrite-statistics` prints the calls and applications of each rule (by
  Python's rule names) on both sides, `--rewrite-limit RULE=N` stops a rule after N applications
  (0 switches it off), `--check-rewrites` checks that a declining rule changed nothing and an
  accepting one something (`isel/rewrite/debug.rs`).
- The MIR text after a stage may differ in ways that reach no code (TODO.md lists them); compare the
  assembly first.

## Corpus

The `.ll` files of the benchmark runs (14,935 files, named by content hash) live on `nix76` in
`/home/matze/llparse_bench_state/data/`; copy them to `~/dev/llparse_bench_ll/` with
`rsync -a --include='*.ll' --exclude='*' nix76:/home/matze/llparse_bench_state/data/ ~/dev/llparse_bench_ll/`
(add `-e 'ssh -o HostName=nix76.lan'` when mDNS fails).

`scripts/corpus_errors.py ~/dev/llparse_bench_ll/ledger` compiles every file with the release
`cg_test` and, for each failure, runs Python on it; only failures where Python succeeds count
(`rust-only`). `results.tsv` has a row per file, `summary.txt` the rust-only failures by message.
`--failing [--only REGEX]` reruns the failed files, `--limit N` takes a prefix, `--resume`
continues. Fix one message per commit.
