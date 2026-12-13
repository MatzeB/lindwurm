# To send back to the Python repository

Things the Rust port needed that belong in `~/dev/llparse` and should go to the Python agent. An entry
is removed once Python's fix is ported.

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
- [ ] `allocsize(N)` on a function whose parameter N does not exist, e.g.
  `define void @f() allocsize(0)`: Python accepts and compiles it; LLVM's verifier refuses it
  (`'allocsize' element size argument is out of bounds`), and so does Rust's parser
  (`line 1: InvalidAttribute`). Found with a hand-written probe, not in a test or corpus file.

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

## Hot entry alignment (pin a2c16dbd)

Found on corpus seed 2027 (`30a37ed4…`, `charsequence_reset`). Rust copies it until Python changes it.

- [ ] `x86/entry_alignment.py` `_emitted_instructions` counts every `MIOperationName` without
  `NO_CODE`, and `g.arbitrary_state` has none (`mir/arbitrary.py`: `KEEP, UNSCHEDULED`), so a
  start block's `arbitrary_state` counts as an instruction although emission writes nothing for
  it. `charsequence_reset` counts 17 instead of 16 and keeps 16-byte alignment where 64 was meant.

## Strength reduction hoists in front of the invoke it reads (pin b191b053)

- [ ] `llvm_transform/lsr_expand.py` `_insertion_point` and `_hoisted` move an expression out of a loop
  to the end of its only outside predecessor (`_preheader`), also where that block has other successors.
  If it ends with an invoke and the expression reads the invoke's result, the new instruction lands in
  front of the definition it reads: invalid IR, which nothing checks. LLVM hoists only to a preheader,
  a block whose only successor is the loop. Example: the inner loop stores to `%p + 2 * (%i + %n)`, `%p`
  comes from an invoke whose normal destination is the header of the outer loop; `%n << 1` and
  `%p + (%n << 1)` are made before the `g.invoke` that defines `%p`. The assembly of this example is
  right all the same. Rust refuses it (`UnavailableValue`).

## `--object-format` with MIR input (pin c9fc1d64)

Found with `test/x86/calls/exception_table_macho_asm.mi`. Rust copies it until Python changes it.

- [ ] `cg_test.py` `cg_mir` builds the policy as `configured_policy(ctx,
  function_policy(function))`, without the `object_format=ctx.object_format` of `cg_function` and
  `_maybe_reparse`. With `--object-format=macho` on an ELF triple only the emission is Mach-O, and
  selection stays with ELF's rules: a `resume` gets no `ud2` after `__Unwind_Resume`, as it does
  from LLVM IR for a macOS triple.

## `half` and `bfloat` arguments on the stack (pin 6bf78bce)

Found with a hand-written probe, not in a test or corpus file. Rust copies it until Python changes it.

- [ ] A `half` or `bfloat` past the eighth SSE argument of a call is stored to its stack slot with
  `MOV64mr`, whose operand is a general register, while the value is in an XMM one: the MIR verifier
  fails after `x86_select_instructions` ("value in XMM0 read by an operand of x.gr64").

## No source location in the `warn-stack-size` warning (pin 499bbe15)

Found by comparing functions with debug information. Rust copies it until Python changes it.

- [ ] `warn_stack_size` takes the file and line from the subprogram attached to
  `function.declaration`, whose metadata is cleared with its body (`llvm_ir/transform.py`,
  `function.metadata.clear()`): for LLVM IR the warning always says `<unknown>:0:0`, also for a
  function with a `!dbg`, where LLVM names the source file and line. `function.debug.subprogram`, which
  `stack_usage_entry` reads, still has it.

## Parameters in registers of their own (pin 1a5a7031)

Found with hand-written probes. Rust does NOT copy this one: it refuses these parameters, at a
definition, a call and the declaration called (`parameters_in_registers_of_their_own_are_refused`),
because the output would be silently wrong against code from another compiler.

- [ ] `nest`, `swiftself`, `swiftasync`, `swifterror` and `inreg` parameters are passed as ordinary
  ones. The x86-64 convention has `nest` in R10:
  `define ptr @f(i32 %a, ptr nest %p) { ret ptr %p }` reads it from RSI. Python is to refuse them
  first and then pass `nest` in R10.

## Returning a constant mask crashes the register allocator (seen at pin 6367d125)

Found by comparing generated splices of `<8 x i1>`. Rust fails in the same place.

- [ ] With AVX-512 (`"target-cpu"="skylake-avx512"` or `sapphirerapids`), a function that only does
  `ret <8 x i1> zeroinitializer` (or `undef`, `poison`, also `<16 x i1>`) ends in an `AssertionError` in
  `_emit_restore` of `regalloc/regalloc.py`, `assert register in reloaded_type.register_class`.
