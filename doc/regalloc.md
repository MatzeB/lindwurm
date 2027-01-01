# Register allocation

`regalloc/regalloc.py` allocates scheduled MIR after critical-edge splitting,
with a module for each phase: the shared records in `regalloc/context.py`,
costs, register state and calls in `regalloc/costs.py`, `regalloc/state.py`
and `regalloc/calls.py`, a block's entry state in `regalloc/entry.py`, one
operation in `regalloc/operation.py`, the edges in `regalloc/reconcile.py`,
the spill stores in `regalloc/deferred_spills.py` and the passes around the
walk over the blocks in `regalloc/post.py`; each module's docstring says what
must run before it. The target supplies register classes, reserved units, and hooks for copies,
spills, reloads, rematerialization, and operand commutation. The same algorithm handles integer, floating-point and
vector registers. Flag lifetime repair remains the scheduler's job.

The original branch comparison is in [regalloc_plan.md](regalloc_plan.md).
This implementation retains main's allocator and SSA reconstruction rather
than importing either alternative allocator.

## Lookahead before mutation

`regalloc/flow.py` snapshots original instructions, constraints, and outgoing
edge arguments. Each instruction has four positions: fixed-input conflicts,
reads, clobbers, and definitions. Edge transfers follow terminator results.
Dependency-only `NO_CODE` operations such as `StateJoin` add no distance;
the standalone next-use analysis applies the same convention.
The allocator advances a cursor by original operation identity; inserted
copies and reloads cannot change its position. Restored values query through
the allocator's original-value map.

A reverse walk over the events of one value (its reads, clobbers and
definition in a block) computes its suffix summaries, including preferences
inherited from tied results. A CFG worklist propagates summaries across edges,
translating destination arguments to their incoming values. Both computations
are iterative, including for long tied chains and cyclic control flow. Queries
binary-search cached suffixes rather than traversing the remaining program.
Liveness considers every block, including closed cycles and paths ending in traps.

The backward flow worklist starts in CFG postorder, with every function block
as a root so disconnected components are included. This puts successors before
predecessors on acyclic paths instead of depending on the block list's storage
order. Changed entries still requeue predecessors until the same summary
equations converge; the initial traversal changes neither the transfer
functions nor allocation costs.

Three choices keep this work proportional to what changes:

- *Positions, not distances, inside a block.* Summaries count from the start
  of their block, so passing an instruction does not change them, and a value
  without an event in the block has one summary for its entry and its exit.
  Distances move to another origin only on an edge, where the length of the
  predecessor and the penalty of a loop exit are added, and in a query, which
  subtracts the cursor's position. A tied operand takes its result's hints as
  they are.
- *The worklist carries values.* Every field of a summary only grows toward
  its result: distances are minima, weights maxima, clobbers unions, and of
  the hints for one register the heaviest, then nearest stays. A block hands
  the entry summaries that changed to its predecessors, which add them to
  their exit summaries without asking their other successors again, and only
  the values whose exit summary changed by that are walked on the next visit.
  The result is the least solution and the same for every visiting order.
- *Ties extend a visit.* Where the changed value is a result that a tied
  operand prefers, the values read there are walked too, and theirs in turn,
  the last definition in the block first.

What the edges themselves say, that a value is transferred there or read by
an argument in a fixed register, enters the exit summaries once, before the
worklist starts. Parallel edges between two blocks are handled as one.

The predecessor merges incoming positions directly into the old exit
summary. Its block length plus any loop-exit penalty is nonnegative.
For a position `p` and shift `d`, taking `min(old, p + d)` also saturates
at `_NEVER` because `old` is already bounded by it. The cursor subtracts
its position only after saturation, leaving `_NEVER` alone. For two single
hints on the same register, compare weight and then shifted position
before building a new hint. The old hint wins a tie even at saturation.
Different registers still merge in register-name order.

Summaries and hint tuples are immutable once published. An unchanged merge
returns the old summary. A first path for a live-in can share the successor
summary when there are no finite positions or hints to move and no local
clobbers to clear. Otherwise the merge writes a new summary for changed
facts, sharing unchanged hints. No entry or suffix is adjusted in place.
Without an event the entry is the exit. The first visit starts with an
empty entry, and every later visit for such a value follows a real exit
change because a tied read would itself be an event. Only values with
events need another comparison at entry.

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

A fixed-register result constrains its definition, not every later copy.
`compute_flow()` takes the target's copy-register-class hook and groups values
by that class's possible units when collecting clobbers. An incoming RBX value
that can move to RCX must see calls that clobber RCX, even though they preserve
RBX. The original identity keeps this wider summary after relocation. The
domains are computed once before the reverse walks; without the hook, a fixed
value retains its single-register domain.
The reverse walk also groups live values by the units already clobbered
before their next read. Another write wholly covered by that mask cannot
remove a hint or add a hazard, so it needs no separate suffix entry.
Reading a value resets coverage because the read can add hints and starts
a new local hazard interval.

## Sparse SSA liveness

`regalloc/liveness.py` computes block live-in/out sets with a use-driven
predecessor walk, following libfirm's sparse liveness construction. An
instruction use outside its definition block makes the value live in there;
an edge operand makes it live out of the source block. Propagation walks
predecessors until it reaches the SSA definition or a boundary already marked
for this value. Uses local to the definition need no boundary facts. The walk
is iterative and visits each value/block boundary at most once, without
resimulating block instructions to a fixed point.

Block arguments are definitions at block entry; edge operands are uses after
the source terminator's results. Even an unused destination argument requires
its incoming edge transfer. An uncommitted ARBITRARY value is never live;
a committed one, whose reads must agree, is an ordinary definition
(doc/arbitrary_and_undef.md, section 3). The existing
exclusion of fixed-register operand values applies to instruction uses, not
edge obligations. Bare Values without an SSA owner are external definitions.
Disconnected components, closed cycles and traps are handled by inspecting
uses in every block, rather than starting from returns.

Live sets remain ordered dictionaries: roots are discovered in reverse block
and instruction order, with edge operands before instruction operands. The
predecessor walk follows explicit edge order. No decision depends on object
addresses or use-list insertion order. Membership agrees with the old dense
fixed-point analysis, but discovery order can differ and affect allocator
tie-breaking. Tests compare against an independent dense solver.

The allocator owns one snapshot after target class preparation. The loop
pressure and invariant passes share it. Registers excluded by the target
are outside the pressure banks and the excluded operand types are never
invariant candidates. When carrying changes MIR, repeat the sparse walk once
to recover discovery order, refresh affected pressure peaks and use the
updated snapshot for flow. With `--check-regalloc` or `--verify-each`, compare
ordered live-ins and live-outs and all loop pressure peaks against a fresh
computation after carrying. Edge splits during allocation update only this
private table.

This analysis requires SSA definition/use relationships. It does not infer
the lifetime of mutable spill-slot contents from their frame-ready state.

For post-allocation passes that only need a few physical registers,
`regalloc/post_regalloc_liveness.py` supplies
`RegisterLivenessQuery(function, registers)`.
Its `live_out(block)` returns the requested register units live after the
terminator, including outgoing edge operands. This complements the sparse SSA
analyses; it neither enumerates SSA values nor constructs their reachability
index. It requires scheduled, correctly allocated MIR and uses the same whole
assigned-register units as `mir.registers.step_backward()`.

The query searches successors forward. A lazy block summary records units read
before any write and units passed through untouched. Reads precede result writes
and clobbers, including for tied operands and call arguments. Even unused writes
kill their units. Block arguments define their assignments at entry; incoming
edge operands read the source assignments at predecessor exit, even if a
destination argument is unused. Aliases are handled by overlapping unit masks.
A summary stops scanning once all requested units have been read or killed.

A read on any path proves a unit live; other paths then need no searching for
that unit. Writes terminate individual paths. Per-unit visited masks terminate
cycles, including disconnected components and loops without exits. Completed
exit answers and block summaries persist across queries. Positive witnesses
propagate back along searched paths and become cached entry facts; an exhausted
search caches deadness at visited entries for units for which no read was found.
An early successful search must not mark unexplored alternatives dead. Later
queries from other blocks can stop at these entry facts, saving CFG traversal
as well as instruction scans.

The caches grow as blocks are queried, without a function-wide upfront scan.
One cold query can still visit the whole reachable CFG, with temporary work
proportional to the visited blocks and edges per tracked unit. These caches
include instruction-dependent facts: rebuild
after changes unless the pass preserves boundary liveness for the tracked units.
The analysis does not verify register allocation and does not discover implicit
machine reads absent from MIR operands.

`live_after(operation)` adds instruction-point queries using a backward cursor.
Within a block, queries must follow reverse schedule order; repeated queries at
the same instruction are allowed. The first query starts at `live_out(block)`
and scans only the suffix after that instruction. Later queries scan just the
gap to the requested point, reading the current instruction list. The cursor
stays after the requested instruction, so a subsequent scan sees its replacement
if the caller rewrites it. No instruction-position map or per-instruction
liveness table is built.

Changing blocks resets the cursor automatically while retaining all boundary
caches. A change in instruction count also restarts the cursor. A forward query
within the same block raises an error; `reset_cursor()` explicitly permits a
fresh scan. Same-size edits must preserve liveness at the current cursor, or
the caller must reset it. These local resets do not invalidate boundary facts;
changes to boundary liveness still require a fresh query object.

## Choosing locations

A result takes its register from its own class. x86 therefore narrows a
result's class to the one all its operand uses accept before allocation,
where that lies within its own (`_narrow_to_use_classes()` in
x86/regalloc.py, after LLVM's constrainRegClass()): an EVEX-only instruction
such as `vpsravw` defines a value of `x.vr128x`, xmm0 to xmm31, which VEX
instructions read only from xmm0 to xmm15. A value that still arrives
outside an operand's class, restored into a fixed register for an earlier
instruction, is copied into the class in front of the instruction, for that
operand alone (`_copy_into_class()`). Where another operand of the
instruction reads the value in its own register, the value dies only once
every operand is in place, as for any last use.

At ordinary joins, block arguments choose existing incoming registers by
incoming-edge frequency. They are placed one by one, the first read
first; of equally weighted registers an argument leaves one to the
join's arguments still to come that arrive in it. Otherwise an argument
fed the same value on one edge as another, arriving in different
registers elsewhere, could take that value's register by register
order: the later argument, which brought it on every edge, then needs a
fresh register and a copy on each of them, and the loop around it a copy
on its back edge as well. A value held only in memory on every predecessor
stays in memory until an instruction needs it. So does one that some edges
bring in a register, where the edges that bring it only in its slot would
reload it more often than its reads run plus the stores of the edges that
do not bring it there (`_memory_cheaper()`): a join of many edges, most
of which spilled the value, read in a cold block. It must also need no
more loads and stores in the code than it saves. Where frequencies tie
or vanish, in cold code, a value read in several places would otherwise
reload at each read for one reload saved on an edge.
`join-skips-memory` gives such an argument a register again. An argument
fed only rematerializable values, such as the constants of a phi that placement
hoisted out of its loop and the loop entry dropped, has no incoming register
either, but takes a free one: each edge recreates its constant there as
cheaply as it would for a store into a slot, which the join would then have
to reload. An argument also takes a free register when no edge brings it in
one but it is read before the loop around it is left and an allocated edge
has its value outside memory (`_stored_on_some_edge()`): the start index of
a vector loop's remainder loop, zero on the edge that skips the vector loop
and the spilled trip count on the other. In memory, the zero is stored into
the slot and the remainder loop reloads it at once; in a register, the edges
recreate or reload it there. Where every edge has its value in memory
already, the read folds or reloads it as cheaply, and a register would only
add a reload per edge. When no register is free, the argument takes that of
a value living through the join whose next read comes later, as at a loop
entry (`_displaced_live_in()`), and that value goes to memory. A target
can have an argument that takes any free register, in these cases or
because the registers it arrives in are taken, leave those that the join's
arguments still to come arrive in (`_awaited_units()`,
`spare_join_arrivals`). Taking the first free one by register order moved
the argument arriving there to another register, whose owner moved on in
turn: at the resumption labels of xz's `lzma_decode` chains of up to six
arguments, a copy on each hot edge for every one. AArch64 opts in. On x86 the
copies fall statically as well, but zstd's sequence decoder runs more of
them: the arguments placed later take registers their own uses do not
want. `join-takes-arrivals` takes the first free register again. Live-ins
inherit the complete incoming location bundle with the greatest combined
edge frequency. Before committing these choices, joins reject rarely used
values that would create likely spill/reload work, as described below.

A join argument also votes for a loop header's already allocated register
when an outgoing backedge passes it to that header argument
(`_allocated_header_preferences()`). The edge's frequency supplies the vote.
The edge may originate in a later split block: a direct SSA edge use still
identifies which header variable the join feeds. This complements the
unallocated-backedge preferences below. A location clobbered during the
argument's lifetime is ignored, as is a register the join is expected to
give to another argument (`_join_register_conflicts()`): independently
moving several arguments into those homes can create a register
permutation. Which register another argument is expected in
(`_join_claims()`): one that feeds an allocated header itself claims that
header's register and no other, since the header's vote carries all that
flows through the join and decides the join for it as well; any other
argument claims the registers it arrives in on most of the allocated
edges, by frequency. An edge that brings an argument somewhere else pays
its own transfer whatever the hint does. It used to withhold the register
from every other argument (`join-hint-any-edge` still does), and a join
of hundreds of edges, the latch of an interpreter's dispatch loop, always
has such an edge: its handler tails then chose registers for the values
they pass to the dispatch without knowing where the dispatch holds them.
Candidates remain free
registers already present on incoming edges; the vote cannot evict a live-in, restore a
memory-only argument, or bypass the rare-use admission check. Live-through
values still take one predecessor's complete placement rather than separate
per-value votes, preserving the join-admission rules.

Before an ordinary join has an entry assignment or a seeded home, its known
loop-header destination also guides the definitions feeding it. This lets a
dying tied/commutable chain keep the carried register before the branch is
allocated. Waiting until the join chooses a location can leave that register
holding the other candidate, requiring an edge copy when the old value wins.
The early vote is capped by both the incoming edge's frequency and the
downstream backedge's frequency, and is ignored if the join value cannot
survive in that register. A loop header does not lend its own carried home
to its preheader definition. Existing availability, last-use, commutation
and join-admission rules still decide which preferences can be satisfied;
an old value that remains live cannot be overwritten to satisfy the vote.
This does not infer a data-dependent bias for maximum or minimum updates.

At a block with an unallocated predecessor, body preferences take priority
and incoming registers are only a fallback (below, "Choosing loop-entry values"). Results can also
prefer an already allocated phi's register. Edges not allocated yet, the back
edges of a loop header, cannot vote; instead the value each will carry lends
the argument its lookahead
(`_carried_preferences()`): the clobbers it has to survive and its hints. So
a counter that the loop updates first thing still avoids the registers a call
later in the loop clobbers, because its updated value lives across that call,
and argument and updated value can share one register with no copy on the
back edge. The register the carried value is defined in votes as well, as often
as the back edge runs (`_defined_registers()`): a call's fixed result
register, or the ones that feed a block argument the edge passes on. This
excludes already allocated definitions and incoming edges: a self-carried
argument must not disguise its preheader assignment as a body preference.
Ackermann's inner loop carries the recursive call's result as its next `y`;
the entry edge alone voted for RSI, where the parameter arrives, and the
back edge copied RAX into RSI on every call. Preferences cannot arbitrarily
evict another useful live value just to save a copy. Next-use queries advance
past earlier uses within a block.

Pointer-update coalescing also depends on selection and scheduling. The x86
address prepass preserves pointer sums guaranteed to have register-value uses,
so a load in another block does not reintroduce the original pointer as a
live input. The scheduler follows intervening join arguments when ordering
reads of the original pointer before its update. Once that input dies, the
allocator's existing vacated-register choice can assign the LEA result to
the same register; no interference or eviction exception is needed.

Generic constant reassociation and x86 address matching retain a scalar
constant add that directly feeds the block argument it increments when a comparison feeding the same block's branch already
tests it and another constant add reads its result. An exit expression `next + c` must
not become `old + (step + c)`: that would keep the old value live on the
exit while the backedge already needs the next one, prohibiting reuse.
The shared syntactic query is in `isel/generic_analysis/loop_values.py`.
It follows direct edge operands, requires no CFG search, and does not
change allocation or spill policy. Complete cancellation still simplifies,
and a value feeding a different argument is not treated as an update of
its input. Genuine exit reads of the old value retain their overlap.

Once a block's entry registers are known, a reverse walk propagates result
preferences through operands that die at a tied instruction. This updates
copy preferences with header assignments made after immutable lookahead was
built. The earlier definition can choose the header register before the tied
instruction would otherwise need a copy. A live operand does not propagate
the preference, since it and the result must coexist. Ordinary availability
and clobber checks still apply, as does the existing eviction policy.
Already allocated ranges retain their registers, so a back-edge permutation
can remain. Libfirm's `becopyheur4.c` copy optimization also groups values
connected by weighted copy preferences, checks interference before merging
groups, and recolors those groups. Such recoloring is outside this local
preference update.

Ordinary if-hammock joins acquire a shared soft register home before their
entry is allocated. The first allocated incoming edge seeds each argument's
home from its exit locations. An empty split bypass can seed it directly
from the conditional head, so reversing the branch does not hide the old
value's register until after the updating arm. Later definitions vote for
that home, including non-tied forms such as LEA; dying inputs are released
before result allocation, so their registers are available. Existing
backwards propagation carries the vote through dying tied operands, and
allocator copies retain their original value identity. No new interference
or eviction exception is introduced: a live input still prevents reuse.

The backwards propagation also reaches the dying operands a tied operand
commutes with (`_inherit_tied_preferences()`), because the tied operation is
commuted to overwrite whichever of them holds the wanted register. An FMA
tied to a loop-invariant factor then accumulates in the register of the
header argument it feeds (SciMark2's `SOR_execute`), and an `x ^= t` keeps
`x` in its header register rather than `t` (salsa20), where the back edge
used to copy. Every dying candidate gets the preference; one that finds the
register still occupied takes another, as a preference never displaces a
live value.

When a tied input has a later instruction reader inside the loop and
its result feeds the same header argument, their preferred register can
already be right. A read only on exit can wait for edge reconciliation
instead of taking a register each round. If no other
operand reads the input and a free register can preserve it, copy the
old value there for later readers. Pin the result in the original
register immediately. Operand resolution must leave that tie alone:
the instruction still reads the original register before writing it.
Keep the usual copy into a new result register when preservation fails,
or for instructions with clobber masks or fixed register inputs.

A value whose only remaining job in the loop is to fill a slot is not live
in that sense (`_only_stored_ahead()`): no instruction of the loop reads it
any more, and the back edge, possibly through a jump-only split block,
passes it to a header argument demoted to memory, into the slot the two
share (`_coalesce_spill_slots()`). That store is due either way. At the
edge, the value held its register to the end of the round, and a later
result that wants the register as its header home took another and was
copied there on the back edge. A result claiming its home therefore spills
such an occupant where it stands, with the slot's store placed as any
deferred spill. Edges that leave the loop may still read the value; they
reload it, as rarely as they run. A value that no back edge stores, one
that only the exit reads, does not count: spilling it would add a store to
every round. n-body after ThinLTO computes new velocities, which live in
their slots across rounds, before the positions they move; the positions'
results took other registers while the velocities waited for the edge's
stores, and the back edge copied them into their homes on every round
(test/x86/regalloc_loops/carried_homes.mi, `@pull_bodies`).

The recognition is deliberately bounded to eight incoming edges and 32
blocks between the immediate dominator and join. Every path must reach the
join without another exit or an edge back to the head. An arm may contain
whole loops: the region is what the head dominates on the way to the join,
and an edge back in block order must be a loop's back edge to a header
inside it. SQLite's `patternCompare` reads a character, and a multibyte
one's continuation bytes in a loop of their own; without that loop's arm
the join of the character had no home, the load took the first free
register, and both ASCII arms copied into the one the join chose. Nested
ifs and split edges qualify; joins that are loop headers and regions with
side exits retain the existing policy. The home is a preference, not a
reservation: final entry allocation reconciles actual residency and
pressure can still require edge transfers. Removing those transfers can
expose empty split blocks to layout's forwarding pass, which then keeps
conditional arms inline under its existing join policy.

The join chooses its argument's register by incoming frequency, and the
home breaks a tie (`_argument_register()`). Static probabilities tie
often: `patternCompare`'s two ASCII arms, which agree on the home, weigh
exactly as much as the multibyte arm, which cannot use it because its
character is still live where the result is defined. Which arm of a true
tie runs more often is unknown, so the tie-break itself wins and loses
alike; gobmk's `count_common_libs` now copies on the busier arm of a swap.

The home is whatever the first allocated arm left the value in, even when
that arm is cold, and an arm allocated later follows it at the cost of a
copy when the join then picks another register by frequency anyway: zstd's
`ZSTD_compressBlock_fast` computes a match end into the home and copies it
back. Choosing the home by the incoming frequency of the allocated arms
instead, with or without letting a hotter arm ignore it, fixed that and
put copies on the hot edges of `ZSTD_decompressSequences`, at a greater
cost (doc/benchmark_log.md, 2026-10-28, "Coalescing join homes").

Instruction results use the same cross-phi clobber preferences as block
arguments. A load feeding a phi whose later uses cross a call should start in
a surviving register, rather than follow the final call-argument register
hint and copy on the edge. `affinity_clobbers` follows these successor
lifetimes; `may_clobber` stops at a phi and still supplies actual preservation
checks for the current SSA value. The preference uses the existing bounded
eviction policy, so it can borrow an incoming callee-save register when that
value's next use is farther away. If no suitable victim exists it falls back
to an available register and the ordinary edge reconciliation. Cheap
rematerializable values retain their existing treatment. Extending the use
of a surviving register earlier can increase pressure on other values; this
is a coalescing preference, not a guarantee of fewer spills throughout the
function.

Inside a loop, cross-PHI clobbers do not justify evicting a resident value
when no surviving register is free and a free register is safe for the
result's own SSA lifetime (`_fallback_clobbers()`). Choosing a different
surviving register would still copy into the PHI's home. Actual clobbers of
the result still constrain the choice; definitions outside loops retain
their existing survival preference.

A clobber after the loop does not disqualify the preferred register of a
value defined inside it (`_loop_local_clobbers()`), neither for a result
nor for the operand a tied result takes over. The loop entry already
counts survival that way (`_loop_entry_clobbers()`, below), so the
argument may sit in a register a call after the loop clobbers; had its
definition refused that register, the two would have copied back and forth
on every iteration to save one preservation at the exit. Misc/pi counts
with `sbb` in a loop and hands the count to `printf` in RSI once
afterwards: the count stays in one register and is stored once before the
call.

The same holds for the register a dying header argument gives up, when
the result flows back into that argument through the loop's block
arguments (`_carried_back()`): the result is the argument's next round.
`patternCompare` advances its string pointer with an LEA; the pointer is
passed to a recursive call after the loop and read again after it, so the
LEA's result avoided the caller-saved register the argument held and the
back edge copied it on every round. Now the pointer stays in one register
and is copied into a callee-saved one before each call.
Where several dying operands give up their registers, that argument's
comes first: a sum adding a loaded word took the word's register, the
first operand's, and the back edge copied it on every round.

The fallback register, when the preferred one is taken, is not another
argument's of the block the value feeds (`_free_beside_arguments()`). An
edge copies its arguments' registers in parallel, and a value defined in
one of them has to leave it before that argument is written; when that
argument's value is still live in the register this one wanted, the copies
form a cycle, and a swap of three moves replaces two. Shootout/lists walks
a list carrying the previous and the current node and loads the next node
where the previous one was. This is a preference among free registers; it
evicts nothing.

When a loop result wants an occupied header register, `_move_carried_value()`
checks whether the occupant flows into another argument on the same backedge.
If that other home is free, a preservation copy can move the old value there
before the result is defined. The result then takes its header home directly,
removing the later result copy. This handles a list's current-to-previous
rotation without requiring the new node to pass through a temporary register.
Only a backedge running at least half as often as the definition qualifies;
no occupied register is evicted, and an actual clobber of the old value's new
home rejects it. The preservation helper excludes every input and output
register of the current instruction, including inputs whose allocation state
has already been freed, so an early copy cannot destroy a dying operand.

After allocating a header's instructions, `_coalesce_header_registers()`
can place a header-local argument and its next-round definition in one spare
register. The argument must die before the new definition; both have only
untied local register reads, and the new definition must still be resident
without preservation copies or spills. All backedges must pass that same
definition, and together outweigh entries. The register is unused by every
other entry value and instruction in the header, including fixed operands
and clobbers. Existing assignments never move. Reconciliation adds a copy
on entry and removes the repeated backedge copy. Tied, fixed, overlapping,
spilled and externally used argument lifetimes retain their homes.

At an ordinary block, a live-in keeps the register it has at the end of the
allocated predecessor with the highest incoming-edge frequency, and the other
predecessors are made to match. Edge frequency includes branch probability, so
a busy predecessor does not win merely because its other successor is hot.
A single-predecessor block preserves its predecessor's locations, translating
edge inputs to the identities of its block arguments. Future clobbers or
infrequent uses do not cause early eviction on a single-predecessor edge.
Actual instruction constraints and pressure decide when a value must move
or spill there.

A simple inner loop (one instruction block plus any split jump backedges)
may admit a hot memory-only live-in by evicting a resident value needed only
after the loop. `_place_loop_live_in()` respects pending argument locations
and loop register claims, and the normal deferred-store policy preserves the
victim outside the loop. Complex control flow retains conservative
residency: a local next-use ordering cannot price every path, and the newly
admitted value may immediately spill again.

A loop entry with many successors is a dispatch: next use ranks a live-in by
the successor that reads it soonest, however few do, so an interpreter would
restore before every round a value that one handler in a hundred needs.
`_rarely_read_after_dispatch()` leaves out of the registers such a block fills
a value with a stack copy that less than a quarter of the dispatch's rounds
read before the dispatch runs again, and every value with a recipe: made
again where it is read, it costs an instruction in the rounds that read
it, where holding it costs the register every round and the recipe again
behind every handler that lost it. A value the block itself reads, or an
argument without a home in memory, is not touched, and the handlers that
do read a value left out reload it themselves
(`test/x86/regalloc_loops/dispatch_rare.mi`). The experiment
`dispatch-keeps-rare-reads` fills by next use alone
(`test/x86/regalloc_loops/dispatch_keeps_rare_reads.mi`).

The share of the rounds that read a value is `_dispatch_reads()`: each
successor's frequency times how often a round through it reads the value,
the frequencies of the reading blocks relative to the successor's and at
most one. A read on a path that hardly runs, as the comparison of a
promoted indirect call under a profile, weighs what that path does.
`_lost_before_use()` takes the same share for how often the next reads of
an argument of a dispatch run, where the lookahead only knows the weight
of the nearest reader, one successor of many: an argument every round
reads keeps its register, and the calls that clobber it save it around
themselves. The off-switches `dispatch-counts-any-read`,
`dispatch-keeps-recipes` and `dispatch-nearest-reader` restore the three
earlier decisions (doc/regalloc_ideas.md, "Dispatches under a profile";
`test/x86/regalloc_loops/dispatch_profile*.mi`).

At joins inside loops, `_lost_before_use()` first checks whether the chosen
register is clobbered in this block before the value's first instruction
read. Such a register cannot carry the incoming value to a use: restoring it
at the join only feeds a spill. Keep the value in memory regardless of the
estimated frequency of later reads. The existing local clobber summary
provides this proof; a union of possible successor clobbers would not.
This matters when a wider register bank makes more loop PHIs fit even though
a call still clobbers every register of their class.

Otherwise reject a candidate only if its next instruction reads run less
than a quarter as often as the join and either its chosen register may be
clobbered before that read, or (for a PHI) more incoming frequency carries
the value only in memory than in registers. A register copy on one path is
not enough to justify reloads on every other path for a rare use. The
clobber summary stops at PHI transfers; the memory-availability check
handles joins feeding a later demoted PHI even when their own lifetime has
no clobber. The frequency threshold still protects values with a hot read
before a merely possible clobber.

In a loop with a call, a live-through value that the header of the join's
loop already keeps in the chosen register, that has a stack copy on some
edge into the join, and that nothing between the join and the back edges
takes the register from, is never rejected (`_header_keeps()`). The header
wants it there on every round, so turning it out at the join spares no
restore: it moves the restore from the edges that bring the value in
memory to the back edges, which run whenever the join does. Stanford
Queens' `Try` keeps two invariants in registers its recursive call
clobbers, for that call alone, and restored both on every round rather
than after the call, which few rounds make. Where every edge brings the
value in the header's register, beside its filled slot, turning it out
adds the back edges' restore and saves nothing: libjpeg-turbo's
`consume_data` under PGO restored two invariants of the AC refinement
decoder on each round of its zero-history scan, for the rare round that
finds a coefficient. Paths that leave the loop take the value along as it
is; a walk beyond 32 blocks gives up. A rematerializable value stays
rejected, since it is recreated where needed at no restore's cost; so
does one no edge has a stack copy of, which turning out would store.
Without these two limits the rule kept constants and values without a
stack copy in registers through joins of loops without calls, and
Stanford's `Bubble` spilled its running minimum for them. In a loop without a call, a value arrives in memory because the
loop had no room for it, not because a rare path clobbered its register;
keeping the register at the join took it from another value, and the
kernel of Polybench's `trmm` stored and reloaded an index on its hot path.

Apply the same check to original PHIs at loop headers. Otherwise the header
can demand a register every iteration which the body immediately gives up.
Conversely, demoting only at the header is insufficient: ordinary joins can
promote the same bits under new PHI identities and reload them before the
backedge. Carried invariants retain their shared-slot handling. The register
pressure analysis and single-predecessor inheritance are unchanged.

Block arguments cannot evict inherited live-ins merely to obtain a preferred
register. If existing incoming registers conflict, a free compatible register
can hold the necessary copy; otherwise the argument is demoted to memory.
Fixed-register arguments still enforce ABI constraints. These decisions keep
ordinary entry selection limited to values already resident on incoming edges.

The lookahead weighs a value's next use by the hottest of the first uses on
the paths ahead, not by the nearest: losing the register costs a restore
before each of them. A loop invariant read right away by a rare case and on
every round by the loop's header is hot; weighed by the nearest use,
SQLite's interpreter gave up `db`'s callee-saved register to a value the
dispatch needs for one call and reloaded `db` on every back edge.

Victims that face an inevitable clobber are preferred. Within a loop, values
defined outside it and never read in it yield before values the loop uses.
Other choices are ranked by a cost in two parts: the store in full, since it
is paid once whatever comes next, and the restores divided by the number of
instructions to the next use, as LLVM divides a live range's spill weight by
its size. A nearer use wants the register back sooner and makes another
eviction follow; a store, by contrast, is paid at the eviction, on every
round when that is in a loop, however far off the next use is. An existing
valid stack copy removes the store cost. The distance counts instructions
only, not the penalty the lookahead adds for each loop exit on the way:
divided by that, every value read next in a hot loop behind an exit looks
free to restore, and the choice among them in a cold block in front of the
loop becomes arbitrary.

Ranking by the whole cost, with the distance only breaking ties, is what the
allocator did before. It makes a value that
has been reloaded once, and so has a stack copy, the cheapest victim of
every later eviction, however soon it is needed: it is turned out, reloaded
at its next read and turned out again. Dividing all of the cost by the
distance instead spreads the store thin and turns out values whose store
runs every round. doc/regalloc_ideas.md has the evidence and the variants
that were measured.

A value that only waits for the return, the caller's value in a
callee-saved register, pays its store at the entry's frequency even where
the evicting block is colder: every path to a return needs its slot, so the
save lands on the hot paths into the function. Its restores are spread like
any other value's; counted in full they would put it on another scale than
the values it competes with.

Rematerializable constants need only recreation, and their recreation is
divided by the distance like a restore, its loop weight included.
They are instructions with one register result and no operand but the
ARBITRARY state, whose other results are states nobody reads: immediates,
constant addresses, and loads from the constant pool.
With `keep_long_recreations`, charge two units at the block weight
in addition to that distance term for a long recipe defined here and
read again before the block ends. Eviction commits to that recreation
even if the read is far away. Otherwise a sequence of widely spaced
reads can rebuild the same address every time rather than save one
preserved register. The price is finite and the recipe can still lose
its register. An intervening clobber still makes eviction free in
`_evict_register`, before this cost is considered.

The initial target-neutral weights are one for rematerialization and two each
for a store and reload, multiplied by block-frequency estimates. Callee-save
entry values participate as ordinary live values, so preserving a new physical
register is not implicitly free. Copy savings enter through register votes;
this is not a complete instruction-cost optimizer.

Rematerializable invariants also have a register obligation at loop headers:
losing their original register can require recreation on each backedge even
when the next instruction use is conditional. Only a loop that reads the
constant where it can save the recreation creates that obligation.
By default any ordinary read counts. With `release_sparse_recipes`,
when peak demand exceeds the bank's capacity, a recipe with eligible
reads on average fewer than once every four rounds gives up that
obligation. Summing read weights lets several rare switch arms
together justify a register. When the bank has room, keep even a
sparsely read ordinary operand. Carried block arguments have no recipe
and still count any ordinary read. Fixed and tied reads alone of long
recipes must meet the frequency threshold even when there is room.
For long recipes even a copy can save instructions (see [Keeping
expensive recipes across calls](#keeping-expensive-recipes-across-calls)).
For single-instruction recipes the following rule applies.
A read in a fixed register, a tied read the instruction overwrites, and an
edge operand feeding a block argument need a copy anyway. Recreating the
constant there costs no more instructions. In bytes it can: x86's 64-bit
immediates take a ten-byte `movabs` where a copy takes three, so a tied
read of one counts as a read in place (the target's `copy_cheaper`) where
the loop has a register for it: where its peak demand, less the values
that live through the outermost loop around it unread, fits the bank
(`_has_room()`). Those give up their registers for a store before that loop
and a reload after, at most: the callee-saved registers, pushed and popped
once per call, and constants of later code, such as the primes XXH64 uses
only for its last bytes. A value an outer loop reads does not count as
passing, since spilling it costs a reload per outer iteration. A byte
saving is not worth a spill: it trades no instruction for an instruction,
often in an outer loop, as in SIBsim4's `link_msps`. XXH64's loop multiplies four words by PRIME64_2, each
`imul` overwriting it; the loop copies it from a register four times a round
instead of rebuilding it, while `best_row`'s inner loop, which needs every
register, rebuilds it (test/x86/regalloc/xxh64_rounds_asm.mi). Loop-entry
pressure budgets limit how many constants can remain in registers alongside
the other live-through values. The loop tree's block intervals
test whether a definition or read is inside a loop. Each loop combines its
direct blocks and children's clobber and pressure summaries, and checks the
header's incoming edges once the non-header entry test passes.
Their estimated recreation cost
includes the header frequency. When it exceeds four times their definition
frequency (the initial store/reload cost scale), they prefer registers that
survive clobbers. At their definition, victim selection considers the loop
they will enter, so successive constants do not evict each other while other
registers hold values the loop never reads. This is a heuristic; preserving
constants can add saves and restores outside the loop, and pressure can still
force recreation.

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

A definition whose value leaves its block on a back edge towards a loop
header, directly or through a join in front of it, votes only by its uses in
its own block besides the header's register for it (`_desire()`), not by the
uses past the edge. The flow lookahead follows the value through the edge
into the header argument's uses, which the header weighed when it chose that
register; counted again, they outvote the header's register in a block that
runs a small share of the rounds. CPython's handler that sends into a
generator computed the new frame and the next instruction pointer into each
other's header registers that way, from the register hints of calls that
read the frame in other handlers, and exchanged them in front of the
dispatch on every round.

A definition that feeds a block argument keeps out of the registers of the
block's other arguments also where that block is a join in front of a loop
header, by the registers the header holds their values in
(`_argument_units()`, `_join_argument_units()`), and also when it would
reuse the register an operand of it just vacated. Without them a result
takes a dying operand's register first, and that register can be the home of
the value the same edge passes next to it, which is then defined elsewhere
and moved back. netbench-url's skip loop loads the skip distance into the
register where the position it read died, adds the start into it, since the
start stays live for the exit and keeps its own register, and so the next
position, the header's value of that register, went to a third register: two
moves on every round instead of one.

A loop join keeps a rematerializable value in the register the loop header
holds it in, as `_header_keeps()` does for a value that would be restored,
when nothing between the join and the back edges takes that register. The
join turns out a register whose next reads run rarely and which may be
clobbered before them; for a recipe that recreates it where it is read, but
where the header holds it, the back edge is such a place, and recreates it
on every round. Puzzle's `Trial` under PGO kept three symbol addresses for
its outer loop in the header of the inner loop, which never reads them, and
the inner loop's join turned them out for the outer loop's rare reads past a
call. A recipe is kept only where every edge into the join still brings it
in that register: where one has lost it, to a call in the loop, keeping it
would recreate it on that edge on every round instead of once where it is
read. sqlite3's `reparentChildPages` recreated a returned zero after each
call in its loop.

## Tied operands and commutation

A two-address instruction's result takes its tied operand's register. Where
that operand dies, the result simply overwrites it; otherwise the allocator
copies the operand to a fresh register first. Before copying, it asks the
target's `can_commute()` whether the tied operand can trade places with
another, and does so when the other one holds the register the result
wants, or when the other one dies here and its register would suit the
result as it is. The target may offer several such trades for one
operation; the allocator takes the first that helps, trying one that brings
in the wanted register before the others (`_commutations()`). So the live
coefficient of a Horner step stays where it is and the dying partial sum is
overwritten. A multiply-add whose second factor dies as well could overwrite
that without a copy, but the sum would leave the register the loop carries
it in and need a copy on the back edge
(test/x86/regalloc/fma_carried_sum_asm.mi). Two operands holding the same
value never trade places: nothing would change but the last-use bookkeeping.

A tied operand that lives on also trades places with a rematerializable
operand that holds no register at the operation: the constant is rebuilt in
the result's register, where it dies, and the other value is read where it
is. Without the trade the allocator copied the value to the result's
register and rebuilt the constant beside it, one instruction more: zstd's
doubleFast hashes multiply a position that lives on by a 64-bit prime the
loop has no register for, `mov %rcx,%rdx; movabs $K,%r9; imul %r9,%rdx`
where `movabs $K,%rdx; imul %rcx,%rdx` does
(test/x86/regalloc/commute_rematerialized.mi). Last uses mark operands, so
the constant's marker moves with it, and the value read in place is pinned
while the result's register is chosen.

The same trade serves an operand that dies here but is only in its stack
slot, when the tied operand lives on: the value has to be reloaded anyway,
and reloaded into the result's register, it needs no copy either. n-body's
step after ThinLTO moves each position by `p + v * dt`, with `dt` folded as
the memory operand of an FMA and the position spilled across the round:
the `132` form tied to the velocity, which the back edge still passes on,
copied it on every round, where the `231` form tied to the position's
reload does not (test/x86/regalloc_loops/carried_homes.mi, `@move_bodies`).

The register a tied result wants is claimed as an untied result's is
(`_claim_desired()`): an old carried value in it moves to its own header
register, and occupants with a valid slot, or that a clobber evicts before
their next use anyway, are displaced, before the operand is copied or
reloaded there. Before, only untied results claimed it, and a tied reload
took whatever register was free, to be copied into the header register on
the back edge.

A value whose last use in its block is a tied operand hands its register
on, and the result perhaps on again: the chain keeps one register only if
none of its values must leave it. A definition, and a tied result choosing
whether to copy, therefore also avoid what the results along that chain
avoid (`_tied_chain_avoid_units()`, up to four ties). bigfib's limb
quotient comes out of MULX, is shifted and has the next two digits added;
the last sum lives past the next MULX, which reads RDX. RDX, vacated by the
MULX's own factor, looked free to the quotient, the chain followed it there,
and the sum had to leave it again for the next MULX and come back: two
copies a limb where llc makes one. Folding the same avoid sets into the
value-flow summaries instead made their fixpoint slow beyond use (a
compile of FreeBench fourinarow went from 10 seconds to minutes), so the
chain is followed where a register is chosen.

x86 lists the legal trades in `x86/instruction_lists.py`: integer `add`,
`and`, `or`, `xor`, `test` and `imul` of every width, scalar `addss`/`sd`
and `mulss`/`sd` (whose upper lanes only scalar values use, so nothing reads
what the swap changes there), comparisons as long as every flags user has a
condition for swapped operands, conditional moves with their condition
negated, and fused multiply-adds. Those of the `213` form first offer to swap
their two multiplicands, which keeps the opcode, so the tie can go to a dying
partial sum while the other factor, the `x*x` of a Horner chain, lives on;
then, like the `231` form, to switch between `213` and `231`, which moves the
tie from a multiplicand to the addend.

A tied result takes its dying operand's register even where a later use
prefers another, unless that use runs at least as often as the operation:
the copy that lands the result there runs every time the operation does.
Misc/pi's loop counts with `sbb`, and `printf` reads the total once, in
RSI, after the loop; copying the count into RSI and back on every round
served that single read. The same holds for a clobber: the operand's
register is given up only for a clobber inside the loop being allocated
(`_loop_local_clobbers()`, above), not for the call after it. Nor is it
given up for a call that clobbers every register of the class, as a SysV
call does all XMM registers: the result is spilled whichever register it
takes, and the copy moved it from one clobbered register to another
(`_survivor_exists()`).

A value an operation reads through its tied operand and another one, the
multiplicand of `x * x + c` or both inputs of `paddd %xmm0, %xmm0`, dies at
the tied operand: of the operands reading a value for the last time,
`_compute_last_uses()` marks a tied one, not the rightmost, unless its
result is early clobber. The operation reads all its operands before it
writes, so the result overwrites the value in place, as LLVM's
two-address pass does when the tied operand is a kill. The other class
operands read the register the result has just taken over
(`_resolve_operands()`); a fixed operand does if that is its register, and
otherwise gets a copy in its own.
Before, they kept the value alive past the operation and the tied operand
took a copy: TSVC s232's recurrence `x = x * x + b[i]` copied twice per
element, into the result and back to the carried register
(test/x86/regalloc/tied_repeated_operand.mi).

The last-use walk also records each value's last instruction read in
the block, including values live out. Allocation retires that entry
before folding the instruction. A reload fold can then query later
reads in the scheduled suffix by the original value.

A fixed early-clobber result reserves its register before the allocator
places inputs. If the register already holds a value, the allocator moves
or spills it and resolves the inputs from their new locations. A class
early-clobber result instead takes its register after the inputs are placed,
while even dying inputs still occupy theirs, and not in a register a
fixed result or a clobber of the operation writes: inline assembly around
`cpuid` writes `={dx}` beside an `=&r`, which, placed in RDX first, was
moved out of it by a copy in front of the asm (test/x86/regalloc/
early_clobber.ll). The other results come after the fixed ones, which
they neither claim nor share a clobbered register with. The lookahead
(`regalloc/flow.py`) records a fixed early-clobber result as a clobber
before the operation's reads, as it does a fixed input, so a value the
operation reads is not placed in that register in the first place: a
guarded divide's divisor, loaded just before, avoids RDX instead of being
copied out of it.

### Operands and results of inline assembly

A call writes its clobbers after it has read its operands, and returns its
results in them. Inline assembly, the other operation with `MI_CLOBBERS`,
may write a clobbered register at any point of its text, so neither an
input nor a result may sit in one, as llc keeps them out: `asm("..." :
"+r"(x) :: "rax")` with x arriving in RAX overwrote x before the text read
it. Only an operand or result whose constraint fixes it to a clobbered
register stays there (`"{rax},~{rax}"`), as llc accepts, and a class operand
may share the register of a fixed result, which is written after the
operands are read. The clobbers are the explicit mask, not the fixed
results that `clobbered_register_units()` adds to it.

`_allocate_operation()` therefore holds the explicit clobbers, but for the
registers of fixed operands and results, for the whole operation
(`_hold()`): a free register in them counts as assigned, one an operand
gives up meanwhile stays so, and eviction and `_claim_desired()` pass over
the occupied ones. Nothing the operation places lands there, neither a
reload, a copy, a tie's register nor a result, and a memory operand's
address registers are reloads like any other. A class operand found in a
clobbered register is copied out of it, as one found in an early fixed
tie's register is; the value itself, if it lives on, is stored or preserved
around the operation like any value crossing a clobber. A tied operand also
avoids the registers of the operation's fixed results, which would displace
its result: `"=r,={ax},0"` with the input in RAX gave the tie RAX and then
moved it out for the fixed result. Early-clobber class results hold the
fixed results' registers and the clobbers whether or not they are free,
where they held only the free ones and could claim an occupied fixed
register that the fixed result then took back with a copy in front of the
asm. A fixed operand reading the value whose register a tie handed over
reads the result's register, which the operation writes after its reads.
Asm that clobbers almost every register can leave no register for its
class operands; the allocator then fails as llc does: `NoRegisterError`
names the operation, and for inline assembly the target reports it as
refused input, in llc's words ("inline assembly requires more registers
than available", `InlineAsmRegistersError` in x86/inline_asm.py), which the
driver and the external backend print as an error. For any other operation
it stays an internal error. Calls, and functions
without inline assembly, take none of these paths. The MIR verifier rejects
an operand or result in the explicit clobbers of a non-call
(doc/mir_verify.md), and so does `--check-regalloc`.

## Reading a spilled operand from its slot

On x86 an inline assembly input marked as accepting memory can use a
spill slot at its declared read width. It goes through the same fold as
a call with extra operands. The replacement keeps the opcode, the state
chain and every result. Frame readiness takes the input's old position
so that all ties, address registers and other operands keep their numbers.
The value checker maps that position to a read of the slot. Stack contents
SSA sees a read, even though the opaque assembly may have other effects.
An ordinary indirect address carries no such promise. See doc/x86_isel.md,
"Inline assembly", for the selection and stack restrictions.

Before an operation is allocated, an operand whose value is only in its stack
slot, and which nothing after it in the block reads, is read from the slot by
the operation itself where the target has a memory form for it
(`_fold_reload()`, the target's `fold_reload` hook). A reload would take a
register for this one read, and maybe turn another value out of it. libfirm
folds reloads the same way after spilling, when a reload has one user in its
block (`check_for_memory_operands()`); LLVM's inline spiller folds at the uses
it spills around.

Targets may commute an operation and adapt its users to expose a memory
operand; the returned index mapping still refers to the original operands.
Tied operands do not fold, since the result takes their register, nor do
rematerializable values, which the allocator rebuilds instead. A value read
again later in the block is reloaded as before, so that the reads share the
register; reads in later blocks are not looked at, which makes this a
heuristic. The replacement keeps the operation's results, the values the
allocator already tracks, and its last-use operands carry over. On x86,
`RELOAD_FOLDS` lists the memory forms: scalar and packed arithmetic, integer
arithmetic and comparisons, `cmp` and `test` against an immediate, which
carries over, and multiply-adds, which read the addend in the `213` or `231`
form and a multiplicand in the `132` form, and an ordinary call's target,
`call *slot`, where the policy folds call target loads (doc/x86_isel.md,
"Folding loads"); not a tail jump, which runs after the epilogue has freed
the slot, nor an invoke, a terminator. A call reading its target from the
slot keeps its own state operand and result, and its argument registers,
frame readiness and fixed results, which its opcode does not declare, move
over with their constraints; the call exchange's position for the call moves
to the replacement (`ctx.call_positions`). The fold asserts that it carries
over every operand but the folded one and every result. A memory form reading more bytes
than the slot holds, a 64-bit one from a narrow value's 4-byte slot, is
declined; the x86 slot of a value that such an instruction reads keeps 8
bytes instead. An operand that names the low
part of a wider value reads the start of its slot: `testb $1, 24(%rsp)`
tests bit 0 of a spilled 64-bit value that a `trunc` to i1 left as it was.
Repeated operands may fold together when the value dies at this operation
and the target consumes every occurrence in the replacement. The target declines folding
only one occurrence and still reloading the others.
For example, x86 can read a self-test's two identical inputs with one
memory comparison against zero. A value still live on an outgoing edge keeps
its reload: folding would merely move the reload into a successor and can
disturb residency and spill-slot sharing. This does not change boundary
residency or sink an already allocated reload to its later user. After
allocation and edge reconciliation, `_fold_allocated_reloads()` revisits
local restores whose registers really were evicted before the next read:
the restored SSA value has just one reader. An adjacent untied reader can
then use the existing memory-form hook. Restricting this to adjacent pairs,
after deferred stores are emitted, keeps shared-slot contents unchanged
between the load and the reader. Restores with multiple readers, an edge
use, a tied input, or an intervening instruction keep their registers.
No eviction-distance estimate or new register assignment is needed. Where
another input of the reader has the register of one of its results, that
input dies there: the hook hears so, with the registers live after the
reader from a walk back over the block that takes every register as live at
its end. A LEA adding the restore to such an input becomes an addition from
the slot into that register, `addq 64(%rsp), %rbx`, if no flags live on
past it (x86 `_fold_lea()`); BLAKE2b's message words are read so. Elsewhere
the hook receives no dying inputs and every assigned register counts as
living on, so it cannot turn a non-destructive operation into a destructive
one.

## Reading a constant from memory

A rematerializable value is recreated, never reloaded, so the fold above
does not apply to it: an evicted constant came back as its own load in
front of the reader, `movups .Lconst(%rip), %xmm0` and `paddd %xmm0,
%xmm1`, where the reader can read the constant pool itself. LLVM's spiller
tries that first (`InlineSpiller::reMaterializeFor()` folds the load it
would rematerialize). Two places do it here, both through the target's
`fold_constant` hook, which builds the memory form reading what the
definition reads; x86 accepts loads of a whole constant pool entry, and
memory forms that read exactly the entry's width.

- **After allocation** (`_fold_allocated_constants()`), once dead code is
  gone, a rematerializable value with one untied reader in its block becomes
  that reader's memory operand. Deciding this while allocating went wrong
  where a successor wanted the constant in a register: each arm before a
  join folded its read, and every edge into the join recreated the constant
  instead (almabench's `planetpv`). Afterwards a recreation that also feeds
  an edge or another read has more than one use and stays. The contents of
  the pool never change, so the reader need not follow the definition at
  once, unlike a stack restore. This covers the copies the allocator makes
  in loops with calls, which clobber every XMM register.
- **Before allocation**, `carry_loop_invariants()` fills a loop's room with
  the invariants it reads most. A rematerializable one left out was live
  through the loop anyway and recreated on its back edge in every round; its
  reads in the loop now take their memory forms instead, so it leaves the
  loop, as LLVM's MachineLICM leaves a folded constant in a loop whose
  pressure is too high to hoist it. With `--no-carry-loop-invariants` this
  does not happen either.

Reads the target cannot fold keep the constant, and where it stays in a
register for the loop nothing changes: hoisting still saves the read in
every round where there is room for it. `--check-regalloc` takes the pool
read for the constant through `ValueFlowHooks.constant_read`
(doc/regalloc_check.md).

**Arguments on the stack.** An argument that arrives in memory is in the
same position as a constant in the pool: its incoming slot holds it for as
long as the function runs, since nothing writes there (no tail call passes
stack arguments, and only a memory argument's block has its address
taken). x86 selection loads it in the entry in the order of its memory
state all the same, which makes it an ordinary value: evicted, it is stored
into a slot of the function's own and reloaded from that. With
`cg_test.py --x86-stack-argument-homes` (`X86Policy.stack_argument_homes`,
off for now) the load depends on the frame alone, as a reload does. The
value is then rematerializable: placement moves the load to where the
argument is needed, the allocator recreates it from the incoming slot and
stores it nowhere, and both folds above read it in place, x86's
`fold_constant` also with fewer bits than the load, which reads the low
part. A call through a stack argument follows the same policy as a call
through a spill slot. Where the target disables memory calls, the allocator
loads the pointer from the incoming slot into a register.
LLVM gets the same from loads of immutable fixed stack objects
(`test/x86/calls/stack_argument_homes_asm.mi`, `cg.stack_argument_homes.t`).

## Recomputing instead of copying

A rematerializable value is executed again rather than reloaded, and where
its definition is no dearer than a register move it is executed again
rather than copied, too: every copy the allocator makes, for a tied or
fixed operand, to preserve a displaced value, on an edge or in a parallel
move, goes through `duplicate_value()`. The opcode trait `AS_CHEAP_AS_MOVE`
says which definitions qualify; x86 takes it with `REMATERIALIZABLE` from
LLVM's `isAsCheapAsAMove` and `isReMaterializable` flags. A recomputation
reads no register, so the original need not stay in its register up to the
copy, and nothing ties the two registers together. LLVM's register
coalescer does the same in `reMaterializeTrivialDef()`, in place of joining
a copy of such a definition.

A definition is rematerializable with extra results only if nothing reads
them, and, unless they are states, only if it has the `REMATERIALIZABLE`
trait: the target's `rematerialize` hook must then leave them out, because
they can be live where the clone goes. x86 recreates the flag-clobbering
`xor` zeroing, `MOV32r0`, as `movl $0`, as LLVM's
`X86InstrInfo::reMaterialize()` does when EFLAGS is live there; late
combine makes it an `xor` again where the flags are dead.

## Preserving a displaced value

Before spilling for a fixed-register input, result, or call clobber, the
allocator tries copying the value into a free compatible register. This also
breaks cycles in fixed-input permutations. The target's `copy_register_class`
hook describes where a copy can live, including for fixed incoming arguments;
the default disables this optimization. x86 permits GPR and XMM copies.

With `order_call_inputs` (AArch64), calls and tail jumps visit a fixed
input after the argument already
occupying its destination. This copies a chain from its free end, before
putting a constant or a reload into a register whose contents are still
needed. Independent inputs keep their order. A cycle whose displaced value
dies at this instruction may use a free caller-saved register until the
read. It needs neither a register surviving the call nor an exchange. If
the value already has a valid slot, keep the reload instead.

A copy that must survive the instruction excludes reserved register units, the
instruction's clobbers and results, and all its input locations. Dead operands
and unused results still exclude registers, even if allocation has already
removed them from its live set. A live call argument therefore keeps its
argument register while a separate copy survives the call. Lookahead prefers
destinations that also avoid later clobbers.

A copy costs one block-frequency-weighted instruction and must be cheaper
than the estimated store and restore. This comparison includes the cost of an
imminent clobber, although eviction ranking discounts that same cost when
choosing which value to evict early. Rematerializable values keep their usual
fallback. Prefer a free surviving register. Preservation does not evict an
occupied register: otherwise it can exchange a spill/restore of the threatened
value for a spill/restore of the occupant and add copies into and out of the
borrowed register. A distant next use does not make that extra memory traffic
free. If no compatible register is free, spill the threatened value; ordinary
register allocation can still evict values when an instruction needs room.
The exchange of the next section is the exception at calls.

The first preservation point records both its position and the SSA definition
whose register held the value there. No slot or store is required yet. If
later pressure forces a spill, deferred placement can store that representative
before the copy. A value inherited from another block may already be a copy
or reload; the store must read that definition, not its original register.
Dead-code elimination removes unused preservation chains after stores are
placed. There is no recursive relocation search or cascading eviction.

## Exchanging a caller's value at a call

A value read after several calls, which arrives in a caller-saved register,
finds no free surviving register at the first call where the callee-saved
registers all still hold the caller's values. Those values only wait for the
return. The value is then stored before the first call and reloaded after
each, where llc saves a callee-saved register once and keeps the value
there. Preservation therefore turns out such an entry value
(`_waits_for_return()`) at a call where that pays:
`_exchange_entry_value()` spills the entry value and copies the threatened
value into its register.

**What the exchange is weighed against.** Spilling the value costs its store
and one reload after each call of this block, from this call on, that it is
read after before the next call comes, and only the reloads that the
register saves: a reload that folds into its reader is an operand either
way, and one into a fixed or tied operand or an edge's destination becomes
a copy from the callee-saved register. Each counted reload runs as often as
the first read on each path after the call that needs the value in a
register (target hook `folds_reload`), so a read on a path that seldom
follows the call counts little. Calls of later blocks do not count: not
every path through the call runs them. `_call_reloads()` finds those calls
and reads once per function with a backward pass over the reads before a
call, edge operands included, and records them by block and, within the
block, by value, from the last call to the first: a query reads the records
of one value in its own block, and none of the value's other calls, however
many there are. Every call has its position there (`ctx.call_positions`),
which the exchange asserts: an operation that replaces a call during the
walk, such as a call reading its target from a stack slot
(`_fold_operand_reload()`), takes over the call's position. It also records the dominator tree for the pricing, and the
blocks that a call follows, by one walk back from the blocks with calls, for
the joins below. The experiment that counts later blocks' calls also gets, for
each block, the set of blocks reachable from it: quadratic in time and memory,
so only for it. The exchange costs the copy at this block's weight, and the
entry value's save and restore at the weight of the block the save lands in,
its store only if the value has no valid slot yet.
`_save_block()` takes that block as the nearest common dominator of this
block and the entry value's other spill points, and above the outermost loop
around it, since stores go above their points and shrink-wrapping keeps the
frame setup out of loops. That loop comes from a table over the loop tree
(`outermost_loops()`), filled from the root down once per function, as every
query would otherwise climb the whole nest. A tie goes to the exchange. Of the
registers that pay, the first in the class's order goes, the order in which
free registers are taken: on x86 that leaves RBP and R13, which need a
displacement byte as address bases, for last. The experiment `call-exchange`
counts the reloads after every later call reachable from this one, whatever
reads the value, as the first version of the exchange did.

**Joins.** After an exchange on one path, a join would otherwise restore the
entry value from whichever predecessor brings it in its register, and the
exchange would be undone before the calls after the join. `_entry_state()`
therefore takes an entry value in memory at a join outside
loops with a call in or after it, when the edges bringing it in memory are
at least as frequent as those bringing it in its register
(`_exchanged_on_entry()`). The other edges then store it. Without a later
call, restoring it on the edges that bring it in memory is cheaper and keeps
the save off the paths that have no call.

**What it trades.** An exchange replaces stack stores and reloads with a
copy, a push and a pop: fewer bytes, but more instructions wherever the
value's reloads would not have run as often as the function's frame setup.
The weights come from static branch probabilities, and the reload count
counts every reachable call once, not per path, so the benefit is an
overestimate where the calls lie on alternative paths. The exchange is also
decided at the call, greedily: the callee-saved register it hands out is no
longer free for a later, hotter value, which then spills instead. And a
different register changes encodings, an RBP or R13 base or a REX prefix.
The measurements, with the regression ledger, are in `doc/benchmark_log.md`;
the experiment stays off.

## Original identities and current representatives

Allocation keeps two identities separate. The original pre-allocation value
keys immutable liveness, lookahead, and spill-slot bookkeeping. Its current
representative names the SSA definition holding its bits in the chosen
register. Copies, reloads, and synthetic boundary arguments map back to that
original value. Original IR block arguments remain independent identities;
reconciliation translates each incoming source to its destination argument.

Both local and boundary states retain the original-to-register and
original-to-representative maps. A relocated value can therefore leave a block
in its new register. At a fully allocated join, `_join_model_edge()` groups
incoming edges with identical locations for every tracked live-through value:
each value's register, if any, and its independent valid-stack-copy promise.
The group with the greatest summed edge frequency supplies the model state;
ties favor the hottest individual edge. Dead values and current SSA
representatives do not distinguish groups. Other edges reconcile to that
complete state. Selecting an existing bundle avoids the register permutations
that independent per-value votes can introduce. Loop entries with unknown
backedges retain the hottest allocated edge's memory promises and the separate
loop-entry policy. Admission checks still reject registers lost before use.
This is a deterministic heuristic, not a frequency-optimal join decision.

**Joins without a call or a loop ahead.** The vote counts how often each
bundle arrives, not what the others cost to reconcile to it. At a return
join that most paths reach after saving the caller's values, they win the
vote, and the path that never touched its callee-saved registers has to
store them on its edge, which keeps the frame setup on that path too. The
allocator prices the bundles instead, at a join from which neither a call
nor a loop is reachable
(`_call_free_join_model()`): a register in the bundle costs a restore or a
copy on each edge that brings the value elsewhere; memory costs a store on
each edge that brings it only in a register, and a restore at the weight
of the value's next use, at most the join's, since the restore runs before
that use, which may be on fewer paths or fold into its reader. The
cheapest bundle replaces the vote's when it costs less. A loop ahead takes
the registers the bundle leaves it at a cost the price does not see, so
such joins keep the vote. So do bundles that would keep in a register an
ordinary value the vote keeps only in memory: the restore on the hot edge
pays only if the cold path runs as often as its static weight, which a
loop guard rarely does. The caller's values and rematerializable values
may move either way.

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

There is no fixed-register copy prepass. Ordinary preservation happens at the
instruction requiring it, even when the preserved value remains live in
successor blocks. A rare clobber can therefore use a free surviving register
without moving an earlier fast-path read. A loop entry deliberately chooses
fresh locations around its PHIs and body uses instead of inheriting the
preheader's choices. Reconciliation supplies those locations on entry and
backedges. Subsequent pressure can still evict a selected value.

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
the loop can retain its original register assignment. The loop walk uses
the allocated reads and register sites indexed by value in loop tree order.
An enclosing loop may drop an obligation before an inner loop sees it, so
the walk consults the current boundary state before changing it. At a join,
propagation counts the predecessors that still supply a register and
decrements the count on each transition to memory alone. A predecessor with
neither location permanently blocks the change.

The block that finally reads the value reloads it at its top
(`_restore_at_entry()`) when it has one predecessor whose branch has another
successor that does not want the value in a register. An edge from a branch
into a block of its own has no edge block, so its code goes in front of the
branch, and a restore there runs on every round of a loop the branch exits:
heapsort's sort loop reloaded the array length for the final `printf` on
each of its eight million rounds. The reload at the top of the exit block
takes over the parameter that carried the value in, which goes with the
edge's obligation. Siblings that all want the value keep sharing the one
restore in front of the branch.

A value that keeps its register throughout a loop is left alone: no back
edge has to restore it, and forgetting the register would add a reload after
the loop. With several inner loops in a row, none of which reads the value,
each of them would end in such a reload, although the value is read only in
the next round of the loop around them. Forgetting it could pay only for a
loop entered with the value in memory, by saving the reload on the way in;
no loop that keeps the value in its register throughout was seen to have
such an entry edge, so nothing weighs the two. The slot of a value carried
through an enclosing loop (below) is also filled already when it entered in
memory, so a boundary that displaces it stores nothing.

A value evicted only on paths that together run less often than the loop is
entered keeps its register obligation: the store on the rare path and the
restore on its way back to the header cost less than a store on every entry
and a reload after the loop. The entry weight is the sum over the loop's
entry edges; the eviction weight the sum over the recorded eviction points
inside the loop. A value a boundary displaced without an eviction point is
still forgotten throughout.

An eviction point the walk recorded inside such a loop has no register
left to store from. Its block is entered with the value in memory, so
every edge into it brings the slot filled, whether from a predecessor
that has the value there or across an edge whose need placement serves.
Deferred placement drops such a point and keeps the choices that put the
store where the remaining needs arise (`_entered_filled()`). Without
that, only the definition and the block dominating all needs were left.
In Lua's `luaV_execute` under a profile, that block is the dispatch, so
the frame base was stored on each of its 1.2 billion rounds for the few
handlers that call. Because such a split must save a store, it wins only
when strictly cheaper (test/x86/regalloc_loops/dispatch_entered_filled_asm.mi).

This cleanup does not replay allocation or recover registers that earlier
decisions reserved unnecessarily. It only changes unused boundary obligations.
Loop members and original uses are cached once per allocation and reused for
victim selection, invariant costs, and entry restoration. After mutation the
cleanup scans the actual reads again. With S spilled values, its region scan
can take O(S times the sum of loop sizes), followed by exit propagation; nested
loops contribute their memberships separately. There is no allocation retry
or unbounded search. Demoted arguments acquire their stack slot immediately, so
local restores can use it before deferred edge transfers fill it.

## Choosing loop-entry values

A block with any predecessor not allocated yet is treated as a loop entry.
The backedge will execute repeatedly, but its exit assignments are not known.
Assignments from the allocated predecessors describe the entry work, so they
must not reserve registers ahead of the loop's next-use ordering.
Memory validity is still inherited: a value with a valid stack copy does not
need another store when it loses its register.

The allocator ranks original block arguments and live-through values together
by next-use distance. Neither kind has intrinsic priority. Among equal next-use
distances, values with an available surviving use preference go first: an
arbitrary choice for one value must not take the register another equally
urgent value specifically needs.
Within each equal-distance group, availability is reevaluated after every
assignment. A value whose preferred register was just taken must not displace
another equally urgent value's still-available preference through an arbitrary
fallback choice.
Arguments that do not fit are demoted to memory. Original PHIs also use the
rare-use rejection described above; loop-local use alone does not guarantee
that filling a register at every iteration is worthwhile.

Incoming transfers fill a demoted argument's slot. It is therefore marked as
defined in memory, just like a carried argument whose shared slot is already
filled. If a later boundary drops a reloaded copy, deferred spilling must not
try to store from the removed argument definition.

Demotion also indexes pending back-edge transfers by the destination's
spill-slot leader, fixed before allocation. To price a join, look up just
that slot and keep the loops containing the join. Sum each source's edge
weights in the order edges first acquired a pending transfer, across all
slots. Skipping an arbitrary operand can give a later argument a different
edge order, and floating-point addition depends on that order.

A rematerializable invariant whose loop uses all require a fixed-register,
tied, or phi copy does not reserve a register. Recreating it at those uses costs
no more than the copy, but for tied reads of a value `copy_cheaper` names
in a loop with room for it. Invariants with an in-place use remain eligible, as do
unused values carried through an inner loop to a later use, within the budget.

Before allocation, `_prepare_loop_costs()` records each loop's peak demand
per bank, including nested loops, from the pressure of the loops' blocks that
carrying invariants measured and refreshed for affected blocks.
The loop regions are intervals in one block order. Read positions index that
order, and child summaries supply clobbers, peak demand and the presence
of calls in nested loops. Record calls separately because a clobber mask
alone does not imply a call. Allocation preserves the calls in each loop.
Deeply nested regions share the block and read indexes.
Values whose next-use distance is below the
loop-exit penalty compete for compatible free registers without a pressure cap.
Subtracting incoming values from peak demand estimates the space needed by
internal temporaries. Bank capacity minus that demand gives an entry budget.
Every selected value consumes this budget, but only arguments whose next use
is at or beyond the loop-exit penalty are rejected when it is exhausted. A
live-through value that arrives in a register keeps one if any is free,
whatever the budget says: the peak may be on a path the loop rarely takes,
and turning the value out at the entry stores it on every entry and restores
it on every exit -- siod's `leval` pushed and popped a register on every
call that nothing in its hot path needed. Where pressure does arise,
instruction-level eviction prefers dormant values and the deferred store
goes where it is cheapest, on the rare path itself if that runs less often
than the loop is entered (below, "Keeping unused loop values in memory").

A free register is not always worth taking, though. Where every one left
is clobbered in the loop before the value's next read, by a call the loop
makes, each round through that call has to copy the value into a
surviving register or restore it after, on the way back to the header as
well, whether or not the next round reads it. A value whose slot is
already filled at the entry enters in memory instead: each read loads it
or takes its memory form (`folds_reload`), on the rounds that read it.
A recipe that does not arrive in such a register does not take it
either: it is rebuilt where it is read, rather than after the clobber and
on every edge back to the header that the clobber reaches; one that
arrives in it keeps it, since moving it costs as much at the entry.
spiff's `G_do_miller` entered the loop around `strcmp` with a flag word,
tested once a round, in such a register. It reloaded the flag word every
round, copied it out of the way of the call's arguments, and shuttled a
value it does not read through a callee-saved register and back; llc tests
the flag in its slot. test/x86/regalloc_loops/entry_clobbered_slot_asm.mi
compares a loop's bounds against their slots; queens_search_asm.mi loads a
column on the way to the call that clobbers it, rather than restoring it
after the call; sqrt_errno_asm.mi rebuilds a zero in the loop rather than
after each out-of-line `sqrt` call.

An argument the budget rejects can still exchange places with such a dormant
resident (`_exchange_dormant_live_in()`): both are only needed after the
loop, so the exchange leaves the loop's pressure as it is. It does so when
the argument in memory would cost more than turning the resident out, both
in the weighted store and restore units of eviction ranking. The argument
costs a store on every incoming edge that brings it a new value, and a
restore at its next use. Passing it to itself costs nothing, and neither
does a value arriving in the slot it shares. Through a join of the loop
that is not allocated yet, only the edges that bring something new count:
a running maximum updated on a rare path passes through the others
unchanged. The resident costs its store, unless it has a stack copy, and
its restores after the loop, or just recreation for a constant. For the
caller's values in callee-saved registers that is one store at the entry
and one restore at the return, often a push and a pop. Ptrdist's ks
showed the difference. Its `FindMaxGpAndSwap` kept `rbp`, `r12` and `r13`
holding the caller's values through a loop of 35 million rounds, and
stored the previous list element, which changes on every round,
into a stack slot instead. The cheapest resident goes first. The exchange
is pressure-neutral, so it uses up no budget.
Values beyond either limit enter in memory, or are rematerialized at their uses.

The budget is the loop's, and a value the loop reads is exempt from it.
The header block is on every path, though, and what it needs is known.
An argument the header block does not read is admitted only while the
bank, less what the header block needs at once, has a register left
(`LoopEntryBudget.header`). That need is counted on the block
(`_header_demand()`): the values it defines while they are live and the
arguments it reads, each from the start of the block to its last read
there or to the end if it lives on. A value with a recipe does not
count: it yields its register at no cost. Nor does a value that lives
through the block, read there or not: one that yields is restored for
its read or read in its slot, a load on each round, where an argument
kept out is stored and loaded. A header that clobbers registers has no
count and admits as the loop's budget says, since across a call the
question is which registers survive. An argument past the count goes the way of a value only needed
after the loop, the exchange above or memory: the header would turn it
out before its first read, and every back edge would bring it back for
that. zstd's sequence loop enters with eleven arguments, of which the
header reads six and has no register to spare; how many of the other
five were admitted used to be how many registers happened to be free at
the entry (`entry-admits-unread` restores that; doc/regalloc_ideas.md,
"Loop entry: what the header turns out unread").
Without pressure banks, only the physical register limit applies. Bank-wide demand
is an estimate: register subclasses and fixed constraints can still cause
spills in the body.

Live-through values that arrive in a register are placed before the
arguments and before anything restored from memory, and each keeps the
register it arrives in when that register is free, survives the loop's
clobbers and no other loop value claims it. Admission by next use alone
would restore a loop value into the register of an outer one whenever the
loop value's use is nearer, which it always is: that costs a store and a
restore of the outer value around the loop and the restore itself, and pays
only with enough rounds, which the static estimate of ten assumes. spiff's
`G_do_miller` enters an inner loop 22 million times for about three rounds
each; the reloads it saved cost thirteen instructions per entry. So the
resident values are admitted first, and a loop value that arrives in memory
takes what is left or stays in memory, where the loop reads it in place.
The order is a deliberate priority of coloring stability over admission by
next use for one class of values, those already in a register; arguments
and memory values keep the shared next-use order among themselves, and an
argument may still turn out a resident value needed later than itself.

With `keep_long_recreations`, an expensive recipe that the loop wants
in a register can take the home of a caller value needed only at return
(`_waits_for_return()`). This applies when the recipe faces a clobber
in the loop and the bank has room for its peak demand (`_has_room()`).
Saving the caller value once can avoid moving the recipe out of a
clobbered register and back on every round. Under pressure the new
register can displace a working value, so keep the usual reservations.

A loop value claims a register it wants on most rounds: that of a
fixed-register use at least half as frequent as the header, or one a back
edge delivers its next value in (`_loop_entry_claims()`). A register the
loop clobbers is no claim: the value is placed in it afresh on every
round whatever it enters in, so the entry serves the first round only.

A clobber between the definition of a carried value and the back edge
normally counts against the argument's register. Drop that cost if
every pending input is an invariant recipe used only on edges and the
loop does not require it in a register. It can be recreated on the
edge, after the clobber. This lets an argument consumed by a call
arrive in the call's input register even when the same call overwrites
it. The argument's own live range still counts in full.

The cost is dropped as well for the registers the argument is wanted
in and keeps until those reads, where it is read after its carried value
is defined: then the two overlap, the back edge copies whatever
registers they take, and the carried value's clobbers are no reason for
the argument to avoid one. Other registers keep the cost, so that a
loop of fixed-register arithmetic does not reshuffle its arguments for
nothing. A list walk that loads the next
node and then frees the current one keeps its pointer in the argument
register of `free`, which the call clobbers after its last read, and
the next node in a register that survives: one copy per round instead
of two and one callee-saved register fewer (BitBench's five11).

A carried value also withholds a preference for a register it
cannot keep until the back edge (`_carried_preferences()`): mandel's inner
loop passes its next coordinates to `hypot` in XMM0 and XMM1 every round,
which that call then clobbers, and the arguments followed those hints out
of the registers the resident coordinates arrived in. Such a register is
still wanted afresh on every round, though, by the definition of the
next value: an argument with no preference of its own leaves the
registers other arguments' next values want at their definitions, even
the one it arrives in (`_loop_entry_register()`), since its copy runs once
at the entry and theirs would run every round. mandel's zero, carried for
the loop's comparisons, arrived in XMM1 and kept the next coordinate from
being computed straight into `hypot`'s argument register. A use of the
entering value itself in a clobbered register does not count: it is
served from wherever the value survives the clobber, every round alike,
and G_do_miller paid a move on each of its 22M entries for freeing the
registers its comparison reads.

A resident value whose own register is claimed chooses another, as an
argument would, among the unclaimed registers, but never one another
resident value arrives in -- that would only move the cost to that value
-- and goes to memory when none remains. The registers residents arrive in
are collected before any is placed, and each is released once its owner
is placed: one its owner left, for a claim, memory, a recipe or the
dispatch rule, goes to the next resident that needs one, before the
arguments, as the order above has it. A constant that enters a loop in a
register and is read there only where a copy is needed anyway keeps no
register, and an address bound the loop reads in place takes the one it
leaves instead of being recreated on every round
(`stale_resident_home_asm.mi`). An argument that finds no free
surviving register turns out the
resident value needed furthest away, preferring among the values needed
only after the loop the one holding a register the argument arrives in:
that saves the entry copy, and any such victim costs the same store and
reload.

An argument left with only registers that other loop values still to be
placed arrive in turns out a resident value instead
(`_takes_pending_home()`), as one with no free surviving register does:
the one needed furthest away, and only if that is further than both the
argument and the value arriving in the register. Taking that register
would move the arriving value, and it whatever it takes, a chain of
copies on every entry, while short of registers some value goes out for
the loop anyway. McGill queens' `find` carries the file pointer and the
column, which arrive in registers its recursive call clobbers, and its
preheader leaves the diagonal pointers and the column's index in
callee-saved registers. The first two took those, and the entry shuffled
six registers on every call.

It applies only where that premise holds: in a loop with a call, when
more of the values that live across its clobbers remain than free
registers survive them, but no more than survive them at all. In a loop
without a call, what has no room can go to memory as an argument or as a
value needed after the loop; an early displacement turned out a value
the loop reads, or one an outer loop restores on every entry, and
oggenc's `dradf4` and SMG2000's `hypre_SMG2BuildRAPSym` gained stack
accesses. Where more values live across the call than any registers
survive it, the next-use order decides which of them go to memory, and an
early displacement only hands one of them a register another wanted: Lua's
dispatch loop then reloaded a value on its hot paths. A register the
argument arrives in itself or wants for a use is no such case either: an
accumulator returned in RAX keeps RAX where another value arrives in it.

For arguments and values restored from memory, first prefer compatible
registers surviving the lookahead's clobbers. Among those, next-use or
backedge-definition hints take priority, with frequency-weighted incoming
assignments used only when there is no body preference. If no free compatible
register survives, use the same hint order among the remaining registers.
When those preferences tie, avoid incoming register units belonging to other
loop-used values still awaiting assignment. These are soft reservations,
removed as each value is considered; survival, body hints, and the current
value's own incoming location remain more important. Dormant values needed
only after the loop do not reserve their incoming registers. This prevents
arbitrary free-register choices from starting unnecessary shuffle chains,
but does not preserve every incoming location under register pressure.

Thus a preheader assignment cannot outweigh a body preference, and a call's
argument hint does not put a value surviving that call in a clobbered register
when a surviving register is available. The policy does not require a register
to survive every clobber anywhere in the loop; later instructions preserve or
spill values when necessary. Intersect each value's lookahead clobber mask
with the loop's clobbers before ranking registers or displacing a live-in.
Calls after the loop must not force entry copies into surviving registers:
their preservation is one-time exit work. This filtering also applies when
ordering equally urgent values by available surviving hints. It is a coarse
filter: if a register is clobbered both inside and outside the loop, the mask
cannot distinguish which occurrence affects the value.

For a live-through value only needed after the loop, spare capacity is a
reason to retain an incoming register, not to fill one. If no allocated
predecessor holds the value in a register, leave its stack copy or
rematerialization recipe alone until it is needed. Otherwise unused spare
capacity can create repeated restores or constant materializations and
shuffle other live-through values on every entry to an inner loop.

A selected live-through value can arrive in memory or a different register.
Edge reconciliation restores or copies it to the selected register and passes
the actual definition through a synthetic block argument. This does not change
its logical identity. The same machinery reconciles the backedges after their
assignments become known.

### Room for the values crossing a loop's calls

A loop entry also turns out values living through the loop unread where more
values cross one of its calls than registers survive the loop's calls
(`_make_call_room()`). `_prepare_call_demand()` records once, in one
backward walk over the calling blocks in loops that hold no indirect branch,
which values cross each call and how often it runs, for each pressure bank
in which a register survives the loop's clobbers, in whole or in part (the
low halves of AArch64's V8 to V15, which hold a value in D8 to D15); for each enclosing loop,
those it defines count as a number, the live-ins it reads and its header's
arguments by value, since only the entry knows which of them arrive in
memory, each with the range of calls it crosses in its block. A value is
classified once per loop and counted where it becomes live and where its
definition ends, so the walk costs a call its operands and results and a
block its live-out set. A value with a recipe is no demand. At the entry,
the registers the calls leave, less those of unread live-ins and of the
recipes the loop keeps, are set against each call's demand, the live-ins in
registers added up over their ranges. The k-th unread live-in, a recipe
first, then by `_dormant_eviction_cost()`, goes only if that is below a
store and a reload at each call still short by k or more registers, and
never one read where it runs more often than the header. With
`call_room_recipes` a recipe the loop reads is a candidate as well, priced
at one rebuild in each block of the loop that reads it: the constants of a
loop whose carried values cross a call go before those values, as
AArch64's floating-point constants rebuilt by one `fmov` each. A target
opts in; on x86 the constant's register went to a value that then needed
copies on the back edge about as often as it saved a store and reload.
Calls on cold paths
count at their frequency, so a rarely taken one turns out nobody. It keeps a
nested loop's word in a callee-saved register across the allocation call of
the inner loop, recreating an outer loop's constant instead. With static
weights it can mistake a call that never runs for a frequent one; the
turn-out then starts a different allocation, which a measured profile does
not have. A loop with an indirect branch is left out: its dispatch carries
values crossing different calls together, which a count per call does not
see (doc/regalloc_ideas.md, "Dispatch loops").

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
to the entry rules above. The experiment `join-drops-slot` leaves the rule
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

## Carrying invariants through loops

`regalloc/loop_invariants.py` runs right before allocation and splits chosen
loop invariants at the loop header: the header gets a new argument, the entry
edge feeds it the value, every back edge the argument itself. SSA
construction (`ir/ssa_construction.py`) then gives every read the nearest
definition: inside the loop the argument, after the loop the argument too,
joined with the value by a new argument where a path around the loop meets
it. The value therefore dies on the edge into the loop. To the allocator the
argument is an ordinary loop phi. It places it in whichever register suits,
restores it once on the entry edge if the value arrives in memory, and keeps
it there around the loop. This preprocessing also makes pressure-based
choices about which invariants to carry; it is no longer necessary solely
to give a live-in a different register. The argument participates in the same body-first register selection as other
loop arguments; matching its incoming register is only a fallback preference.

Renaming only the reads inside the loop is not enough: a value also read
after the loop would stay live through it next to its copy, taking a second
register, and the copy would cost a move on every entry. Heapsort's inner
loop showed both.

How many invariants a loop can take comes from its register pressure, the way
libfirm's Belady spiller bounds its start working set with `beloopana`. The
per-block peaks of `analysis/register_pressure.py`, which count call clobbers
and fixed operands, give the loop's peak per bank. Every value live into the
header and defined outside is live at every point of the loop, so the peak
less their number is the pressure of what the loop computes itself, and the
bank's capacity less that is the room for invariants. Invariants an enclosing
loop carries already take their share of it; the rest goes to the ones read
most often, weighted by block frequency, as long as that weight exceeds the
entry's: restoring once at the entry has to be cheaper than restoring at the
reads. Outer loops choose first, so a value used in an inner loop can travel
through the whole nest in one register. An invariant the loop does not read
counts against the room but is never carried; the allocator sends it to
memory for the loop as before.

The argument shares the slot of what the entry edge passes it, since they
hold the same bits. If allocation evicts the argument while that
slot is still empty, deferred spill placement also considers the entering
value's definition, following enclosing carried arguments when they share
the same slot. A cheaper definition outside the loop fills the slot for all
iterations. This does not change the chosen header register or move a
non-invariant phi's changing value out of its loop. If a header argument
only fed the removed store, ordinary dead-code cleanup removes that argument
and its backedge restores; an argument read before eviction stays live.
Slot coalescing pairs them first and ignores their interference, but
checks everything else against both. Where that value is in memory at the
end of the preheader, the argument starts out in memory too, so
losing its register inside the loop needs a reload later but no store.

Candidate frequency is a block estimate. Moving a store to its source
definition can cross a guard and require frame setup on a previously
frame-free exit. A later dominating point where the source is still
available may preserve that exit; the regression ledger and TODO keep
this placement tradeoff visible.

If a carried invariant is read only by fixed or tied operands and cannot
get a register surviving the loop, its header argument stays in memory.
Restores belong at those reads, rather than on fast backedges that do not
read the invariant. The shared-slot policy still fills its slot outside the
loop; a surviving register remains preferable when one is available.

With `carry_loop_invariants` enabled, a target can still turn off
`rebuild_loop_invariants`. Then the pass skips rematerializable values
entirely, leaving the allocator free to keep the original through a loop
nest. Both options default to true.

A rematerializable value gets no header argument: a phi of a constant loses
the recipe, and evicting it inside the loop would need a store. Its definition
is cloned at the end of the block entering the loop instead, and the loop
reads the clone, which is rematerializable itself. The original stays for the
reads outside the loop, if there are any, since dropping it costs nothing.
Reads in a fixed register do not count towards the choice: they need a copy
or a clone of their own either way. Loops with a call are left to the
allocator's handling of loop constants, which keeps them in registers the call
does not clobber; a clone made on the way in got a clobbered one and was
rebuilt on every round. What counts is a clobber of a register the constant's
class holds, not the clobbering instruction: inline assembly that clobbers
only the flags, as a benchmark's `DoNotOptimize` does, leaves an outer loop
free to carry the constant. Taken for a call, it left the constant to the
inner loop, whose clone was rebuilt on every round of the outer one: a ten-byte
`movabs` of the FNV prime in folly's hash benchmark
(test/x86/regalloc_loops/asm_flags_invariant_asm.mi). Multiple-entry loops and loops that run no more
often than their entry are skipped. An inner loop also leaves a constant
pool load defined outside its enclosing loop at its definition. Rebuilding
it on the inner entry can repeat the load on every round of the enclosing
loop.
The pressure is measured once, before any split, and bank-wide: fixed registers
and subclasses can still make the allocator spill the argument inside the
loop, which then costs a reload per read as it did before. Across a call in
the loop the argument needs a callee-saved register; the count leaves room
for that, but the save and restore it costs the function are not weighed
against the reloads it saves.
`cg_test.py --no-carry-loop-invariants` turns the split off.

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

## Printing the analyses

`cg_test.py --print-analysis=NAME` prints what the allocator's analyses say
about the MIR a run writes, as comments under each block label and after
each operation (doc/mir_tests.md, "Analyses"). They came with the Rust port
of the backend, which compares its allocator with this one analysis by
analysis to find the first place they disagree; the other side matches the
formats literally, so a format changes only together with it.

| Name | Notes |
|---|---|
| `regalloc.liveness` | each block's live-in and live-out values (`compute_liveness()`) |
| `regalloc.pressure` | the demand of each register bank at each instruction (`instruction_pressure()`) |
| `regalloc.loops` | each block's loop depth, whether it heads its loop, and its frequency |
| `regalloc.flow` | the lookahead of each register value where it is defined: next-use distance, use weight, clobbered units, affinity, local clobbers before the use, and hints |
| `regalloc.state` | the register of each block argument and of each live-in and live-out value |

Sets keep the order the analysis found them in; register units print as
hexadecimal masks, weights with six decimals. `regalloc.pressure` needs
scheduled MIR before allocation, `regalloc.flow` scheduled MIR, and
`regalloc.state` is meant for allocated MIR; the other two read any MIR.
The analyses read the MIR as it is printed, whereas the allocator computes
them after its own preparation of the function (narrowed classes, operand
constraints, carried loop invariants): where that preparation changes the
function, the allocator works from other facts than a dump of its input
shows. `regalloc/analyses.py` is target-neutral; `x86/regalloc_analyses.py`
supplies the x86 pressure banks and copy classes. The tests are
`test/x86/regalloc/analysis_*.mi`.

## Printing the CFG analyses

Three analyses that are not the allocator's own but that it and other
passes depend on print the same way, from `mir/cfg_analyses.py`, which is
target-neutral:

| Name | Notes per block |
|---|---|
| `cfg.frequency` | `block` with its frequency, `in` with the frequency of each edge into it, `out` with the probability of each edge out of it, `recorded` or `estimated` (doc/branch_probability.md) |
| `cfg.dominators` | `idom`, `-` for the entry; `children` in the dominator tree; `frontier`, the dominance frontier; `unreachable` for a block the entry does not reach |
| `cfg.postdominators` | the same for the reversed CFG (`ipdom`); its root stands for every block without successors, `-` names it, and paths that never end are not counted (`no exit`) |

The frequencies are those every frequency-driven pass computes
(`mir_branch_probabilities()`, `compute_block_frequencies()`), which are
floating point and print with six decimals, `inf` for a closed cycle.
Probabilities print exactly, as reduced fractions of the integer weights
they are normalized from (`successor_weights()`). Block lists follow the
order of the function's blocks, edges that of a block's edges, so that
another implementation need not reproduce the order in which a walk finds
them. The tests are `test/mir/analysis_{frequency,dominators,postdominators}.mi`,
hand-written generic MIR; the unit tests of `test/unit/test_dominance.py`
and `test_block_frequency.py` keep the property checks over random graphs.

## Experiments

A heuristic under evaluation goes in behind a name in `REGALLOC_EXPERIMENTS`
(`regalloc/context.py`), off by default, and reads
`RegAllocContext.experiments`; `cg_test.py --regalloc-experiment NAME`,
which may be repeated, turns it on, and so does a `.mi` test's RUN line.
bench.py compares such variants from one checkout as configurations like
`-c base=llpc -c exp=llpc@--regalloc-experiment=NAME`, whose options are part
of the assembly key (doc/bench.md). An experiment becomes the default, or goes,
once its measurements say which; the heuristic a default replaced goes with
its experiment (doc/regalloc_ideas.md names the last commit that has those).
`call-exchange` prices the exchange of a caller's
value at a call by every later call reachable from it ("Exchanging a
caller's value at a call"); `join-drops-slot` leaves out the stack copy a
join keeps to save the stores of a loop's back edges, and
`join-slot-whole-chain` prices every join the argument feeds rather than
only those whose value reaches the back edge that the copy serves (both
"Shared phi spill slots"). `dispatch-keeps-rare-reads` also fills the
registers of a dispatch with values few of its successors read;
`dispatch-counts-any-read` counts a successor whole for a read on any of its
paths, `dispatch-keeps-recipes` lets values with a recipe compete for a
dispatch's registers, and `dispatch-nearest-reader` judges an argument of a
dispatch by its nearest reader ("Choosing locations").
`defer-guarded-recipes` leaves a rematerializable value out of a loop header
where a rare successor dominates its reads (doc/regalloc_ideas.md, "Guarded
rematerialization at loop headers"). `join-hint-any-edge` withholds a loop
header's register from the join in front of it wherever another argument
arrives in it on any edge ("Choosing locations"). `entry-admits-unread`
gives an argument a loop header does not read a register while one is free,
also where the header block needs them all itself; `entry-unread-to-memory`
is a proposal that sends such an argument to memory without trying a dormant
resident's register first (both "Choosing loop-entry values").
`entry-takes-clobbered` lets a value living through a loop take a free
register the loop clobbers before its next read, as before, also where its
slot is filled or it is a recipe arriving elsewhere (same section).
`unread-out-first` turns out, at the top of a block outside loops whose own
demand leaves no room for the values living through it unread, enough of
those values (with a recipe or a stack copy first, then those needed latest)
before its instructions evict values they read (`_turn_out_unread()`). It
answers OpenSSL's ECDH under PGO, whose inlined field squaring reloaded its
two limb pointers five times each while values it never reads kept their
registers, but it moves zstd's and zlib's decoders the other way; ranking
those values first at each eviction instead of turning them out kept less of
the gain and lost elsewhere (doc/benchmark_log.md, 2026-11-18).

`keep-addresses` tries to keep a symbol address across calls even when
that displaces a live value. In a large function the spill can cost more
than the recreations saved (doc/benchmark_log.md, 2026-11-29). The
experiment remains available with its original eviction policy.

## Keeping expensive recipes across calls

A target can opt in with `keep_long_recreations` and identify values
with `long_recreation`. For a value with at least three uses,
`_prepare_address_recreations()` walks forward and counts the reads
separated by calls, weighted by block frequency. Several reads between
calls share one recreation. A surviving register is worth asking for
once the saved recreations weigh at least twice the entry frequency,
enough to cover saving and restoring the register. A long recipe counts
as one saving because copying the value into an argument register still
costs a move. Pricing each instruction beyond that copy separately gave
the same decisions at calls.

`_keeps_address()` asks for a surviving register only if one is free or
still holds the untouched value of the caller. This is a preference at
the definition. Later users can still evict the value.

With `release_sparse_recipes`, a fixed argument read in a loop can
also save instructions by copying
a long recipe from a register. Include it in the combined read weight
in `_reads_in_place()` with the same threshold. Otherwise
every cold arm of a switch could claim a register for the entire loop.

## Measurements

Slot sharing, not the lookahead alone, is what reduces the spill cost of
high-pressure code. The lookahead makes allocation several times slower on
small inputs and costs memory for its cached events and slot-interference
sets; very large high-pressure functions deserve profiling. Numbers are in
`doc/benchmark_log.md`.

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
