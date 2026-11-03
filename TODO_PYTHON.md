# To send back to the Python repository

Things the Rust port needed that belong in `~/dev/llparse` and should go to the Python agent.

## The register allocator analyses

`regalloc/analyses.py` and its registration in `cg_test.py` (`regalloc.liveness`,
`regalloc.pressure`, `regalloc.loops`, `regalloc.flow`, `regalloc.state`, used as
`--print-analysis=NAME`) exist only on the Python branch `regalloc-analyses`, in the worktree
`~/dev/llparse_analyses` (made with `git worktree add -b regalloc-analyses ../llparse_analyses main`,
plus symlinks to the generated `.venv`, `asm2mir/gen` and `x86/gen` of `~/dev/llparse`).

- [ ] Have the Python agent review and merge them into `main`, with `.mi` tests of their own (as
  `cfi_rows` and `exception_table` have).
- [ ] Then point `scripts/llvm2mir_compare.py` at `~/dev/llparse` again: today the comparison of
  analyses needs `--python-repo ~/dev/llparse_analyses`.

The Rust side is `src/x86/analyses.rs`, with fixtures in `tests/fixtures/mir_passes/analyses*`.
The same branch has a one-line pointer in the Python repo's `TODO.md`.

## Assembly trimming (`--asm=body`)

`cg_test.py` drops the framing lines (`.text`, `.globl`, `.p2align`, `.type`, `.size`,
`.Lfunc_end`) from the emitter's text with the `_FRAME_LINE` regex (`_emit_function`).

- [ ] Suggest doing the trimming in the driver / check code (where output blocks are compared)
  rather than in the emitter's output path: the emitter should always write the full assembly, and
  `--asm=body` should be a view applied by the caller. The Rust port currently mirrors Python
  (filter inside `emit_function` via `AsmWriter::asm_body`) and can move once Python does.
