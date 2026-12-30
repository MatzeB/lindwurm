# Tail duplication

`scheduler/tail_duplication.py` copies a small block that leaves the function
into the predecessors that jump to it, and after layout a small block that
jumps on in place of the jumps to it. It also unfactors computed-goto
dispatch tails after register allocation. Its interface is documented at the top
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
Each copied exit has one successor with implicit probability one. The return pass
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
   conditional edges into the return have their blocks. A block is copied
   if at least two predecessors jump to it: one with a single predecessor
   is better served by layout placing it behind that predecessor. Whether
   the paths join values in it does not matter. A return of the same value
   on each path, which LLVM writes without a PHI, still has that value
   copied into the return register at the join, where a copy lets each
   path compute or reload it there; and in a function with a frame the
   late pass, which counts the epilogue, rarely copies it any more (Olden
   perimeter's `MakeTree`, `add $96, %rsp; pop %rbx; ret`). The early pass
   copied only joins at first, and lost such a return when generic
   simplification folded a PHI of one value.
2. **Late**, after the prologue and epilogue and before block layout. Now
   a return block holds its epilogue too, the `add $n, %rsp` and the pops,
   so the count is what will actually be emitted. Allocation has put every
   value an edge passes into the register of the argument it feeds, so a
   copy that reads those values in place of the arguments is correct
   without further work. The late pass looks through the jump-only blocks
   that layout will forward (`forwarding_blocks()`): a jump that only gets
   to the return through such blocks takes a copy too, composing the edge
   values along the way.

## Computed-goto dispatch tails

Interpreter handlers often join in a block that calls a helper, fetches the
next opcode and jumps indirectly through a label table. Every handler pays
for the join's register transfers and a jump back to it. Distinct joins can
choose different homes for the program counter, table base and opcode;
reconciling them can permute registers and then move the same values back.
This is the shape in evalloop's `eval`, and is related to the dispatch-home
problem in Lua's `luaV_execute` described in [allocation](regalloc.md).

The [LLVM TailDuplicator](https://github.com/llvm/llvm-project/blob/release/23.x/llvm/lib/CodeGen/TailDuplicator.cpp)
gives indirect branches a separate size allowance before allocation and a
larger allowance than ordinary tails for computed gotos after allocation.
It still rejects calls before allocation. Its post-allocation duplication
can undo the common-tail factoring of interpreter dispatches without
reopening call preservation decisions.

Ours runs `x86_duplicate_indirect_branches` after frame lowering and before
late combining. It copies a computed-goto tail into its unconditional
predecessors, including calls whose register preservation and frame
requirements are already fixed. The independent target budget is
`X86Policy.indirect_tail_duplication`; ordinary return and jump limits do
not restrict it. A copied predecessor becomes another candidate, so a
chain of shared joins can be unfactored while the complete copied tail
still fits that budget. Each copy consumes a direct predecessor jump,
which bounds this process.

Dispatches that own compiler-generated switch tables are excluded: their
tables name outgoing slots owned by that block. Entry and landing-pad
tails, addressed tails, and operations the target cannot clone are also
excluded. A predecessor may itself carry a landing label; copying a tail
after that label preserves what computed gotos enter.

Before allocation, each computed-goto label has at most one indirect
source: `llvm2mir` merges `indirectbr`s that share targets into one
dispatch (doc/x86_isel.md, "Computed gotos"), which duplication copies
back into the handlers. Critical-edge splitting can then put the label on the unique edge
block that performs that path's transfers. After allocation, copies may
share a landing label: each keeps the assigned physical homes of its
incoming values. No new edge transfers or critical-edge splitting run.
The verifier continues checking unique labels, edge register agreement,
dominance, clobbers and physical-register lifetimes.

The dispatch's arguments and instruction results can be read by handlers
beyond its outgoing edges. Copies therefore need SSA repair. The lazy
builder in `ir/ssa_construction.py` publishes each copy's definitions at
the end of its predecessor and resolves downstream uses through new block
arguments. Reads before those appended definitions use the incoming
iteration's version, not the version the next dispatch defines. State
values and assigned register types participate in the same repair; new
argument types are copied before later passes can mutate them. Outgoing
probabilities and landing labels are retained.

Duplication exposes edge transfers followed by their inverse in one
block. Late combining removes a whole-register copy back to its original
register only when that register has not been written or clobbered in
between; an unused intermediate copy can then disappear too. Calls and
partial-register writes block that proof. Register homes and allocation
policy are unchanged. Duplication increases static code size, so the
instruction-count benefit and affected-workload guards belong in
`doc/benchmark_log.md`, not a general claim that larger tails run faster.

The handwritten `indirect_dispatch.ll` interpreter and its LLVM runtime
checker cover accumulator values, PC advancement, data-stack operations,
observation-call order and direct dispatch backedges. Its allocated MIR
capture covers live-out repair and shared landing labels; an oversized
tail remains shared. `round_trip_copies.mi` covers the inverse permutation
and keeps copies when the original register is overwritten.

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
The separate computed-goto allowance described above is an exception to
the ordinary tail-size limit.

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
  in a function with calls it copies a return only when every predecessor
  that jumps to it runs at least that often per call, by the static block
  frequencies of `analysis/block_frequency.py`. All or none: copying into
  the hot predecessors alone leaves a join that the cold paths still
  reach, and the constants those paths return are then computed in the
  entry, where placement puts a value that several edges use; they live
  across the calls, get spilled, and are reloaded at the join, on the hot
  path too where that path still ends there (FreeBench/mason's `md`).
  Capping the number of copies instead measured worse than either: the hot
  joins are the ones with many predecessors.

- **None in a function compiled for size**: `optsize`, `minsize`, or cold
  as a whole by its profile (doc/cold_code.md). Both limits are 0 there, so
  the copies of jump targets after layout, which take the late limit, go
  too. Each copy of a return repeats the epilogue, up to six pops and an
  `add`, and the unwind rows around it, where a jump to the one return is
  two bytes. One return also lets frame layout push the callee-saved
  registers of such a function (doc/x86_isel.md, "Pushing callee-saved
  registers"), as fewer of its returns come around the saves. What it
  costs is a jump per call where such a function runs after all, as one
  that training missed does.

  One return is copied all the same: a lone `ret`, in a function without
  a frame or a path that has left it (`X86Policy.bare_return_copies`,
  `duplicate_return_targets()`). It is one byte, and the jump to it two
  or five, so every copy saves bytes; and as the copy changes neither the
  stack nor a saved register, it needs no unwind rows. Without it, a
  function that returns a different constant on each of many paths, as a
  switch over names or table entries does, traded each `ret` for a jump
  and grew. The copies are made after layout, where it is known which
  predecessor comes right before the return and needs no jump at all;
  only unconditional jumps take one, as a conditional branch to the return
  would need a block of its own for the copy. A return with one more
  instruction in front is not copied: `pop %rbx; ret` needs unwind rows
  of its own, and the others, such as `xor %eax, %eax; ret`, take at
  least three bytes, more than a short jump (doc/benchmark_log.md has what
  copying those too would save).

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
them as before. One whose predecessors all took copies has none left, and
the pass removes it with what only it reached (mir/unreachable.py), as
`duplicate_branch_tails()` does.

## Conditional tails after layout

`duplicate_branch_tails()` copies a small block inside a loop that ends in
a two-way conditional branch into the predecessors that reach it with a
jump that layout left taken. Two folly shapes call for it. In a scan loop
whose continue path jumps to a latch shared with another path, the latch
test (`cmp; jne header`) is copied into the continue path, which then
branches back once per iteration instead of jumping to the latch and
branching from there. In a loop whose join tests a value and branches to
the header or out, the copy lets each path branch on its own.

**Where in the pipeline.** After allocation and after layout, before the
jump-tail copies of "After layout". Before layout, a predecessor that ends
in a jump to the block may well fall into it once laid out: in a chain of
`if (x[i] != -1) {...}` tests, each then-arm falls into the next test, and
copies made there only moved the taken branch to the other path, adding
taken branches where layout would have had none. After layout the jump is
known to be taken, and the copy never adds one. After allocation, the
values the predecessor passes sit in the registers of the block's
arguments, as for the other late copies. Values the block defines and its
successors use are repaired with the lazy SSA construction of
"Computed-goto dispatch tails". x86 drops the contents of stack slots before
the pass, which would need the most repair and which nothing reads any more
(doc/x86_stack_coloring.md).

**Cost model.** A predecessor that jumped ran the jump, then the block's
branch; its copy runs the branch, which emission points at the more
probable successor, and a jump to the other one unless that comes next. The
path to the more probable successor loses one taken branch, the other path
keeps its count, and neither runs more instructions. What grows is code:
the block's size per copy. The limit counts the block's emitted
instructions, the branch included; a predecessor runs at least a quarter as
often as the block, so cold paths keep jumping to the original. Only blocks
inside loops are copied, where the saved jump repeats. A target that
sets `skip_cold` also excludes a jump if the profile marks either end
cold. Without a profile the extra test excludes no blocks.

## Conditional tails before allocation: a design

Not implemented. VersaBench 8b10b's `calc` shows the case: two table
lookups, each tested; the paths of the first test meet in a join that
stores one result, masks the second lookup and tests it:

```text
ours                                  llc
  test first; jne b                     test first; jne b
a: ...; jmp join                      a: ...; store; test second; je c
b: load                               b: load; store; test second; jne d
join: store; and; test second; je c   d: ...
d: ...                                c: ...
```

llc's tail duplication before allocation copies the join into both
predecessors (`TailDuplicator`, at most four instructions at `-O3` when the
join ends in a conditional branch), and layout lets each copy fall into
one of the join's successors. Path `a` loses its jump, and the second test
gets a branch of its own on each path.

**Where in the pipeline.** Early, with the return copies: after critical
edge splitting and before placement, in SSA, on generic block arguments.
Before placement, because placement hoists into the join what both its
successors compute (the mask above), which grows the join past the size
limit; on copies, it hoists into each. Before allocation, because the
copies end the join's arguments, which allocation would otherwise have to
bring into the same registers on both paths, as for returns. The copy
reads each predecessor's edge values in place of the join's arguments.
Unlike a return, a conditional tail has successors: each value the join
defines and its successors use becomes a block argument of every
successor, fed by each copy (the SSA repair of "Computed-goto dispatch
tails" does this for one successor; it generalizes to two). The copies'
edges into successors that now have several predecessors are critical, so
splitting runs again for them; layout forwards the edge blocks that stay
empty.

**Cost model.** A predecessor takes a copy only if it ends in an
unconditional jump to the join, as for returns: a conditional one would
need a new block and saves nothing. The join's emitted instructions, its
terminator excluded, stay within a limit of three, LLVM's at `-O3` less
the branch. The copy saves the jump, weighted by the predecessor's
frequency, and costs the join's size once per extra copy; with a profile,
a cold predecessor (by the same 80% and profile odds as "Joins and profile
data" in doc/block_layout.md) keeps jumping to the original. Layout must
then place each copy before one of its successors; a copy that falls into
neither saves nothing and is not made.

**Correlated branches.** The second effect, the separate branch sites, is
what llc's layout gains on 8b10b beyond the jump, and it is not something
the frequencies show: a profile weighs the join's branch as a whole, not
per incoming path. Make a copy for it only where its branch can differ by
path: its condition depends on a join argument or on a value defined after
the paths split. Where it depends only on values from above the split, as
in 8b10b, the copy is justified by the jump alone, and the branch-site
split is a side effect whose effect on prediction is not known in advance.

**Risks.** Experiments that duplicated the second test by hand lowered
cycles and branch misses at some code offsets and slightly raised them at
another (8b10b controls in doc/benchmark_log.md), so predictor aliasing can turn
either way, and
the rule needs address sweeps and LBR evidence (scripts/block_cycles.py)
before it is on by default. Code grows by the join's size per copy. New
successor arguments add joins that allocation must reconcile, which can
cost the copies they were meant to save where many values cross; a limit
on the values the repair adds bounds that. Flags must not live across the
copy's start, which the scheduler's flag repair already rejects. Changing
the join's shape also changes what placement and cmov conversion see, so
the first version should run behind an option and be measured with
counts and taken branches on the suites first.

## Not done

- **Other successor shapes.** Conditional tails are copied only after
  layout (see "Conditional tails before allocation: a design" for the early
  form), and general switch-table dispatches are not copied. The
  computed-goto SSA repair does not by itself provide table remapping or a
  profitability policy for them.
- **Frequency-based decisions in layout.** LLVM's `MachineBlockPlacement`
  duplicates a block into a hot predecessor when that gives a fall-through
  the frequencies favour, and leaves cold predecessors jumping. Ours copies
  into every predecessor that jumps. Leaving cold predecessors a join of
  their own needs the constants they return computed near them, by
  rematerialization or placement, before it pays; profile data (`!prof`
  branch weights) would make the hot/cold split more reliable than the
  static heuristics.
- **Jump tails behind a conditional branch.** A conditional branch whose
  targets both lie elsewhere is emitted as a branch and a jump. When one
  target is a small block that jumps on, the edge to it could get a copy
  right behind the branch, which then falls into it and runs one taken
  branch less. That was tried after layout and reverted. In folly's gallop
  search, the case it was meant for, the hot path got slower with the copy,
  at unchanged addresses and with no more mispredictions. The one gain
  measured elsewhere came from the 16 bytes the copy moved the code behind
  it, which any shift would have done. Across the suites the copies did not
  change executed instruction or jump counts measurably
  (doc/benchmark_log.md, 2026-12-06, "jump tails behind conditional
  branches").
- **Interpreter joins.** `sqlite3VdbeExec` ends most opcodes with a jump to
  a common block that checks for an error and moves to the next opcode
  before the dispatch. That block has successors, so it is out of reach of
  this pass.
- **Larger epilogues after allocation.** The late pass leaves alone an
  epilogue of several pops that a block reaches with a jump after setting
  the return value. Before allocation such returns are copied anyway; what
  is left are those that the early pass could not copy, with a call or more
  than three instructions, which LLVM leaves too.
