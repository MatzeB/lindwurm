# Allocation before the walk

Start here to trace a next-use distance, register preference or
live-through value. Liveness tells the allocator which values must
survive. Lookahead estimates the cost of the choices that preserve them.
The walk advances a cursor through these facts as it changes the MIR.

[Allocation overview](regalloc.md) · [Debugging a decision](regalloc.md#debugging-a-decision)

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
