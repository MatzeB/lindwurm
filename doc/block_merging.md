# Block merging

`scheduler/block_merging.py` keeps one copy of blocks that emit the same
instructions and lead to the same blocks, as the first step of LLVM's
BranchFolder (`HashEndOfMBB`, tail merging of whole blocks) does. Its
interface is documented at the top of the module; this document covers
where the copies come from, why merging is free, where it runs and what is
left.

## Where equal blocks come from

- **Edges into a join.** Splitting critical edges gives every branch into a
  join a block of its own, which holds what that edge has to bring: a
  constant the join's argument takes on this path, the reloads and copies
  that put values where the join wants them. Checks that all leave with the
  same error code, or a state machine whose cases all go back to one
  dispatch block from the same registers, get as many equal edge blocks as
  they have branches.
- **Returns copied before allocation** ([tail duplication](tail_duplication.md)).
  A return of up to three instructions is copied into every predecessor
  that jumps to it, and each copy later gets the epilogue. Where the
  predecessors are such edge blocks, and bring the same value, the copies
  are equal from their first instruction to the `ret`.
- **Traps and calls that do not return**, which source code repeats after
  every check.

## Why it costs nothing

A predecessor reaches the kept block the way it reached its own copy: by a
taken branch, or by falling through if layout puts it there. No path gets a
jump it did not have, and at most one of the copies could have been a
fall-through target before, as now. The instructions that run are the same;
what goes is the bytes of the other copies, and with them branch targets
that the predictor and the instruction cache had to hold apart.

## What "the same" means

After register allocation every value has its register, and an edge passes
values that already sit where the successor's arguments expect them. So two
blocks emit the same text when their operations pair up with equal opcodes
and properties (immediates, addresses, conditions, operand constraints),
equal result registers, and operands that are either the results of the
paired operations before them or values from outside the blocks in the same
home: the same register and subregister, the contents of the same stack
object, or the memory state. The terminators lead to the same blocks and
pass values from the same homes.

The MIR stays in SSA form. Where the two blocks read different values from
one home, the kept block gets an argument in that home, and every
predecessor passes the value it has there: the predecessors of the kept
block the one it read, those of the removed block the other. A value both
read needs nothing; it dominates the predecessors of both.

What the instructions do not show has to agree as well, and the target says
what that is (`entry_states`). On x86 it is the unwinder's description
(`unwind_entry_states()` of x86/unwind.py): the distance of RSP and RBP from
the CFA, and where the callers' values of the callee-saved registers are.
Two traps behind different saves emit the same call, but one row of call
frame information cannot describe both. Blocks that end in a return undo
the frame with their own instructions and differ there if their frames do;
the check matters for blocks that never get that far.

The trap behind the never-taken exit of an infinite loop
([infinite loops](infinite_loops.md)) stays the block of its own that the
exit needs. Two loops in one function have two such traps that look alike;
neither is emitted, so there is nothing to save.

## Where it runs

Once, after the late return duplication and `vzeroupper` insertion, in
front of block layout: every instruction that will be emitted is in place,
and layout places the merged block for all its predecessors. Merging
repeats within the pass until nothing changes, since blocks that jumped to
two merged blocks may now be equal themselves.

`cg_test.py --no-merge-blocks` and `X86Policy.merge_blocks` turn it off.

## What is left

- **Common tails.** Blocks that differ in their first instructions and end
  in the same ones, such as two exits that store different values and then
  run the same epilogue, stay apart. LLVM's tail merging splits such blocks
  at the common suffix; that adds a jump to all but one path, so it wants a
  frequency below which the bytes are worth more than the jump.
- **The order of independent instructions.** Two epilogues that restore the
  same registers in different orders are different text. A canonical order
  for restores would make more exits equal.
- **States that differ but agree enough.** Two blocks merge only when the
  unwinder's states at their tops are equal. Where one path merely knows a
  second location of a register, the common part would describe both.
