# TODO

## Send back to the Python repository

- **The register allocator analyses.** `regalloc/analyses.py` and its registration in `cg_test.py`
  (`regalloc.liveness`, `regalloc.pressure`, `regalloc.loops`, `regalloc.flow`, `regalloc.state`, used
  as `--print-analysis=NAME`) exist only on the Python branch `regalloc-analyses`, in the worktree
  `~/dev/llparse_analyses` (made with `git worktree add -b regalloc-analyses ../llparse_analyses main`,
  plus symlinks to the generated `.venv`, `asm2mir/gen` and `x86/gen` of `~/dev/llparse`). Give them
  to the Python agent to review and merge into `main`, with `.mi` tests of their own (as `cfi_rows`
  and `exception_table` have). Until then the comparison needs
  `scripts/llvm2mir_compare.py --python-repo ~/dev/llparse_analyses`. The Rust side is
  `src/x86/analyses.rs`, with fixtures in `tests/fixtures/mir_passes/analyses*`.
