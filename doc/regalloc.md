# Register allocation

`regalloc/regalloc.py` allocates scheduled MIR after critical-edge splitting.
The target supplies register classes, reserved units, and hooks for copies,
spills, reloads, rematerialization, and operand commutation. GPR and XMM values
use the same algorithm. Flag lifetime repair remains the scheduler's job.

The original branch comparison is in [regalloc_plan.md](regalloc_plan.md).
This implementation retains main's allocator and SSA reconstruction rather
than importing either alternative allocator.

## Lookahead before mutation

`regalloc/flow.py` snapshots original instructions, constraints, and outgoing
edge arguments. Each instruction has four positions: fixed-input conflicts,
reads, clobbers, and definitions. Edge transfers follow terminator results.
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

Victims are ranked by estimated additional store and restore work until their
next use, with next-use distance breaking ties. An existing valid stack copy
removes the store cost. Rematerializable constants need only recreation.
The initial target-neutral weights are one for rematerialization and two each
for a store and reload, multiplied by block-frequency estimates. Callee-save
entry values participate as ordinary live values, so preserving a new physical
register is not implicitly free. Copy savings enter through register votes;
this is not a complete instruction-cost optimizer.

Stores are deferred until all evictions are known. For one eviction the
allocator chooses the less frequent of the definition and the recorded
eviction point, preferring the latter on ties. Multiple evictions and boundary
displacements still use the dominating definition. These are positions known
to hold the original physical value; SSA dominance alone would not justify
moving a store to an arbitrary intervening block.

## Frame setup and spill ordering

Spills and reloads consume `mir.mistack.frame_setup(function)`, creating the entry's
`FrameSetup` if selection did not already need a frame. Entry spills are
inserted after setup. The token guarantees that the frame exists; it does not
chain stores to their reloads. Allocation runs after scheduling and its
insertion points preserve that order, so rescheduling after allocation would
require additional memory dependencies.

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
and lookahead does not report a clobber of that register. Rematerializable
values are also eligible. Demoted arguments are excluded.

The entry must supply a valid stack copy or rematerialization recipe. Existing
edge reconciliation inserts the restore, while successors inherit the header's
register choice. Final SSA reconstruction threads the restored definition
through block arguments, including backedges. The serialized MIR therefore
contains the complete dataflow. This works for both GPRs and XMMs.

This is conservative placement, not general region allocation. It skips
multiple-entry loops, does not choose a different original register, and does
not reserve the register against subsequent pressure. Hard constraints and
later evictions can still require additional restores.

## Measurements

Compared with unchanged main at `828d35f` on the same LLVM inputs and identical
pre-allocation pipeline, the initial measurements are:

| Input | Main weighted cost | New weighted cost |
| --- | ---: | ---: |
| spill | 850 | 690 |
| spill_branch | 1145 | 679 |
| q2 | 745.949 | 745.199 |
| euclid | 74 | 64 |
| lea | 17 | 16.5 |
| ack | 83.25 | 83.25 |
| fib | 94.5 | 88.5 |

These are heuristic frequency-weighted instruction costs, not execution times.
The two spill programs return 210 and N-queens prints 92 solutions. The added
loop-restore test executes with GPR/XMM inputs deliberately clobbered by a
call and checks the reconstructed MIR after printing and parsing it.

Lookahead alone was not a pressure solution: its first measurements were 850
and 1179 on the spill cases. The slot-sharing stage produces the large gains.
Allocation takes more time: this small sample measures roughly 1–15 ms per
input with the new analysis (occasionally around 17 ms), versus roughly 1–4 ms
on main. Peak Python allocations measured around the allocator with
`tracemalloc` rise from 163 to 385 KiB for `spill_branch`, and from 178 to
393 KiB for `q2`. Timing measurements above exclude tracing. The cached events
and slot-interference sets consume additional memory; very large high-pressure
functions deserve further profiling. No general runtime speedup is claimed
from this small corpus.
