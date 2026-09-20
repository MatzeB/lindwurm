# TODO

Cost comparison against the asm2mir baseline (`/tmp/asm2mir-costs.csv` vs.
`cg_test.py --regalloc-cost`, 2026-09-11): equal on 67 functions, worse on 10,
better on none. Two distinct causes, tracked below.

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
- `alloca` and complex `gep` inputs do not compile; both are on the asm2mir
  side of the comparison and missing from ours.

## Emit the global variables the parser now accepts

`llvm_parse` reads every form of global variable, initializer and constant
expression (see `test/globals.ll`), but `x86/emit.py:_emit_global()` still only
writes integers of 1/2/4/8 bytes, `c"..."` strings and zero fill, and raises for
everything else. Open, roughly in the order real programs need it:

- Symbol references (`ptr @x` -> `.quad x`), and `getelementptr`, `ptrtoint`,
  `add`/`sub` constant expressions as `symbol + offset` relocations. GEP
  offsets need struct layout, which needs the datalayout: `Module.data_layout`
  is kept as the raw string and `StructType.size_bytes()` returns None.
- Arrays, structs (with padding) and vectors, recursively; `ConstantFP` (the
  bits are ready to be written); `undef`/`poison` as zeros.
- `section`, `comdat`, `thread_local` (`.tdata`/`.tbss`), `common` (`.comm`),
  weak and linkonce linkage (`.weak`), `align` on anything but variables.
- Unnamed (`@0`) and quoted (`@"two words"`) globals: `x86_symbol_names()` is
  keyed by name and writes names unquoted, so these come out as broken
  assembly rather than an error. LLVM calls the unnamed ones `__unnamed_N`.
- `blockaddress`, aliases and ifuncs (`.set`, `.type ..., @gnu_indirect_function`).

Parser leftovers next to globals: functions take none of `#N` attribute
groups, `section`, `comdat`, `align`, `gc`, `prefix`, `prologue`,
`personality` or metadata attachments yet, and instructions take no metadata,
which is what stands between the parser and unmodified clang output.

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
  to stay a real definition (zero); `freeze` is not parsed yet.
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

## LLVM IR parser and printer: what is still missing

Measured on 2026-09-20 with `scripts/parser_inventory.py` over 8,315 files of
LLVM's tests (Assembler, Bitcode, Verifier, Transforms/InstCombine,
SimplifyCFG, GlobalOpt and CodeGen/X86): 4,273 parse, print and parse back,
668 are skipped, 3,374 fail. The numbers are files by their *first* error, so
whatever sits behind an earlier error is undercounted (invoke and landingpad
hide behind `personality`, for instance). Rerun the script to see what moved.

Bugs in what is there:

- **Value numbering (1,345 files).** `_value_def()` gives every value a
  number, the named ones too, and an instruction written without `%N =` gets
  none although LLVM numbers every unnamed non-void result. `%1 = ...` in a
  function with named arguments therefore fails with "Bad value number".
- **The printer invents names (78).** Unnamed values print as `%v0`, `%v1`,
  which collides with values really called that; they should print as the
  numbers LLVM would give them, which needs the point above.
- **Any instruction may stand without a result name (54)**, e.g. a dead
  `load`; only call, store and the terminators are accepted that way.
- **Result types of vector instructions (37).** A `getelementptr` with a
  vector operand and an `icmp`/`fcmp` of vectors get the scalar type `ptr` and
  `i1`. Operands of a resolved `%value` are not checked against the type
  written in front of them either, which is how this went unnoticed.
- **Metadata after a declaration (24).** A `declare` takes its attachments in
  front of the return type; the parser looks for them behind the header and
  swallows the `!named = ...` that follows.
- `bitcast` between a vector and a scalar of the same size is rejected in
  constant expressions (13); labels starting with `.` do not scan (10);
  `fcmp true`/`false` (9); `/* */` comments (1).

Missing instructions: `extractvalue`/`insertvalue` (151), `atomicrmw`,
`cmpxchg`, `fence` (72), `freeze` (44), `indirectbr`, `callbr`, `invoke`,
`landingpad`, `resume` and the funclet instructions (34 visible), `va_arg` (7),
`ptrtoaddr` (7).

Missing pieces of instructions that exist: inline `asm` as a callee (244),
`metadata` operands as the old debug intrinsics and constrained FP intrinsics
pass them (197), calling conventions other than the six known ones, on calls
and functions alike (196), `volatile` and `atomic` loads and stores (146),
`addrspace`, `inalloca` and `swifterror` on `alloca` (96), operand bundles
(37), `musttail`/`notail` (34), `#dbg_value` records (10).

Function headers: `personality` (196); `section`, `comdat`, `align`, `gc`,
`prefix`, `prologue`, `addrspace`, `partition` (150); unnamed functions `@0`
(10); attachments on declarations (see above).

Module level: ThinLTO summaries `^0 = ...` (13), which can simply be skipped,
`!GenericDINode(... operands: {...})` (a few), `uselistorder` (1).

91 files use an attribute group they never define; those tests run on a `.bc`
file next to them, LLVM rejects their text as well.
