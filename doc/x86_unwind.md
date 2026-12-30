# x86 unwind information

An exception, a debugger, a profiler or `backtrace()` walks the stack by the
unwind information of each frame on it: for every instruction of a function,
where the caller's stack pointer (the CFA, canonical frame address), return
address and callee-saved registers are. A function with landing pads adds
what the C++ personality routine reads: which calls may land where, and what
each landing pad catches. On ELF both are DWARF call frame information in
`.eh_frame`, written by the assembler from `.cfi_*` directives, and a
language-specific data area (LSDA) in `.gcc_except_table`.

The backend derives the frame rows from final allocated MIR and emits
exception tables for functions with landing pads. This document describes
that model, LLVM's corresponding rules, the ELF and Mach-O encodings, and
the remaining work.

## What LLVM does

**Which functions get tables.** `AsmPrinter::getFunctionCFISectionType()`
puts a function's frame description into `.eh_frame` when
`Function::needsUnwindTableEntry()` holds: it has `uwtable`, or it lacks
`nounwind`, or it has a personality. Otherwise it gets one in `.debug_frame`
when the module has debug information, and none at all without. Clang marks
every function for x86-64 Linux `uwtable` (asynchronous tables are the
default), so in practice every function gets CFI. Unlike llc, we emit none
for a function without instructions (doc/x86_isel.md, "Unreachable"). `uwtable(sync)` makes no
difference to llc's x86 output for ELF: both emit precise rows in the
epilogues too (checked with llc 21 on a function with two calls and two
returns; the outputs are identical). For Darwin llc writes no epilogue rows,
since compact unwind describes the prologue only.

For an unrolled stack probe the ordinary rows describe each stack
adjustment. A fixed probe loop without a frame pointer uses its
invariant R11 limit as the CFA base while RSP moves and restores
the RSP-based rule at the end. With a frame pointer the RBP-based
CFA already spans the probe, including for dynamic allocation.

**Callee-saved registers on paths that do not return.** LLVM's generic
`determineCalleeSaves()` skips saving callee-saved registers in a function
that is `noreturn` and `nounwind` and lacks `uwtable`, but only where the
target's `enableCalleeSaveSkip()` allows it, and x86 does not: llc saves RBX
even in

```llvm
define void @nr(i64 %a) noreturn nounwind {
  call void @g(i64 %a)
  call void @g(i64 %a)
  call void @h(i64 %a)   ; noreturn nounwind
  unreachable }
```

and with `uwtable` describes the save with `.cfi_offset %rbx, -16`. LLVM's
prologue saves every callee-saved register the function writes, once, for all
paths, so the question of a path that ends without a return does not arise.

**Rows.** llc writes `.cfi_def_cfa_offset` after each push and stack
adjustment, the `.cfi_offset` of all pushed registers after the last push,
`.cfi_def_cfa_offset` again after each pop and `add` of an epilogue, and,
with a frame pointer, `.cfi_def_cfa_register %rbp` after `movq %rsp, %rbp`
and `.cfi_def_cfa %rsp, 8` after the final pop. A pop gets no `.cfi_restore`:
the rule keeps pointing at the slot, which still holds the value. After an
epilogue in the middle of a function, its CFI fixup pass
(`CFIFixup.cpp`) re-establishes the body's state at the next block: a plain
`.cfi_def_cfa_offset` where only pops and an `add` preceded it,
`.cfi_remember_state`/`.cfi_restore_state` where more differs.

**Personality and LSDA.** A function gets `.cfi_personality` and
`.cfi_lsda` only if it has landing pads (`DwarfCFIException`; the Itanium
personalities do nothing without invokes). The LSDA (`EHStreamer`) is a
header, a call-site table, an action table and a type table:

- Header: LPStart omitted (`0xff`), the type table's encoding and the
  offset to its end, the call-site encoding (`uleb128`) and table length.
- Call sites, in address order: start and length of a range relative to the
  function's start, the landing pad (0 for none) and the action (0 for
  none, else one plus the byte offset of the first action record). Each
  invoke's call gets a range between labels around it. Where a call that may
  throw lies between invoke ranges, a range with landing pad 0 covers the
  gap, up to the end of the function after the last one: a call the table
  does not cover makes the personality terminate.
- Actions: per landing pad a chain of records, each a `sleb128` filter (a
  positive type index for a catch, a negative byte offset into the
  exception specification table for a filter, 0 for a cleanup) and a
  `sleb128` self-relative offset to the next record (0 ends the chain).
  Landing pads whose type ID lists share a suffix share its records
  (`computeActionsTable()`). A landing pad that only cleans up has action 0.
- Types: the type infos in reverse order of their IDs, ending at the base
  that the header's offset names; a catch-all's null is a 0 entry. Filters
  follow the base as `uleb128` type ID lists, each ended by 0.

Type IDs number the type infos by first appearance, landing pads in order
and each one's clauses from the last, as `exception_type_ids()` in
`x86/isel/lower_generic.py` already does for `llvm.eh.typeid.for`.

**Encodings.** For position-independent code on x86-64 ELF, which is what we
generate: `.cfi_personality 155, DW.ref.__gxx_personality_v0` (indirect,
pc-relative, sdata4), where `DW.ref.<personality>` is a hidden weak 8-byte
object holding the personality's address in a comdat section
`.data.DW.ref.<personality>`; `.cfi_lsda 27, .Lexception<N>` (pc-relative
sdata4); type entries with encoding 155 as well, each a pc-relative
reference to a private stub `.L<typeinfo>.DW.stub: .quad <typeinfo>` in
`.data`. The LSDA itself is `GCC_except_table<N>:` in
`.section .gcc_except_table,"a",@progbits`, aligned to 4.

**Mach-O.** The same directives, but `.cfi_personality 155,
___gxx_personality_v0` names the personality itself (the assembler makes the
GOT reference), `.cfi_lsda 16, Lexception<N>`, type entries
`.long __ZTI…@GOTPCREL+4`, and the LSDA in `__TEXT,__gcc_except_tab`. The
assembler turns a function's CFI into a compact unwind entry where it can and
falls back to the DWARF description where it cannot.

## How our frames differ

LLVM's frames are fixed between prologue and epilogue: the prologue saves
each callee-saved register to one slot, RSP changes only there and in
the epilogues, and the CFI is a handful of rows written by frame lowering.
Ours are not:

- **Callee-saved registers are SSA values** (doc/x86_isel.md, "Pushing
  callee-saved registers"). The caller's value of RBX arrives as an entry
  argument and the allocator keeps it wherever is cheapest: in RBX, copied
  into another callee-saved register, spilled to a slot and reloaded, or
  pushed by the prologue. Its location changes along the function, and
  differs between paths.
- **They die where no return follows.** A path that ends in `unreachable`
  (x86 `TRAP`, after `__cxa_throw`, `_Unwind_Resume`, `abort` or `exit`)
  has no edge to the exit, so nothing keeps the caller's values alive on it,
  and the allocator hands their registers to other values. `blowup()` keeps
  its argument in RBX across `__cxa_allocate_exception` without saving RBX
  at all: unwinding through it would hand its caller a clobbered RBX even
  with perfect CFI.
- **The frame moves.** Shrink-wrapping (x86/prologue_epilogue.py) sets the
  frame up in a block other than the entry and tears it down where control
  leaves the region it dominates, so blocks without a frame follow blocks
  with one. Tail duplication copies epilogues into predecessors after frame
  lowering, so epilogues sit in the middle of the layout. Late combine turns
  an 8-byte adjustment into a push of an arbitrary register and a pop into
  a dead one. A dynamic alloca moves RSP by a size only known at run time;
  such a function first pushes RBP and establishes its frame pointer before
  other pushes and fixed allocation. Its epilogue restores RSP below those
  saves and pops them before restoring RBP.

What stays simple: RSP is constant within the body apart from dynamic
allocas, calls never move it (arguments are stored, not pushed), and every
change of RSP is one of a few instructions whose effect is known.

## Which functions get tables

As LLVM: a function gets CFI in `.eh_frame` if it has `uwtable` (of either
kind), lacks `nounwind`, or has a personality. We emit no debug information,
so the others get none, and `.debug_frame` is not needed. The x86 policy
records the decision (`unwind_table`), where selection and the emitter read
it and `.mi` tests can set it in the function's context. `uwtable` then leaves `_KNOWN_GAPS` in
x86/policy.py.

Rows are precise at every instruction, whichever kind `uwtable` asks for, as
llc does on ELF: a profiler or debugger interrupting the function anywhere
reads correct values, and it costs only `.eh_frame` bytes. Mach-O gets the
same rows (see "Mach-O").

## Keeping the caller's values recoverable

In a function with tables, the caller's value of every callee-saved register
must be recoverable at every point: in a register or in a stack slot. Paths
that return already guarantee it, as the value flows to the return's fixed
register operand. For the others, selection makes `unreachable` an
`UNREACHABLE_KEEP` (x86/trap.py) rather than `UNREACHABLE` in such a
function: a terminator with one GR64 operand per callee-saved register,
reading the entry argument, which the allocator follows to whatever value
holds the caller's value on that path. It emits nothing; where a `ud2` is
wanted (doc/x86_isel.md, "Unreachable"), the pair is `TRAP_KEEP` and `TRAP`,
and "trap" below means either. Functions without tables keep the plain ones:
nothing can unwind them or read their rows. In a preserve_none function, which keeps RBP
alone, the other operands read an uncommitted ARBITRARY, which takes no
register.

Not every trap strictly needs this. Correctness asks for it after a call
that may throw, which an exception unwinds through while the call runs. A
trap after a `nounwind` noreturn call (`abort`, `exit`, `__assert_fail`) or
with no call before it only serves a debugger or profiler stopping on the
way, which then sees correct callee-saved registers in every frame. LLVM
gives that everywhere, its prologue saving each register once for all
paths, so every trap of a function with tables keeps the values; the cost
is only register pressure on cold paths that may no longer hand those
registers to other values.

The operands must not force the values back into their registers, as the
returns' fixed-register operands do: the trap never runs, so a reload in front
of it would be dead code, on every path to `abort()`. They need not: the
allocator folds them, as it folds a reload into an instruction's memory form
(`_fold_reload()` in regalloc/operation.py). Where a caller's value is only
in its slot when the trap is reached, the trap reads the slot instead, one
operand at a time: the operand reads the function's ARBITRARY value from
then on, and the trap's properties name the slot by the operand's position
(MIR prints `x.UNREACHABLE_KEEP [6: stack] ...`). `--check-regalloc` follows the
folds like those of memory forms, stack contents reconstruction has the trap
read each slot, so that coloring cannot reuse it before the call, and where
frame layout turns the slot into a push, the trap reads the push's contents.

This is LLVM's rule per path rather than per function. Where LLVM saves a
register once in the prologue for every path, we keep its caller's value on
the paths that need it, which costs nothing on paths where it stays in its
register anyway, and the allocator decides where it is cheapest.

**Infinite loops.** A loop with no way out leads to neither a return nor a
trap, so nothing keeps the caller's values alive in it either, and an
exception thrown by a call in it unwinds through the function all the same.
Every such loop gets a way out that is never taken before llvm2mir returns
(`end_infinite_loops()` in isel/infinite_loops.py): one jump in it becomes
the generic `LOOP_INFINITE`, with the control flow shape `ALWAYS`, whose
first edge continues the loop and whose second, of probability 1 in 4096,
leads to a block holding an `unreachable`, which selection makes an
`UNREACHABLE_KEEP` in a function with tables. The loops are the parts of the CFG from which
no return or trap is reachable and which cannot be left; one way out each
suffices, as every block that cannot reach an end reaches one of them. A
loop whose blocks all end in conditional branches gets a block of its own
on one of its edges for it. Emission writes the jump onwards and leaves out
the trap, which nothing reaches. doc/infinite_loops.md has the background: how
other compilers model such loops, the pitfalls of a never-taken branch, and
how this one meets them.

Rejected alternatives:

- Fixed-register operands on `TRAP`, as on returns: correct, but the reloads
  above.
- Saving every callee-saved register the allocated function writes at its
  entry, after allocation, as LLVM does: it stores on paths where the value
  never leaves its register, and duplicates slots the allocator already
  made.

The fold is one case of an operand that needs its value to exist but is
satisfied by a known stack slot as well as by a register. Statepoints and
stack maps for garbage-collected languages want the same. See
"Global data and unwind information" in TODO.md.

## Reading the rows off the final code

The rows are not carried through the passes, as LLVM's `CFI_INSTRUCTION`s
are: they are an analysis of the final MIR, `cfi_rows()` in
asm_emit/unwind_rows.py (doc/unwind_rows.md) with the x86 classifiers of
x86/unwind.py, which the emitter runs on a function with tables as it
writes it. LLVM needs
the instructions because its rows record frame lowering's decisions, which
later passes could not recover. Ours follow from what the code does: how it
moves RSP and RBP, and what it copies, stores, reloads, pushes and pops.
That the MIR alone suffices to describe the frame is also a check that it
says enough, and nothing in between has to keep pseudo-operations in place
or skip over them.

The analysis needs the final instruction order, after block layout and
everything else that moves or inserts instructions, and it reads the
layout as the order of addresses.

### Instruction effects

Both forward analyses use the same reverse postorder of reachable blocks.
For each instruction, `_written()` collects the register units of all its
results (including implicit definitions) and its clobber mask. Only writes
overlapping RSP or RBP need inspection for a frame change. An actual
definition gives a base and a constant adjustment, or an unknown value.
A mask alone kills register locations without defining a new stack depth.
The frame solver replays just the frame changes in each block, in order.

Once the incoming frames have converged, `_steps()` walks each block from
its final frame. It records each instruction's outgoing frame, written
units, CFA-relative store ranges, full-width transfers and call flag. A
back edge can disprove an apparent frame base on the first visit, so no
slot is resolved on that visit. The location solver and the layout walk
reuse these records. Both sides of an exchange read the incoming locations.
Only the layout walk chooses rows, in address order.

The records live for one analysis of the function. Block merging also
asks for entry states, but can change the code before emission. Its
queries about a prefix of a block resolve the instructions from the
state supplied with that query.

### Rows

A directive after instruction I describes the frame from the next
instruction on; the row in effect at I has to describe the state before I.
At a call it also has to describe the state after it: an unwinder looks up
a caller's frame at the return address minus one (libgcc's
`uw_frame_state_for()` executes rows up to, not including, the return
address), which lies in the call. Nothing a call does changes the CFA or
the caller's values' locations as long as only locations that survive the
call are named, so the rule is: **at a call, name only locations the call
preserves**, a callee-saved register or a stack slot, never a register the
call clobbers that still holds the value as an argument.

### The CFA

The CFA is the stack pointer before the call that entered the function, so
at entry `CFA = RSP + 8`, which is the CIE's initial row. Every RSP value in
the MIR has a known offset from the CFA, computed forward along the SSA
definitions of RSP:

| Definition | Offset from the CFA |
|---|---|
| entry argument | -8 |
| `PUSH64r` | operand - 8 |
| `POP64r` | operand + 8 |
| `SUB64ri32` / `ADD64ri32` of RSP | operand ∓ immediate |
| `LEA64r` from RBP (dynamic-stack epilogue) | RBP's offset + displacement |
| copy into RSP of a computed value (dynamic alloca) | unknown |
| block argument | the edges' values agree, or unknown |

The row initially names `RSP + -offset` (`.cfi_def_cfa_offset`). Pushing
RBP gives `CFA = RSP + 16` and saves the caller's RBP at `CFA - 16`. The
following `movq %rsp, %rbp` switches the CFA register to RBP, with the same
offset (`.cfi_def_cfa_register %rbp`), for fixed and dynamic stacks alike.
Further pushes and local or dynamic allocations leave that rule unchanged.

The epilogue pops the other saves, then RBP. Its final pop makes RBP's offset
unknown and restores `CFA = RSP + 8` (`.cfi_def_cfa %rsp, 8`). A dynamic-stack
epilogue first uses RBP to find RSP below the saved registers, but keeps the
CFA on RBP until the final pop. Rows at block boundaries reconcile paths whose
records have already been popped with paths that still have them. Functions
without a frame pointer continue to name the known RSP offset throughout.

### Where the caller's values are

A forward data flow over the final code finds, for each callee-saved
register R, the set of locations holding the caller's value of R before
each instruction. A location is a register or a frame slot named by its
offset from the CFA, which covers pushes, spill slots, the frame pointer's
save slot and slots addressed through RBP alike.

The callee-saved registers are those the function's convention keeps, read
from its exit block's arguments (`saved_registers()` in regalloc/callee_saves.py):
all of RBX, RBP and R12 to R15 for C, RBP alone for preserve_none, whose
callers expect the others changed. The rows leave the others at the CIE's
rule, with no directive, as llc's do, and a call where one is lost is no
error.

- At entry: R itself.
- An instruction writing a register or a slot removes it from every set;
  a call removes the registers it clobbers. A copy, store, reload, push or
  pop that moves the caller's value adds its destination; only the 64-bit
  ones do, while a narrow value's `movl` and 4-byte slot (doc/x86_isel.md)
  only write. A 64-bit register exchange transfers the incoming contents
  of each operand to the other register, using the locations before the
  exchange for both transfers.
- A slot that ends up more than 128 bytes below RSP is removed: a signal
  handler's frame may overwrite it, but the System V ABI keeps it out of
  the red zone right below RSP, so a pop leaves its slot valid, and the
  rows need no `.cfi_restore` after it, as llc's do not. A call removes
  every slot below RSP, its return address and the callee's frame going
  there. Where RSP's distance from the CFA is unknown, after a dynamic
  alloca, RSP is below the whole frame.
- Where paths meet: the intersection.

This tracks what the locations physically hold rather than what SSA
liveness says, so it needs no bookkeeping from earlier passes and also
serves as a check of them. The CFA's data flow is solved first: which
slot a store relative to RBP reaches depends on what RBP is, and a slot
removed for a frame that another path later disproves would not come back. Frame slots are written only by stores the code
shows: a store relative to RSP, or to RBP where it is the frame pointer, at
a constant distance. Spill slots and the locals sharing their offsets are
accessed only that way (x86/stack_ssa.py); a store through any other
pointer, RBP holding an ordinary pointer included, or with an index, as
into an array on the stack, cannot reach them.
A store at a constant distance stays inside its own object: an ordinary
store that would leave it is undefined, and combining removes it
(doc/x86_isel.md, "Stack"). Vectorized loops leave such stores on paths
never taken, which would otherwise overwrite the pushes above an array and
make the rows report the caller's value lost at the next call. Another kind
of write outside its object would still do that.

Each row names one location per register: `.cfi_restore R` when it is R
itself (the CIE's rule, which unwinders take as "unchanged"),
`.cfi_register R, S` for another register S, `.cfi_offset R, -n` for a
slot. A slot comes first, as slots change least and as it is what llc names
after its pushes, then R itself, then another register, keeping the current
location among equals, to keep rows few. The row at an instruction picks
from the locations valid both before and after it where there are any, and
at a call only from those: an unwinder reads the caller's frame at the
call, and only what the call preserves survives it. An empty set at a call
is an error: the allocator broke the guarantee of the previous section.
Elsewhere the row says `.cfi_undefined`.

### Block boundaries

Rows follow addresses, not the CFG. At the top of each block the analysis
chooses the block's entry state: the CFA, on which all predecessors agree,
and for each register a location from the intersection, preferring the one
in effect at the end of the block before it in the layout. It writes the
difference from that block's final row: the CFA, and each register's rule. After a
mid-function epilogue this is what llc's CFI fixup writes. Using
`.cfi_remember_state`/`.cfi_restore_state` instead where it saves bytes is a
later refinement, as is merging redundant directives.

## Emission

`x86_emit_function()` writes `.cfi_startproc` after the function's label
and `.cfi_endproc` after its last instruction for a function with tables,
and the directives `cfi_rows()` gives at the top of each block and after
each instruction. The assembler builds the CIE and FDEs; no `.cfi_sections`
is needed.

A sibling jump leaves after its epilogue has restored the stack and saved
registers. The rows at a direct or indirect tail jump therefore describe
the caller's restored state. A throwing tail callee returns to the original
caller's return address; the removed wrapper needs no LSDA call-site entry
for its jump. An invoke still has a call-site entry and its exceptional
edge, so it cannot use this exit shape. `indirect_tail_unwind.ll` checks
exception propagation and a saved register across an indirect sibling jump
whose wrapper restores a frame before leaving.

## The LSDA

**What it needs from earlier.** Each landing pad block (one per invoke,
made by LLVM-to-MIR transfer, isel/llvm2mir.py) records the clauses of the
`landingpad` it leads to,
in `MIBlockProperties.actions` (mir/exceptions.py): catch type infos,
filter lists and the cleanup flag, by symbol, null for a catch-all. MIR
prints and parses them on the block
(`landing_pad(cleanup, catch @_ZTIi, catch null, filter [@_ZTIc])`). The
function records its personality and its type infos in the order of their
type IDs (`MIFunction.exceptions`, in a capture's context as
`exceptions`): selection numbers them with `exception_type_ids()`, as
lowering numbered them for `llvm.eh.typeid.for`, on the same landing pads,
so the selectors the personality hands the landing pads are the ones they
compare with. A function without a personality to name, as in MIR
captured before selection, whose context keeps only the declaration, gets
no exception table.

**Call sites.** The emitter labels each invoke's call before and after, as
llc does, and starts the function with `.Lfunc_begin<N>`. The call-site
table lists each invoke's range with its landing pad and action, and, where
a stretch of code between invokes or after the last one holds a call, that
stretch with landing pad 0. As in llc, a stretch whose calls all name
functions declared `nounwind` takes none; the emitter reads that off the
declaration of a direct call's target. Anything else counts as a call that
may unwind: an indirect call, also one marked `nounwind` itself, as calls do
not carry that, a runtime function without a declaration, and
`_Unwind_Resume`, which starts by unwinding the frame that calls it. A
missing entry for a call that does throw would make the personality
terminate.

Where an entry has the landing pad and action of the one before it, the two
become one (`add_call_site()` of `asm_emit/lsda.py`), and so do two without a
landing pad. The range then covers the code in between as well. That code
cannot unwind, or it would have an entry of its own, so it does not matter
which entry it has. Every invoke has a landing pad block of its own, also in
the laid-out MIR, but the pads of one `try` or of one object's scope often
only jump to common code. Emission leaves such a pad out, and its entry
names the block behind it (`landing_block()` of `mir/emitted_blocks.py`),
which is how neighbours come to share one. The registers are the same either
way, the jump transfers nothing, and the frame description is that of the
block landed in.

**Actions and types** follow LLVM's `computeActionsTable()`, `getFilterIDFor()`
and `emitTypeInfos()` (`action_table()` in mir/exceptions.py): a cleanup
with clauses gets type ID 0 first, the clauses follow from the last, the
landing pads are visited sorted by their type IDs and share the records of
a common start. The action records, type table and exception
specifications match llc's byte for byte for the same landing pads
(`exception_table.ll`).

**Symbols and sections** as llc writes them (see "What LLVM does"):
`DW.ref.<personality>` and the type info stubs `.L<typeinfo>.DW.stub` are
module-level data, which the functions collect in a `ModuleExceptions` and
the module writer emits once after them (asm_emit/lsda.py).

**Tests.** `--print-analysis=x86.lsda.exception_table` prints the parts of
the table that do not depend on addresses next to what they describe: the
types, filters and action records on the entry block, each landing pad's
action on it, the landing pad of each invoke on the invoke
(`exception_table.mi`). The emitted tables show in the `.t` assembly of
functions with landing pads, and `cg.unwind_frames.t` and `cg.call_sites.t`
   run them.

## Mach-O

The rows are the same, and the emitter writes the same directives, with
the encodings, symbol names and section of "What LLVM does", which the
assembly format descriptor in x86/emit.py holds (`lsda_section`,
`lsda_encoding`, `eh_stubs`): `.cfi_personality 155` names the personality
itself and the assembler makes its GOT entry, `.cfi_lsda 16`, type infos
as `@GOTPCREL+4` references, the table in `__TEXT,__gcc_except_tab`, and
no DW.ref or stubs. llvm-mc assembles it into compact unwind entries where
it can and DWARF descriptions in `__eh_frame` where it cannot; our rows in
the middle of functions make that the more frequent case, which costs size
but not correctness. Leaving out the epilogue rows, as llc does for
Darwin, would not help: our callee-saved values move in the body.
`exception_table_macho_asm.mi` shows the spelling.

## Testing

- `.mi` tests print the rows next to the instructions they describe, with
  `--print-analysis=x86.unwind.cfi_rows` on the final MIR (doc/mir_tests.md,
  "Analyses"): `cfi_rows.mi` and its successors cover the cases above, a
  frame, a shrink-wrapped frame, an epilogue in the middle after tail
  duplication, the push and pop from late combine, a frame pointer with a
  dynamic alloca, a caller's value pushed, in another register, spilled
  without a push, and moving between them. The existing `.t` assembly tests
  show the emitted spelling. `frame_record.mi` and `frame_record_asm.mi`
  cover record-only frames, other pushes, alignment, dynamic teardown, tail
  calls and cold exits; `cg.frame_record.t` unwinds through these records and
  checks values retained across the calls.
- `.mi` tests of allocation and of the frame show `UNREACHABLE_KEEP` keeping the
  caller's values, folded into a slot and then into a push's contents.
- The LSDA's tables are derived at emission the same way, so an analysis
  prints them in `.mi` tests too: call sites on the invokes, actions and
  types on the landing pads. During development, the row table that
  `llvm-dwarfdump --eh-frame` decodes is compared with llc's for functions
  where both compilers generate the same frame, and the LSDA's action and
  type tables byte for byte.
- One runtime `.t`, guarded like the vector division oracle (x86-64 Linux,
  and a C++ runtime to link with), the only new `.t`, compiles `.ll`
  modules with `cg_test.py` and runs them: a catcher keeping values in all callee-saved registers
  across a call into our frames, which overwrite all callee-saved registers
  and throw through `__cxa_throw`, and checks the catcher's values
  afterwards. Before our LSDAs exist, the catcher's module is compiled by
  clang from `.ll`; afterwards everything is ours, with catch, catch-all,
  cleanup with `_Unwind_Resume`, and rethrow.
- The suite programs with exceptions: `Shootout-C++/EH/except`, `spirit`,
  `stepanov_container`, `reversefile`, `wordfreq`, `spellcheck`, and the
  whole benchmark set for regressions, with static instruction counts to
  show what keeping the caller's values costs.

## Plan

Each step leaves the suite green and is committed on its own.

1. **CFA rows.** The `unwind_table` decision, `cfi_rows()` with the CFA
   rows and block boundary reconciliation, `.cfi_startproc`/`.cfi_endproc`
   and the directives in the emitter; `--print-analysis` to show them in
   `.mi` tests. A `.mi` test of the cases; the `.t` assembly outputs gain
   the directives (most test inputs lack `nounwind`,
   so they get tables, as with llc). Check: the row tables of a sample of
   functions against llc's.
2. **Recoverable callee-saved values.** `UNREACHABLE_KEEP` in functions with
   tables, its fold into slots in the allocator, the regalloc checker and
   stack contents reconstruction following the folds, MIR printing and
   parsing. `.mi` tests of allocation and of the frame. Check: the benchmark
   set still passes, and the static instruction counts show the cost.
3. **Callee-saved register rows.** The location data flow, the rows and the
   error at calls that may throw. `.mi` tests of each location kind; the
   first runtime test, through our frames into a catcher compiled by clang.
   `uwtable` leaves `_KNOWN_GAPS`.
4. **LSDA.** Landing pad clauses on pad blocks, personality and type
   numbering on the function, call-site, action and type tables, `DW.ref`
   and the type info stubs. `.mi` tests of the clause data and, through
   `--print-analysis`, of the tables; the runtime test extended to
   everything compiled by us.
   `Shootout-C++/EH/except` passes and joins scripts/benchmarks.toml.
5. **Mach-O.** Encodings, symbol names and sections, shown by extending an
   existing assembly `.t` rather than a new one; the assembler accepting the
   output is the check.
6. **Size.** `.cfi_remember_state`/`.cfi_restore_state` and fewer redundant
   rows where they make `.eh_frame` smaller, measured against llc's in
   doc/benchmark_log.md.

## Open questions

- Functions in comdats are only made `.weak` today (doc/x86_emit.md); once
  they go into section groups, their LSDAs need to go into the group's
  `.gcc_except_table.<name>` as llc does.
- Personalities other than the Itanium C++ one (`__gcc_personality_v0` for C
  cleanups, Rust's) use the same tables; only their names differ.
