# TODO

Cost comparison against the asm2mir baseline (`/tmp/asm2mir-costs.csv` vs.
`cg_test.py --regalloc-cost`, 2026-09-11): equal on 67 functions, worse on 10,
better on none. Two distinct causes, tracked below.

## Backend coverage and next steps

State after static alloca and lifetime lowering (2026-09-20): simple
integer-and-pointer functions increasingly compile through the full pipeline,
but general C/C++ program coverage has not been measured since these changes.
Passing regression tests establish individual supported cases, not that most
programs compile. Parser coverage is substantially broader than backend coverage.

What works now:

- Common 32/64-bit integer arithmetic, bitwise operations, shifts and funnel
  shifts/rotates; integer/pointer loads and stores; branches and phi values.
  Width coverage still varies by instruction.
- Direct calls and indirect calls through registers or memory operands,
  using the supported SysV integer/pointer register arguments. Conservative
  direct tail calls are supported; functions containing allocas are excluded.
- Non-volatile `memcpy`, `memmove` and `memset` intrinsics with address space 0
  and i64 lengths lower to libc calls through a reusable libcall selector.
- Fixed-size entry-block allocas in address space 0 use distinct frame slots
  alongside spills, with explicit or ABI alignment up to 16 bytes. Addresses
  are materialized with LEA and remain valid across calls and block boundaries.
- `llvm.lifetime.start/end` accept the older size-plus-pointer and newer
  pointer-only signatures. They emit no code and forward the incoming state;
  they do not break memory ordering or cause stack-slot reuse. A slot used only
  by lifetime markers need not be materialized.
- `llvm_ir.data_layout.DataLayout` supplies store size, allocation size, ABI
  alignment and struct offsets. Alloca sizes and simple GEP strides use it.
  Fixed scalar, pointer, array, vector and struct layouts are supported; this
  does not imply instruction selection supports operations on all those types.

Next improvements, with priorities to be checked against real inputs:

1. Rerun `scripts/backend_inventory.py` on representative C/C++ compilation
   databases. Record failures by function and translation unit, including
   which fixes would remove a file's only blocker. The script compiles function
   bodies independently: also test whole-module emission, linking and execution
   before claiming that a complete program works.
2. Extend GEP lowering to multiple indices, nested arrays and struct fields,
   using DataLayout's allocation strides and field offsets. Share the existing
   address matcher across loads, stores, LEAs and indirect calls. Fold static
   alloca addresses directly into memory operands where possible.
3. Complete integer division/remainder: currently only i32 `srem` is selected.
   Add signed and unsigned quotient/remainder at 32 and 64 bits, preserving
   state ordering and fixed-register constraints. Close width gaps in other
   operations, including the currently i32-only `select`, and lower `freeze`.
4. Extend the calling convention to stack-passed arguments beyond the six
   integer/pointer argument registers, aggregate arguments/results and the
   associated `byval`/`sret` handling. Other calling conventions are parsed but
   not implemented. Add `switch` lowering, initially as compare/branch sequences.
5. Complete global initializer and relocation emission (see the section below).
   Function-level selection alone does not establish support for C++ vtables
   or other initialized global data.
6. Add dynamic/non-entry allocas, stack realignment above 16 bytes and
   `stacksave`/`stackrestore` with an explicit stack-pointer/state design.
   `inalloca`, `swifterror`, nonzero alloca address spaces and oversized frames
   currently fail explicitly. Lifetime-based slot reuse needs separate
   control-flow and escape analysis; keep whole-frame storage until then.
7. Floating-point/vector selection and ABI support remain deferred, including
   floating-point libcalls. Atomics, exception handling, operand bundles and
   additional intrinsics also remain gaps; prioritize them from the inventory.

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

## Smaller items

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
