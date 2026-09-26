# TODO

Cost comparison against the asm2mir baseline (`/tmp/asm2mir-costs.csv` vs.
`cg_test.py --regalloc-cost`, 2026-09-11): equal on 67 functions, worse on 10,
better on none. Two distinct causes, tracked below.

## Backend coverage and next steps

State after static alloca, varargs and scalar FP lowering (2026-09-20): simple
integer, pointer and float/double functions compile through the full pipeline,
but general C/C++ program coverage has not been measured since these changes.
Passing regression tests establish individual supported cases, not that most
programs compile. Parser coverage is substantially broader than backend coverage.

What works now:

- Common 32/64-bit integer arithmetic, bitwise operations, shifts and funnel
  shifts/rotates; integer/pointer loads and stores; branches and phi values.
  Scalar `sdiv`, `udiv`, `srem` and `urem` support widths 1 through 64, sign- or
  zero-extending narrow operands before native IDIV/DIV and threading state and
  flag clobbers. Width coverage still varies by instruction; wider integers and
  vector division/remainder are unsupported.
- Scalar `float`/`double` loads/stores, exact constants, `fadd`, `fsub`, `fmul`,
  `fdiv`, and bitwise `fneg` using baseline SSE2. All `fcmp` predicates handle
  unordered operands; FP branches, phi values and selects work. Also supported:
  `llvm.sqrt`/`llvm.fabs`, `fpext`/`fptrunc`, integer/FP bitcasts, signed i32/i64
  conversions and unsigned i32/i64 conversions. Unsigned i64 uses SSE2 sequences
  with sticky-bit rounding for integer-to-FP and a 2^63 offset for FP-to-integer.
  `llvm.fmuladd.f32/f64` emits a single scalar FMA when the function explicitly
  enables `+fma` in `target-features` (unless AVX is disabled); otherwise it uses
  a legal SSE2 multiply/add pair. XMM copies and full-register spills
  preserve live values across calls and control-flow edges. Ordinary LLVM FP
  operations assume the default environment; constrained FP is not implemented.
- Direct calls and indirect calls through registers or memory operands,
  using SysV integer/pointer arguments in six GP registers, float/double in
  eight independent XMM registers, and overflow in eight-byte stack slots.
  Scalar FP results return in XMM0; calls clobber all sixteen baseline XMMs.
  Conservative direct tail calls are supported;
  variadic functions, stack-passed calls and functions with allocas are excluded.
- Non-volatile `memcpy`, `memmove` and `memset` intrinsics with address space 0
  and i64 lengths lower to libc calls through a reusable libcall selector.
- Fixed-size entry-block allocas in address space 0 use distinct frame slots
  alongside spills, with explicit or ABI alignment up to 16 bytes. Addresses
  are materialized with LEA and remain valid across calls and block boundaries.
- `llvm.lifetime.start/end` accept the older size-plus-pointer and newer
  pointer-only signatures. They emit no code and forward the incoming state;
  they do not break memory ordering or cause stack-slot reuse. A slot used only
  by lifetime markers need not be materialized.
- `llvm.va_end` (including pointer-address-space overloads) is a no-op in x86
  ISel and forwards the state chain without materializing its pointer. This is
  target-specific, not a preparation rewrite. SysV `va_start` and `va_copy`
  initialize/copy the 24-byte cursor; `va_arg` retrieves integers up to 64 bits,
  pointers, float and double from register-save or overflow areas, advancing state
  even when its result is unused. Start/copy/arg require address space zero.
  Incoming GP and XMM registers are saved before body side effects, allowing
  forwarding a `va_list` to C consumers, including unnamed floating arguments.
  Named floating parameters consume the corresponding FP save slots; variadic
  callers set AL to the total number of XMM argument registers used. Aggregate
  and vector variadic arguments are still unsupported.
- `llvm_ir.data_layout.DataLayout` supplies store size, allocation size, ABI
  alignment and struct offsets. Alloca sizes and GEP decomposition use it.
  Fixed scalar, pointer, array, vector and struct layouts are supported; this
  does not imply instruction selection supports operations on all those types.
- `isel_preparation` lowers scalar fixed-layout GEPs into `PtrAdd` chains and
  explicit index conversion/scaling. Nested arrays/structs, negative indices,
  constant offsets and GEP constant expressions with literal integer indices
  work in both materialized pointers and folded memory/call operands. Narrow
  index arithmetic wraps before extension; oversized constant indices truncate.

Next improvements, with priorities to be checked against real inputs:

1. Rerun `scripts/backend_inventory.py` on representative C/C++ compilation
   databases. Record failures by function and translation unit, including
   which fixes would remove a file's only blocker. The script compiles function
   bodies independently: also test whole-module emission, linking and execution
   before claiming that a complete program works.
2. Extend address preparation beyond fixed scalar GEPs: vector-result/scalable
   GEPs, symbolic constant-expression indices, and target support for nonzero
   address spaces or non-64-bit pointer/index layouts. Runtime indices wider
   than 64 bits still need wide-integer selection. Preserve useful GEP nowrap
   guarantees once justified, and fold static alloca addresses directly into
   memory operands where possible.
3. Extend integer division/remainder beyond scalar widths 1 through 64 as
   needed. Optimize constant divisors and share quotient/remainder work where
   safe, preserving state ordering and fixed-register constraints.
   Close width gaps in other operations and lower `freeze`.
4. Extend the calling convention to aggregate arguments/results and the
   associated `byval`/`sret` handling. Other calling conventions are parsed but
   not implemented. Extend scalar switch lowering with memory result tables and
   jump tables after designing their MIR representation; see
   [Switch lowering: remaining steps](#switch-lowering-remaining-steps).
   Extend variadic ABI classification with vector and aggregate
   support alongside their ordinary calling-convention support. Avoid saving
   unused argument registers, and optionally guard XMM saves with incoming AL;
   the current implementation unconditionally saves the full register area.
5. Complete global initializer and relocation emission (see the section below).
   Function-level selection alone does not establish support for C++ vtables
   or other initialized global data.
6. Add dynamic/non-entry allocas, stack realignment above 16 bytes and
   `stacksave`/`stackrestore` with an explicit stack-pointer/state design.
   `inalloca`, `swifterror`, nonzero alloca address spaces and oversized frames
   currently fail explicitly. Lifetime-based slot reuse needs separate
   control-flow and escape analysis; keep whole-frame storage until then.
7. Extend FP support with remainder/libcalls and narrow integer
   conversions, other FP formats, vector operations/ABI, and constrained FP with
   an explicit rounding/exception-state design. Add `llvm.fma` (which requires
   fusion, unlike `llvm.fmuladd`) and a proper target-feature/CPU model; currently
   FMA selection only consults explicit per-function feature attributes.
   Improve FP select lowering
   (currently GPR bitcasts plus CMOV) and constant materialization (currently
   integer immediates plus MOVD/MOVQ; consider a constant pool). Atomics,
   exception handling, operand bundles and additional intrinsics also remain
   gaps; prioritize them from the inventory. Relax conservative load folding
   across intervening state only with alias and dependency-cycle analysis.

## Switch lowering: remaining steps

Scalar switch lowering is implemented in `x86/_isel_switch.py`: comparisons,
destination masks, and constant/affine/packed results for integer selectors of
1 through 64 bits. The planner retains a comparison fallback. See
[the switch lowering design](doc/switch_lowering.md) for the full plan.

- Design the MIR representation for function-owned jump tables and immutable
  result tables before enabling them. Decide table ownership, stable IDs,
  printing/parsing, verification, and how code-target entries refer to outgoing
  edge slots that survive critical-edge splitting and block layout.
- Materialize typed result tables with ABI stride/alignment, exact integer and
  floating-point encodings, and guarded loads that cannot move above their
  range or membership checks. Preserve observable default paths through holes.
- Add finite-successor indirect branches, table emission and relocation support.
  Resolve code targets after layout; account for every successor in liveness,
  allocation and verification. Define the supported PIC/code models and teach
  cost/layout handling that indirect branches cannot fall through.
- Exercise table MIR roundtrips and assembled execution, including repeated
  destinations, shared blocks, register pressure, multiple functions, default
  holes and PIC linking. Enable each strategy only once its full pipeline works.
- Tune x86 strategy costs and instruction choices against measured execution,
  code/data size and compile time. Consider native-width comparisons, register
  bit tests, profile-guided splits and the interaction with register pressure.
- Extend pointer-result tables when symbolic constants and relocations can be
  retained through emission. Selectors wider than 64 bits need multiword
  comparisons and index arithmetic before x86 can enable them.

## LLVM IR preparation before instruction selection

Implemented API in `isel/preparation.py`:

```python
def isel_preparation(function: Function, data_layout: DataLayout) -> bool:
    """Normalize LLVM IR in place; return whether anything changed."""
```

The pass stays in our LLVM-level IR, introducing a `PtrAdd` instruction as a
restricted representation of byte GEPs. It knows DataLayout but not x86
addressing modes, machine registers or MIR state. After GEP normalization
it rotates loop counter updates (`isel/induction.py`, `doc/induction.md`);
further preparations should have their own explicit input/output contracts. The pass must be deterministic and
idempotent, so selecting the same function again does not keep expanding it.

Pipeline placement: choose the backend's effective DataLayout, run preparation,
then build MIR with ISel. It runs at the public
`x86_select_instructions()` entry point before constructing the ISel context,
so direct callers and `cg_test.py` get the same behavior. This entry point now
mutates its LLVM input. The preparation function is also callable independently
for testing and printing the normalized LLVM IR. Selection and
preparation must receive the same layout, including target defaults when the
module has no explicit layout string.

`PtrAdd` contract and GEP normal form:

- Add `PtrAdd` in `llvm_ir/instructions.py`, with exactly two operands: a
  pointer base and an integer byte offset of the address space's index width.
  The result has the base's pointer type/address space. There is no element
  type or implicit scale. It is pure, with the semantics of an unflagged
  `getelementptr i8`, not integer addition on a pointer representation. In
  particular, a narrower index width leaves higher pointer bits unaffected.
- Keep parsing full LLVM GEPs. Preparation lowers each supported scalar,
  fixed-layout GEP to a chain of `PtrAdd`s, one per variable offset term and
  an optional final constant offset. Already normalized nodes are unchanged.
  Do not convert pointers to integers to perform the calculation.
- Print `PtrAdd` using LLVM's valid `getelementptr i8` syntax, not a new
  textual opcode. Re-parsing produces GEPs; preparing again recovers the same
  normal form. This is an internal node distinction, not a new LLVM language
  feature or a partially lowered MIR operation.
- Walk the original source type once. The first index steps by the source
  type's allocation size. Subsequent array indices use element allocation
  size; indices within vectors use tightly packed element store size, which
  may differ under custom alignment. Reject non-byte-addressable vector
  elements. Struct indices add the constant field offset and select the next
  type. Use DataLayout for all strides and field offsets.
- Sign-extend or truncate each sequential index to the pointer index width
  *before* multiplying by its stride. Fold constants, omit zero-stride terms,
  and build ordinary `mul` instructions for variable byte offsets (a `shl`
  is equivalent for a nonzero power-of-two stride). Arithmetic wraps at the
  index width, including the stride and accumulated constant. A zero offset
  can use the base directly, including no-index GEPs and zero-size types.
- Preserve a stable shape: variable products in original index order, each
  consumed by a `PtrAdd`, followed by the combined constant offset. Keep
  existing pointer chains and shared values rather than eagerly flattening
  them into one integer sum. Do not reassociate or widen the arithmetic
  producing an original index: an i32 add must still wrap at i32 before its
  result is sign-extended for the GEP. Do not duplicate shared arithmetic or
  introduce InstCombine's more involved add/sext splitting in the first pass.
- `inbounds`/`nusw` and `nuw` carry over as `nsw` and `nuw` to the
  multiplication that scales an index, which strength reduction relies on as
  SCEV does; the `PtrAdd`s and other generated arithmetic stay unflagged.

For example, `getelementptr [33 x i32], ptr %p, i32 %row, i32 %col`
under the ordinary x86-64 layout becomes:

```llvm
%row64 = sext i32 %row to i64
%col64 = sext i32 %col to i64
%row_bytes = mul i64 %row64, 132
%col_bytes = mul i64 %col64, 4
%row_ptr = getelementptr i8, ptr %p, i64 %row_bytes
%result = getelementptr i8, ptr %row_ptr, i64 %col_bytes
```

The last two instructions are `PtrAdd` nodes internally. The chain exposes
common intermediate addresses for CSE and possible future loop optimizations,
while the address matcher can still fold single-use chains into one address.

Implementation boundaries and checks:

- Put reusable GEP type traversal/offset decomposition in `llvm_ir/gep.py`.
  The preparation pass owns instruction insertion and replacement. Add LLVM
  mutation helpers for insertion and erasure alongside `replace_all_uses_with`:
  maintain parent pointers, operand use lists, unique names and value references
  in metadata. Insert arithmetic immediately before the old GEP to preserve
  dominance; preserve debug locations where applicable without copying arbitrary
  metadata onto instructions to which it does not apply.
- Add a corresponding `PtrAddConstantExpr` for normalized GEP constant
  expressions in function operands, printed as an i8 GEP constant expression.
  Normalize recursively and keep them constants, including on phi edges,
  rather than introducing instructions with dominance problems. Share the
  two-operand decomposition with instruction address matching. Emitting global
  initializers remains separate work.
- Constant expressions are copied when normalized so shared constants in other
  functions/global initializers are not modified. Currently their indices must
  be literal integers; symbolic constant-expression index arithmetic is future
  work. GEP flags (including constant `inrange`) are conservatively dropped.
- Validate types and indices before rewriting. Diagnose vector-result GEPs,
  scalable layouts and unsupported address spaces/index widths explicitly;
  those need matching vector or pointer support in the backend. Avoid assuming
  pointer representation width and index width are always equal.
- The x86 matcher opens `PtrAdd` as base plus byte offset, then uses its
  existing arithmetic matcher; it no longer traverses LLVM aggregate types.
  When a product, several variable terms or a large offset cannot fit one
  addressing mode, materialize intermediate pointers/offsets into registers
  and form the final address with LEA. Standalone `PtrAdd` selection must
  always have this fallback. Preserve shared computations according to the
  existing use-count policy. Loads, stores, indirect calls and standalone
  addresses must all use this matcher.
- Cover nested and packed structs, multidimensional arrays, negative/narrow
  indices, truncation and wrapping, zero-size types, large offsets and strides,
  shared GEPs, constant expressions and idempotence. Check use-list integrity
  and LLVM print/parse round trips. Exercise each address both folded into
  loads/stores/indirect calls and materialized for returns, call arguments or
  phi edges; compare executable results with LLVM where possible.

### Lessons from LLVM trunk

Reviewed upstream `main` at `316d12deb7725d55f90c01b72799df18a7d71d81`
(2026-09-20 local date). This is a normalization convention, not a restriction
on accepted LLVM IR: multi-index GEPs remain legal input.

- [InstCombine #151333](https://github.com/llvm/llvm-project/pull/151333),
  merged September 2025, splits GEPs with multiple non-zero offsets, exposing
  shared intermediate bases for CSE/LICM. This supports using pointer chains
  rather than the initially proposed single GEP with a summed integer offset.
- [InstCombine #180745](https://github.com/llvm/llvm-project/pull/180745),
  merged March 2026, canonicalizes source element types to byte arrays of the
  same allocation size. Trunk still represents a scaled variable offset as
  e.g. `getelementptr [4 x i8], ptr %p, i64 %i`. Constant offsets and selected
  arithmetic cases become i8 GEPs. Our late preparation deliberately goes
  further: always expose the scale as arithmetic and use a byte-only node.
- LLVM's `IRBuilder::CreatePtrAdd` still constructs an i8 GEP. Our dedicated
  class gives ISel a strict two-operand contract while retaining compatible
  printing. See the [builder][llvm-ptradd-builder] and the full
  [InstCombine handler][llvm-gep-combine], including its add-to-GEP-chain folds.
- Use [`emitGEPOffset`][llvm-gep-offset] as the model for casts and scaling,
  and [`GEPOperator::collectOffset`][llvm-gep-operator] for separating variable
  terms from the constant. The former can suppress nowrap assumptions; LLVM's
  flag propagation should not be copied without the same preconditions.
- [`getSequentialElementStride`][llvm-gep-stride] distinguishes array/first
  index allocation stride from tightly packed vector element stride. This
  corrects the initial proposal to use allocation size for every sequence.
- [`SeparateConstOffsetFromGEP`][llvm-gep-separate] also offers lowering into
  chained single-index byte GEPs, with extra target/loop profitability logic.
  Borrow the decomposition, not those heuristics. LLVM's SelectionDAG and
  GlobalISel still handle general GEPs themselves; our explicit preparation
  contract is a project choice, not something upstream input guarantees.

[llvm-ptradd-builder]: https://github.com/llvm/llvm-project/blob/316d12deb7725d55f90c01b72799df18a7d71d81/llvm/include/llvm/IR/IRBuilder.h
[llvm-gep-combine]: https://github.com/llvm/llvm-project/blob/316d12deb7725d55f90c01b72799df18a7d71d81/llvm/lib/Transforms/InstCombine/InstructionCombining.cpp
[llvm-gep-offset]: https://github.com/llvm/llvm-project/blob/316d12deb7725d55f90c01b72799df18a7d71d81/llvm/lib/Analysis/Local.cpp
[llvm-gep-operator]: https://github.com/llvm/llvm-project/blob/316d12deb7725d55f90c01b72799df18a7d71d81/llvm/lib/IR/Operator.cpp
[llvm-gep-stride]: https://github.com/llvm/llvm-project/blob/316d12deb7725d55f90c01b72799df18a7d71d81/llvm/include/llvm/IR/GetElementPtrTypeIterator.h
[llvm-gep-separate]: https://github.com/llvm/llvm-project/blob/316d12deb7725d55f90c01b72799df18a7d71d81/llvm/lib/Transforms/Scalar/SeparateConstOffsetFromGEP.cpp

Future alternative: consider partially lowering LLVM IR into MIR before final
instruction selection. That would require a separate design round for mixed
IR, types, legality, state, verification and pass boundaries. For now the
chosen direction is normalization within LLVM IR; do not introduce partial
MIR lowering as part of this preparation pass.

## Two-address arithmetic costs a copy: prefer LEA, then undo it

Seven of the losses are one instruction each, all the same shape: `add_two`
emits `mov %rdi, %rax; addl %esi, %eax` where `leal (%rdi,%rsi), %eax` does it
in one. The tied operand of `ADD32rr`/`ADD32ri`/`SUB32ri` forces the input
into the output register, and when the input lives on -- or arrives in the
wrong register, as an argument does -- the allocator has to copy.

Plan, in three parts that only pay off together:

1. **Prefer the three-address LEA form** wherever the pattern allows it.
   DONE in instruction selection for 32- and 64-bit `add r, r`, `add r, imm`
   and `sub r, imm` (as an encodable negative displacement). LLVM operand use
   checks preserve SUB when a local comparison can share its flags through
   CSE; folded memory operands keep their arithmetic instructions.
   Scaled indexes and local add chains share the memory-address matcher.
   Still open: recognizing comparisons of an arithmetic result. The scheduler
   also needs to avoid hoisting these flag-free computations across calls and
   lengthening their live ranges;
   the former post-scheduling LEA pass hid this issue.

2. **Allocation hints the result towards the input register.** DONE:
   `_assign_results()` prefers a register an operand of the operation just
   died in, after a fixed-register wish and subject to the clobber veto. That
   keeps `x = x + 1` in one register across a loop, as the tie used to force,
   and leaves such LEAs in the shape step 3 can rewrite.

3. **Post-regalloc peephole rewrites LEA back** when input and output ended up
   in the same register: `lea imm(%r), %r` -> `add $imm, %r` / `sub`, `lea
   (%r,%s), %r` -> `add %s, %r`, `lea (,%r,2), %r` -> `add %r, %r` or `shl`.
   The rewrite is only legal where EFLAGS is dead at that point, which needs a
   liveness check on the fixed EFLAGS register (the scheduler's non-overlap
   guarantee helps: any EFLAGS definition is consumed before the next one).
   Runs after `x86_allocate_registers` and before frame layout so the cost
   report sees it.

   These immediate and two-register rewrites are now implemented in
   `x86/late_combine.py`. `X86Policy.use_inc_dec` selects INC/DEC for +/-1;
   existing ADD/SUB can also convert when their users ignore carry. The pass
   lazily tracks register-unit liveness backward within each block. TODO:
   compute precise inter-block register-unit liveness instead of conservatively
   keeping EFLAGS live at every exit when any cross-block flag use exists.
   `movl $0` becomes MOV32r0 (`xorl %r, %r`) where EFLAGS is dead.

Expected effect: the seven one-instruction losses disappear, and functions
where the tie forced a copy today get shorter without any spill-side change.

## Spilling under real pressure

`spill` (867 vs 49) and `spill_branch` (1173 vs 496) are the allocation gap
proper: the baseline keeps the loops in registers where we evict. Things to
look at with `-d regalloc.regalloc` and `-d regalloc.flow`:

- Which values are evicted and whether the doomed-victim rule and the
  callee-saved preference (`clobbered_lifetime`) pick the same victims a
  frequency-aware choice would. Both loops are hot; the cost model weights
  a store inside them heavily.
- `_emit_deferred_spills()` still places stores at the definition or the one
  eviction point; with block frequencies now available (`analysis/`), the
  cheapest dominating block should be chosen instead (see the TODO in its
  docstring).
- Whether rematerialisation could cover more of the pressure: constants and
  address computations that we spill today.
- Before spilling a live value displaced by a fixed-register requirement or
  a call clobber, try moving it to a free compatible register that survives
  the instruction. `_displace_register()` and `_spill_across_call()` currently
  spill directly; the existing lookahead avoids clobbers when choosing a
  register but does not perform this repair. Respect pinned operands, tied
  results, reserved registers and overlapping register units, and preserve
  call arguments while moving their live-through values. Compare the copy
  cost with spilling/rematerialization and any extra callee-save cost. Cover
  fixed incoming arguments, calls and fixed-register input permutations.
- Avoid restoring saved incoming callee-saved values on hot loop paths merely
  to reconcile register assignments. In `test/queens.ll`, current code reloads
  the caller's RBX inside the innermost loop and R14 inside the outer loop;
  llc restores its saved registers only at the exit. Investigate keeping those
  values in their spill slots through the loops and restoring them where the
  ABI actually requires them. This is distinct from call-clobber repair: the
  queens loops contain no calls. Measure both changes against llc without
  attributing the entire runtime gap to allocation; loop simplification and
  instruction selection also differ.

## Division by constants: what is left

`_divide_by_constant()` replaces every division and remainder by a non-zero
constant (see doc/x86_isel.md). Not done yet:

- **Remainder directly** (Lemire, Kaser, Kurz, "Faster Remainder by Direct
  Computation", 2019): for a 32-bit `urem` without a use of the quotient,
  `r = mulhi64(lowbits64(c * x), d)` with `c = ceil(2^64 / d)`, two multiplies
  and no subtraction; measured up to 25-30% faster than the quotient route.
  Not practical at 64 bits, where it needs 128-bit fractions.
- **Divisibility tests**: `x % d == 0` is `x * inverse(d) <= limit` for odd
  `d` (with a rotate for even ones), or Lemire's `(c * x mod 2^N) < c`; both
  replace the remainder altogether. LLVM does this in its backend too
  (`TargetLowering::buildUREMEqFold`/`buildSREMEqFold`, from `SimplifySetCC`),
  not in the IR passes, so the input keeps the `urem`/`srem` and `icmp`. A
  comparison pattern, in `_isel_icmp_flags()`.

## Code placement: what is left

`ir_opt/placement.py` runs between `x86_combine` and `schedule_function`. It
hoists every operation that is free to move to the deepest definition among
its operands, runs CSE over the whole function with the target's policy,
which at that moment finds every common subexpression, and sinks each
operation to the block of
lowest frequency between there and the nearest common dominator of its uses.
Whatever takes part in the state chain stays in its block, and so does what
reads an unspillable register; the definition of one follows its users.

Left to do:

- In the allocator, restore a value once in front of a loop rather than at
  every use inside it. Reloads and rematerializations are both block-local: a
  value crosses an edge only in its original register, and a loop header's
  live-ins get what the preheader had at its end. A value that left its
  register before the loop, at a call or under pressure, is therefore restored
  in every block of the loop that uses it: a constant that a call in an outer
  loop evicts is rebuilt in each inner loop (Shootout/sieve:
  `leaq main.flags(%rip)`), and a spilled pointer is reloaded in the innermost
  loop (nsieve-bits). Placement puts the constant in front of the loop; the
  allocator cannot keep it there yet. The restored copy would have to enter
  the loop as a new definition through a block argument, the way
  `_materialize_edge_restores()` threads restores made on edges, and the
  decision needs block frequencies and the pressure inside the loop.
  Deferred on purpose: which values to carry into a loop, and at which loop
  of a nest, is a heuristic with room for tuning, so it wants its own round
  with the benchmarks at hand rather than a first guess.
- Duplicate what is rematerializable instead of sinking it only to the common
  dominator of two branches, where it is dead on other paths.
- Run the pass after critical edges are split, or split before it, so that a
  value used by one edge only can sink into the block of that edge.
- Instruction selection still makes constants and addresses in the entry
  block. It no longer has to for the sake of CSE and could make them where
  they are used.
- An operation whose only tie to the state is `AnyState`, such as the load of
  an address from the GOT, could move like a pure one.
- A flag consumer (`SETCC`, `CMOV`) is pinned. It could move together with the
  compare that feeds it.

## Comparisons: what is left

Instruction selection picks the final instruction for every `icmp`: `cmp`,
`test`, and later `bt`, in the forms `_isel_icmp_flags()` documents. A `cmp`
next to a `sub` of the same operands shares its flags through the x86 CSE
policy (`x86/cse.py`), which placement runs over the whole function.

- The old combine also merged `mov C; sub C, x` with `cmp x, C`, giving `abs`
  its `neg` + `cmovl` (`test/cg.abs.t` has a `test` more since). That needs a
  rule of its own, in the CSE policy or in combine.

Still to do from the list of comparison patterns:

- Research whether flag reuse pays in time, not just in size. It is on by
  default (`REUSE_FLAGS` in `x86/isel.py`, `cg_test.py --no-flag-reuse` turns
  it off) because it saves the `test`. Open: how `lea` + `test` + `jcc` and
  `mov` + `add` + `jcc` or `dec` + `jcc` count in micro-ops on current cores
  (macro fusion, move elimination, the flag merge `inc`/`dec` need), and
  whether the different code shape affects branch prediction beyond the
  placement effect seen on sieve (see "Code placement makes timings
  unreliable").
- Flag reuse covers `add`, `sub`, `and`, `or` and `xor` compared against zero
  (`_reuse_flags()`). Not yet: shifts by a nonzero constant and `neg`, which
  set ZF and SF too; `add nsw`, after which greater and less-or-equal than
  zero would be sound as well; and a LEA selected before the comparison
  whose operands were still pending, which keeps its `test`.
- Narrow `test $imm` to `testb` when the mask fits a byte, in memory also at
  the byte the mask lies in.

## Code placement makes timings unreliable

Shootout/sieve takes 2.25s or 2.76s depending on three bytes in front of its
loops: flag reuse replaced `leal -1(%r15), %r15d; testl` with `decl` in a
block laid out before them. `perf stat` shows the same 25.0G instructions
either way, but 143M branch misses instead of 67M and 10.4G cycles instead of
8.5G; moving the loops back with a three-byte `nop` gives 75M misses and
8.9G cycles. Where the branches of a hot loop land matters to the predictor,
and we align nothing but functions.

- Block layout aligns hot loop blocks entered by a jump to 16 bytes, with
  LLVM's rule (`doc/block_layout.md`, "Loop alignment"). Averaged over code
  positions this is neutral, and sieve loses 5%: decide whether to keep,
  restrict or drop it (`doc/benchmark_log.md`, 2026-09-26).
- `scripts/bench.py --offsets 4 -r 3` averages over the four 16-byte
  positions of a function in a cache line; single-position timings of these
  benchmarks are not to be trusted.
- Measure with `perf stat -r 5 -e cycles,instructions,branch-misses`,
  pinned to a performance core (`taskset`), rather than by wall time: other
  work on the machine and the efficiency cores skew the latter. Judge a code
  change by instructions first and by more than one benchmark's cycles.

## Tail duplication

Consider when and where to perform tail duplication: before register allocation
to expose optimization opportunities, or during block layout to remove jumps
and improve fallthroughs. Evaluate the benefit against code growth, instruction
cache pressure and register pressure, using block frequencies to guide which
tails to duplicate. Define how duplication updates SSA values, block arguments
and analysis validity at the chosen pipeline stage.

## Analysis manager and pass results

Design an analysis manager to compute and cache analyses on demand. Have passes
report which IR properties and analyses they preserve and which properties they
establish, change or invalidate. Integrate these reports with `passes/run.py` so
the manager can reuse valid results and invalidate affected analyses, including
their dependents, after each pass. This should also supersede the
`before_regalloc` / `after_regalloc` callbacks in `cg_test.py`.

## Moves on control-flow edges cost a jump each

Across the 14 benchmarks that compile completely, 32 of our 48 `jmp` end a
block holding nothing but moves — 21 only register copies, the rest
rematerialized constants and reloads, 53 moves in all — against 3 of llc's
23. Blocks ending real computation are level (15 against 18). Critical edge
splitting gives an edge its own block for the moves it needs; an empty one is
forwarded away by block layout, but one with a move has to jump to its
target, since only one predecessor of a join block can fall through into it,
and layout already lets the more frequent one. Example, `ack` in
BenchmarkGame/recursive.c:

    .LBB0_8:
        movq    %rax, %rcx      # edge copy into the block argument in %rcx
        jmp     .LBB0_6

- **Fewer moves on edges (register allocation).** Most of these are block
  arguments given another register than a value arriving on some edge, or a
  value in a different place on each side of it. Bias the allocator towards
  giving a block argument the register its incoming values have — llc's
  allocator mostly does, which is why its edge blocks stay empty — weighted
  by edge frequency, so that the back edge of a loop and other hot edges are
  the last to carry a move. Every edge made free removes a move and, usually,
  a `jmp`.
- **Tail duplication (block layout / emission).** Where the target of such a
  block is short and ends in a branch, copy it into the block: the block then
  ends with the target's own branch instead of a `jmp`, as in
  `movq %rax, %rcx; decl %r15d; jne .LBB0_3` for the example. Trades code
  size for the jump; only for a few instructions, and only where the edge is
  frequent enough to matter.

## Smaller items

- Have `make generated` run `ruff format` on what the generators write
  (`x86/gen/`, `asm2mir/gen/`), so that formatting the tree does not change
  generated files and they come out the same way every time.
- Let targets register their MIR printers and have `mir/print.py` select one
  through a target reference on each `MIFunction` or a future `MIModule`.
  Functions for different targets should coexist and print correctly without
  replacing the global hooks installed by `setup_dunder_str()`.
- Consider moving `split_edge()` from `ir/critical_edges.py` to `ir/mutate.py`.
- Associate `subregister_index: SubRegIndex | None` with each `BlockEdgeOperand`.
  Decide where to store this metadata while keeping MIR layered on top of IR.
- Reconsider next-use computation for `BlockEdgeOperand`s and `BlockArgument`s:
  should passing values across block edges count as real uses, or should
  next-use information reflect the uses of the corresponding block arguments?
- The register allocator freed a last-use operand's register before the
  operation's other operands were resolved, so a reload for a later operand
  could land in it (found by the register verifier once LEA read two dying
  values). Fixed by deferring the frees; the same pattern may still lurk in
  `_pin_fixed_and_tied()`, whose copies free registers mid-operation.
- `_pin_fixed_and_tied()` asserts when a fixed operand's register holds a
  value the same operation also reads through another operand. The flow
  analysis now records such conflicts so placement avoids them, but the
  allocator should be able to copy the value out rather than assert.
- Dynamic/non-entry `alloca`, stack realignment above 16 bytes and complex
  `gep` inputs do not compile yet. Fixed entry allocas use distinct frame slots;
  lifetime markers currently do not enable slot reuse.

## Emit the global variables the parser now accepts

`llvm_parse` reads every form of global variable, initializer and constant
expression (see `test/globals.ll`), but `x86/emit.py:_emit_global()` still only
writes integers of 1/2/4/8 bytes, `c"..."` strings and zero fill, and raises for
everything else. Open, roughly in the order real programs need it:

- Symbol references (`ptr @x` -> `.quad x`), and `getelementptr`, `ptrtoint`,
  `add`/`sub` constant expressions as `symbol + offset` relocations. Use the
  new DataLayout API for GEP offsets and padded sizes; global emission still
  uses the legacy `Type.size_bytes()` approximation.
- Arrays, structs (with padding) and vectors, recursively; `ConstantFP` (the
  bits are ready to be written); `undef`/`poison` as zeros.
- `section`, `comdat`, `thread_local` (`.tdata`/`.tbss`), `common` (`.comm`),
  weak and linkonce linkage (`.weak`), `align` on anything but variables.
- Unnamed (`@0`) and quoted (`@"two words"`) globals: `x86_symbol_names()` is
  keyed by name and writes names unquoted, so these come out as broken
  assembly rather than an error. LLVM calls the unnamed ones `__unnamed_N`.
- `blockaddress`, aliases and ifuncs (`.set`, `.type ..., @gnu_indirect_function`).

The parser now carries function attributes, sections, comdats, GC names,
prefix/prologue data, personality functions and metadata attachments. Parsing
and round-tripping these annotations does not provide their backend lowering.

## Unwind information

No `.cfi_*` directives, `.eh_frame` or exception tables are emitted, so an
exception cannot unwind through any function we compile: the unwinder finds
no frame description and calls `std::terminate`. Code for `invoke`,
`landingpad` and `resume` can be selected without this, but a landing pad
is only ever reached once all of the following exist:

- CFI for every function, not only those with landing pads. RSP is constant
  in the body, so the CFA is simple; callee-saved registers are not. They
  are SSA values the allocator keeps in any register or slot, so every call
  site needs rows saying where the caller's value of each one is right now
  (`.cfi_offset` / `.cfi_register`); synchronous unwinding only needs them
  at return addresses.
- The LSDA in `.gcc_except_table` with `.cfi_personality` / `.cfi_lsda` and
  the `DW.ref.<personality>` symbol. In a function that has one, every call
  that may throw needs a call-site entry, with landing pad 0 where there is
  none, or the personality terminates.
- Action and type tables for `catch` and `filter` clauses, and
  `llvm.eh.typeid.for` as the constant index into the type table.

`Shootout-C++/EH/except.cpp` throws on purpose and cannot pass before this;
the other SingleSource programs with catch clauses (spirit,
stepanov_container, reversefile, wordfreq, spellcheck) need checking.

## `poison` and `undef` without an instruction or a register

Instruction selection turns `poison` and `undef` into zero (`_isel_value()` and
`_match_immediate_simple()` in `x86/isel.py`). That is correct, but it costs a
`mov $0` and a register per function where neither is needed. In optimized
code most of them are call arguments: dead argument elimination rewrites the
unread parameters of, for example, the fortified `printf` wrappers to
`i64 poison`, and the ideal code leaves the argument register alone.

Plan: an `ANY_REG` operation with a register class result, no operands and no
code, selected where the zero is now.

- What matters is that such a value has no live range. Rather than requiring
  one node per use and verifying it -- an invariant CSE breaks by merging
  identical operand-less operations, and every pass duplicating a use would
  have to keep -- give the allocator one rule at the use site: an operand
  whose value is defined by `ANY_REG` is never looked up, kept, spilled or
  transferred. Any register satisfying the operand constraint will do,
  *without evicting anything*; it may even hold another live value, as a read
  disturbs nothing. A tied operand takes the register of the result; a
  fixed-register operand (a call argument) and an edge operand feeding a block
  argument need nothing at all. The use count is then irrelevant.
- The value is `undef`-like: each use may see different bits. That is legal
  for everything derived from poison, and no backend pass assumes otherwise.
  `freeze poison` is the exception, it promises one consistent value and has
  to stay a real definition (zero); `freeze` has no ISel pattern yet.
- Touch points: the operation and its printing/parsing, the use-site rule,
  liveness and next-use (skip those operands), `reconcile_edge()` (skip those
  transfers), `mir/verify_registers.py` (the definition writes no register),
  emission (nothing). Select it in the block of its user, not in the entry
  block like the constants.
- It can land in two steps. `_is_rematerializable()` already accepts an
  operation with one result and no operands, so an `ANY_REG` that merely emits
  nothing should allocate correctly unchanged: never spilled, dropped under
  pressure, recreated per use. It only holds a register while live. The
  use-site rule is then an optimization on top.

## LLVM IR parser and printer: state and what is left

Two scripts measure it; rerun them to see what moved, and on other inputs to
find what these did not exercise.

- `scripts/parser_fidelity.py` compares against LLVM itself: a file `llvm-as`
  accepts is parsed and printed, the result goes to `llvm-as` too, and LLVM's
  own printing of both modules has to be the same. On 2026-09-21 with LLVM
  21.1.8: all 423 modules clang makes of the llvm-test-suite SingleSource
  benchmarks (at -O3, -O0 and -O2 -g, C and C++) come back the same. Of 7,549
  files of LLVM's tests that this LLVM accepts (Assembler, Bitcode, Verifier,
  InstCombine, SimplifyCFG, GlobalOpt, CodeGen/X86), 7,495 come back the same,
  45 the same but for the place of intrinsic declarations, and 9 do not. Those
  9 are listed in `scripts/parser_fidelity_expected.txt`, each with a word
  for why it stays that way; the script fails on any other difference and on
  a listed file that no longer differs.
- `scripts/parser_inventory.py` needs no LLVM: it only checks that our parser
  reads what our printer wrote, and groups the files that fail by their first
  error. It started at 3,374 failing files of 7,647 and is at 77, most of them
  not valid for LLVM either.

**Not to do: IR upgrade mechanisms.** LLVM reads IR of older versions and
rewrites it on the way in: intrinsics by their former names or signatures,
typed pointers, constant expressions, linkages and calling conventions that
are gone. This parser reads the IR of a current LLVM and does not follow. It
is what `Assembler/autoupgrade-lifetime-intrinsics.ll` on that list is about,
and most of what the inventory script still reports.

**For later: a table of the intrinsics.** A function called `llvm.*` without
a declaration is declared by the parser, as the assembler does. Without
knowing the intrinsics, the parser guesses: called with one signature the name
stays as written, called with several each gets the name and the type it is
most likely overloaded on (`llvm.umax.i32`), and nothing checks a signature.
LLVM corrects such names where its own rules differ, as far as it can: six
files on the list above end up with names it rejects. A list of the intrinsics
with their overloaded positions would give the exact names, tell an overloaded
intrinsic from a plain one, and let the parser reject a wrong signature.
Instruction selection could match its builtins against the same list.

**Not to do, for now: use-list order.** `uselistorder` and `uselistorder_bb`
say in which order the uses of a value are kept, which a pass walking a use
list can observe. Nothing here depends on that order, so the parser reads the
directives and drops them, and the printer writes none. Should a pass ever
need reproducible use lists this can be revisited; it has low priority.

What else is left:

- The printer normalizes rather than preserves: besides the use-list order,
  the ThinLTO summary is read and dropped, numbered values and globals are
  renumbered, a declaration made for an undeclared intrinsic is printed.
- `module asm(target_features: "...", target_cpu: "...")`, a recent addition
  this LLVM does not know either.
- LLVM 21 reads a `0xH` literal of more than four digits, newer versions
  reject it and so does this parser.

Beyond parsing: nearly everything the parser accepts is more than instruction
selection compiles; `scripts/backend_inventory.py` ranks what is missing
there. Calling conventions other than C are recorded but not honoured.
