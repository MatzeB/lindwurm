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

LLVM frontend support is separate work: the reader consumes `.mi`, not `.ll`.
LLVM types and carrier source types are currently opaque spellings. A semantic
LLVM type model, arbitrary-precision constant arithmetic, and bit-exact float
parsing/validation would require additional implementation; retaining their
text does not supply those semantics.
