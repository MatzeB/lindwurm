# Code placement

Code placement decides which block each operation belongs in. It runs as
`place_operations()` (`ir_opt/placement.py`) between critical edge splitting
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
best block that is still above all uses. Nothing is duplicated.

1. **Hoist** (`_hoist()`). Every operation that is not pinned moves to the
   deepest block, in the dominator tree, among the blocks defining its
   operands. The definitions all dominate the operation, so they lie on one
   path of the tree and the deepest of them is well defined. An operation
   without operands goes to the entry. Definitions are visited before their
   users, so each operation sees its operands already hoisted.

2. **CSE** (`cse_function()`, see `doc/cse.md`). Operations with the same
   opcode, properties and operands have now been hoisted into the same block,
   wherever they came from, so this is the moment to find every common
   subexpression of the function. It is the only place CSE runs.

3. **Sink** (`_sink()`). Users are visited before definitions. The lowest
   block an operation may be in is the nearest common dominator of the blocks
   of its uses, where a use by an edge operand counts in the source block of
   the edge. Every block on the tree path from where the operation is now down
   to that one is legal; it goes to the one with the lowest block frequency
   (`analysis/block_frequency.py`), the lowest one on a tie. An operation
   nothing uses is removed.

Critical edges are split before placement, so an edge from a block with
several successors to one with several predecessors starts in a block of its
own. A value used only on such an edge counts in that edge block and sinks
into it. In `test/queens.ll` the next value of the innermost loop counter,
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

### What is pinned

`_is_pinned()` keeps an operation where it is if

- it is a terminator, or not a machine instruction (`AnyState`);
- it has a state operand or result. Every block has a state argument of its
  own, which confines such an operation to its block anyway, and whatever
  orders against memory, may trap (integer division threads state) or has an
  effect must not run on paths it was not on;
- it reads an unspillable register, such as a flags register. That value
  cannot follow it across a block boundary;
- it is `UNSCHEDULED` (`mir/traits.py`), without a position of its own:
  frame setup, and `IMPLICIT_DEF`, one per register class in the start
  block. That is never live, so it costs nothing there, and sinking it would
  only make copies of it.

An operation that *defines* an unspillable register its users read goes to
the nearest common dominator of all its uses, whatever that block costs: its
users are pinned, and otherwise the scheduler has to recompute the value for
a user in another block, through a hook the target provides (see
`doc/cse.md`).

## Guarantees

The MIR verifier checks that every definition dominates its uses (edge
operands included), and once a function is scheduled, that it comes before
them within a block. That check came with this pass, as the property it could
break; it found at once that the allocator placed spill stores in front of
the `AnyState` they read.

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
- **Duplication.** Something rematerializable could be copied into each
  branch instead of sinking only to their common dominator, where it is dead
  on the other paths.
- **Constants where they are used.** Instruction selection still makes
  constants and addresses in the entry block; it no longer has to for CSE.
- **`AnyState` operations.** A load whose only tie to the state is `AnyState`
  could move like a pure one.
- **Consumers of unspillable registers** are pinned; they could move together
  with the operation that feeds them.

## Tests

- `test/cg.placement.t` with `test/placement.ll`: sinking into one branch,
  a common subexpression of two branches, a loop invariant, and a guarded
  division that must stay put.
- `test/unit/test_verify_dominance.py`: the dominance check of the verifier,
  and placement plus scheduling keeping dominance.
