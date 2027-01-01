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

## Fixed addresses in cleanup graphs

Large exception-handling functions can share many local stack and
RIP-relative symbol addresses between distant blocks. Carrying these LEAs
through a cleanup chain costs a scheduler liveness fact for every value at
every live block boundary. Allocation also builds next-use summaries for
those facts.

After placement and CSE, x86 estimates this potential cost from the number
of shared fixed addresses and the size of the CFG. Above the budget it
builds each eligible address once per reading block, including blocks
that pass it to an outgoing edge. The replacement uses the same stack
object or symbol, displacement and any frame-ready dependency. It has no
memory read. Frequently read addresses, definitions whose readers would
introduce a materialization into another loop, and incoming and outgoing ABI
slots retain their existing placement.
The scheduler and allocator then see block-local lifetimes for the
localized addresses.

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
cost of a live register. The late single-use, same-block fold keeps the
choice open until placement has decided where the load belongs.

### Do the folds after placement undo selection?

No. Selection keeps a load in a register for pressure in one case: when
several instructions read it. No fold after placement reverses that:

- `fold_constant_loads()` folds a vector pool load only into a sole reader in
  its own block, a scalar one into a sole local reader too, and shared
  scalar constants only in loops whose calls clobber every XMM register,
  where the register could not be kept anyway.
- `fold_compared_loads()` folds a load that a comparison alone reads after
  placement's CSE merged comparisons in different blocks into one. Selection
  saw several readers there, not a pressure decision.
- `fold_broadcast_loads()` folds a broadcast from memory into its sole
  reader in its block as an embedded broadcast (doc/x86_vectors.md,
  "Embedded broadcasts"); selection made the broadcast a register only
  because the reader's broadcast form is an EVEX one.

None folds a load that placement hoisted out of a loop, and none extends
a load's life or reads memory more often than the code it replaces. Each
pays for itself: with any one of them turned off (`cg_test.py
--no-place-fold=vector|scalar-local|scalar-loop|compare|broadcast`), code
only gets longer, and placement still puts the load where it did. So all
five stay on; the switch remains for measuring them.

| Change | Fold | Why |
|---|---|---|
| `cf0bff47` | vector constant into its sole reader in the block | llc reads such a constant from memory; a register load cost an instruction |
| `5181921a` (Mandel follow-up) | shared scalar constants in loops with calls clobbering every XMM register; sole local scalar readers | each round recreated the constants after the call |
| `e325533d` | load into the comparison that alone reads it | placement's CSE merged comparisons selection had seen separately (bzip2's `mainGtU`) |

The benchmark log has their measurements: "Mandel remaining constants,
layout and scalar spill accounting" and "flags live into an exit block, and
the compare's load folded"; the dated entry on the folds after placement
has those of the switch.

The decision placement defers is a different one: whether to hoist a
constant out of a loop at all, which costs a register for the whole loop.
Folding every constant in selection, as LLVM's SelectionDAG does, gives
shorter code than hoisting by instruction counts, which cannot see the load
a register read saves in each round, but loses that saving even where the
loop has registers to spare. LLVM recovers it in MachineLICM, which unfolds
an invariant load and hoists it when the loop's pressure allows
(`ExtractHoistableLoad()`), and in its spiller, which folds the load it
would rematerialize into the reader (`InlineSpiller::reMaterializeFor()`).
Here the hoist comes first and register allocation takes it back where the
pressure says so (doc/regalloc_operations.md, "Reading a constant from memory"): a loop
constant that the loop's room leaves out is read from memory in the loop,
and a constant recreated for a single reader becomes its memory operand.
Selection could fold the single-reader vector constants itself if it knew
where placement leaves them, the least frequent block on the dominator path
to the reader; that would move the late vector fold into selection without
changing the code, and is not done.

### Forming a latch from a split backedge

After allocation, `hoist_hot_backedge_shifts()` can move an otherwise isolated
constant right shift from a split backedge to immediately before its
predecessor's comparison. Ordinary block layout then forwards the jump-only
edge and lets that comparison branch directly back to the header.

The edge must be unique, target a dominator, and have probability above three
quarters. The shift's flags must be unused, the comparison must not read its
data register, and that register must be dead on the other successor. Explicit
edge reads and argument definitions also prevent speculation. Edge-local
sources stay put; block arguments are mapped to their incoming values before
the move and newly unused arguments are removed. The comparison replaces the
shift's arithmetic flags before the conditional branch.

The other path can execute an extra shift, so this is a biased-latch choice,
not unconditional edge motion. The pass changes neither assignments nor
preservation choices and runs before cached physical liveness queries.
