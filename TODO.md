# Remaining port work

The first phase targets Python's `ir/`, `mir/`, and `graph/` packages.
The Rust implementation has working foundations but does not yet provide full
parity with those packages. Implemented features and ownership invariants are
documented in [README.md](README.md).

## IR and graph utilities

- [ ] Port the dialect-independent printing hooks from `ir/print.py`;
  printing currently lives in the MIR layer.
- [ ] Port loop-tree verification from `graph/loops.py`, including structural
  invariants, reachability coverage, and cyclic strong connectivity.

## Machine IR

- [ ] Complete per-opcode property schemas and semantic verification. The
  reader recognizes generic opcode names, but checks beyond structural SSA
  are currently limited to core scalar/control-flow operations, constants,
  arbitrary values, state joins, and frame setup.
- [ ] Port target-independent register constraints, operand/result
  specifications, clobber modeling, and register verification from
  `mir/mioperation.py`, `registers.py`, and `verify_registers.py`. This should
  not require porting the x86 backend or register allocator.
- [ ] Complete state/stack validation and construction helpers, including
  the helpers in `mir/arbitrary.py`, `mistack.py`, and `state_join.py`.
  State types, symbolic stack objects, contents types, and frame declarations
  already have representations.
- [ ] Port jump-table modeling, declarations, printing, and verification from
  `mir/jump_table.py` and its parser/printer integration.
- [ ] Port `mir/output_blocks.py` handling.
- [ ] Port branch-probability estimation from `mir/branch_probability.py`.
  Explicit successor probabilities already parse, print, and receive basic
  validation.
- [ ] Complete Python-compatible attribute canonicalization, including
  omission of defaults; the Rust printer currently preserves written defaults.
- [ ] Extend compatibility tests beyond the counting-loop example. Its Rust
  output has been accepted and reproduced unchanged by the Python parser,
  verifier, and printer.

## Future region support

Nested regions are representable in a shared context. These extensions are
future work, rather than prerequisites for the current flat MIR port:

- [ ] Define and implement region deletion and teardown of nested containers.
- [ ] Define capture and dominance rules for values from enclosing regions.
  Verification currently expects definitions within the region being checked.
- [ ] Add nested-region text syntax when a dialect needs it.

## Scope boundaries

Register allocation, scheduling, and the x86 backend remain excluded from the
first phase. In particular, the reader rejects x86 imports and register syntax;
frame parsing does not handle pushed registers.

The MIR reader consumes `.mi`, not `.ll`, and its carrier source types remain
opaque spellings. The standalone LLVM frontend has a semantic type model, but
arbitrary-precision constant arithmetic and bit-exact float parsing/validation
still require additional work; retaining source spellings does not supply
those semantics.

The new standalone `llvm_ir`/`llvm_parse`/`llvm_print` path reads and round-trips
`.ll` text but does not feed MIR yet. Its next steps are:

- [ ] Port the loop transformations in the first `cg_test.py` stage,
  `x86_strength_reduce`. The loop-free boundary, a count-up-to-countdown
  rewrite, basic scalar GEP preparation, and Python comparison driver are in
  place; other reachable loops currently return an unsupported error.

- [ ] Replace retained instruction text with structured opcode variants and
  operand roles, with SSA use lists and safe mutation/printing.
- [ ] Port the Python parser's instruction and constant type checks, including
  exact wide integer normalization and bit-exact floating point formats.
- [ ] Model attributes, metadata, global properties, and debug records as
  editable data rather than retained text.
- [ ] Integrate LLVM functions and globals with the Rust MIR transfer path.
