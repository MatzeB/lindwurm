# Choosing block entry locations

An argument can have a different incoming value on each edge. A live-through
value has one identity but may arrive in several locations. The allocator
chooses both sets of homes before it emits [edge transfers](regalloc_spills.md#edge-reconciliation).
When a predecessor has yet to be allocated, start with
[loop entry](#choosing-loop-entry-values).

[Allocation overview](regalloc.md) · [Debugging a decision](regalloc.md#debugging-a-decision)

## Ordinary joins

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
edge frequency. A register that only recreatable values arrive in, such as a
zero the statically likeliest edge holds, weighs next to nothing
(`_light_constant_arrivals()`, `light_join_constants`): that edge
recreates its value in whatever register the join chooses, for the copy
it would otherwise need. Without that, the remainder loop of a
vectorized reduction took the zero's register for its start index, and
the partial sum, which every computing edge brought in that register,
went elsewhere, with a swap on each edge from the vector loop. AArch64
opts in; on x86 it is unmeasured (`join-constants-light`). Before
committing these choices, joins reject rarely used
values that would create likely spill/reload work, as described below.

### Votes for a header register

A join argument also votes for a loop header's already allocated register
when an outgoing backedge passes it to that header argument
(`_allocated_header_preferences()`). The edge's frequency supplies the vote.
The edge may originate in a later split block: a direct SSA edge use still
identifies which header variable the join feeds. This complements the
[back-edge preferences](regalloc_operations.md#votes-from-back-edges). A location clobbered during the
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

### Body preferences and pointer updates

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

### Shared homes for conditional arms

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

The recognition is deliberately bounded to eight incoming edges and 32
blocks between the immediate dominator and join. Every path must reach the
join without another exit or an edge back to the head. An arm may contain
whole loops: the region is what the head dominates on the way to the join,
and an edge back in block order must be a loop's back edge to a header
inside it. SQLite's `patternCompare` reads a character, and a multibyte
one's continuation bytes in a loop of their own; without that loop's arm
the join of the character had no home, the load took the first free
register, and both ASCII arms copied into the one the join chose. Nested
ifs and split edges qualify; joins that are loop headers retain the
existing policy, and so do regions with side exits unless the target opts
in (`side_exit_homes`, AArch64). There a path may leave the region, by an
edge out of what the head dominates or at a block without successors, such
as an error return: the paths that stay still reach the join, and their
arms share its home, and the region may grow to 256 blocks instead of
32. Many copies at joins chosen after all their predecessors sat in such
regions. Two homes are then left out because
they would make another arm move a value aside and back: the register of
a value that also lives through the join, which stays taken on every arm,
and the register of one value passed to two arguments, which only one of
them can have on the other arms. The home is a preference, not a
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
Where a join with a home still takes another register, that is almost
never a tie, exact or within rounding: the home did not arrive at all, a
hotter arm brought the value elsewhere, or every arriving register was
taken. A wider tie rule or a margin would reach nothing.

Seeding homes also at joins that are no if region (loop headers aside) was
dropped before it was built (doc/benchmark_log.md, 2027-01-01): most copies
at such joins carry a value that is already a block argument upstream,
whose register that join or the entry chose before the arms of this one
are allocated, so a home recorded at this join comes too late for them;
what such seeds could reach at most is small.

The home is whatever the first allocated arm left the value in, even when
that arm is cold, and an arm allocated later follows it at the cost of a
copy when the join then picks another register by frequency anyway: zstd's
`ZSTD_compressBlock_fast` computes a match end into the home and copies it
back. Choosing the home by the incoming frequency of the allocated arms
instead, with or without letting a hotter arm ignore it, fixed that and
put copies on the hot edges of `ZSTD_decompressSequences`, at a greater
cost (doc/benchmark_log.md, 2026-10-28, "Coalescing join homes").

## Choosing a predecessor as a model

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

## Inheriting a live-in register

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

### Dispatch frequency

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

### Rejecting a clobbered home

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

### Loop pressure and entry budgets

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

### Exchanging dormant values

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

### Register order and clobbers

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

### Conflicts between residents and incoming values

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
