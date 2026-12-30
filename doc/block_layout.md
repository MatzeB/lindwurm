# Block layout

Block layout decides the order in which the blocks of a function are emitted.
The interface — how `layout_blocks()` mutates MIR and what emission does
with the resulting order — is documented at the top of `scheduler/block_layout.py`. This
document covers why the order matters, how the algorithm chooses it, and what
could be done better.

## Where it runs

`cg_test.py` runs `layout_blocks()` as a separate pass after register allocation
and frame/prologue/epilogue lowering, before emission. It rewrites forwarding
edges, removes forwarded and unreachable blocks, reorders `MIFunction.blocks`, and sets
`BLOCKS_LAYOUTED`. The entry remains first and the ABI exit remains last.
Emission requires this property and consumes the stored order directly.

That late position is deliberate: layout drops jump-only blocks, which is
only sound once no pass will add instructions to them any more. Critical edge
splitting creates such blocks so that placement and register allocation have
a place for what an edge alone needs; the ones they left empty are the ones
layout removes. `hoist_edge_moves()` (`scheduler/edge_moves.py`) empties more
of them first: register moves in the block of an edge from a conditional
branch go in front of the branch, when the other paths do not need the
registers they write and the edge is not much rarer than the others, so that
the branch goes straight to the join instead of through a block that jumps
there. Where another successor that has no other predecessor starts with the
same move, before anything writes its register, the hoisted one serves it
too and its own goes (`_merge_duplicates()`): ackermann's early return and
its loop both copy the parameter into RAX. Only a hoisted move whose
register no later hoisted move overwrites still holds its value at the
branch: gobmk's `attack_move_reason_known` loads a table address into RCX
on both edges and then replaces it with an element address.

A target can list expensive opcodes in `no_speculation`. An edge prefix
through the last such instruction can move only if every successor
already needs that prefix. A group with identical moves on all edges
qualifies directly. For the other successors compare the prefix with
the same register assignments and input values that duplicate removal
will see after hoisting.

A jump table's edges get the same treatment as a group: where the edge
blocks of an indirect branch hold the same copy, it goes in front of the
branch once, and the table points at the joins themselves. folly's
`crc32c_hw` dispatches into a Duff's device whose cases each join the
value loaded before the dispatch with the previous case's result; the
table's 26 targets were `mov %rcx, %rax; jmp` blocks, two taken branches
per dispatch where one does.

The pass first does the reverse where that test fails
(`_sink_constants()`): a constant standing in front of the branch that
only the edge block reads, in it or on its edge, goes into that block.
Every other path stops computing it, and the block was too rare for its
moves to be hoisted. Such a constant comes from placement, which keeps
one definition at the common dominator of several uses
(doc/placement.md, "Constants"), and from allocation, which made it again
for the other uses.

Just before layout, `x86_duplicate_return_blocks()` copies return blocks of
at most two instructions, epilogue included, into the blocks that jump to
them (doc/tail_duplication.md), so layout has fewer jumps to arrange. Right
after it, `x86_duplicate_jump_targets()` copies a block of at most two
instructions that jumps on in place of each jump to it that layout left
taken, where the block itself does not fall through.

## Liveness for edge moves

Hoisting an edge block must preserve the physical registers needed along the
other successors. The pass makes one hoisting decision at a time and solves
liveness again after each move, because hoisting can remove block arguments
and the corresponding incoming edge operands.

Walking every instruction during every fixed-point iteration made this very
expensive on large functions with many eligible edges. Instead, cache each
block's backward register transfer as `generated | (live_out & preserved)`.
Evaluate the existing instruction transfer on empty and all-register sets to
build the summary. This keeps the semantics of unused results, clobbers,
overlapping registers and tied reads in one place. Outgoing edge operands are
read after the terminator's results; block arguments define registers at block
entry. ARBITRARY edge values transfer nothing.

A predecessor worklist propagates these summaries without visiting instructions.
After a hoist, only the edge block and its predecessor need new summaries;
the CFG itself is unchanged. Each new solve starts from empty sets, rather
than the previous solution: after removing a use, a cycle could otherwise
keep a register live indefinitely. All blocks enter the worklist, including
loops without exits. The candidate order and hoisting decisions remain the same.

## What a good order saves

A branch to the block that comes next costs nothing:

- An unconditional jump to the next block is not emitted at all.
- A conditional branch falls through into its not-taken target. When the
  *taken* target is the next block instead, emission inverts the condition
  (`CCODE.NEGATED`) and branches to the other one, so either target can be
  the fall-through for `CONDITIONAL` terminators. `CONDITIONAL_FIXED`
  terminators cannot be inverted: only their not-taken target can fall
  through, and the instruction keeps its explicit taken target even when
  both targets coincide.
- Inline assembly that may jump (`ASM_GOTO`) falls through only into its
  default target; its other edges are jumps in its text, taken wherever
  their targets are.
- A conditional branch whose targets are both elsewhere needs a `jmp` behind
  it. When explicit successor probabilities favor the original not-taken
  edge, an invertible conditional branches directly to that target instead.
  The less probable path then executes the extra jump. Unknown or equal
  probabilities preserve the original direction. This final orientation
  happens after the existing loop rotation choices.

Every edge that does not fall through costs a taken branch, which the front
end pays for even when it is predicted. So the aim is to turn as many edges as
possible into fall-throughs, weighted by how often each is taken. For loops
that means rotation: a loop that closes with `je exit; jmp header` pays for
two branches per iteration, one that closes with `jne header` and falls out of
the loop pays for one.

## Cost calculation

Before layout, a cost model charges every unconditional jump its normal
instruction cost. `BLOCKS_LAYOUTED` signals that the stored order can be used
to discount jumps to the next block, handle conditionals whose targets
coincide, and count an extra jump when a conditional cannot fall through.
Fixed conditionals retain their instruction and may fall through only on the
not-taken edge. Target-specific implicit instructions, such as frame setup
and teardown, can be added to this estimate before emission. See
`analysis/README.md` for cost reporting in the x86 pipeline.

Layout changes the CFG; recompute block frequencies before taking a new cost
snapshot. Any later CFG or block-order mutation must clear `BLOCKS_LAYOUTED`
before rerunning layout. Running it again without such a change is a no-op.

## The algorithm

This is the greedy algorithm of libfirm's `be/beblocksched.c` (the ILP-based
one in the same file is not ported). It links blocks in pairs, `next` and
`prev`, one edge at a time, and places them afterwards. Join-order constraints
and loop compaction keep ordinary conditional regions and loops together.

1. **Empty blocks** (`forwarding_blocks()`). A block other than the entry
   whose only instruction is a `JUMP` is dropped, and a branch to it goes on to
   where its jump leads, following chains of such blocks. Edge arguments are
   composed along the chain and their use lists are updated. A block with
   additional operations or arguments used outside its outgoing edge stays,
   so forwarding does not erase a needed SSA definition. Operations that
   emit nothing and only pass state on (`NO_CODE`, one state read and one
   state write, no other result in use) do not count: the end of a stack
   object's lifetime, which frame layout has consumed by then, would
   otherwise keep a block that a conditional branch then reaches only to
   jump on. A bypassing edge passes the state such an operation reads
   (`forwarded_value()`), and the operation goes with the block. Its pseudo
   probes go to a neighbour that runs as often, if one does
   (doc/pseudo_probes.md). A ring of empty
   blocks stays, since it has nowhere else to go. After register allocation an
   edge carries no moves — every edge operand already sits in the register of
   the block argument it feeds — so such a block really does nothing.
   Unreachable blocks are also removed, disconnecting their operands and edges.
   The ABI exit is retained even for a function that never returns.

2. **Edge frequencies.** Only edges that can fall through are candidates;
   self-loops and edges to the entry or exit block are excluded. Every
   candidate gets the number of times it is
   taken per function entry, from `analysis/block_frequency.py`, capped so
   that infinite loops stay comparable. An edge that leaves a loop also gets
   an *exit penalty*: how much hotter the loop is than the edge. Making such
   an edge a fall-through places the exit right behind the loop, and that
   pays off most for the hottest loops.

3. **Linking**, in three runs over the edges. An edge links its source to its
   target only if the source has no `next` and the target no `prev` yet.

   1. *Jumps.* For every block its most frequent incoming edge, and only if
      the source ends in an unconditional jump. A jump that becomes a
      fall-through disappears entirely, which is the biggest saving there is,
      so these go first.
      Edges entering a deeper loop do not participate in this first choice:
      its latch must get a chance to precede the header before a preheader
      claims that slot. Many heuristic exits can otherwise make an actual
      loop backedge look colder than its one-time entry edge.
   2. *Loop exits*, prioritized by exit penalty. This run skips an exit if it
      has already linked one for the source's loop, and counts each selected
      exit for every loop it leaves on the way out. This is a preference,
      not a guarantee that every loop gets a fall-through exit; the other
      linking runs can also choose exits.
      It also skips the exit of a latch that the header branches to besides
      another member of the loop. Linked here, that exit would leave the
      latch falling out of the loop, and the header would fall into the
      latch rather than into the other member: in a byte search whose
      header tests a range and branches to a bit test for bytes inside it,
      such a byte would take three branches. Left to the next run, the
      latch links to the header, the header to the other member, and the
      latch goes above the header, as LLVM's `findBestLoopTop()` puts it;
      rotation can still cut the ring in front of the header and let the
      latch fall out of the loop. A loop around a call of the function
      itself keeps the exit, since it is not rotated.
   3. *Everything else*, most frequent first. The header's edge to such a
      latch waits while the latch leads back to the header: linked, it
      would close the ring and take the header's fall-through from its
      other successor, and rotation would cut one of the ring's links
      again anyway. Here a conditional branch may
      fall through into either target if it can be inverted. On a tie the
      not-taken target wins, so
      a branch keeps the sense it was selected with unless the frequencies say
      otherwise — instruction selection tends to make the likely path the
      fall-through. One exception: an edge into a block that emits nothing
      but a test of the value the branch tests goes first, the next step of
      an else-if ladder (see "Ties between the arms of a branch" below).

   Links may close a cycle. The most frequent edge of a loop is usually the
   back edge from the latch to the header, and linking it while the header
   already leads to the latch closes the loop into a ring.

4. **Placement.** A walk from the entry follows the links. Where a chain ends
   it continues with the most frequent successor that can be reached by
   fall-through and that nothing links to yet,
   and failing that with the hottest chain some placed block branches to,
   by the frequency of its first block, the one found first on a tie. That
   is LLVM's choice from its worklist (`selectBestCandidateBlock()`): a
   rarely taken branch to an error path is found early but placed after
   the hotter chains found later, rather than between them, where it would
   take up cache lines of the hot code and lengthen its branches.
   A loop header that linking put behind its own latch, while the header
   itself was linked to fall out of the loop, counts as starting a chain
   when the latch is not placed yet: the block in front of the loop takes
   the header's slot and the latch loses its link. Rotation (step 6) cuts
   the loop again once its members are ordered and may put the header
   first; without this the block in front of the loop had already fallen
   into its other successor, which then stayed between it and the loop. A
   scan loop's guard in folly's gallop search took its taken branch into
   the scan on every search and fell into the copy of its empty case; it
   now branches to the empty case and falls into the scan, as llc lays it
   out. A header linked to another member of its loop keeps its latch
   (`_latch_wants_top()`), and so does a header whose block in front has
   no other successor: that block has no other way to fall, and taking
   the header from the latch only reorders the loop around the jump that
   enters it, which in large functions moved loop nests the guard case
   never touches. Loop
   compaction (step 5) then keeps each loop's members together, so a cold
   member goes to the end of its loop rather than of the function. A ring
   is cut where the walk first reaches it: entering the
   loop `header -> body -> latch -> header` at the header cuts the link out of
   the header, and the loop is laid out `body, latch, header`. That is the
   rotation: the latch falls through into the header, the header's exit falls
   through out of the loop, and the one branch taken on every iteration is the
   header's branch back to the body. The walk reaches the loop through a jump
   to the header, which is taken once. Where the cut should go once the
   loop's order is final, step 6 decides.

5. **Loop compaction.** Build scope orders from the greedy order, processing
   innermost loops first and treating each as one member of its parent scope.
   A child contributes its first greedy position to its parent's order and
   the first and last blocks of its chosen layout to the parent's rotation.
   Flatten the nested orders once, after all rotations are decided.
   Keep all retained members of each loop contiguous. After a complete inner
   loop, prefer a remaining member whose first block is a fall-through successor
   of the loop's last block, unless the block greedy placement put in front of
   that member falls into it more often: an edge block holding the copies of
   a frequent exit falls into its join, while the inner loop's last block
   reaches the same join through a rare exit and only got there because the
   join was the loop's exit target. The other way round, a list walk's latch
   runs to the end of the list far more often than a rare found-key check
   falls into the join, and keeps the join. Otherwise
   preserve the scope order. This prevents
   an early exit chain from splitting the rest of a loop into a distant island.
   A block member that cannot fall into the member following it in greedy
   order takes a remaining member it can fall into instead, provided that
   member's greedy predecessor does not fall into it: after rotation a loop
   no longer starts with the block a branch in front of it enters, and the
   branch's other target, an early return say, can fill the slot behind it.
   Taking a member its greedy predecessor falls into would trade one
   fall-through for another on estimates alone; in huffbench that moved a
   loop's latch away from the inner loop exit that falls into it. Inner loops remain indivisible, and the function entry stays first.

   Exceptionally cold arms already at the end of greedy placement can stay out
   of compaction and rotation in natural innermost loops with a call on every
   completed iteration. A call block must dominate all backedges and all loop
   exits; a call present only on a recovery path is insufficient. Recursive
   call loops keep the existing policy. A broader version lengthened hot
   branches in arithmetic loops and failed the suite byte gate; the dated
   Mandel follow-up records that counterexample and the restricted policy.
   The eligible suffix contains only non-header loop
   members with frequency below one fifth of function entry. After all hot
   scopes are ordered, each arm returns just after the last hot member of its
   own loop, preserving its order among sibling arms. Inner cold suffixes go
   before outer ones when their insertion point agrees. Forwarded headers
   protect their resolved target, so outlining cannot remove every retained
   member of a loop. This prevents a rare
   recovery arm from becoming the rotated entry and forcing hot preheaders to
   jump into the middle. Keeping the arms beside their loop limits the distance
   of conditional branches to them. Headers, other cold blocks and non-loop
   suffixes keep the normal policy. No instructions or edges are duplicated.

6. **Rotation** (`_rotate_loop()`), part of compaction, of each loop as soon
   as its members are ordered, before its parent's members are. The loop's
   cyclic order stays; what is chosen is the cut, in front of one of its
   members. See the next section.

### Rotation

Placement cuts a ring where the walk first reaches it, and compaction may
move members around, so the cut is often not where it should be. The loop
from nsieve-bits shows what that costs. Its body tests a bit and, rarely,
clears it in an arm; the latch joins both:

```
body:   ...; btl; jae latch          latch:  add; cmp; ja exit
then:   xor; mov                     body:   ...; btl; jae latch
latch:  add; cmp; jbe body           then:   xor; mov; jmp latch
```

Cut in front of the body (left), every iteration that skips the arm takes
two branches, `jae` and `jbe`. Cut in front of the latch (right), the skip
is the back edge, the arm jumps back, and every iteration takes one branch.
The loop is now entered by a jump into its middle and left from its top,
both once per entry. ks's hottest list walk and sieve's middle loop have
the same shape.

LLVM gets this from `findBestLoopTop()`, which puts a latch above the header
when that gains fall-throughs, and with profile data from
`rotateLoopWithProfile()`, which prices every rotation of the loop's chain.
`_rotate_loop()` does the latter for every loop, from the estimated
frequencies. A cut makes the edge across it a taken branch, lets the new
last block fall out of the loop, and lets a block outside fall into the new
first block. Only the member tails next to the cut change their successor,
so each candidate costs O(1) against the cyclic total. The candidates are
ordered by:

1. the frequency of branches taken within the loop;
2. the frequency of branches taken into and out of it: the edge from the
   new last block out of the loop, minus the most frequent edge into the
   new first block from outside, which compaction of the parent may let
   fall through. A block that greedy placement put in front of another
   block outside the loop, one it can fall into, does not count: as a
   test in front of a loop that falls into the return skipping it, it
   jumps into the loop wherever the loop is cut, and the credit would
   keep the loop's last exit test off the back edge (libstdc++'s digit
   count in `std::to_string`). A block that can only fall into the loop
   keeps the credit: the probe of a hash table that falls into its scan
   of matching slots, which usually ends in the first round;
3. the frequency of conditional branches not taken, so that a `while` loop
   keeps its test at the bottom: `jmp test; body: ...; test: jcc body` takes
   as many branches as `test: jcc exit; body: ...; jmp test`, but executes
   one branch per iteration instead of two;
4. the frequency of the first block, which is entered by jumps only and so
   is what loop alignment pads;
5. the cut that keeps the greedy layout's fall-through exit at the end.

A conditional branch that falls into neither target counts both edges as
taken, the jump behind it included. Costs within a relative tolerance are
equal.

Rotation only cuts the ring; which member follows which is compaction's
choice, and compaction appends the members left over once no member falls
into another. That end is where the ring closes, so a leftover lands
between the member that falls into the first one, a latch into its header,
and the first one, and no cut lets the latch fall into the header.
`_close_ring()` moves the members behind the closing member, as they are,
to the boundary where the cyclic order keeps the most fall-through weight.
A loop around a jump table had its cases there, behind the latch: each case
jumped to the latch, which branched back to the dispatch, three taken
branches per round. Behind the indirect jump, which cannot fall through
anyway, they let the latch fall into the dispatch, and the round takes two.

The members go only to a boundary nothing falls across, and not when an
inner loop is among them. The fall-through weights promised more in two
of folly's loops and the cycles said otherwise: a string construction loop
whose one-character copy arm went next to the branch to it, at the cost of
that branch's other fall-through, lost on every string length the arm does
not copy; a gallop search whose nested search and scan loops went above the
outer header with the latch ran slower although it took fewer branches.

Putting branches within the loop first is a judgement about the estimates.
LLVM's static estimate (doc/branch_probability.md) gives each exiting branch
a probability of 1 in 32 to leave, so a loop with one exit is estimated to
run 32 times per entry, but one with twelve exits fewer than three times:
it would rather keep the entry's fall-through than one in the loop. (Before
the estimate was LLVM's, an exit had a tenth of another edge's weight: 11
iterations, and fewer than 1.5.) Rather than weigh a loop's entries against its
iterations with such numbers, rotation lets the iterations decide and uses
entries and exits only to break ties, like the linking runs, which let a
latch precede its header before the preheader may claim that slot. A loop
that really runs once or twice per entry can lose a jump per entry by this.

One such loop can be recognized: a loop around a call of the function
itself is entered once per call, so its entries are about as frequent as
its iterations. Ackermann's loop around its recursive call runs once or
twice per call, and queens' search loop eight times; rotated, each call
paid a jump into the loop and a taken exit, and both ran markedly slower
(as they do with llc, which rotates them). Such a loop keeps the greedy cut,
which enters and leaves it by falling through. `layout_blocks()` takes the
test for such a call from the target (`x86_calls_itself()`); without one,
every loop is rotated.

### Joins and profile data

[LLVM's MachineBlockPlacement](https://github.com/llvm/llvm-project/blob/main/llvm/lib/CodeGen/MachineBlockPlacement.cpp)
preserves CFG order unless edge probabilities strongly favor breaking
it. In a triangle, placing the join before the conditional arm adds a jump back
from that arm. In a diamond, placing the join before the other arm also risks
extra taken branches when the estimates are wrong.

Our greedy linker conservatively rejects a conditional forward edge to a join if another
predecessor remains between its source and target in reverse postorder, in the
same loop scope, unless the candidate carries more than `odds` times the
other edge's frequency. Backedges and loop exits
retain their separate policy. This covers nested triangles as well as diamonds;
strongly cold arms can still be outlined. It is a constraint on the existing
greedy algorithm, not a port of LLVM's full chain builder or tail duplication.

Two things hid such a triangle. Allocation leaves the copies an edge needs
in a block of its own, so a branch that bypasses the arm goes to that block
and only its jump reaches the join; the rule judges the branch, through the
block, against the join and lets the block's jump stand or fall with it. And
the join may be the header of a loop nested in the source's loop, entered
from the arm and straight from the test in front of it: folly's gallop
search narrows a range and ends in a linear scan, unless the range is short
from the start. On a frequency tie the scan went in front of the search,
behind the bypass's block; the search then jumped into the scan and the
scan jumped out over the search. Kept in order, the search falls into the
scan and the scan out of the loop.

A simple diamond needs one jump over a sibling arm whichever arm comes first.
For balanced diamonds, keep the more frequent arm next to the join and put the
other arm first, so the less frequent path pays for that jump. On a
frequency tie, the original not-taken arm wins the fall-through into the join.
This overrides reverse-postorder ties; blindly retaining that order can put a
jump after every recursive call in Ackermann. Both arms must have a single
incoming and outgoing edge, share the join's loop scope, and be the join's only
predecessors. A bias stronger than `odds` retains the outlining rule.
For more complex diamonds, unconditional join edges retain their greedy
frequency ordering: reverse postorder alone does not establish which sibling
arm should pay for the jump.

The odds are LLVM's (`getLayoutSuccessorProbThreshold()` and the backward
check of `hasBetterLayoutPredecessor()`, which for a threshold `T`
requires `edge × (1 − T) > other × T`):

| function | join | branch | `T` | odds |
|---|---|---|---|---|
| without profile | any | any | 80% (`StaticLikelyProb`) | 4 : 1 |
| profiled | any | without weights | 80% | 4 : 1 |
| profiled | a latch, the arm run more often than the loop is entered | weighted | 80% | 4 : 1 |
| profiled | other | weighted, to a triangle | 2/3 × 51/50 = 68% | 102 : 48 |
| profiled | other | weighted, any other | 51% (`ProfileLikelyProb`) | 51 : 49 |

A profiled function is one whose LLVM function carries a
`function_entry_count` above 0, which llvm2mir records as the `PROFILED`
property (`profiled` in the MIR function header); instruction selection
keeps it. LLVM's `Function::hasProfileData()` also accepts a count of 0,
but that is a function training never entered: PGO leaves its branches
without weights, and the 51% would act on the static estimate, the guesses
the 80% is there for. The path a workload takes only outside training
(a dictionary mode, an error path) keeps the static odds that way.

The same holds within a profiled function, branch by branch. PGO
annotates only the branches training reached; one it never reached, or
one a later pass built without weights (`!{!"unknown", !"pass"}`), has
the static estimate too. A weighted branch is one whose probabilities are
its own `!prof` weights (`profiled=true` beside them in MIR,
doc/branch_probability.md, "Where they live"), and only it gets the
profile odds. LLVM decides by the function alone. Weights that a pass
copied onto another branch, as loop peeling does, still look measured.

One kind of weight layout does not take as measured: a zero on a loop's
back edge, into the header of a loop around the branch (directly or through
a block that only jumps on), while another edge has some
(`estimate_zero_back_edges()` in mir/branch_probability.py, which
`layout_blocks()` calls first). The scan tests the targets of zero-weight
edges against the loop intervals. The loop vectorizer writes
`!{!"branch_weights", i32 1, i32 0}` on its loops from its own estimate, not
from what ran. For a vector loop that runs once per entry, as in fannkuch,
the zero is right, and the passes before layout keep it: edge moves sink
the loop's increments onto the back edge. For the scalar loop behind
runtime checks that fail, as in floyd-warshall, it is wrong, and that loop
runs every iteration. Taken at its word, emission puts the exit on the
conditional branch and the back edge on a jump, two branches per
iteration, and layout has no reason to keep the exit next to the loop. So
layout gives such a branch the static estimate, which favors the back edge,
and the branch is no longer a weighted one; emission then branches back on
the conditional branch. A wrong zero costs at most a jump out of a loop
that runs once, a right one a jump per iteration. Other zero weights keep
the profile: LLVM's `calcMetadataWeights()` ignores weights only when all
are zero, and keeps such a back edge's zero too; llc's single `jne` there
comes from its placement putting the exit next to the loop.

A branch to a triangle is one with two targets of which one is a
successor of the other.

The 80% guards against the static estimate: its probabilities are guesses
(doc/branch_probability.md), and a wrong guess at 70% would cost the
common path a jump. A profile measures them, so layout trusts it with
what the jumps actually cost. Outlining a diamond's arm saves the likely
path the jump over its sibling and costs the other one a jump back: it
pays above 50%. Outlining a triangle's arm makes the likely path fall
through instead of branching over the arm, and costs the arm a taken
branch to it and a jump back: it pays above two thirds. LLVM adds 2% to
both against noise, and so do we. A profile trained on another workload
than the one that runs can still misplace a join that the static rule
would have kept in line, as it does for llc.

A join that is its loop's latch, a block with an edge back to the header,
can keep its arms in the loop instead. Rotation can then put the latch
first and cut in front of it ("Rotation"): the edge that skips the arm
becomes the back edge, the arm falls through and branches back, and each
iteration takes one branch either way, at the price of a jump into the
loop and a taken exit per entry. Linking the skip edge as a fall-through
takes the arm out of the loop's ring instead: the loop is entered and left
by falling through, and the arm takes two more branches each time it runs.
Rotation itself puts branches within the loop first and cannot weigh the
two, since linking has decided the ring by then. So under a profile, a
latch keeps the 80% when the competing arm runs more often than its loop
is entered, twice as often for a diamond's arm, whose likely arm needs no
branch in the loop either way. LLVM weighs the same when it chooses the
loop's top before building its chain (`findBestLoopTop()`,
`FallThroughGains()`). A memo-clearing loop that decrements a reference
in a third of its many iterations keeps its arm; cpython's tuple unpacking,
three iterations per entry and an increment arm in a third of them, moves
the arm out, as llc does.

### Worked example

Shootout/sieve's middle and inner loops, before and after the port:

```
before                              after
.LBB0_4:                            .LBB0_6:
    leaq  main.flags(%rip), %rdx        leaq  main.flags(%rip), %rdx
    ...                                 ...
    je    .LBB0_16                      je    .LBB0_11
    ...                                 ...
.LBB0_13:                           .LBB0_9:
    ...                                 ...
    cmpq  $8193, %rdx                   cmpq  $8193, %rdx
    jb    .LBB0_15                      jb    .LBB0_9
    jmp   .LBB0_7                   .LBB0_10:
.LBB0_15:                               leal  1(%rcx), %ecx
    jmp   .LBB0_13                  .LBB0_11:
.LBB0_16:                               leaq  1(%rax), %rax
    jmp   .LBB0_8                       cmpq  $8193, %rax
                                        jne   .LBB0_6
```

The trampoline blocks `.LBB0_15`/`.LBB0_16` are forwarded away, the inner loop
closes with a single `jb` and falls out into its exit, and the middle loop
closes with `jne`.

### How frequencies are counted

libfirm computes edge frequencies on the CFG as critical edge splitting left
it: there every edge either enters a block with a single predecessor or
leaves one with a single successor, so the edge's frequency is that block's.
`BlockFrequencyInfo.edge_frequency()` gives the same numbers directly. Both
derive from the same branch probabilities, so neither makes the layout
independent of them.

## Differences from libfirm

- libfirm removes an empty block only if it has a single predecessor, because
  a block there can carry only one label. Here a label is just a name, so any
  block that is empty but for its jump goes.
- libfirm recognizes a loop exit only when the exit's target has a single
  predecessor (and, since it removes empty blocks after collecting the edges,
  only when that target is not an empty split block). Here every edge from a
  deeper to a shallower loop counts.
- libfirm breaks ties by node number; here ties go to the earlier block in
  reverse postorder and, within a conditional branch, to the not-taken edge.

## Loop alignment

Once the order is fixed, `_align_loop_blocks()` marks blocks for alignment
(`MIBlockProperties.alignment`, see `mir/mifunction.py`), and the emitter puts
`.p2align` with `nop` padding in front of them. `layout_blocks()` takes the
alignment as an argument; `cg_test.py` passes the x86 policy's
`loop_alignment` (`x86/policy.py`): 16 bytes as llc's `X86TargetLowering`
prefers for every CPU, none in a function optimized for size. The rule starts
from LLVM's `MachineBlockPlacement::alignBlocks()`, with an additional limit
on executed padding. A block is aligned when

- it is in a loop, and is not the entry;
- no profile calls it cold (doc/cold_code.md);
- it runs at least a fifth as often as the entry, and at least a fifth as
  often as its loop's header;
- its layout predecessor does not fall into it, or that fall-through edge
  carries at most a fifth of the block's visits and runs at most once per
  function entry, according to the estimated edge frequencies; or it is the
  header of an innermost loop that runs at least eight times for each
  fall-through into it (`_PADDED_ITERATIONS`).

The last condition keeps the padding off hot paths: in front of a block that
is reached by jumps the `nop`s never run. That is why the rule looks at every
block rather than at loop headers only. After loop rotation the block that a
back edge enters is often the latch, and the header is the one the latch falls
into. A loop entered once through a fall-through and then through its back
edge gets aligned too; the padding runs once. For nested loops, comparing
fall-through traffic only with the target's frequency is insufficient: an
inner loop's back edges may dominate while its entry still runs on every
outer iteration. The per-function-entry limit rejects padding on those
frequent fall-through paths without adding jumps or changing block order.
These are heuristic frequencies, not a guarantee about runtime counts.

The per-entry limit came from ks, whose list walks ran their padding 346M
times; it also left the inner loops of sieve, entered by falling through
once per outer iteration, unaligned where llc aligns them. An innermost
loop's header that runs eight times or more per fall-through gets its
padding back: the nops then cost at most an eighth of an instruction per
iteration. Rotation had meanwhile turned ks's walks into loops entered by
jumps, and measured over code positions sieve gained and nothing else moved
(`doc/benchmark_log.md`, 2026-10-13). The threshold is the single value
measured, not a tuned one.

The hope was predictability. Where the branches of a hot loop land matters
to the branch predictor and to fetch, and small benchmarks move by a fifth
of their time when unrelated changes shift their code by a few bytes
(the sieve placement control in doc/benchmark_log.md). Averaged over code
positions, though, alignment turned out neutral on most benchmarks and a
loss on one; it does not remove the spread either, since calls, returns and
the branches inside a loop still land wherever they do. Whether to restrict
it further or leave it off is open. Measurements are in
`doc/benchmark_log.md`.

A loop of a few instructions can still straddle a 64-byte line at 16-byte
alignment: one of 17 bytes that starts 48 bytes into a line has its last
byte in the next one. On Intel's recent cores such a loop costs a cycle
more per iteration, as its instructions come from two lines of the decoded
cache; yacr2's `Maze3` scans a column in a loop of six instructions and 17
bytes, and at one of four code positions runs a quarter slower, with llc as
much as with us. So the first block of an innermost loop gets the target's
`small_loop_alignment` instead, 32 bytes on x86, where its padding runs at
most once per function entry, the loop's blocks come in a row, call
nothing (a call leaves the line anyway) and hold at most eight
instructions (`_SMALL_LOOP_INSTRUCTIONS`, about four bytes
each, no byte sizes being known before emission): a loop of 32 bytes or
fewer at a 32-byte boundary never crosses a 64-byte one. The padding
grows by up to 16 bytes in front of a block that is entered by a jump.
The header of an inner loop aligned only for running eight times per
fall-through keeps 16 bytes: its padding runs on every outer iteration,
and with 32 bytes there the nops McGill's chomp, sieve and Adobe's
functionobjects ran outweighed what the alignment saved
(`doc/benchmark_log.md`, 2026-11-06). llc keeps 16 bytes for every CPU.

The assembler pads with a few long `nop`s: the directive has no fill byte,
since `0x90` would make it up to 15 single-byte ones, and a fall-through
into an aligned block executes them.

For frequently entered single-block innermost loops, the target may supply
conservative encoded-byte bounds through `layout_blocks(loop_size=...)`.
Only a header already admitted by the hotness and eight-iteration padding
amortization gates is considered. Its exit must fall through and its other
edge must be a self-backedge; removed forwarding blocks do not count as
members. If the lower bound exceeds the ordinary alignment and the upper
bound fits the stronger alignment, the header takes the stronger alignment.
This protects intermediate-sized loops without padding loops that already
fit the smaller boundary, or guessing that a large loop will fit.

The x86 bounds in `x86/loop_alignment.py` deliberately cover only a subset
of scalar operations. They include the worst-case SIB and displacement,
a segment override, EVEX promotion, and the short local backedge. Unknown
forms retain the existing policy. Integer-to-float conversions, calls and
operations that may acquire a false-dependency breaker are not modeled.
The policy changes the loop boundary, not global function padding: linked
loop addresses, executed padding and total code size are the validation
criteria. A short loop that starts at either half of a fetch line stays
inside that line when its byte bound fits the half-line alignment.

LLVM has two other mechanisms that we leave out. `-x86-branches-within-32B-
boundaries` pads in the assembler so that no jump crosses or ends at a
32-byte boundary, a workaround for a microcode update on Skylake-family
cores. It is off by default, and in the fib2 experiment it did not help.
`X86PadShortFunction` pads short functions for the original Atom.

### Line runs

The rules above decide by instruction counts and rounds, without bytes, and
an alignment pads whether or not the loop would cross a line. So a hot loop
of 33 to 64 bytes at 16-byte alignment crosses or not by where the code
before it ends, and that changes from build to build: CPython's
`scanstring_unicode` scans in a loop of 58 bytes that one build placed 32
bytes into a line and the next at its start, and the unpack-tuple copy loop
of 32 bytes, entered by falling through and running seven rounds, crossed
after an unrelated change made the code before it smaller. On recent Intel
cores the crossing costs a fetch line a round (the frontend counters said
as much; `doc/benchmark_log.md`, 2026-12-02).

Layout cannot know where a loop begins, but the assembler can.
`_mark_line_runs()` records on the first placed block of each hot innermost
loop the number of blocks in its row up to the last one that branches back
to the first, where the cycle ends (`MIBlockProperties.line_run`,
`line_run=N` in MIR); a side path placed behind it, which jumps back in,
does not count. The loop is marked where

- its header runs at least a fifth as often as the entry;
- its blocks start a row, and those that run at least a fifth as often as
  the header are all in it;
- nothing in the row calls;
- it runs at least five rounds for each fall-through into the row
  (`_LINE_RUN_ROUNDS`), bounding the cost of entering the row relative
  to the cost of the loop. LLVM's loop alignment uses the same bound
  on fall-through frequency.

Emission writes the row to a buffer, estimates the bytes S up to its last
branch back to the first block from that text (`x86/instruction_length.py`;
the jump out of the loop behind that branch does not run each round), and
puts `.p2align 6,,K` with
K = (S - 1) % 64 behind the block's own alignment: the assembler pads to the
next 64-byte line only where that takes at most K bytes, which is exactly
where the row would otherwise take one more line than ceil(S / 64). Rows
that fit their alignment (S at most the alignment), rows of more than two
lines and rows holding an alignment of their own get nothing. The estimate
is the sum of simple per-instruction lengths, exact on almost all
instructions and one byte long on two-byte VEX prefixes; an error costs
only padding that was not needed or a crossing left in place, so it needs
no bounds. If up to three preceding fall-through blocks have an entry
reached only by branches, emission can put the fetch-line directive
there instead. This requires the prefix, the row and the worst-case
padding of the row's ordinary alignment to fit in the same number of
lines as the row itself. The row's ordinary alignment stays in place.

Otherwise, a fall-through path into a row with an alignment of its own
would run the directive's padding. By default emission then drops the
directive (below); with the entry jump on, it puts a jump to the row's
entry label before both alignment directives. Taken entries and backedges
already target the label. The entry jump costs one instruction even if the
assembler needs no padding at that address. A row without an alignment of
its own pads only where it would cross one more line, by at most K bytes:
with K = 17, in 47 of the 64 positions it does not pad at all, and a jump
there would go to the next instruction. A fall-through into such a row
runs the padding instead.

By default (`X86Policy.line_run_entry_jump` = -1) a row with an
alignment of its own that is entered by falling through has neither: it
drops the fetch-line directive and keeps only its own alignment, padding
as llc does, so no entry jumps over padding and such a row may cross one
more line. Rows entered only by branches and rows without an alignment
of their own keep it. The entry jump is a taken branch on every entry,
written before the address is known: where the padding really is a few
bytes, which only the assembler knows, it cannot pay for itself, and on
folly the line a row may cross by falling through cost less than the
jumps did (doc/benchmark_log.md).

`--line-run-entry-jump=MIN` restores the entry jump where the directive
can add at least MIN bytes beyond the block's own alignment A, falling
through the padding elsewhere. Behind A the directive pads 0 bytes or a
multiple of A, so it can add at most K - K % A; with 1, a directive that
can add nothing goes, as does its jump, which would skip only the
ordinary alignment that every other aligned loop falls through. 0 keeps
every directive and its jump. `--line-run-rounds=N` replaces the five
rounds per fall-through. The static estimate gives a loop with one exit
about 32 rounds and a search loop that leaves on any of three tests
about 11, so with the entry jump on, a bound between them keeps it off
loops whose trip count the IR does not say. That is where a hot entry
into a short loop pays the most: an outer loop around a search that
usually stops at once. A profile gives the real rounds.

Tried and dropped (`68f6542a` on branch `claude_3_ii3`, reverted there by
`2d9cf45a`): jumping only where a fall-through would run 16 bytes of padding
or more on average. Where the code before the row ends is unknown, the own
alignment A pads (A - 1) / 2 bytes on average, and the directive then
starts at each multiple of A in the line alike; behind a 16-byte alignment
with K below 32 that is 11.5 bytes, and the entry fell through. It was meant
for Folly's `stdfind_scalar` json loop, entered by a jump over 13 bytes of
ordinary alignment in a work report's binary. In ours the same loop
landed where the directive added 16 more, and the fall-through ran 29
bytes of nops, slower than the jump; the same assembly with only that jump
turned into a nop, at unchanged addresses, was as slow. An average cannot
see where the code lands, and a bound on the expected padding moves
neither way reliably (`doc/benchmark_log.md`, 2026-12-07).

## History

The first version was plain Pettis–Hansen chaining in one run over all edges,
which refused links that would close a cycle and placed the chains in reverse
postorder. It rotated sieve's loops only because the chains happened to line
up, and it had no notion of loop exits. The libfirm algorithm gets rotation
from allowing rings and cutting them during placement, and gives loop exits
their own linking phase to encourage fall-through out of loops.
Where the ring was cut stayed up to the walk, though, and loops whose body
skips an arm took two branches per iteration on the common path; choosing
the cut by cost (step 6) came later.

## Ideas

- **Bounded padding.** LLVM can cap the bytes spent on one alignment
  (`getMaxPermittedBytesForAlignment`, 0 on x86). A cap would matter for
  alignments beyond 16 bytes or when padding runs on a fall-through.
- **Cold code at the end.** The walk takes the hottest pending chain next,
  but a chain still extends into a cold fall-through successor. Exceptionally
  cold arms of qualifying innermost call loops already outlined by greedy
  placement are now attached after their loop's hot members, outside rotation.
  Other blocks with low
  frequency — error paths, the `abort` after a failed check — could go
  after everything hot of the function. LLVM keeps them in their loop too
  unless it has profile data (`collectLoopBlockSet()`).
- **Ties between the arms of a branch.** On equal estimates the not-taken
  edge wins: the false successor of the IR branch, since instruction
  selection branches to the true one. LLVM's `selectBestSuccessor()` keeps
  the first successor on a tie, the IR branch's true target, so where
  InstCombine left the sense of a test is what decides. Neither order is
  right in general. Tests of single bits, which the static estimate gives
  50:50 (LLVM's zero heuristic skips one-bit masks), make the tie common in
  else-if ladders on flags, and there the not-taken rule falls into every
  body: sqlite3VdbeExec's `opcodeProperty` tests took six branches per
  dispatch where llc takes two. A tie therefore first lets fall through an
  edge into a block that emits nothing but a test of the value the source's
  branch tests (`LayoutTies.LADDERS`, the target's `tested_value`, on x86
  `TEST reg, imm`); otherwise the not-taken edge wins as before. Ties to
  the taken edge everywhere (`--layout-ties=taken`, and with diamonds
  `taken-diamonds`, the 2026-10-28 experiment) fix the ladder too but are a
  coin flip elsewhere: patternCompare's inner loop then lets its rare
  multi-byte arm fall through and takes three branches per iteration
  instead of one. `--layout-ties=not-taken` selects the rule without the
  ladder exception. Layout changes like these are judged by taken branches
  and cycles; executed instruction counts barely see them
  (`doc/benchmark_log.md`, 2026-11-30).
- **Layout-aware tail duplication.** Duplication after layout copies a
  small block only where layout already left a jump to it. Deciding the
  copies while linking, as LLVM's `MachineBlockPlacement` does, could also
  pick the fall-through that a copy makes possible.
- **The ILP formulation** in libfirm's file finds the optimum and could serve
  as a yardstick for the greedy result on the benchmarks.

## Tests

- `test/unit/test_block_layout.py`: rotation, forwarding, rings of empty
  blocks, nested triangles, diamonds, strongly cold arms, loops with many
  exits, preferred loop exits, fixed conditional branches, loop alignment
  and its MIR syntax (`align=16` and `line_run=N` after the block
  arguments), and 100 random
  CFGs checked for every block being placed exactly once.
- `test/x86/frame_layout/loop_rotation.mi` runs layout alone on loops that
  skip an arm, reduced from nsieve-bits, ks and sieve, and
  `loop_rotation_asm.mi` shows their assembly.
- `test/x86/frame_layout/profiled_layout_asm.mi`: diamonds and triangles
  with the same weights in profiled and unprofiled functions, and a
  triangle joining at a loop latch.
- `test/x86/frame_layout/zero_back_edge_asm.mi`: floyd-warshall's scalar
  loop behind a runtime check, whose back edge weighs zero, branches back
  on its conditional branch; `test/unit/test_mir_branch_probability.py`
  checks that only such zeros take the estimate.
- `test/x86/emit/line_run_asm.mi`: the line run directive, and loops that
  fit their alignment, call, or run too few rounds per fall-through;
  `line_run_entry_asm.mi` and `line_run_rounds_asm.mi` the two experiments;
  `test/x86/arith/repeated_adds_asm.mi` a directive that could add nothing
  behind a 16-byte alignment, gone with its jump;
  `test/unit/test_instruction_length.py` the length estimate.
- `test/x86/frame_layout/unreachable_asm.mi` and the other `*_asm.mi` tests
  show the layout in the emitted assembly; `lifetime_forwarding_asm.mi`
  forwarding past the end of a lifetime.

Join-register coalescing also affects the graph this pass sees. A split
bypass containing an edge copy remains a real block and can hide the
triangle from the forward-join rule. When allocation gives the incoming
definition the join argument's register, the bypass becomes a forwarding
block; layout sees the triangle and keeps its arm inline, emitting the
inverted branch over it. This needs no separate target layout exception.
