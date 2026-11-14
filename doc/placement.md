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
   subexpression of the function. Before merging, predict where each operation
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
   (`analysis/block_frequency.py`), the lowest one on a tie. An operation
   nothing uses is removed. A constant that would go to the common
   dominator itself may get copies below it instead (see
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

A constant, an operation without operands, that sinks to the common
dominator of its uses runs on every path through that block, also on the
paths that need it nowhere. A shared zero is the common case: the earlier
constant CSE, or placement's own, gives a `return 0` on an early exit and a
cold call's zero argument one definition, and its common dominator is the
entry, where the fast path computes the zero for nothing. The register
allocator rematerializes the return's zero in the return register anyway,
since the call wanted it in another; LLVM materializes constants in each
block that uses them.

`_split_constant()` divides the uses by the child of the common dominator
whose dominator subtree holds them. Each group gets a copy, in the cheapest
block from the child down to the common dominator of the group's uses (a
loop invariant still leaves the loop). The split is taken if no path from
one copy reaches a copy again, itself included, before it comes back to the
dominator or ends (`_exclusive()`). Each copy then runs at most once each
time the dominator runs, whatever the branch probabilities: never more often
than the single definition, and less often where a path needs none. As with
CSE's speculation check, a path leaving the dominator's region can only
return through the dominator, and a budget bounds the searches.

Estimated frequencies alone do not decide. A cold call with a zero argument
that loops back to a fast test whose result is another zero
(`sqlite3BtreeDataSize`) would run both copies on that path; the estimate
puts them below the entry, but splitting by the estimate also took apart a
zero of zstd's `ZSTD_decompressSequences` in four, and the allocation of
its hot loop got worse (doc/benchmark_log.md).

A copy that is at the common dominator of its own uses is divided again the
same way, so the uses that need a constant on one side only get it there.
A use in the dominator itself keeps the copy there. Only a constant whose
single definition would sit at the common dominator is considered: one
hoisted above it, out of a loop, already runs less often than any copy
below.

A constant kept at the common dominator because a path runs two of its
uses may lose all but one of them at allocation, which rematerializes it
where its register was taken in between: behind a call, in a loop. What
is left then runs on every path for the use of one edge.
`hoist_edge_moves()` puts such a definition into the edge's block after
allocation where that edge is rare (`_sink_constants()`,
doc/block_layout.md).

Each copy dominates its uses, so no block argument joins them, and each
stays an operand-free definition the allocator can rematerialize. That is
the difference from demand placement, which joins copies in block arguments
and therefore stays off by default. Placement's CSE still merges equal
constants where that costs no more, and the split takes them apart again
where they are needed separately.
`place_operations(..., split_constants=False)` keeps one definition.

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

Eligibility is deliberately restricted to a fixed global symbol plus a
constant offset. Such an address can be formed where the read moves, without
carrying a dynamic base or index through the guard. Fewer reads alone do not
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
ARBITRARY value, and those of another class or width than their leader.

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

- **Carrying a value into a loop** (`TODO.md`, deferred on purpose). Placement
  puts a constant in front of a loop, but when a call in the loop evicts it,
  the allocator restores it at every use inside the loop, since reloads and
  rematerializations are block-local and a loop header's live-ins get what the
  preheader had at its end. Restoring once in front of the loop needs a new
  definition fed through a block argument and a heuristic over frequencies and
  pressure.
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
- **Constants where they are used.** LLVM-to-MIR transfer and
  instruction selection still make constants and addresses in the entry
  block; they no longer have to for CSE. The rewrite builders
  (isel/rewrite_utils.py) make theirs in the block that reads them: the
  constant CSE before placement merges equal constants by dominance, and
  the constants of expansions in sibling blocks merged in the entry block
  are not always split again (`_split_constant()`), as for the fill
  constants of CPython's `memset` calls in `_pickle`.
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
  exit, one zero for a cold path that loops back, a constant every path
  needs after a first use, and a copy split again below two exits.
- `test/unit/test_verify_dominance.py`: the dominance check of the verifier,
  and placement plus scheduling keeping dominance.
- `test/unit/test_demand_placement.py`: exhaustive small DAG coverage and
  no-repetition checks, SCC entries, parallel edges and budgets.
- `test/unit/test_placement_demands.py` with `test/x86/loops/demand_placement.ll`: copies,
  merged definitions, loop preheaders, CFG preservation, fallback and allocation.
- `test/x86/loops/demand_placement{,_enabled}.mi`: placement in both
  modes across branch choices and loop trip counts.
