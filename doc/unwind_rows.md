# Unwind rows from the final code

`asm_emit/unwind_rows.py` finds the call frame information of a laid-out
function from its final MIR: where the CFA is and where the caller's value
of each tracked register lives, before every instruction. The emitter writes
the result as `.cfi_*` directives (`asm_emit/cfi.py`). Nothing earlier in
the pipeline prepares for it or carries rows: the rows follow from what the
code does, and that the MIR suffices to describe the frame is a check that
it says enough. doc/x86_unwind.md has the x86 side: which functions get
tables, how the allocator keeps the caller's values recoverable, the LSDA
and Mach-O.

## Two flows

Both are forward data flows over the reachable blocks in reverse
postorder, starting optimistically from what the first path brings.

The frame flow follows how far the stack pointer, and the frame pointer
where one is set up, are from the CFA. Only instructions that write one of
them take part; a clobber mask alone kills register locations without
defining a new depth. Where paths disagree the distance is unknown.

With the frames converged, each instruction becomes a step resolved
against its incoming frame: the frame after it, the register units it
writes, the bytes it stores relative to the CFA, its full-width transfers
and whether it is a call. A back edge can disprove an apparent frame base
on the first visit, so no slot is resolved before the frames settle.

The location flow keeps, for each tracked register, the set of registers
and CFA-relative slots holding the caller's value. A write removes a
location, a transfer of the caller's value adds its destination, and paths
meet in the intersection. A slot below the stack pointer survives only
within the red zone, where no signal handler may overwrite it, and never
at a call, whose return address and callee frame go there. x86 System V
and Darwin arm64 have 128 bytes; AArch64 Linux has none, so there a slot
is lost as soon as SP moves past it.

The steps live for one analysis. Block merging asks for entry states too
(`unwind_entry_states()`) and resolves the prefix of a block from the state
it supplies (`unwind_state_after()`).

## Rows

The CFA is described relative to the frame pointer while the target uses
one and its distance is known, otherwise relative to the stack pointer.
Each tracked register gets one location: a slot first, then the register
itself, then another register, keeping the current one among equals. The
row at an instruction picks from the locations valid before and after it
where there are any. Registers the caller does not expect back keep the
CIE's rule.

At a call the row is chosen from the state after the call's own writes:
an unwinder reads the caller's frame with that row while the callee runs.
For callee-saved registers this changes nothing, since a call keeps them.
A return address register that the call instruction writes, LR on
AArch64, still in itself is valid before the call and not at it: it needs
a slot or a register the call keeps. None at a call is an error.

## Synchronous tables

A target can describe a function's rows as synchronous: they need to hold
at calls only. On AArch64 every macOS function is synchronous. Rows are
needed at calls and at the end of the first prologue, whether or not the
function calls anything: the assembler derives the compact unwind
encoding from the rows, so a leaf with a frame and no rows would read as
frameless to a crash reporter or sampling profiler. The end of the
prologue is the first instruction that neither changes the row nor moves
the stack while no row has been written and the row differs from the
entry row; under a frame pointer a stack adjustment leaves the row alone
but belongs to the prologue. The walk compares the row needed there with
the last one written and places the change behind the last instruction
before it that changed the row or moved the stack, or at the top of the
block whose entry brought it. A frame then gets one body row behind its
prologue, and teardowns get none.

Rows follow addresses, not the CFG: the layout walk reconciles each block
with the end of the block before it, at its top, and writes a directive
behind each instruction after which the row changes.

## The target's record

`UnwindTarget` holds what is target-specific: the stack and frame pointer,
the stack pointer's distance from the CFA on entry, the tracked registers
in order, the width of their slots, the red zone of a function, which
registers its callers expect back, and whether the CFA follows the frame
pointer. Three classifiers describe instructions: `frame_change` (the new
value of the stack or frame pointer as base plus offset, or unknown),
`stores` (bytes written relative to the CFA, or unknown) and `copies`
(full-width transfers between registers and slots, all reading the old
locations).

Two options shape the directives only: `sort_offsets` orders a change as
llc does on AArch64 (behind an instruction the saves in address order;
for a whole row, at a block's top or in synchronous tables, the saves from
the CFA down and the restores last register first), and
`register_only_cfa` says whether a new CFA register with an unchanged
offset is written alone (x86) or with its offset (AArch64).
