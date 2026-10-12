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
its loop both copy the parameter into RAX.

Just before layout, `x86_duplicate_return_blocks()` copies return blocks of
at most two instructions, epilogue included, into the blocks that jump to
them (doc/tail_duplication.md), so layout has fewer jumps to arrange.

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
- A conditional branch whose targets are both elsewhere needs a `jmp` behind
  it.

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
   so forwarding does not erase a needed SSA definition. A ring of empty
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
   3. *Everything else*, most frequent first. Here a conditional branch may
      fall through into either target if it can be inverted. On a tie the
      not-taken target wins, so
      a branch keeps the sense it was selected with unless the frequencies say
      otherwise — instruction selection tends to make the likely path the
      fall-through.

   Links may close a cycle. The most frequent edge of a loop is usually the
   back edge from the latch to the header, and linking it while the header
   already leads to the latch closes the loop into a ring.

4. **Placement.** A walk from the entry follows the links. Where a chain ends
   it continues with the most frequent successor that can be reached by
   fall-through and that nothing links to yet,
   and failing that with the oldest chain some placed block branches to (a
   FIFO worklist). A ring is cut where the walk first reaches it: entering the
   loop `header -> body -> latch -> header` at the header cuts the link out of
   the header, and the loop is laid out `body, latch, header`. That is the
   rotation: the latch falls through into the header, the header's exit falls
   through out of the loop, and the one branch taken on every iteration is the
   header's branch back to the body. The walk reaches the loop through a jump
   to the header, which is taken once.

5. **Loop compaction.** Build scope orders from the greedy order, processing
   innermost loops first and treating each as one member of its parent scope.
   Keep all retained members of each loop contiguous. After a complete inner
   loop, prefer a remaining member whose first block is a fall-through successor
   of the loop's last block. Otherwise preserve the scope order. This prevents
   an early exit chain from splitting the rest of a loop into a distant island.
   Rotate whole scope members to keep the greedy layout's selected fall-through
   exit at the end of the compacted loop; otherwise inserting an outlined arm
   after that exit can reintroduce a jump on every iteration. Inner loops remain
   indivisible, and the function entry stays first.

### Joins without profile information

[LLVM's MachineBlockPlacement](https://github.com/llvm/llvm-project/blob/main/llvm/lib/CodeGen/MachineBlockPlacement.cpp)
preserves CFG order unless estimated edge probabilities strongly favor breaking
it. In a triangle, placing the join before the conditional arm adds a jump back
from that arm. In a diamond, placing the join before the other arm also risks
extra taken branches when the estimates are wrong.

Our greedy linker conservatively rejects a conditional forward edge to a join if another
predecessor remains between its source and target in reverse postorder, in the
same loop scope, unless the candidate carries more than four times the other
edge's frequency (the static 80% bias used by LLVM). Backedges and loop exits
retain their separate policy. This covers nested triangles as well as diamonds;
strongly cold arms can still be outlined. It is a constraint on the existing
greedy algorithm, not a port of LLVM's full chain builder or tail duplication.

A simple diamond needs one jump over a sibling arm whichever arm comes first.
For balanced diamonds, keep the more frequent arm next to the join and put the
other arm first, so the less frequent path pays for that jump. On an estimated
frequency tie, the original not-taken arm wins the fall-through into the join.
This overrides reverse-postorder ties; blindly retaining that order can put a
jump after every recursive call in Ackermann. Both arms must have a single
incoming and outgoing edge, share the join's loop scope, and be the join's only
predecessors. A bias stronger than four to one retains the outlining rule.
For more complex diamonds, unconditional join edges retain their greedy
frequency ordering: reverse postorder alone does not establish which sibling
arm should pay for the jump.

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
- it runs at least a fifth as often as the entry, and at least a fifth as
  often as its loop's header;
- its layout predecessor does not fall into it, or that fall-through edge
  carries at most a fifth of the block's visits and runs at most once per
  function entry, according to the estimated edge frequencies.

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

The hope was predictability. Where the branches of a hot loop land matters
to the branch predictor and to fetch, and small benchmarks move by a fifth
of their time when unrelated changes shift their code by a few bytes
(`TODO.md`, "Code placement makes timings unreliable"). Averaged over code
positions, though, alignment turned out neutral on most benchmarks and a
loss on one; it does not remove the spread either, since calls, returns and
the branches inside a loop still land wherever they do. Whether to restrict
it further or leave it off is open. Measurements are in
`doc/benchmark_log.md`.

The assembler pads with a few long `nop`s: the directive has no fill byte,
since `0x90` would make it up to 15 single-byte ones, and a fall-through
into an aligned block executes them.

LLVM has two other mechanisms that we leave out. `-x86-branches-within-32B-
boundaries` pads in the assembler so that no jump crosses or ends at a
32-byte boundary, a workaround for a microcode update on Skylake-family
cores. It is off by default, and in the fib2 experiment it did not help.
`X86PadShortFunction` pads short functions for the original Atom.

## History

The first version was plain Pettis–Hansen chaining in one run over all edges,
which refused links that would close a cycle and placed the chains in reverse
postorder. It rotated sieve's loops only because the chains happened to line
up, and it had no notion of loop exits. The libfirm algorithm gets rotation
from allowing rings and cutting them during placement, and gives loop exits
their own linking phase to encourage fall-through out of loops.

## Ideas

- **Bounded padding.** LLVM can cap the bytes spent on one alignment
  (`getMaxPermittedBytesForAlignment`, 0 on x86). A cap would matter for
  alignments beyond 16 bytes or when padding runs on a fall-through.
- **Cold code at the end.** Blocks with low frequency — error paths, the
  `abort` after a failed check — could go after everything hot rather than
  where the walk happens to reach them.
- **Tail duplication.** A small block with several predecessors that end in
  jumps (a shared return, for instance) could be copied into each of them to
  save the jumps.
- **Threading non-empty blocks.** A block holding a single cheap instruction
  and a jump is not forwarded today.
- **The ILP formulation** in libfirm's file finds the optimum and could serve
  as a yardstick for the greedy result on the benchmarks.

## Tests

- `test/unit/test_block_layout.py`: rotation, forwarding, rings of empty
  blocks, nested triangles, diamonds, strongly cold arms, loops with many
  exits, preferred loop exits, fixed conditional branches, loop alignment
  and its MIR syntax (`align=16` after the block arguments), and 100 random
  CFGs checked for every block being placed exactly once.
- `test/x86/frame_layout/cg.unreachable.t` and the other `cg.*.t` tests show the layout in the
  emitted assembly.

Join-register coalescing also affects the graph this pass sees. A split
bypass containing an edge copy remains a real block and can hide the
triangle from the forward-join rule. When allocation gives the incoming
definition the join argument's register, the bypass becomes a forwarding
block; layout sees the triangle and keeps its arm inline, emitting the
inverted branch over it. This needs no separate target layout exception.
