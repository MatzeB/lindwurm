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
at a call, whose return address and callee frame go there.

The steps live for one analysis. Block merging asks for entry states too
(`unwind_entry_states()`) and resolves the prefix of a block from the state
it supplies (`unwind_state_after()`).

## Rows

The CFA is described relative to the frame pointer while the target uses
one and its distance is known, otherwise relative to the stack pointer.
Each tracked register gets one location: a slot first, then the register
itself, then another register, keeping the current one among equals. The
row at an instruction picks from the locations valid before and after it
where there are any, and at a call only from those: an unwinder reads the
caller's frame at the call. None at a call is an error. Registers the
caller does not expect back keep the CIE's rule.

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
