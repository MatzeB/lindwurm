# Register allocation

`regalloc/regalloc.py` allocates scheduled MIR after critical-edge splitting.
The target supplies register classes, reserved units, and hooks for copies,
spills, reloads, rematerialization, and operand commutation. GPR and XMM values
use the same algorithm. Flag lifetime repair remains the scheduler's job.

The original branch comparison is in [regalloc_plan.md](regalloc_plan.md).
This implementation retains main's allocator and SSA reconstruction rather
than importing either alternative allocator.

An optional spill-first allocator is available as `--regalloc=two-phase`.
Its libfirm-inspired phase boundary, implementation, and current limitations
are described in [regalloc_two_phase.md](regalloc_two_phase.md). The allocator
described below remains the default.

## Lookahead before mutation

`regalloc/flow.py` snapshots original instructions, constraints, and outgoing
edge arguments. Each instruction has four positions: fixed-input conflicts,
reads, clobbers, and definitions. Edge transfers follow terminator results.
Dependency-only `NO_CODE` operations such as `StateJoin` add no distance;
the standalone next-use analysis applies the same convention.
The allocator advances a cursor by original operation identity; inserted
copies and reloads cannot change its position. Restored values query through
the allocator's original-value map.

A reverse walk computes per-value suffix summaries, including preferences
inherited from tied results. A CFG worklist propagates summaries across edges,
translating destination arguments to their incoming values. Both computations
are iterative, including for long tied chains and cyclic control flow. Queries
binary-search cached suffixes rather than traversing the remaining program.
Liveness seeds every block, including closed cycles and paths ending in traps.

Summaries distinguish:

- Distance to an instruction use, with a penalty for leaving a loop.
- Distance to a phi transfer. This remains a location obligation even when no
  instruction needs to read the value at the edge.
- Fixed-register preferences, weighted by the frequency of their uses.
- Clobbers anywhere in this register lifetime, which discourage choices.
- Clobbers in the current block before the next use, which can make an early
  eviction cheaper because the register must be vacated anyway.

A successor clobber union never proves an inevitable eviction before a fork.
Ordinary phi transfers end the source register lifetime: reconciliation can
change registers there. Uses and preferences propagate through the phi, but
its later clobbers do not constrain the incoming register. Fixed-register exit
arguments remain ABI reads at the edge. All hard constraints, operand pinning,
register-unit conflicts and clobber repair remain authoritative.

## Choosing locations

Block arguments combine frequency-weighted incoming-register votes with
lookahead preferences. Results can also prefer an already allocated phi's
register. Edges not allocated yet, the back edges of a loop header, cannot
vote; instead the value each will carry lends the argument its lookahead
(`_carried_preferences()`): the clobbers it has to survive and its hints. So
a counter that the loop updates first thing still avoids the registers a call
later in the loop clobbers, because its updated value lives across that call,
and argument and updated value can share one register with no copy on the
back edge. Preferences cannot arbitrarily evict another useful live value just
to save a copy. Next-use queries advance past earlier uses within a block.

A live-in keeps the register it has at the end of the first allocated
predecessor, and the other predecessors are made to match. Not so a
rematerializable one whose register the block clobbers before its next use,
such as a constant zero before a call: it is rebuilt at that use anyway, and
carrying it in would only make the other predecessors set a register that is
lost unread.

Victims that face an inevitable clobber are preferred. Within a loop, values
defined outside it and never read in it yield before values the loop uses.
Other choices are ranked by estimated additional store and restore work until
their next use, with next-use distance breaking ties. An existing valid stack copy
removes the store cost. Rematerializable constants need only recreation.
They are instructions with one register result and no operand but the
ARBITRARY state, whose other results are states nobody reads: immediates,
constant addresses, and loads from the constant pool.
The initial target-neutral weights are one for rematerialization and two each
for a store and reload, multiplied by block-frequency estimates. Callee-save
entry values participate as ordinary live values, so preserving a new physical
register is not implicitly free. Copy savings enter through register votes;
this is not a complete instruction-cost optimizer.

Rematerializable invariants also have a register obligation at loop headers:
losing their original register can require recreation on each backedge even
when the next instruction use is conditional. Their estimated recreation cost
includes the header frequency. When it exceeds four times their definition
frequency (the initial store/reload cost scale), they prefer registers that
survive clobbers. At their definition, victim selection considers the loop
they will enter, so successive constants do not evict each other while other
registers hold values the loop never reads. This is a heuristic; preserving
constants can add saves and restores outside the loop, and pressure can still
force recreation.

Stores are deferred until all evictions are known. For one eviction the
allocator chooses the less frequent of the definition and the recorded
eviction point, preferring the latter on ties. Multiple evictions and boundary
displacements still use the dominating definition. These are positions known
to hold the original physical value; SSA dominance alone would not justify
moving a store to an arbitrary intervening block.

## Tied operands and commutation

A two-address instruction's result takes its tied operand's register. Where
that operand dies, the result simply overwrites it; otherwise the allocator
copies the operand to a fresh register first. Before copying, it asks the
target's `can_commute()` whether the tied operand can trade places with
another, and does so when the other one holds the register the result
wants, or when the other one dies here and its register would suit the
result as it is. So the live coefficient of a Horner step stays where it is
and the dying partial sum is overwritten. Two operands holding the same
value never trade places: nothing would change but the last-use bookkeeping.

x86 lists the legal trades in `x86/instruction_lists.py`: integer `add`,
`and`, `or`, `xor`, `test` and `imul` of every width, scalar `addss`/`sd`
and `mulss`/`sd` (whose upper lanes only scalar values use, so nothing reads
what the swap changes there), comparisons as long as every flags user has a
condition for swapped operands, conditional moves with their condition
negated, and fused multiply-adds, which switch between the `213` and `231`
forms to move the tie from a multiplicand to the addend.

## Preserving a displaced value

Before spilling for a fixed-register input, result, or call clobber, the
allocator tries copying the value into a free compatible register. This also
breaks cycles in fixed-input permutations. The target's `copy_register_class`
hook describes where a copy can live, including for fixed incoming arguments;
the default disables this optimization. x86 permits GPR and XMM copies.

The destination must exclude reserved and occupied register units, the
instruction's clobbers and results, and all its input locations. Dead operands
and unused results still exclude registers, even if allocation has already
removed them from its live set. A live call argument therefore keeps its
argument register while a separate copy survives the call. Lookahead prefers
destinations that also avoid later clobbers.

A copy costs one block-frequency-weighted instruction and must be cheaper
than the estimated store and restore. This comparison includes the cost of an
imminent clobber, although eviction ranking discounts that same cost when
choosing which value to evict early. Rematerializable values keep their usual
fallback. Preservation does not evict another value to open a register, so it
does not introduce additional saves of incoming callee-saved registers.

The first preservation point is recorded as the latest safe spill point for
the original physical definition. No slot or store is required yet. If later
pressure forces a spill, deferred store placement uses that earlier point
instead of reading the now-overwritten original register at the eviction.
After stores are emitted, a reverse walk deletes preservation copies with no
remaining uses, including whole chains. A copy read before a later spill stays.
Removing copies does not replay allocation, so their temporary occupancy may
still have influenced other register choices.

For now this applies only to values that are not live out of the block.
Boundary snapshots export original register locations, not arbitrary local
copies; supporting preservation across edges needs that representation and
edge reconciliation to carry the relocated values. The existing spill path
handles those values. Each attempt scans the instruction's operands/results
and the compatible register class; there is no relocation search or cascading
eviction.

## Frame setup and spill ordering

Spills and reloads consume `mir.mistack.frame_setup(function)`, creating the entry's
`FrameSetup` if selection did not already need a frame. Entry spills are
inserted after setup. The token guarantees that the frame exists; it does not
chain stores to their reloads. Allocation runs after scheduling and its
insertion points preserve that order, so rescheduling after allocation would
require additional memory dependencies.

## Keeping unused loop values in memory

Boundary assignments are chosen during the ordinary allocation walk, but edge
transfers are emitted after all blocks have been allocated. Before emitting
them, the allocator removes register obligations throughout a loop for values
that were spilled, were defined outside the loop, and have no reads in the
loop. It checks actual instruction operands, ordinary edge operands, and
pending transfers for demoted arguments. Local copies count as reads of their
original value. Deferred store placement then ensures the stack copy dominates
the whole loop.

This particularly helps incoming callee-saved values: a loop may borrow RBX,
but restoring the caller's RBX on every backedge serves no instruction in that
loop. The stack copy remains valid until a later use, usually a return. The
memory assignment propagates through unused exit blocks when all predecessors
already supply memory, placing restores closer to that use. A path bypassing
the loop can retain its original register assignment.

This cleanup does not replay allocation or recover registers that earlier
decisions reserved unnecessarily. It only changes unused boundary obligations.
Loop members and original uses are cached once per allocation and reused for
victim selection, invariant costs, and entry restoration. After mutation the
cleanup scans the actual reads again. With S spilled values, its region scan
can take O(S times the sum of loop sizes), followed by exit propagation; nested
loops contribute their memberships separately. There is no allocation retry
or unbounded search. Demoted arguments acquire their stack slot immediately, so
local restores can use it before deferred edge transfers fill it.

## Shared phi spill slots

Before mutation, the allocator computes interference between phi-connected
values. Noninterfering values of the same register class can share a stack
slot. Group merging checks all members, including conflicts introduced by an
earlier merge. Definition positions count, even for locally unused results,
because deferred stores may be emitted there.

This only coalesces slots; it does not change which values are spilled or force
them into the same register. If an incoming value already has a valid copy in
the destination's shared slot, edge reconciliation needs no memory transfer.
This removes substantial load/store traffic in loops with more phis than
registers. Interfering values, including simultaneously live destination
arguments, retain separate slots.

## Restoring a loop invariant

At a hot single-entry loop header, a value arriving in memory may reclaim its
original register if that register is free after placing the block arguments,
its definition is outside the loop, its next use is hotter than the entry,
and nothing in the loop clobbers that register. Rematerializable values are
also eligible. Demoted arguments are excluded.

A clobber after the loop does not count: the value keeps its stack slot, so a
call in an enclosing loop only ends the register copy there, and the next use
restores it as it would without this. Stepanov's inner loops read their end
pointer this way, which lives across a rarely executed `printf` of the outer
loop; lookahead over the whole lifetime ruled the restore out and left a
reload in every iteration.

The entry must supply a valid stack copy or rematerialization recipe. Existing
edge reconciliation inserts the restore, while successors inherit the header's
register choice. Final SSA reconstruction threads the restored definition
through block arguments, including backedges. The serialized MIR therefore
contains the complete dataflow. This works for both GPRs and XMMs.

This is conservative placement, not general region allocation. It skips
multiple-entry loops, does not choose a different register when the original
one is taken at the header, and does not reserve the register against
subsequent pressure. A different register needs the restored copy to enter
the loop as a new definition: a value keeps one register for its whole life,
and a block's entry state names original values only. Hard constraints and
later evictions can still require additional restores.

## Measurements

Slot sharing, not the lookahead alone, is what reduces the spill cost of
high-pressure code. The lookahead makes allocation several times slower on
small inputs and costs memory for its cached events and slot-interference
sets; very large high-pressure functions deserve profiling. Numbers are in
`doc/benchmark_log.md`.
