# x86 code placement

The x86 adapter supplies the unspillable-register set, CSE policy, and
property-copy hook for generic [demand placement](placement.md). Splitting is
disabled by default because joins can hide rematerialization information.
`x86_place_operations(function, demand_placement=True)` or
`cg_test.py --demand-placement` enables it. `--no-demand-placement` explicitly
keeps the default single-definition sinking.

`x86/placement.py` copies scalar instruction properties and the mutable
`AddressProperties` and `ConstantAddress` records. Symbols and stack objects
retain their identity. Each address copy has its own operand indices, so later
operand remapping cannot modify a sibling instruction. Unknown property kinds
decline duplication before the IR changes. Operand constraints and result
types are copied by the generic pass.

The generic eligibility checks exclude live fixed-register results, including
flags, and operations that thread state. Dead flags outputs may be copied
along with an ordinary register result; the scheduler continues to order flags
definitions and uses. Existing flag-rematerialization recovery is unchanged.

## Merges offered again

Placement's CSE offers a merged operation again to the copies it declined
to merge with before only for register sign extensions (`movsx`, `movslq`;
doc/cse.md). The generic rewrite turns `sext (add nsw pos, c)` into
`add (sext pos), c`, one extension of the position for each neighbour in
gobmk's `fastlib`, and most of them stayed in the neighbours' blocks, where
llc extends the position once and keeps the result. Other operations stay out:
fannkuch's zero extension of its argument (`mov %edi,%eax`), merged into
the entry, lived across the vector loops and pushed other values to the
stack; bc's `execute` merged a constant zero, a GOT load and a
multiplication from many switch cases into one register each, live across
the dispatch loop. Recomputing those where they are used costs no more
than keeping them.

## Constants folded into their reader

Scalar and vector constants come from the constant pool, a load with the ARBITRARY
state that placement moves like any free operation (doc/x86_vectors.md). A
load that placement leaves in the block of its only reader becomes that
reader's memory operand (`fold_constant_loads()` in x86/mutate.py, with the
memory forms the allocator folds spill reloads into): `pmulhw
.Lconst(%rip), %xmm0` in place of a `movups` to a register, as llc does. A
constant that several instructions read, which CSE has made one load, or
one that placement hoisted out of a loop stays in its register, as LLVM's
MachineLICM keeps a hoisted constant in a register where the pressure
allows.

Scalar pool reads also fold when a hoisted or shared constant's readers all
belong to loops containing a clobber of every allocatable XMM register.
Keeping a register constant across such a clobber requires rematerialization
or a spill restore. `_clobbering_loop_blocks()` includes the clobber's own
scope and its enclosing loops; a call in a sibling scope does not qualify a
reader. A calling convention preserving some XMM registers does not qualify.
Each reader must have a direct memory form of exactly the pool entry's width,
and each block may read the constant only once. An unfusable reader, including
the left input of subtraction, keeps the entire shared materialization.
Packed users cannot widen a scalar pool read. Ordered reads and state users
retain their original operations.

This is a profitability heuristic: it does not prove the clobber executes
between every pair of readers. A rare call can replace a register resident
constant with repeated memory reads. The suite ledger in the dated Mandel
follow-up records this tradeoff and every measured regression. No-call loops
and constants shared by several operations in one block keep the previous
hoisting policy. A sole local scalar reader can fold without a loop or call.

Instruction selection folds an independent load only when its value has one
use. Duplicating a shared pool load into every reader would hide it from
placement and repeat invariant memory reads inside loops. Two readers in one
block therefore share a register too: this avoids duplicate loads, at the
cost of a live register. Register allocation can still fold reloads if that
register pressure causes a spill. The late single-use, same-block fold keeps
the choice open until placement has decided where the load belongs.
