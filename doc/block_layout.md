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
layout removes.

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
`prev`, one edge at a time, and places them afterwards.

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
closes with `jne`. Across the 14 benchmarks that compile completely, this took
the number of `jmp` instructions from 61 to 41 and the jump-only blocks from 14
to 0.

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

## History

The first version was plain Pettis–Hansen chaining in one run over all edges,
which refused links that would close a cycle and placed the chains in reverse
postorder. It rotated sieve's loops only because the chains happened to line
up, and it had no notion of loop exits. The libfirm algorithm gets rotation
from allowing rings and cutting them during placement, and gives loop exits
their own linking phase to encourage fall-through out of loops.

## Ideas

- **Loop alignment.** We align only functions. `TODO.md` ("Code placement
  makes timings unreliable") shows sieve's time moving by 20% with three bytes
  in front of its loops, through branch misses. llc emits `.p2align 4` before
  loop headers; layout knows the loops and could mark headers to align,
  perhaps only hot ones.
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
  blocks, preferred loop exits, fixed conditional branches, and 100 random
  CFGs checked for every block being placed exactly once.
- `test/cg.unreachable.t` and the other `cg.*.t` tests show the layout in the
  emitted assembly.
