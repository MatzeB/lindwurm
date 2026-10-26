# Tail duplication

`scheduler/tail_duplication.py` copies a small block that leaves the function
into the predecessors that jump to it, and after layout a small block that
jumps on in place of the jumps to it. Its interface is documented at the top
of the module; this document covers why, where it runs, and the limits.

## What it saves

Instruction selection turns LLVM's single return block into one MIR block
with a `RET64`, its phis into block arguments. Every path that returns jumps
there. This has three costs:

- **The jump.** Layout can fall through into the return from one
  predecessor; every other one pays a taken `jmp`. In sqlite3 many of the
  executed unconditional jumps went to a block holding nothing but `ret`:
  the cases of `sqlite3VdbeSerialGet`'s jump table each ended in `jmp` to
  its `ret`.
- **The join copies.** Register allocation gives each block argument one
  register, and every predecessor has to bring its value there. A join that
  stores one value and returns another needs the value in a register other
  than RAX and the count in a register that is then copied into RAX, so the
  paths of `sqlite3GetVarint` ended in `mov %rcx, %rdx; mov $3, %ecx;
  mov %rdx, %rax; jmp` to `mov %rax, (%rsi); mov %rcx, %rax; ret`.
- **What the join computes for all.** A constant that one path returns is
  materialized before the branch that picks it, since the join's argument
  has to be in place on every edge.

A copy of the return block in each predecessor removes all three: the path
returns itself, and its values feed its own return, so a constant goes
straight into RAX where that path returns. llc does the same; its paths of
`sqlite3GetVarint` read `or %eax, %ecx; mov $3, %eax; mov %rcx, (%rsi);
ret`, and so do ours now.

## What is copied

A block whose terminator has the `EXIT` shape: `RET64`, or a tail call
(`TAILJMP*`), whose only edge goes to the ABI exit. Copying such a block
needs no SSA repair: it has no successors that could use its values, and
its outgoing edge goes to the exit, which takes one more incoming edge per
copy. The copies of its operations read what each predecessor passed on its
edge for the block's arguments; the copied terminator gets edges of its own.
Each copied exit has one successor with implicit probability one. The pass
leaves conditional predecessors intact, including their ordered probability
slots, both before allocation and after the epilogue. It never copies a
multi-successor terminator.

Not copied are:

- the entry and landing pads;
- a block with values used outside it and its outgoing edges (impossible
  for a return block, checked all the same);
- a block with an operation whose properties the target cannot copy
  (`clone_properties()` of `x86/placement.py`, which demand placement uses
  too: a call's register mask, for one);
- a block with more instructions than the limit. Only instructions that are
  emitted count: not `UNSCHEDULED` or `NO_CODE` operations.

Only predecessors that end in an unconditional jump take a copy. A
conditional branch to the return would need a new block for the copy, which
saves no branch. Critical edge splitting has already given such an edge a
block of its own, so before allocation that block takes the copy.

## Where it runs

Twice, as in LLVM, which duplicates tails early in SSA form and late after
register allocation and in block placement:

1. **Early**, right after critical edge splitting and before placement
   (`x86_duplicate_return_blocks()` without `REGISTERS_ASSIGNED`). Here the
   copies remove the join's arguments, so allocation never has to bring the
   values of all paths into the same registers, and placement can sink what
   one path returns into that path. Splitting comes first so that the
   conditional edges into the return have their blocks. Only joins are
   copied (a block with arguments besides its state) with at least two
   predecessors that jump to it: a block with one predecessor is better
   served by layout placing it behind that predecessor, and a block without
   arguments gains nothing the late pass would not give it.
2. **Late**, after the prologue and epilogue and before block layout. Now
   a return block holds its epilogue too, the `add $n, %rsp` and the pops,
   so the count is what will actually be emitted. Allocation has put every
   value an edge passes into the register of the argument it feeds, so a
   copy that reads those values in place of the arguments is correct
   without further work. The late pass looks through the jump-only blocks
   that layout will forward (`forwarding_blocks()`): a jump that only gets
   to the return through such blocks takes a copy too, composing the edge
   values along the way.

## After layout

Blocks that jump on are copied too, but only once layout has fixed the
order (`duplicate_jump_targets()`, `x86_duplicate_jump_targets()`, right
after `layout_blocks()`). A jump to a block of at most two instructions
(`X86Policy.tail_duplication`, the jump included) takes a copy of that
block when the block does not come next and does not fall through itself:
the path then runs the copy's instruction and its jump instead of the jump
to the block, the instruction and the block's jump, one taken branch less.
Where the block falls through into its successor, a copy would trade a jump
for a jump and only add bytes, so it stays. A block whose predecessors all
took a copy goes. This is what LLVM's post-allocation `TailDuplicator`
does for blocks of `TailDupSize` instructions with an unconditional branch,
except that it runs before `MachineBlockPlacement` and copies into every
predecessor that ends in a jump.

Before layout the same copies can cost: a predecessor that layout would
have placed in front of the block, which falls into its successor, had no
jump at all, and its copy then ends in one. A loop latch of one increment
shared by several paths is the typical case; block layout rotates the loop
around it. After layout, every copy removes an executed jump and none adds
one.

Not copied are a block that jumps to itself, one whose address is taken
(an indirect branch still reaches it), a landing pad, the entry, a block
whose arguments or results are used beyond its outgoing edge (its copies
would need SSA repair: the successor it dominates reads its values
directly), and anything the target cannot clone. Interpreter loops gain
most: sqlite3's `sqlite3VdbeExec` ends many opcodes in a shared reload and a
jump to the dispatch.

## Limits

LLVM duplicates at most `TailDupSize` instructions: 2 at `-O2`, 4 at `-O3`
(`TargetInstrInfo::getTailDuplicateSize()`, which x86 does not override),
counting the return. Before register allocation it does not duplicate
returns or calls at all (`TailDuplicator::shouldTailDuplicate()`): a return
may become a long epilogue once the prologue/epilogue pass has run, and a
call constrains allocation at every copy.

Ours:

- **Late: 2 instructions** (`X86Policy.tail_duplication`), LLVM's `-O2`
  limit. `ret` alone, `add $n, %rsp; ret`, `pop %rbx; ret`, a store and a
  `ret`. A copy never executes more instructions than the original path did,
  so the limit only bounds the code growth: `ret` is shorter than any `jmp`,
  and two instructions about as long as a jump and an alignment.
- **Early: 3 instructions** (`X86Policy.early_tail_duplication`), counting
  the return or tail call but not what the frame adds later, and no calls.
  Unlike LLVM we do copy returns early: the join copies are what costs most
  in functions like `sqlite3GetVarint`, and they are only avoided before
  allocation.
- **Early, in a function with calls: every predecessor, by default.** A
  function that calls most likely saves registers, and every copy of its
  return then gets its own epilogue: an `add` to the stack pointer, up to
  six pops and the `ret`. That is where the code grows, mostly on paths
  that hardly run, such as the many `return 0` exits of `patternCompare`.
  It adds no executed instructions, and the measurements found no cost in
  cycles either, so the default copies into all predecessors.
  `X86Policy.early_tail_duplication_frame_frequency` trades speed for size:
  in a function with calls it copies a join only when every predecessor
  that jumps to it runs at least that often per call, by the static block
  frequencies of `analysis/block_frequency.py`. All or none: copying into
  the hot predecessors alone leaves a join that the cold paths still
  reach, and the constants those paths return are then computed in the
  entry, where placement puts a value that several edges use; they live
  across the calls, get spilled, and are reloaded at the join, on the hot
  path too where that path still ends there (FreeBench/mason's `md`).
  Capping the number of copies instead measured worse than either: the hot
  joins are the ones with many predecessors.

`cg_test.py --early-tail-duplication N --tail-duplication N
--early-tail-duplication-frame-frequency F` sets the limits, 0 turning
either of the first two off.

## Layout

The pass runs before `layout_blocks()` and leaves it fewer edges to arrange:
a copied return has no successors to fall through to. A predecessor that
layout would have placed in front of the return now has its own copy and
emits it, at the cost of the bytes of the copy where the jump was free;
that is the case LLVM's layout-time duplication decides by block
frequencies, and the small late limit keeps it cheap. Jump-only blocks that
an edge passes through stay for their other predecessors; layout forwards
or removes them as before.

## Not done

- **Other small blocks.** LLVM also duplicates blocks that end in an
  indirect branch (interpreter dispatch, up to 20 instructions before
  allocation). Before layout ours copies only blocks that leave the
  function, which need no SSA updating, and after layout blocks of two
  instructions that jump on, whose values nothing beyond their edge reads;
  copying a block whose values are used further on would need new block
  arguments in the blocks it dominates.
- **Frequency-based decisions in layout.** LLVM's `MachineBlockPlacement`
  duplicates a block into a hot predecessor when that gives a fall-through
  the frequencies favour, and leaves cold predecessors jumping. Ours copies
  into every predecessor that jumps. Leaving cold predecessors a join of
  their own needs the constants they return computed near them, by
  rematerialization or placement, before it pays; profile data (`!prof`
  branch weights) would make the hot/cold split more reliable than the
  static heuristics.
- **Interpreter joins.** `sqlite3VdbeExec` ends most opcodes with a jump to
  a common block that checks for an error and moves to the next opcode
  before the dispatch. That block has successors, so it is out of reach of
  this pass.
- **Larger epilogues after allocation.** The late pass leaves alone an
  epilogue of several pops that a block reaches with a jump after setting
  the return value. Before allocation such joins are copied anyway; what is
  left are returns without arguments behind a jump, which LLVM leaves too.