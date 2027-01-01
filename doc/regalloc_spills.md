# Spill slots, edge transfers and frame placement

A slot can exist before any store fills it. The allocator first chooses
which values may share slots. After the block walk it resolves
[edge transfers](#edge-reconciliation), places [deferred stores](#placing-deferred-stores)
and removes redundant memory traffic. [Frame coloring](stack_coloring.md)
can later give different slots the same physical offset.

[Allocation overview](regalloc.md) · [Debugging a decision](regalloc.md#debugging-a-decision)

## Shared phi spill slots

Before mutation, the allocator computes interference between phi-connected
values. Noninterfering values of the same register class can share a stack
slot. Group merging checks all members, including conflicts introduced by an
earlier merge. Definition positions count, even for locally unused results,
because deferred stores may be emitted there.

This only coalesces slots; it does not change which values are spilled or force
them into the same register. The shared slot is the largest the target's
`make_spill_slot` makes for any member, so a narrow value's group with a wide
one gets the wide slot; the target stores whatever the slot is wide enough
for (x86: doc/x86_isel.md). If an incoming value already has a valid copy in
the destination's shared slot, edge reconciliation needs no memory transfer.
This removes substantial load/store traffic in loops with more phis than
registers. Interfering values, including simultaneously live destination
arguments, retain separate slots.

Register and stack locations are independent requirements at a block boundary.
An ordinary PHI also inherits its model edge's stack copy when its source
and destination share a coalesced slot and the future affinity clobber
summary covers its entire register class. This summary crosses PHI
transfers: a later call can make the shared stack home useful even when
this PHI's own lifetime has no clobber. Without that class-wide hazard,
retaining the copy can require stores on a hot updating backedge solely
because the model edge happened to arrive in memory; do not introduce
that obligation in call-free integer loops. Look up the incoming operand's
original allocation identity: an earlier edge reconciliation may already
have replaced it with a reload or physical copy. The snapshot is keyed by
the original value, so inspecting the rewritten operand loses an existing
stack-copy promise. Register residency and stack availability are independent;
keeping the PHI in a register does not invalidate its unchanged stack home.
Mark that home filled on entry so deferred spilling never stores from the
PHI merely because its register is later discarded.

A join may inherit both copies from one predecessor while another holds only
the register. Reconciliation must fill the missing stack copy even when the
register already matches: later eviction can discard that register without
another store. For deferred spills, this edge joins the recorded placement
points; ordinary phi transfers store into the destination's slot before any
register moves. A shared slot needs no store only when the incoming state
already guarantees its contents.

An edge used to join the recorded points only for a value a boundary
displaced. For any other value that lives straight through, the usual case
being one evicted on the other path into the join, the edge stored at once,
although the store of that eviction is placed later and often lands where
it dominates the edge too: at the definition, when the eviction and the
edge are both in a loop the value was defined in front of. The edge's store
then wrote what the slot held, on every round. The same went for a value an
edge passes to a block argument that is in memory and shares its slot: the
edge stored it there, and so did every other edge and eviction of that
value.

Such an edge now records where the
slot is needed, as for a displaced value, and deferred placement puts one
store for all of it: at the definition, at a block top that dominates the
needs, or at each eviction point and edge that no other dominates,
whichever weighs least. That is the value's own slot in both cases, and
nothing else is stored into it while the value lives, as the values that
share a slot do not live together; so whatever store dominates the edge
leaves the slot as the edge needs it. An argument with a slot of its own
is still filled on the edge, and a rematerializable value is stored
there, having no store elsewhere. By those weights the stores never cost
more than before, since the edge's own store was one of them; a store that
moves to the definition can still set the frame up on a path that had none
(`test/x86/regalloc_loops/dispatch_out_slot.mi`).

A join argument also keeps the stack copy some of its edges bring when that
saves a store a loop pays on every round (`_join_keeps_slot()`). An
interpreter's dispatch join takes the operand pointer of the last round,
which the loop header keeps in its slot, on most edges, and a new one on the
edge of the opcodes that compute it; the cases pass it on to the latch, and
the back edge into the header's slot. Without the copy the back edge stores
the pointer on every round, although on most paths the slot holds it
already, and each case that evicts its register stores it again. With the
copy, the edges that bring a value not in the slot store it, and evictions
and the back edge need no store. The edges that store are priced by their
frequency, twice for an edge out of a block that only jumps: critical edge
splitting leaves such blocks, layout removes them while they stay empty, and
a store keeps one, with its jump unless it falls through in place of another
(zstd's binary-tree match search lost a fall-through on one of its two
branches this way). The joins further on that the argument feeds in the same
slot add theirs: the back edge finds the bits in the slot only if they keep
the copy too, so their edges that bring a value neither from this chain nor
already in the slot store as well. A row of conditional updates, each
joining the old value with a new one, would otherwise take the copy at every
join, and store at every update to save one store per round (HPCCG's
`generate_matrix` appends up to 27 matrix entries this way). That price
stands against the back edges of the loops around the join through which the
argument's bits reach a header argument demoted into the same slot, directly
or through further joins (`_slot_needed_after()`). Only back edges count: a
store on the edge into a loop runs once per entry, as rarely as the edges
into a join before it, and counting them made a join before a loop that
seldom repeats take the copy and lose registers to it. Loop headers are left
to the [loop entry rules](regalloc_entries.md#choosing-loop-entry-values). The experiment `join-drops-slot` leaves the rule
out.

The joins further on that add to the price are those whose value reaches one
of the priced back edges: a reverse walk over the same phi chain from the
values those edges pass (`_reaching_priced_edges()`). A join behind the
loop's exits does not count, since the back edge does not depend on it.
bzip2's decoder has a variable passing from the join at a resumption label
to the block that saves all variables on return, and the many edges into
that block would outweigh the back edge (`test/x86/regalloc_loops/resume_join.mi`).
A back edge of an enclosing loop stays priced, and so do the joins on the way
to it. The experiment `join-slot-whole-chain` counts every join the argument
feeds in the slot, however far that leads
(`test/x86/regalloc_loops/resume_join_whole_chain.mi`).

## Edge reconciliation

Register homes are chosen before emitting edge transfers. Each edge's code,
its copies, stores and reloads, goes in front of its source's terminator.
Critical-edge splitting leaves every edge out of a block with several
successors leading to a block with one predecessor, and allocation requires
that (`_check_split_edges()`; abnormal edges carry nothing but state). It
adds no blocks of its own, so such an edge's code also stands in front of
the shared branch and runs on every path: a reload for one successor is a
common case, as is a restore that several successors share.

So what another successor still needs has to survive that code.
`_reserved_registers()` collects, for a block with several successors, the
registers the terminator reads and those holding a value another outgoing
edge carries; edge code may neither write them nor borrow them. That is why
its multi-successor part is required, not an optimization: without it, a
reload for one successor could overwrite a value the other one reads. A
live-through restore may still be shared before a branch when its register
does not clobber a terminator input or another successor's value, and every
successor that wants that register agrees on the value; this includes homes
of values not resident at the branch. Landing pads and the synthetic
never-taken trap edge keep their required direct incoming edges with the
same checks.

Two conflicts cannot be resolved in front of a shared branch, and
allocation refuses them rather than emit wrong code:

- A successor wants a register that the terminator or another successor
  reads ("reserved at the terminator", in `reconcile_edge()`).
- A store, of an edge's own stack transfers or of a deferred spill placed
  at the terminator, writes a slot another successor reads as a different
  value (`_check_shared_branch_store()`). Slots compare by spill leader,
  which covers block arguments sharing their incoming value's slot, and
  values by origin; a successor's block argument expects what its own edge
  passes.

Both checks are part of allocation, not a debugging aid, and the answer to
either is a split edge before allocation: the edge's code then runs after
the branch. `--check-regalloc` reports such a store too, as a wrong value
where a reload of the slot feeds a checked operand, but only when it runs.

### Keeping shared branches legal

Placement keeps them from firing. Edge code for a successor with one
predecessor has three sources:

- Live-ins. The successor's entry state takes each live-in where the
  predecessor's exit state has it, or sends it to memory, storing it into
  its own slot, which every successor reads as that value. No register
  code.
- Live-ins that loop-exit cleanup keeps in a register at the successor
  while the predecessor's exit has them in memory. The register is the one
  the value had at that exit when the successor was allocated; the
  siblings and the terminator's inputs were placed against the same exit,
  so no other value is there unless a sibling's block argument took it, and
  the next point keeps arguments out of it. The reload still goes in front
  of the branch only when every sibling wants the value in a register and
  none reads or expects another value in that one
  (`_sibling_needs_register()`); otherwise it goes to the successor's top
  (`_restore_at_entry()`).
- Block arguments. One keeps its incoming register when that is free,
  which needs no code. Otherwise it takes a register `_shared_branch_units()`
  leaves, one the terminator does not read and no sibling holds or expects
  a value in; so does a constant recreated on the edge. Without one it
  goes to memory, into its own slot, which the store check guards.

Fixed-register arguments only arise in the entry, the exit and abnormal or
landing-pad entries, which take nothing from an edge's code. So the two
refusals guard what this argument might miss, such as hand-written MIR.

Block-argument placement also uses a separate clobber preference propagated
through phi transfers. A value passed unchanged through several arguments
can then start in a register that survives calls in its later incarnations,
avoiding a move to a callee-saved register and back on every loop iteration.
This preference does not extend the source value's lifetime: the ordinary
clobber summary still stops at a phi, and local hazards and spill decisions
continue to use that summary. If all surviving registers are occupied, the
usual boundary victim selection and fallback still apply.

### Parallel copies and register cycles

Register cycles first borrow a free compatible register, excluding reserved
registers, pending register-copy destinations, and values already in place.
Destinations of deferred loads may serve as scratch: the loads execute after
the register permutation, once its temporary is dead. Ordinary copies
can benefit from hardware move elimination; x86's register `XCHG` executes
several dependent micro-operations despite being one instruction. When no
scratch register exists, target swaps still avoid a stack temporary.
Before any of that, a short recipe on a cycle (a constant the target
rebuilds in one instruction) leaves the cycle and is recreated after the
moves (`_on_cycle()`): it costs the one instruction its copy would, and
the rest of the cycle may become a chain. With `edge_recipes` (AArch64,
where a constant is never longer than a copy) every such recipe an edge
moves is recreated instead of copied, wherever it is.

Edge reconciliation treats registers and stack slots as one parallel copy.
A store must wait until every pending memory move or final register load has
read the destination slot's old contents. Dependencies use physical slot
identity: coalesced values can share a slot, and a loop argument's next
instance overwrites its current instance. Acyclic stack copies run in that
dependency order. A blocked final load can run early if its register is free
and enough scratch registers remain for the other stack copies. Otherwise a
private temporary slot saves the old contents and redirects all pending reads,
breaking slot cycles as well as dependencies on occupied load destinations.

A constant that has to arrive in a slot needs no register where the target
stores it as an immediate (`RegAllocContext.spill_constant`; x86 `movl $0,
slot`). With every register taken, going through one would store and reload
what that register holds around the constant and its store.

Pending register stores protect their source registers until they run. If a
stack copy needs one of those registers as scratch, reconciliation parks the
source and turns the store into a memory move. Register moves and values
already in their destination register can be parked too. Parking reuses an
existing stack copy only if this edge never writes its slot; otherwise it
uses a private temporary. This rule also applies to register cycles after
the stack copies finish, when an ordinary spill slot may already hold a new
phi value. Early loads keep their destination registers protected for the
rest of reconciliation. Restored live-through values feed SSA reconstruction
just like final loads. When sibling edges need the same live-through restore
before their shared branch, the first restore updates the predecessor's
register and representative maps. The next edge reuses that definition; two
independent reload definitions in the same register would overlap. Registers
needed by a previously reconciled sibling remain reserved. Each shared
branch counts how many outgoing edges keep a value through liveness or an
operand. Subtracting the current edge's contribution identifies the sibling
reads. Splitting an edge replaces its contribution, and rewriting its
operands updates the count before the next sibling is reconciled.

## Placing deferred stores

Stores are deferred until all evictions are known. The store has to come
before every point where the slot is first needed: each eviction point, and
each edge that brought the value into a boundary that displaced it while the
edge still had it in its register. On every other path the slot is already
full. The allocator takes the least frequent of these placements, preferring
the later one on ties:

- the one eviction point, if that is the only need;
- each eviction point, if there are several and no recorded edges: the
  cases of a dispatch that evict a value only some of them need would
  otherwise share one store in the dispatch, every round. Only eviction
  points qualify, where the value is in its own register; a recorded edge
  can be followed by moves that take that register over;
- the recorded edges, for a value only boundaries displaced;
- each eviction point and recorded edge together, for a value that has both,
  leaving out the needs whose block another need's block strictly dominates
  (`_first_needs()`): the store there has filled the slot on every path to
  them. Without this choice a value evicted on a rare path and displaced at
  a boundary elsewhere had nothing between the definition and a dominating
  block top, and when no block top qualified, it paid for a store on every
  path through the definition. This choice loses ties with the definition.
  Stores on two branches that are not exclusive can both run, and the
  callee-saved register that one store would save on entry then takes two;
- the top of a block below the definition that dominates all needs and has
  the value in its register on entry (`_dominating_top()`). It walks the
  dominator tree from the needs' nearest common dominator up to the
  definition. The recorded entry state proves the register holds the
  original value on every path into that block; SSA dominance alone would
  not justify moving a store to an arbitrary intervening block;
- the definition, which dominates all of them.

The dominating block matters for arguments and callee-saved entry values,
which the entry defines. With the store at the definition, a function whose
early exits need neither value still paid for the frame, the stores and the
reloads on every call. With the store below those exits, shrink-wrapping
moves the frame there too (`doc/x86_isel.md`, "Shrink-wrapping").

## Wiring SSA representatives

Live-through values receive synthetic entry arguments with the selected
register, of the original's width (`RegAllocContext.stand_in_type`, by
default `stand_in_type()`): an argument standing in for a value of a
subregister is one too, so that a target can keep copying and spilling it
as narrowly as the value itself, as carried loop invariants' arguments do.
A target that moves some whole register values as narrower ones, because
nothing reads more of them (x86: doc/x86_isel.md), gives their stand-ins
the narrower type. Uses inside the block read these representatives. Edge reconciliation
fills their operands from the actual predecessor definition, including when
no instruction is needed because the registers already agree. Parallel copies,
swaps, and reloads likewise wire their resulting definitions into the edge.
Loops can be allocated before their backedges are known: those operands are
filled after every block has an exit state. Trivial synthetic arguments are
then removed: those whose inputs other than themselves are one value. The
decisions come from summaries, per argument its distinct inputs with their
edge counts and the arguments its edge uses feed, and the IR changes once
at the end (`replace_block_arguments()`). Taken one at a time, a cleanup
that many calls unwind to costs time cubic in the calls: the arguments of
a chain of blocks, replaced from its end, each move all the uses gathered
so far, and the pad's argument is looked at again for each of them, with a
pass over its incoming edges. Dead-code elimination removes unused cycles.
Serialized MIR contains all value flow without depending on the allocator's
identity map.

## Removing what allocation left unread

Allocation leaves values nobody reads: a preservation chain that a later
spill made unnecessary, a definition every use of which got a
rematerialization of its own, and block arguments that SSA reconstruction
created for restored or recreated values which the block then evicted before
reading them. Every edge into such an argument still feeds it, so a loop
header whose first instructions take its argument's register made the back
edge recreate a constant on every iteration for nothing (SQLite's
`patternCompare`). At the end, the allocator therefore runs the generic
mark-and-sweep of `mir/dead_code.py`, which removes the arguments, the
operations nothing with an effect reads, and whatever only fed them, cycles
of arguments around a loop included. A reload or a stack slot's address
goes when unread, a spill store or an ordinary load does not.
`regalloc/check.py` accepts the removal of an operation without an effect:
had something needed it, a read would find the wrong value.

## Stores into a filled slot

The walk knows per value whether its slot holds it (`in_memory`), and so
never stores a value twice on a path where it lives straight through. A
block argument is another value than what its edges pass, though, and the
values of one phi web share a slot. That the slot holds the argument at the
top of its block is, during the walk, a promise the entry state makes: every
edge that has not filled the slot must then store, the back edges not
allocated yet among them. So the entry state makes it only where a rule says
it pays (carried arguments, "Shared phi spill slots"), and otherwise the
walk forgets a fact that can turn out to hold on every edge. A later
eviction then stores what the slot holds already: a value restored at the
top of a loop and stored back at its end, a header argument that only
passes through.

Most stores of this kind found so far were not that case, though, but the
edge stores of a value that lives straight through, which no longer arise
("Shared phi spill slots"); what the pass below removes beyond those is the
block argument's case.

`remove_filled_stores()` (`regalloc/filled_stores.py`) derives the fact
after the walk, when every store, reload and edge transfer exists, and
removes a store where the last store into its slot wrote the same bits on
every path to it. It reads the allocated MIR alone, through the target's
classification of copies, slot stores and slot loads that the value flow
check uses (`RegAllocContext.classify`), not the allocator's own maps: a
copy holds what its source holds, a reload what its slot holds, a block
argument and a slot at the top of a block what their edges pass when those
agree, and two of them in one block that receive the same on every edge
hold the same. That last rule is what finds a slot holding a loop's
argument. Slot contents use sparse definitions. Stores define the contents,
and joins are placed at the iterated dominance frontier of the stores only
where another access or join needs the contents. A load or store reads its
reaching definition directly, including across blocks that just pass the
contents through. If a store's two numbers still differ, a bounded proof
compares the incoming values at their joins. A definition that dominates
another join stays fixed while the proof follows that join's predecessors.
This lets the proof find a register argument that agrees with a slot even
where the slot needs no join of its own. A repeated pair closes a cycle
only if every other predecessor obligation also agrees. Each store has
its own fixed edge budget and keeps the store if the proof exceeds it.
The proof compares whole numbers and does not match a truncation to a join.
The numbering is optimistic around loops and repeats until
nothing changes; a slot nothing has stored to holds a value of its own, so
a store that only repeats itself on the next round stays. A transfer of 32
bits leaves the low half: an 8-byte store of a 32-bit copy is not a store
of the value it was copied from, and a 4-byte slot holds the same after
either. A join whose edges all pass truncations holds no more bits than the
widest of them, so truncating it again gives the join itself; a loop
argument that one edge passes a 32-bit copy of itself is such a join. Its
width has to hold from one walk to the next and may only grow: worked out
anew in each walk, the argument is narrow in one walk, because the copy was
a truncation in the walk before, and whole in the next, because the copy
then was the argument itself, and the numbering never settles. As a guard
against another such case the walks are counted, and far more of them than
the function has blocks fail an assertion instead of compiling on.

Removing such a store changes no byte of the frame at any point, so nothing
else has to follow; the restore that only fed it goes with dead code, and
one read by a single other operation can now fold into it, which is why
this runs before `_fold_allocated_reloads()`. Only the allocator's own
slots are looked at, those with more than one store, and none that holds
values in registers of different sizes. A slot whose contents now live from
the earlier store to the later reads interferes with more slots, so frame
offsets are shared less often (`test/unit/test_filled_stores.py`).

The numbering knows nothing of the values the function had before
allocation, and it finds more equal than the allocator moved around: two
block arguments of one block that receive the same on every edge, through
a cycle of such arguments too, are two values to the allocator, each with
a register or a slot of its own, and one number here. A store of one into
a slot that holds the other is then removed, rightly. The value flow check
finds the same arguments equal in the function before allocation and
accepts the slot's later reads (doc/regalloc_check.md, "Equal block
arguments"). Such arguments are better made one before allocation, which
saves the allocator the second home.

## Dead stores into a slot

Deferred spill placement fills a slot before every point that needs it
(an eviction point, an edge that displaced the value at a boundary), and
edge reconciliation stores for its own moves. Each of those decides for one
value at a time, so none of them sees whether the slot is read again
before the next store into it: a loop argument that one inner loop's entry
turns out is recorded as displaced on every edge where it was in its
register then, also on the edge that leads straight back to the header,
where the next round's value is stored again before anything reads it.
Placed value by value, the stores that make such a store dead are the
same value's own later stores, which do not exist yet when it is placed.

`remove_dead_slot_stores()` (`regalloc/dead_slot_stores.py`) therefore
runs after the walk, on the allocated MIR, right after
`remove_filled_stores()`: liveness of the allocator's slots, one bit per
slot, backwards over the CFG. Every access the target lists for frame
layout (`RegAllocContext.stack_references`, the list slot sharing already
relies on) reads the slot, a folded memory form or the read a trap keeps in
its metadata included, unless the value flow classification calls it a
store into that slot; a store writes all of it. The edges are the CFG's:
landing pads, asm goto targets and the abnormal edges of returns-twice
calls are successors like any other. A store after which its slot is dead
goes, whichever step placed it. Slots whose address is taken, whose
lifetime is marked, or that are accessed at different widths or register
sizes are left alone, as a narrower store would not write what a wider
read sees.

The order matters where a store at the definition and a repeated one in a
loop both stand: `remove_filled_stores()` removes the repeated one first,
and the one at the definition is live then; the other way round, the store
at the definition would be dead and go, and the loop would keep its store.

## Frame setup and spill ordering

`StackObject.does_not_escape` proves that the object's address cannot escape,
regardless of whether it contains a pointer. It defaults to false, including
for allocas and older MIR text. The x86 spill-slot factory and private fp80
scratch storage set it to true. MIR frame declarations preserve this as
`does_not_escape=true`.
Nonescape alone is not permission to reuse the slot: access completeness,
contents liveness and special frame requirements also need to be checked.
Both targets use `scoped_lifetime()` in `isel/alloca_lifetime.py` to check
whole-object lifetime markers and track escape separately. An object can
have a proven lifetime region even if its address escapes.

`StackObject.model` separately records opaque, complete direct-access, or
contents-SSA coverage. Spill slots start with complete direct accesses; the
x86 post-allocation reconstruction pass adds contents definitions, reload
uses, and merge arguments immediately after allocation. These do not replace
ordering state. Frame layout uses contents interference to share ordinary
spill-slot offsets. See [stack_coloring.md](stack_coloring.md) for the contracts
and coloring algorithm.

Spills and reloads consume `mir.mistack.frame_setup(function)`, creating the entry's
`FrameSetup` if selection did not already need a frame. Entry spills are
inserted after setup. The token guarantees that the frame exists; it does not
chain stores to their reloads. The allocator preserves
store and reload order by where it inserts them. The [late loop
scheduler](scheduling.md#loop-bodies-after-allocation) adds memory
dependencies before reordering allocated code. Loads can pass other loads,
but a store stays ordered with respect to every other memory access.

## Callee-saved registers in the prologue

The allocator treats what a callee-saved register held on entry like any
other value: it stays in its register until pressure spills it, and a
reload brings it back before a return. Where a spill slot only ever holds
that value, the target's prologue can save the register there instead and
its epilogues restore it (x86 pushes and pops, doc/x86_isel.md, "Pushing
callee-saved registers"); regalloc/callee_saves.py finds such slots and
then removes the spills, reloads and copies the saves replace.

`callee_saves()` finds the slots. The values holding a register's
caller's value are the entry argument, copies of such values, block arguments
every incoming edge feeds one, and reloads of slots that nothing but such
values is stored to. Loops carry the value through block arguments that the
back edges feed from each other, so the set is found optimistically, as
the greatest fixed point: every copy-like value belongs until one of its
inputs does not. A spill slot is one node in that dependency graph. Its
stores feed it and its reloads read it. A slot all of whose stores store
members is that register's save slot.

What it needs of a target is a record of values and queries,
`CalleeSaveHooks`: the registers in save order, whether a value fills a
whole such register, the source of a register copy, and the value a spill
stores and a reload defines. Removing a spill needs nothing more: the
spill's state result is replaced by its state input (mir/mistate.py).

A save slot can also be no save at all. Placement hoists loop constants
into the preheader, the walk evicts a callee-saved register's caller's
value for one, and the loop entry then recreates the constant at each use
in the loop: the eviction stays, with a spill and reloads, though nothing
else is ever put in the register. `drop_unwritten()` finds such registers
in the final allocation, before the frame is laid out: no value but the
caller's value occupies any part of the register and no operation
clobbers it. It replaces the members in that register by the entry
argument and deletes the spills, reloads and the slot, so that frame
size, saves and call frame information follow without a later rewrite.
It is derived from the allocation, not carried by the walk. Functions
with landing pads or abnormal edges keep their saves, as the unwinder
and a second return restore registers there.

## Frame placement after allocation

A target supplies the blocks needing its frame and the ordinary
callee saves to `choose_save_point()` in `regalloc/frame_placement.py`.
Use their nearest common dominator, walking out of loops, only if it
runs less often than entry. Entry remains the fallback. The region
contains the reachable blocks dominated by the save point. Its returns
need teardown. An edge leaving for a shared continuation must be a plain
jump carrying state, so that teardown can precede the jump. The save
point must still see the caller's register values and teardown must not
overwrite another live value.

Targets emit their own saves and restores. `RegisterValues` repairs SSA
for a fixed register across the region. Record the restored definition
at each end that leaves it. Where restored values meet each other or
paths with the original entry value, the walk adds block arguments
on demand and removes trivial ones.
