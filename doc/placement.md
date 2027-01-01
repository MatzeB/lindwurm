# Code placement

Code placement decides which block each operation belongs in. It runs as
`place_operations()` (`ir_transform/placement.py`) between critical edge splitting
and `schedule_function`; the scheduler then orders the operations within
their blocks. This document covers why the pass exists, how it decides, and what is
left.

## Why

Instruction selection leaves an operation in the block of the LLVM
instruction it came from, and it used to make every constant and address in
the entry block, so that the block-local CSE of the time could merge them. The
register allocator was left to repair the placement: a constant defined in the
entry block is live across the whole function, gets dropped at the first call
or under pressure, and is rematerialized in front of each use.
Rematerialization is block-local, so a loop of several blocks rebuilt the same
global address in every block (Shootout/sieve).

Before selection, `sink_definitions` can place operand-free values that
will acquire a state dependency. It takes the current MIR dominators
and block frequencies from a fresh analysis manager. Start at each
definition's block and choose the least frequent dominator of its
readers below or at that block. Count an edge use at its source.
As in ordinary placement, the abnormal dispatch emits no code and
cannot host a definition.

Where an operation may go is not a matter of where it was selected, though,
but of the values it reads and of who reads its own: anywhere on the path of
the dominator tree from the deepest definition among its operands down to the
nearest common dominator of its uses.

## The algorithm

This is the global code motion of Click's "Global Code Motion / Global Value
Numbering" (PLDI 1995): hoist everything as far as it goes, then sink it to the
best block that is still above all uses. This is the default and the fallback.
Experimental demand placement can make copies on alternative paths when that
saves execution; it never introduces repeated execution on one path.

1. **Hoist** (`_hoist()`). Every operation that is not pinned moves to the
   deepest block, in the dominator tree, among the blocks defining its
   operands. The definitions all dominate the operation, so they lie on one
   path of the tree and the deepest of them is well defined. An operation
   without operands goes to the entry. Definitions are visited before their
   users, so each operation sees its operands already hoisted.

2. **CSE** (`cse_function()`, see `doc/cse.md`). Operations with the same
   opcode, properties and operands have now been hoisted into the same block,
   wherever they came from, so this is the moment to find every common
   subexpression of the function. Equal constants always merge
   (see [Constants](#constants)). For the rest, predict where each operation
   would sink separately and where their combined uses would put the survivor.
   Reject a merge if its frequency exceeds the sum of the separate frequencies,
   multiplied by `cse_frequency_factor` (default 1.0), or, without such an
   allowance, if it would run on a path that needs neither computation. It is
   the only place CSE
   runs. See [CSE profitability](cse.md#placement-profitability) for the preview
   and its limits.

3. **Sink** (`_sink()`). Users are visited before definitions. The lowest
   block an operation may be in is the nearest common dominator of the blocks
   of its uses, where a use by an edge operand counts in the source block of
   the edge. Every block on the tree path from where the operation is now down
   to that one is legal; it goes to the one with the lowest block frequency
   (`analysis/block_frequency.py`), the lowest one on a tie. Short paths are
   walked directly. When repeated long walks justify indexing the tree,
   power-of-two path segments answer later queries while retaining the same
   tie order. A long-latency
   chain is the exception: a target's `long_latency` hook names the slow
   operations (x86: division and square root), and they and whatever
   computes from them stop at the latest tie above the last block with a
   call before their use. Sunk below a call, the chain only starts when the
   call returns. Above it, out-of-order execution overlaps it with the call,
   at the price of a value live across the call; higher still, it would be
   live across the earlier calls as well, while one call suffices to hide
   it. The chosen block may hold earlier calls, which the chain may follow
   there. The calls of the use block count unless the use is a chain
   operation already placed there, and a call in a block between the use
   block and a use further down covers that use
   (`_sink_before_calls()`, `_late_calls()`). SmallPT's `radiance` builds an
   orthonormal basis, a square root and a division, from the hit normal and
   uses it after `cos` and `sin`, in a block that the `sqrt` libcall
   expansion split off; the chain runs after the two `erand48` calls of the
   block before, and before `cos`. An operation nothing uses is removed. A
   constant gets a copy for each group of its uses where one definition
   above them would run on a path that needs none (see
   [Constants](#constants)).

4. **Optional demand placement**, within the users-first sink traversal. For
   eligible computations, use the convex hull of demand blocks on the CFG with
   maximal cyclic SCCs contracted. Place copies at the hull's incoming boundary,
   using existing blocks outside loops. A plan is accepted only when all sites are
   legal and the sum of their execution frequencies is strictly below that of
   the single-site candidate. Equal cost keeps the single definition. Feed
   merged definitions through block arguments using
   [SSA construction](ssa_construction.md).

Splitting is disabled by default because joins can hide rematerialization
information from register allocation (see the profitability discussion below).
`place_operations(..., demand_placement=True)` or `cg_test.py --demand-placement`
enables it; `--no-demand-placement` explicitly selects the default. The optional
`placement_budget` argument accepts a `graph.demand_placement.PlacementBudget`:
100,000 shared work units, 8,192 per graph query, and at most eight sites by
default. Materialization also reserves work against the shared budget.
Exhausted or unsupported queries use the single-site candidate.

Only movable operations with virtual-register live results are currently
eligible. Live fixed-register results, `KEEP`, clobbers, and definitions whose
earliest block is inside a loop keep the baseline. The default property-copy
hook supports scalar properties; targets can supply `clone_properties` for
richer properties or decline individual operations. Copies have independent
operand constraints and result types.

The shared graph index is built once from the existing loop analysis and stays
valid throughout placement: the pass adds arguments and instructions, but
changes no blocks or edges. It uses sparse, bounded traversals rather than
all-pairs reachability. See [demand-driven placement](demand_placement.md) for
the proof, costs, and remaining restrictions.

These execution guarantees describe the placement pass's output. Later passes
have their own cost models: in particular, `hoist_edge_moves` may hoist a cheap
computation from an edge block to remove a jump, executing it on an additional
path. Preserving demand placement through that tradeoff is separate work.

### Constants

A constant, an operation without operands, is not a computation that
placement has to keep single. A copy costs what the original costs, each
copy can stand right above its uses, and the register allocator recreates
a constant anyway wherever keeping it would cost a register. What
placement decides for a constant is two things at once: which of its uses
share a definition, and where each definition runs.

**How it arrived says nothing.** Every constant is made in the entry
block: by LLVM-to-MIR transfer, by the rewrite builders
(isel/generic_build.py) and by instruction selection, and hoisting would
take it there anyway. How many definitions an equal constant arrives as
is an accident of the passes before. The early constant CSE (doc/cse.md)
makes one of those it finds; what a later pass or instruction selection
makes comes on top, one definition each time. Placement's CSE therefore
merges equal constants without its preview of the cost
(`_PlacementCSE.constants`): every use of a constant reads one definition
when the sites are chosen, and the choice is made for all of them
together.

It used to be made twice, with opposite leanings. CSE refused a merge
whose definition could run on a path that needs neither of the two, and a
split refused copies of which some path could run two. Where both
objections held, a constant stayed as it came: one definition if it came
as one, apart if it came apart. A constant of the source came as one and
stayed in the common dominator of its uses, on every path, for the
allocator to recreate at each use behind a call. The constants of an
expansion stayed apart, each next to its use, as long as the builders
made them in the block they expanded, where the early CSE, which merges
by dominance, left siblings alone; made in the entry block, they came as
one. Where a constant is built decides nothing any more.

**The sites** (`_constant_sites()`). A definition has to dominate its
uses, so the candidates are the blocks on the dominator tree's paths from
the entry down to the uses. Going from the uses up, a block on these
paths either holds a definition for everything below it or leaves the
definitions below it where they are:

- A block that uses the constant holds it: nothing below can do without.
- A block with one path below it holds the definition if it runs less
  often than what is below: a loop invariant leaves its loop, as any
  other operation does, and otherwise the definition stays down, next to
  its use.
- A block where the paths to several definitions part holds one for all
  of them if every path from it needs the constant and some path would
  run two of the copies: if it runs less often than the definitions below
  together, by the estimated block frequencies, and no path from it
  reaches none of them before it comes back to the block or ends
  (`_avoidable()`). Otherwise each part keeps its own.

Below the block where its paths part, a definition therefore runs on no
path that needs none, whatever the branch probabilities. That is the rule
CSE has for every other operation, which must not be merged into a block
that runs where neither of the two did (doc/cse.md, "Placement
profitability"), and for the same reason: the static probabilities make
error paths look likely, and a definition above a hot path and a cold one
is paid on the hot path whatever the estimate said of the cold one. The
search stays inside the dominance region of the block, as CSE's does, and
a budget shared by the whole placement bounds it; once spent, the
estimate decides alone.

Only the blocks with uses and those where paths part are visited one by
one. On the path between two of them a definition moves up only to blocks
that run less often, so each block knows the nearest one above that does
(`_DominatorPathMinimum.climb()`): a constant used far below its
definition does not cost a step per block between.

The cases, by what the paths below a block do:

- The two sides of a branch that both need the constant get a copy each;
  together they run exactly as often as the block above them, and each
  holds its register for a shorter time.
- A constant needed on an early exit and on the long path, or by a cold
  call only, leaves the paths that need none. The shared zero is the
  common case: a `return 0` and a cold call's zero argument had their
  definition in the entry, where the fast path computed it for nothing.
- Uses that follow each other on every path keep one definition above
  the first; copies would both run.
- Where one definition would run on some path that needs none and of the
  copies some path would run two, the copies win. A second copy on a path
  costs an instruction where the path uses the constant anyway, and often
  nothing: across a call the allocator would have recreated the one
  definition for the second use. A definition on a path that needs none
  costs the same instruction where nothing was needed, a register down
  to the uses, and a recreation wherever that register is taken on the
  way. This is the one case where the earlier rules disagreed and left
  the constant as it came.

**Constants of several instructions.** The last case counts every
definition as one instruction, which holds for x86, where any integer is
one move. A 64-bit constant on AArch64 takes up to four, and a switch
whose cases fall through one into the next, as a hash's tail does, runs
one copy per case left on the longest path while its empty case needs
none: with the copies winning, the constant was built again in every
case. A target that says what a constant costs (`constant_cost`) gets
the one definition at the parting block, as the earlier rules would,
where some path would run so many copies that all but one cost more than
the definition and a register cost the path that needs none
(`_copies_outweigh()`). The frequency condition above still has to hold:
by the estimate, the copies together run more often than the parting
block. The path count bounds what a wrong estimate costs: should the path
that needs none be the hot one, it pays one definition and a register,
where the other path saves several definitions each time it runs. Copies that follow each other are counted on the longest acyclic
path through the parting block's dominance region, under the shared
search budget. A constant of one instruction keeps the rule as it was.

**What the allocator repairs and what it does not.** A definition far
above its uses is not lost once it is there: the allocator drops a
constant at no cost when it needs the register, recreates it in front of
the next use, and removes a definition every use of which got its own
(doc/regalloc_spills.md, "Removing what allocation left unread"). It does not
move a definition down. One that some path still reads directly keeps
running on every path through its block, and where the paths join again
the edges that lost the constant recreate it for a successor that may not
read it, as often as the allocator's own estimate allows.
`hoist_edge_moves()` puts such a leftover into a rare edge's block after
allocation (`_sink_constants()`, doc/block_layout.md). The general case
is placement's to get right; the allocator's recreations are the second
line, and they cost an instruction each time they act.

**A definition that only shapes allocation.** Some constants are never
read where they are: every use passes them on, to a block argument, into
a fixed register, or as the operand its instruction overwrites. The
allocator serves each such use with a new instance and removes a
definition nobody read after all. One definition or a copy at each use
then leaves the same instructions in the same places, and the choice
still has an effect: until the allocator first needs its register, the
one definition holds it, and what is turned out for it, or kept because
of it, is different. Which values a loop finds in registers at its
header is what the code in front of the loop left there
(doc/regalloc_entries.md, "Choosing loop-entry values"), so a definition that
never reaches the final code can decide what a hot loop keeps in memory.
zstd's sequence decoders had the better residents with it and lose them
with the copies, while other functions gain the same way
(doc/benchmark_log.md has both). Placement cannot tell the cases apart,
and should not have to: the loop's residents are for the allocator to
choose by their reads in the loop (TODO.md).

Each copy dominates its uses, so no block argument joins them, and each
stays an operand-free definition the allocator can rematerialize. That is
the difference from demand placement, which joins copies in block
arguments and therefore stays off by default.
`place_operations(..., split_constants=False)` keeps the earlier single
definition: CSE merges equal constants only where its preview allows.

Critical edges are split before placement, so an edge from a block with
several successors to one with several predecessors starts in a block of its
own. A value used only on such an edge counts in that edge block and sinks
into it. In `test/inputs/queens.ll` the next value of the innermost loop counter,
which only the back edge reads, goes into the back-edge block, behind every
use of the old value in the latch. Left in the latch in front of them, both
values would be live at once and the edge would need a copy. A next value the
latch reads itself, say for the exit test, stays in the latch; the scheduler
then orders the old value's readers first (`doc/scheduling.md`).

"As late as possible" alone would be the wrong aim: it carries whatever a
loop leaves unchanged into the loop. Taking the least frequent block on the
path puts a loop invariant in front of the loop while still sinking what is
only needed on one branch into that branch.

Finally the operations that stayed in their block get their original order
back (`_restore_order()`): the scheduler keeps the order it finds where it has
a choice, and placement should show only where it changed a block.

### Guarded reads

Ordinary memory reads carry real state and stay pinned during global code
placement. LLVM input can nevertheless contain a read before a rejecting
branch whose value is needed only after the guard. `sink_guarded_loads()`
handles this before instruction selection, while loads and their state
dependencies still have generic forms. It uses the block-local memory-state
form produced by LLVM-to-MIR: control-flow edges carry state into successor
block arguments.

Eligibility is deliberately restricted to a fixed address plus a constant
offset: a global symbol, or a static stack object (an alloca of a constant
count in the entry block, addressed from the frame). Such an address can be
formed where the read moves, without carrying a dynamic base or index
through the guard. Stack objects matter for libstdc++'s `std::string`:
`capacity()` reads the 8-byte union word of the small-string buffer before
testing `data == local_buf`, and only the heap side uses it. Read above the
test, it overlaps the byte stores of the character and terminator just
written into the buffer, and waits for a failed store forward every time
(folly's fbstring benchmarks, llc sinks it as well). Fewer reads alone do not
justify sinking: a longer address lifetime can introduce copies, saved
registers, spills, and different branch/layout choices. Dynamic addresses need
a separate profitability model before this pass may sink them.

The source must end in a conditional branch. The selected successor must have
exactly one incoming edge and dominate every data use of the load; an edge use
counts in its predecessor. A successor that dominates the source is excluded.
Consequently it cannot run more often than the source: the read moves down a
guard without introducing execution on another path. A preheader may accept
the read, but a nested loop header with a back edge cannot. Repeated sinking
through guards descends the dominator tree. Loads already below a guard are
never hoisted out, including reads protected by null or bounds checks.

The read must be neither volatile nor atomic. `load_unchanged_at()` from
`isel/memory_disambiguate.py` proves that the source's remaining effects cannot
change its bytes. Unknown writes, synchronization, returning-twice calls,
stack restoration, or exhausted proof budgets keep the read in place. The old
state output is bypassed and the moved load reads the successor's entry state.
A bounded walk through that entry state's
parallel ordinary reads and joins finds the first ordered effects and outgoing
edges. Each waits for the moved read as well as its original dependencies.
The destination must have one state entry argument. Direct references to
predecessor state and independent arbitrary-state roots can be valid SSA but
bypass its entry frontier; such a destination is conservatively excluded. The local-input
check and frontier traversal each have a bounded work budget.
This keeps a destination write after the read even when that write does not
use its value, preserves parallel reads, and handles independent state paths
without relying on operation-list order.

This rule reduces executions of the original read. A fixed address is not
necessarily free to rematerialize in position-independent code: external
globals can require GOT reads, and sharing their bases with other accesses
changes register lifetimes and address work. Copy homes, instruction
encodings and loop alignment remain costs to inspect. Extending it to successors
with other incoming edges would require a separate execution and state-merge
proof.

### What is pinned

`_is_pinned()` keeps an operation where it is if

- it is a terminator, or not a machine instruction;
- it has a state operand or result. Every block has a state argument of its
  own, which confines such an operation to its block anyway, and whatever
  orders against memory, may trap (integer division threads state) or has an
  effect must not run on paths it was not on. A state operand of the
  ARBITRARY value and a state result nobody reads order nothing and do not
  count: a load from the constant pool or the GOT, which no store reaches,
  has both.
  Neither does the frame-ready state of frame setup (`is_frame_ready()`),
  which holds everywhere: the LEA of a stack slot moves freely;
- it reads an unspillable register, such as a flags register. That value
  cannot follow it across a block boundary;
- it is `UNSCHEDULED` (`mir/traits.py`), without a position of its own:
  frame setup, and `ARBITRARY_STATE`. An uncommitted `ARBITRARY`, read once
  in its block, is parked in the start block while placement moves its
  reader, then joins the reader in its final block; it is never live. A
  committed one, whose reads must agree, is placed like any other operation
  (doc/arbitrary_and_undef.md).

An operation that *defines* an unspillable register its users read goes to
the nearest common dominator of all its uses, whatever that block costs: its
users are pinned, and otherwise the scheduler has to recompute the value for
a user in another block, through a hook the target provides (see
`doc/cse.md`).

## Equal block arguments

A block argument that every edge passes the same value is that value, and
two arguments of one block that receive the same on every edge are one
value. Both exist: clang leaves variables in that start alike and are
passed on alike around a loop nest, each a phi of its own, and step 2
makes many more. Operations computed apart and joined by a block argument
become one operation, an address of a structure's field computed in three
blocks for instance, and from then on every edge passes the argument the
same value, through a chain of joins if the value is carried far. Nothing
reads such an argument differently from its value, but every pass after
this one sees a value of its own in each block, and the allocator gives it
a register or slot and a transfer on every edge.

With `merge_arguments` (the default of `cg_test.py` and `llpc`;
`--no-merge-equal-arguments` leaves it out), `merge_equal_arguments()` of
`mir/equal_arguments.py` runs after CSE and replaces each such argument by
the value it equals, its leader:
the value passed, or the first of the equal arguments of a block. It
numbers the arguments optimistically, so that "the same" counts arguments
already found equal and the relation follows cycles of them: an edge not
visited yet does not speak against the others, and the walk repeats until
nothing changes. The leader's definition dominates the block of every
argument it replaces, since it dominates all the edges into it. Arguments
of the exit, which are the function's results, and of landing pads stay,
as do those not in a register class, those some edge passes an uncommitted
ARBITRARY value, and those of another class or width than their leader. So
does an argument that receives a result of a terminator, `asm goto`: the value
exists only on the edges out of its block, where its readers cannot go.

An operation that read a replaced argument may now go further up and meet
another, so hoisting and CSE run again when something was replaced, which
can make more arguments equal; four times at most. What only fed a
replaced argument is left without a use and goes in step 3.

`--check-regalloc` uses the same analysis to know which original values
are one (doc/regalloc_check.md, "Equal block arguments").

## Guarantees

The MIR verifier checks that every definition dominates its uses (edge
operands included), and once a function is scheduled, that it comes before
them within a block. That check came with this pass, as the property it could
break; it found at once that the allocator placed spill stores in front of
the state they read.

## Effect

Constants that were set up in the entry block before the first branch now
sit where they are needed. Measurements are in `doc/benchmark_log.md`.

## Ideas and what is left

- **Carrying a value into a loop.** Allocation already splits chosen
  invariants at the header (doc/regalloc.md). Carrying a rematerializable
  clone through partial clobbers still needs a surviving register. See
  "Code placement: what is left" in TODO.md.
- **More demand-placement scopes.** Loop-variant computations need scopes per
  iteration; general invalidations and boundary repairs need further analysis.
  Spill placement and frame setup do not yet use the shared helper.
- **Profitability after allocation.** The current cost compares executions of
  the placed operation; it does not price new block arguments, edge copies,
  register pressure, or lost rematerialization. In particular, the allocator
  recognizes operand-free operation results as rematerializable, but a block
  argument joining equivalent constant copies loses that knowledge. Accounting
  for this cost, or preserving rematerialization recipes through such joins,
  is needed before assuming every accepted plan improves final machine code.
- **Constants read from memory.** A load from the constant pool or the
  GOT has an operand, the ARBITRARY state, and is placed as one operation:
  CSE merges two of them only where its preview allows, and what is one
  load stays one. For these, how many definitions arrive still decides,
  and a copy is not free of cost to judge by executions alone: next to
  its only reader the load becomes that reader's memory operand
  (doc/x86_placement.md), in a register it serves several.
- **Uses on edges.** Passing a constant to a block argument takes an
  instruction on that edge in any case, a definition made for the edge or
  a copy of a shared one, which the allocator makes by recreating the
  constant; so does a read in a fixed register. Such a use could leave the
  decision to the reads that share a register, and take a definition of
  its own where none stands above it. Measured, that moves much more code
  than the rule above, in both directions (doc/benchmark_log.md).
- **The price of a register.** That a definition above its uses holds a
  register on the way down enters only where a block's paths part. A
  constant kept across a call is recreated behind it, so one definition
  for uses that follow each other with a call between them runs as often
  as the copies would.
- **Consumers of unspillable registers** are pinned; they could move together
  with the operation that feeds them.
- **Selection after replaced arguments.** What read a block argument was
  selected for a value of its own: an address that was joined by an
  argument could not go into the memory operands that read it, and stays
  an `lea` with one reader once the argument is replaced. Folding it
  afterwards (a 64-bit `lea` of a register and a constant into every
  memory operand that reads it as base, when nothing else reads it) was
  tried and removed: it takes the instruction out of a block that runs
  rarely and did not pay where it applied (doc/benchmark_log.md,
  2026-11-10, "equal block arguments").

## Tests

- `test/x86/loops/merge_equal_arguments.mi`: arguments equal from the
  start around a loop, and one that CSE makes equal to an address.
- `test/x86/loops/placement.mi`: sinking into one branch,
  a common subexpression of two branches, a loop invariant, and a guarded
  division that must stay put.
- `test/x86/loops/placement_constants.mi`: zeros on both sides of an early
  exit, copies for a cold path that loops back, a constant every path
  needs after a first use, copies below two exits, and one definition for
  a constant that arrives as two.
- `test/x86/memory/memset_fill_constants_asm.mi`: the fill constants of
  expanded `memset` calls, made in the entry block, next to their stores
  in the assembly, on two sides of a branch and one after the other.
- `test/unit/test_verify_dominance.py`: the dominance check of the verifier,
  and placement plus scheduling keeping dominance.
- `test/unit/test_demand_placement.py`: exhaustive small DAG coverage and
  no-repetition checks, SCC entries, parallel edges and budgets.
- `test/unit/test_placement_demands.py` with `test/x86/loops/demand_placement.ll`: copies,
  merged definitions, loop preheaders, CFG preservation, fallback and allocation.
- `test/x86/loops/demand_placement{,_enabled}.mi`: placement in both
  modes across branch choices and loop trip counts.

## Splitting constants and scheduling across calls

Leaving constants that are only passed on under the earlier split
recovered the decoder case but lost the interpreter gain. Header
admission addresses the pressure at its source. Fixed and edge uses
can cost a move anywhere, yet separating them changes join homes.

The late-constants experiment moved roots past a preheader call that
otherwise followed them as a dependency of the terminator. In fldry
the reload moved inside the loop. In pi removing the clobber from the
live range lost the preference for the loop register and added copies.
Moving roots alone therefore does not solve the placement problem.

## Pointer updates across a callback

In `htab_traverse` the empty-slot path and callback path compute the
same update. Merging it into their dominator leaves the old pointer
live for the callback. Rejecting speculative CSE alone removed a copy
but left both a LEA for the comparison and an ADD in the latch. Demand
placement excludes definitions whose earliest block is inside the loop.
A shared latch would need to factor the comparison with the update.
Changing load width or address matching cannot fix that lifetime.
