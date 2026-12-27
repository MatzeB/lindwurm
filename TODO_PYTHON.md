# To send back to the Python repository

Things the Rust port needed that belong in `~/dev/llparse` and should go to the Python agent. An entry
is removed once Python's fix is ported.

## Incoming stack slots as indirect call targets

- [ ] Apply the call-target loading policy to `fold_constant()` in `x86/mutate.py`.
  With the optional `--x86-stack-argument-homes`, a seventh integer or pointer argument
  can supply an indirect call target from its incoming slot. After an asm clobbering
  all allocatable GPRs, both compilers emit `callq *64(%rsp)` even on Haswell tuned
  for znver4. With the option off (the default) they reload and emit `callq *%rax`.
  The `CALL64r` entry in `RELOAD_FOLDS` reaches this path without the
  `_call_target_folds()` check used in `fold_reload()` and `folds_reload()`.

## Implicit intrinsic signatures

- [ ] Handle mismatched implicit intrinsic declarations before lowering.
  Both readers accept these calls without a declaration. Python raises
  `ValueError` and Rust panics during lowering. LLVM 23.1.0 rejects the
  integer `fabs` at the call and canonicalizes the byte swap to
  `llvm.bswap.i16` (`opt -passes=verify -S`).

```llvm
define i32 @absolute(i32 %x) {
  %v = call i32 @llvm.fabs.f32(i32 %x)
  ret i32 %v
}

define i16 @swap(i16 %x) {
  %v = call i16 @llvm.bswap.i32(i16 %x)
  ret i16 %v
}
```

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

## Integer inline-asm outputs in XMM16 to XMM31

- [ ] `call i64 asm "", "={xmm17}"()` (also `i32` and `ptr`), with AVX-512: `_output_move` reads the
  result with `VMOVPQIto64rr` or `VMOVPDI2DIrr`, whose operand class is `vr128`, so the verifier
  fails after selection ("value in XMM17 read by an operand of x.vr128"). Without verification the
  assembly is right (`vmovq %xmm17, %rax`); the Z forms take these registers.

## Scalarized x86_fp80 classification

- [ ] Vector legalization introduces scalar `llvm.is.fpclass.f80` calls after
  the scalar expansion has run. Selection rejects these calls.
