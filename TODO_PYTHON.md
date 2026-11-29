# To send back to the Python repository

Things the Rust port needed that belong in `~/dev/llparse` and should go to the Python agent.

## Assembly trimming (`--asm=body`)

`cg_test.py` drops the framing lines (`.text`, `.globl`, `.p2align`, `.type`, `.size`,
`.Lfunc_end`) from the emitter's text with the `_FRAME_LINE` regex (`_emit_function`).

- [ ] Suggest doing the trimming in the driver / check code (where output blocks are compared)
  rather than in the emitter's output path: the emitter should always write the full assembly, and
  `--asm=body` should be a view applied by the caller. The Rust port currently mirrors Python
  (filter inside `emit_function` via `AsmWriter::asm_body`) and can move once Python does.

## Test inputs real LLVM rejects

`llvm-as` (LLVM 23.1.0) rejects two corpus files that Python accepts; Rust follows LLVM and fails to
parse them. Decide whether Python should stay lenient (then Rust needs the same fallbacks) or follow LLVM.

- [ ] `test/llvm_parse/function_headers.ll` line 51: `ptr brand_new_attribute %p`, `ptr newer(1, 2) %q`.
  Python's parser takes any unknown attribute word as a generic attribute ("attributes this parser has
  no keyword for"); LLVM: `expected ')' at end of argument list`.
- [ ] `test/llvm_parse/debug_records.ll` line 16: `uselistorder i32 %x, { 2, 0, 1 }` where `%x` has two
  real uses plus uses in `#dbg_value(!DIArgList(...))` records. Python seems to count the debug-record
  references (three indexes accepted); LLVM: `wrong number of indexes, expected 2`.

## LLVM reader (pin 86e74fd4)

Found while porting `llvm_parse/parser.py` to Rust's token reader. Rust copies each until Python
changes it.

- [x] `_parse_function_body` ends a body at the end of the text as well as at `}`: a module whose
  last function lacks its closing brace is read without complaint (LLVM: `expected instruction
  opcode`). Fixed in 3d3f0673.

## One file for the adjustments of the TableGen dump

`scripts/generate_x86_tables.py` imports Python's patching of the dump
(`x86/llvmtables/make_instruction_defs.py`: `adjust`, `model_evex_like_vex`, `evex_pairs`,
`control_flow_shape`; `instruction_flags.py`) from the pinned `python/`, together with whatever
those modules import.

- [ ] Optional: move that patching into one self-contained module (standard library only, working
  on the dicts of `llvm-tblgen --dump-json`), so that the generator depends on one file instead of
  the repository's modules. Less pressing since `python/` is a pinned submodule and the build
  generates the tables from it.

## Generic simplifier (pin a8dd5fce)

Found while porting `isel/simplify/`. Rust copies each until Python changes it.

- [ ] `binary.simplify_with_replaced` (refining path) and `insert_extract_value.py` (`_indices` of
  `extract.properties` / `insertion.properties`) pass an operation's properties where the code
  expects the operation, so flags, predicates and indices are lost: an `icmp` never simplifies
  there, and `insertvalue.extract-roundtrip` / `extractvalue.insert-chain` never fire. Rust marks
  these calls `Props::Record`.
- [ ] `binary.thread_over_select` unpacks `first, second = operation.operands` of an existing
  operation of the same name; a division that threads state has three operands (ValueError).
- [ ] `casts.fold_bitcast` raises `LayoutError` on a scalable-vector constant
  (`bitcast <vscale x 4 x i32> zeroinitializer to <vscale x 2 x i64>`): `size_in_bits` does not
  take scalable types. Rust treats the layout error as no fold.
- [ ] `fp_arithmetic.fma_fmul` and `floating.cannot_be_negative_zero` call `fp_class` without the
  context, so `nofpclass` arguments are not used there (LLVM's computeKnownFPClass uses them).
- [ ] `load._element_at` calls `divmod(offset, stride)` before checking `stride == 0`
  (ZeroDivisionError for zero-size array elements); `get_element_pointer._divisible` likewise.
- [ ] `vectors.simplify_shufflevector` passes the inner shuffle's mask to `_no_poison_for_undef`;
  the docstring speaks of the lanes the outer shuffle selects.
- [ ] `constant_range.parse_range`: `int(typ[1:])` is outside the `try`, so a malformed width
  raises; Rust returns None.
- [x] `icmp.thread_over_select`/`thread_over_phi` swap an `fcmp` predicate with the integer
  `swapped()` (KeyError on `olt`, `oeq`, ...; seen on corpus files): fixed in b49c01e4. The
  RecursionError of `is_known_nonzero` over PHIs on corpus files: fixed in 2631a4a8.

## Strength reduction expander (pin 86e74fd4)

Found on corpus seed 2054 (`0b1c236d…`, `PyUnicode_FindChar`). Rust copies it until Python changes it.

- [x] `Expander._reusable_phi` compares `node_of(describe(phi))` with the recurrence to expand,
  also for the phis the expander made itself. Their description is taken from the instructions it
  emitted, and the analysis folds them (`zext (zext (trunc x))` is one extension) where the node
  keeps both, so the expander does not recognise its own phi: it makes a new one for the same
  recurrence each time, and expands the start again when the key differs (post-increment).
  `_merge_congruent_phis` does not clean this up either: it compares each phi only with the first
  one seen per description, and the re-expanded start has other poison sources. In that loop,
  three pointer phis with the same start and step stay where one would do. Either remember the
  node each new phi was made for, or make `node_of` canonical in the same way as the analysis.
  Fixed in 41747bc7: the expander remembers the node of each new phi (`phi_nodes`).

## Block merging (pin 4bf7dde6)

Found on corpus seed 2054 (`621630d3…`, `X509at_get0_data_by_OBJ`). Rust follows Python.

- [ ] `_share_tails` merges tails that read different `g.arbitrary` values in one register home
  (here the unused fourth argument of a tail call). `_merge` gives the kept tail a block argument for
  them, of the arbitrary value's type, which has no register: the verifier reports `No register
  assigned` after `x86_merge_identical_blocks`, and the file fails. The argument could take the
  register the operand reads, or `_same_value` could treat two arbitrary values as the same.
