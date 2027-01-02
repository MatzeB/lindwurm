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

## Control transfers and code size

A switch retains its indirect transfer when several entries share one
block, and a conditional can lose its branch entirely. Other
predecessors still reach the chosen block by a taken branch or a
fall-through. If two predecessors previously fell through into separate
copies, layout can put the shared block after only one of them. The
other path then needs a jump. Sharing saves the bytes of the other
copies and the branch targets that the predictor and instruction cache
would otherwise hold apart.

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

Two cases from one jump table can share a block. When both edges
carry the same register, stack and state homes, the table keeps its
entries and both case indices refer to one successor slot. The surviving
edge gets the sum of the old slot probabilities. A conditional with two
such edges becomes an unconditional jump, and the compare that only it
read goes, and so on for what only that read, where nothing else reads the
flags and nothing has an effect (`has_effect()` of mir/dead_code.py). This
also works for compare and bit-test branches selected from a switch. Computed gotos, asm-goto and
exception or abnormal edges keep their target identity and edge count.

The MIR stays in SSA form. Where the two blocks read different values from
one home, the kept block gets an argument in that home, and every
predecessor passes the value it has there: the predecessors of the kept
block the one it read, those of the removed block the other. A value both
read needs nothing; it dominates the predecessors of both. Neither do two
`ARBITRARY` instances without a register, uncommitted when the allocator
ran: either read takes any bits, so the kept block reads its own, and an
argument for them would need a register they never got. A tail that moves
such a read away from its instance's block gets an instance of its own
(`localize_unallocated_arbitrary()`, doc/arbitrary_and_undef.md); one
nothing reads any more goes.

After frame lowering, equivalent stores can each define a different
private stack object assigned to the same physical frame storage. The
stores must have the same opcode, concrete address and operand homes, so
they write the same number of bytes at the same displacement. The objects
must have the same frame offset and extent, and their addresses must stay
private. Each differently named contents value has to be defined by its
matched store and read only within its own block. A read of incoming
contents from different logical slots still prevents merging, even at one
physical offset. Reads of the same logical object use the existing
edge-specific SSA values. The correspondence between stack objects must
be one to one across all operands, results and outgoing values of the
matched code.

The chosen block keeps its original stack SSA identity, and the frame
keeps all laid-out objects. Memory disambiguation and stack coloring have
already run. Their results remain valid because the merge keeps access
order and the same physical bytes on each path. The unwind check compares
the physical frame/register state at entry, and CFI after layout reads
the same register homes and concrete displacements. Current debug
emission records the subprogram and variables, without stack slot
locations. There is no slot renumbering or frame compaction in this pass.

What the instructions do not show has to agree as well, and the target says
what that is (`entry_states`). On x86 it is the unwinder's description
(`unwind_entry_states()` of x86/unwind.py): the distance of RSP and RBP from
the CFA, and where the callers' values of the callee-saved registers are;
AArch64's is in doc/aarch64_isel.md, "Block merging". Two traps behind
different saves emit the same call, but one row of call frame information
cannot describe both. Blocks that end in a return undo the frame with
their own instructions and differ there if their frames do; the check
matters for blocks that never get that far.

The trap behind the never-taken exit of an infinite loop
([infinite loops](infinite_loops.md)) stays the block of its own that the
exit needs. Two loops in one function have two such traps that look alike;
neither is emitted, so there is nothing to save.

## Pseudo probes

Probes take no part in the comparison. A merged block or call keeps those
that all of its copies had (`merge_block_probes()`, doc/pseudo_probes.md).

## Where it runs

Once, after the late return duplication and `vzeroupper` insertion, in
front of block layout: every instruction that will be emitted is in place,
and layout places the merged block for all its predecessors. Merging
repeats within the pass until nothing changes, since blocks that jumped to
two merged blocks may now be equal themselves.

`cg_test.py --no-merge-blocks` and `X86Policy.merge_blocks` turn it off.

## Common tails

Blocks that differ in their first instructions and end in the same ones,
such as two exits that store different error codes and then run the same
cleanup call and epilogue, are not equal, and unlike equal blocks they
cannot share for nothing: the common part becomes a block of its own, one
of the blocks falls into it, and every other one needs a jump there. LLVM's
BranchFolder does this for any common tail of three instructions. That is
one reason its code is smaller than ours and executes more instructions,
so here it is done only where the jump hardly ever runs
(`CommonTails`, `X86Policy.common_tails` and `common_tail_frequency`):

- **Only blocks outside loops, and only those that run rarely** by the
  static frequencies: at most `common_tail_frequency` times per call of the
  function. Outside loops a block runs at most once per call, so a wrong
  estimate costs one jump per call at worst. In a loop it costs one per
  round, and the estimate is weakest exactly there: the blocks of a state
  machine that is entered through a switch look cold, because each is one
  of fifty targets, and run for every byte of input (bzip2's decoder).
  A block in a loop therefore never takes the jump, unless the tail holds
  a call (below).
- **A block that runs often keeps its instructions**, and takes part only
  where the whole of it is the tail of the others. Its own paths are then
  unchanged; the rare blocks jump to it, as they would to a tail split off
  one of themselves.
- **At least `common_tails` instructions**, the terminator included, as
  LLVM's `-tail-merge-size`: a jump is two or five bytes, and a tail of
  `add $24, %rsp; ret` is no longer than that.

The longest tail of the block that runs most often goes first, with every
other block that ends in the same instructions; the tail is a block again
and may share a shorter end with further blocks in the next round. The
state the unwinder is in has to be the same in front of the tail in every
block that shares it, as at the top of whole blocks. Splitting moves the
last instructions and the edges out to a new block and leaves a jump; the
new block and the tail of the other block are then equal blocks and merge
as those do, block arguments for values in the same home included.

### Tails with a call in loops

A target can set `CommonTails.calls`, as AArch64 does. Then blocks in
loops share a tail that holds a call, at any static frequency: the jump
one of them takes runs beside the call's own two transfers and whatever
the callee does, where in bzip2's decoder it replaced nothing but a few
stores. Two further rules keep it from costing more than that:

- **One loop.** The blocks that share are members of the same innermost
  loop. A tail in another loop would be a second way into one of them
  and make the loop irreducible or longer on its hot path.
- **A profile goes first.** In a function with a profile, a block that
  runs more than `frequency` times per call (the profiled frequencies,
  `CommonTails.frequencies`) keeps its tail, as a hot block outside loops
  does: the static estimate says nothing about which arm of a loop runs,
  the profile does.

The block of the group that runs most often by the static frequencies
keeps the tail and falls into it. Landing pads never share, and an invoke
keeps its own edges, so two invokes share nothing but whole blocks. Pseudo
probes follow the rules of every common tail (doc/pseudo_probes.md): a
block's probes stay at its start, in front of the jump.

### Shorter tails outside loops

A target can also set `CommonTails.short_tails`, as both targets do with
two (`X86Policy.common_short_tails`, `SHORT_TAILS` of aarch64/merging.py).
Outside loops this shares tails that end in a jump at any frequency,
and tails that end in a return where only returns a profile calls rare
take one, as LLVM's BranchFolder does when it takes shorter tails:

- **Tails that end in an unconditional jump.** Every block of the group
  jumps to the same block. At most one of them falls through to that
  block after layout, and the one that runs most often keeps the tail, so
  the others already take a jump and now take it to the copy instead.
  That costs no jump only if the copy falls through to the old target
  after layout. If the copy ends in its own jump, a partner takes two
  (jump to T; X; Y; jump to L) where it took one; outside loops that is at most one
  more per call.
  The keeper may split, because it falls into its tail, which layout
  places behind it.
- **Tails that end in a return.** The keeper splits the same way, but a
  partner gives up its return for a jump, so only partners that a profile
  calls rare share. Without a profile such tails keep `minimum` and the
  rare blocks: the static estimate can call a hot return rare, as it did
  for the return of true in snappy's `SnappyIOVecWriter::AppendFromSelf`
  in a build without a profile. Where every return repeats a long
  sequence, the zeroing of call-used registers on AArch64,
  `CommonTails.returns_at_any_frequency` lets partners of any frequency
  outside loops share tails of `minimum` instructions: the jump costs
  less than another copy of the sequence.
- **Conditional tails** keep `minimum` and the rare blocks. The branch
  would follow a new jump in each partner.

Outside loops a block runs at most once per call, so a keeper that layout
does not place in front of its tail costs at most one jump per call. In a
loop the copies stay. Taking a tail out of the middle of a hot function
changes the offsets of the code behind it and its distance to other
functions: a single build can gain or lose about 1.5% of cycles in a
workload by that placement alone, which only links at equal addresses tell
apart from the code (doc/benchmark_log.md).

`cg_test.py --common-tails N`, `--common-tail-frequency F` and
`--common-short-tails N` set the three numbers for x86. `--common-tails=0` shares whole blocks only. The minimum for
suffix sharing is two instructions. A shared suffix consisting of just
a jump would leave another jump in each predecessor, eligible for the
same split on the next round.

## What is left

- **Repeated cleanup regions.** Keep the default common-tail frequency
  cap. In mvfst's `writeFrame` a higher cap shares more epilogues, while
  matching the remaining cleanup requires looking at the successors,
  physical operand homes and unwind state. The loop veto made no
  difference there. A follow-up should start with a concrete repeated
  cleanup and preserve the frequent path's fall-through. Check executed
  jumps on inputs that reach it: CPython training leaves
  `scanstring_unicode`, `_parse_object_unicode` and `scan_once_unicode`
  at entry count zero. See the cap sweep in doc/benchmark_log.md
  for the measured tradeoff.
- **Tails of blocks that run often.** A block that runs often could give
  its tail to the others if layout were sure to let it fall through; it
  does where the tail goes behind it, which nothing guarantees today.
  `short_tails` relies on that outside loops.
- **The order of independent instructions.** Two epilogues that restore the
  same registers in different orders are different text. A canonical order
  for restores would make more exits equal.
- **States that differ but agree enough.** Two blocks merge only when the
  unwinder's states at their tops are equal. Where one path merely knows a
  second location of a register, the common part would describe both.
