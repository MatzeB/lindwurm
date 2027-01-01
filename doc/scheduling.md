# Instruction scheduling

Scheduling decides when operations run within a block. Before allocation,
both targets try to keep register demand low and protect flag lifetimes.
After allocation, eligible loops get a second ordering based on instruction
latencies. Start with the pipeline for the target you are debugging.

| In execution order | x86 | AArch64 |
|---|---|---|
| Normal order and flag repair | `schedule_function()` inside `x86_schedule()` | `schedule_function()` with NZCV and load neighbours |
| Pressure search | Default. `--scheduler=current` skips it | No search. Bank counts guide the normal order |
| Before allocation | Hoist flag producers, then reassociate eligible sums | Share literals, then reuse arithmetic flags |
| Register allocation | Shared walk with x86 hooks | Shared walk with AArch64 hooks |
| Late loop ordering | Default when tuning for `znver5`, optional elsewhere | Enabled by default |

The rows show the relative order of these decisions. See
`x86/passes.py` and `aarch64/passes.py` for the intervening passes.
The normal scheduler uses operand dependencies and register demand.
The [late loop pass](#loop-bodies-after-allocation) uses target latencies
once the register assignments are fixed. For flag repair, see
[the repair algorithm](../scheduler/flag_repair_design.md).

## The algorithm

This is libfirm's "normal" scheduler (`ir/be/beschednormal.c`), named after
the strong normal form theorem it borrows from. Evaluate an expression tree
by computing the operand that needs the most registers first, then the rest
in descending order, and it needs as few registers as possible
(Sethi-Ullman).

The scheduler breaks ties in definition order (`mir/definition_order.py`).
Selection order and the order in which uses were created can both change
when MIR is printed and read back. Sorting first makes the schedule
reproducible.

1. **Dependencies** (`_local_definitions()`). An operation depends on the
   operations of its block whose results it reads. The terminator also
   depends on the definitions of what the block passes along its edges, since
   those values have to exist when it branches. The state chain is made of
   ordinary operands, so it orders loads, stores and calls with no extra
   edges.

2. **Register need** (`_register_need()`). Sort an operation's register
   operands by their own need, descending; the i-th is computed while i
   results of earlier ones wait, so the operation needs the maximum of
   `need_i + i`, and at least one register if it has a register result.
   Operands from other blocks are there already and count one. State values
   and unspillable registers such as EFLAGS take no allocatable register and
   count nothing. Operations share operands, so on a DAG this is an estimate.

3. **Operand order.** Each operation lists what it depends on in the order to
   compute it: descending need, then the definition order. Of equally
   demanding operands, one that reads a value another of them still
   computes with goes after it (`_sharing_operands()`). Computed last, it
   is that value's last reader and a two-address target may overwrite the
   value's register; computed first, it keeps the value live beside its
   own result. In BLAKE2b's step `a + m` and the chain from `d ^ a` both
   read `a`: with the sum first, x86 needs a LEA and a reload of `m`
   instead of `add m(%rsp), a`, and a register more for every step. The
   rule holds only where the two share nothing deeper: if the operand's
   other inputs lead to a value the other one computes with too, delaying
   it would keep that value live across the other's chain. A bit reader
   is that case: the next field's position is the sum of this one's
   position and width, and both extracts follow from that position. Nor
   does it delay an operand the other one depends on: that operand comes
   first anyway, and delaying it only lets a third operand's chain run
   ahead. In a shuffle, the swap's load reads the next random index's
   address, and the delay put the previous swap before that index, so the
   unrolled steps ran one after another. Each
   check walks dependencies breadth first over a bounded number of
   operations and compares only small groups of equal
   operands, so wide and deep blocks stay linear; a call keeps its
   argument order (below) instead. A definition
   of an unspillable register the operation reads goes last, directly in
   front of it. Nothing can clobber the flags in between, and the flag repair
   rarely has anything to do.
   For calls, equally demanding definitions feeding fixed-register operands
   follow the call's operand order before other equal-demand dependencies.
   This can put independently computed arguments directly into their ABI
   registers, avoiding a swap through a copy and reload. Shared definitions
   use their first fixed operand's position and are still scheduled once.
   Data/state dependencies and unspillable lifetimes take precedence; there
   is no change to call operands or register allocation. The later pressure
   scheduler may replace this preference when its cost improves.

4. **Loop-carried values** (`_add_loop_carried_order()`), described below.

5. **Flag chains** (`_add_flag_chain_order()`). In a wide addition such as
   `add, adc, adc`, each `adc` reads and replaces the carry flag. A clobber
   between links would lose the carry. Flag repair cannot repeat an `adc`
   without the flags it read.

   Walking backwards from the final link keeps the chain together. But
   another operation can read an earlier link's sum or memory state and
   start the chain too soon. The scheduler makes that reader visit the
   ends of the chain first unless doing so would introduce a cycle.

   Two chains may start with the same links once CSE has merged them, such as
   the sums of one value with two constants of the same low limb. The links
   behind the shared one both read its flags and overwrite them, so no order
   keeps both chains together: before the walk, `_split_flag_chains()` gives
   each chain its own copy of the shared links.

6. **Schedule.** A root is an operation with no local dependants.
   A depth-first walk emits each operation after its dependencies.
   Visit ordinary roots without register results first, then roots with
   register results, then the terminator. The terminator depends on the
   edge values, so its operand order usually determines most of the block.

   Visit unread state joins last. They emit no code, but visiting them
   early can pull a chain of stores forward and keep its inputs live.
   The terminator still ends the emitted block.

libfirm sorts the roots by height first. Its heights count the distance to a
user in the block, so a root, which has none, always has height 0, and the
comparison never decides anything; we leave it out. libfirm also feeds the
result into its list scheduler as a preference. We already have a valid
topological order and use it directly.

## Target-requested adjacency

`schedule_function(..., should_schedule_adjacent=..., pressure_banks=...)`
accepts a callback on a producer/consumer pair. After repairing flags and
reserved-register lifetimes, `schedule_adjacent()` clusters local pairs the
target requests. It delays a producer past independent instructions. Its
state-only users travel with it: a StateJoin between CMP and Jcc does not emit
code and still follows both of its state inputs. A real intermediate consumer
of the producer makes that cluster illegal.

SSA and unspillable-register constraints always win. With pressure banks, a
cluster may increase a peak while it remains within bank capacity. For a bank
already over capacity, its peak cannot increase. Fusion therefore wins over a
smaller live-value area when the estimated demand still fits, but yields when
it would increase estimated spill demand. Fixed-register constraints and
coalescing mean this pre-allocation estimate cannot prove the final spill count.
Callers omitting banks get dependency/lifetime checks without a pressure budget.

The pressure scheduler receives the same callback. Within bank capacity its
DAG adds artificial edges around accepted incumbent pairs, preventing
independent instructions from being scheduled inside them, much like LLVM's
[MacroFusion mutation](https://github.com/llvm/llvm-project/blob/f7e8e3d0bf7c9f5bfc8e7693ecad67cceda074ae/llvm/lib/CodeGen/MacroFusion.cpp).
Overfull blocks use a soft adjacency preference: lower excess peak demand
comes first, then the number of split pairs, then live areas and bank peaks.
This lets the search split even an originally adjacent pair when that reduces
spill demand. Partial search states retain the pending producer so a state-only
pseudo does not count as an intervening instruction. The ordinary pressure
search retains its componentwise peak guarantee relative to its incumbent,
above capacity. A
final adjacency attempt handles opportunities exposed by a lower-pressure
order. There are no synthetic IR operands or results.

### Neighbours without an edge

`neighbour_key` asks a second question, for operations with no edge
between them that gain from being neighbours: two loads that become one
instruction, for example. The target gives an operation a group, a
position and a step instead of judging pairs, so `requested_neighbours()`
finds partners by lookup, linear in the block: the same group, the
position a step away, at most `NEIGHBOUR_REACH` operations later, the
nearest one. `neighbour_order()` moves the second up behind the first if
its inputs are defined there, otherwise the first down as for a producer.

The budget is the one above, but evaluated per window: a reorder that
permutes the operations between the two leaves the live values outside
them as they were, so `_Suffix` keeps the walk's states from the bottom up,
steps only through the window, and above it only until the states agree
on the copies loop edges need. Pairs go from the bottom of the block up,
so the kept states stay valid and a block with thousands of pairs costs
about one walk. The pressure scheduler does not see this question.

Pairs are disjoint and require a same-block data dependency. The callback can
request other producer/consumer pairs, although the current x86 policy requests
only flag producers and Jcc. This is local grouping, not general latency-aware
scheduling. See [x86_macro_fusion.md](x86_macro_fusion.md) for CPU and encoding
restrictions and integration with selection and edge moves.

## Loop-carried values

A block passing the next value of argument `a` along an edge (the next value
of a loop counter, say) has to hold both values at once if it computes the
next one while its operations still read the old one. They need two
registers, and the edge a copy from one to the other. Sethi-Ullman does not
see this: it knows nothing of the block argument the edge feeds.

So for each such edge value, the readers of `a` in the block go before its
definition, unless a reader depends on the new value itself. Readers are
added as extra dependencies of the definition, and the check runs against
what was added already, so two values swapping places cannot form a cycle.
Critical edge splitting moves the operands of a split edge onto the edge out
of the new block, so the rule also looks at the edges of a successor that
only this block reaches.
LLVM's machine scheduler adds the same ordering through its CopyConstrain
mutation. A flags producer read first this way can end up apart from its
conditional branch; x86 rebases a compare's address onto the next value to
join them again (doc/x86_macro_fusion.md, "Rebasing a compare past an
increment").

The readers go first in the definition's list, ahead of its operands.
Where they are independent of the definition, as a load through the old
pointer is of the incremented one, that only orders them. A reader the new
value depends on comes first anyway, so putting it in front changes
nothing but the walk's priority. Usually that helps: in a sum
`s' = ((s + x0) + x1) + ...` the first link reads `s` early and the
accumulator keeps its register along the chain, which the operand order
alone would not do.

The same holds along the chain that computes the next value. Where it is
a chain of two-address operations, each overwriting the result of the one
before, every link's input dies at the link only if the link reads it
last. CRC's `crc = (crc << 8) ^ table[(crc >> 24) ^ byte]`, unrolled, is
such a chain of `shl` and `xor`, and each step also reads the accumulator
for the table index with `shr`. Where the walk put the `shl` first, the
`shr` read the accumulator last and overwrote it, the `shl` took a copy,
and the accumulator moved to another register at every step and back on
the edge. So the rule follows the tied operands from the edge value back
to the argument, at most 64 links, and puts the other readers of each
link's input that overwrite it as well before the link, with the same
checks (`_add_tied_chain_order()`,
`test/x86/schedule/carried_tied_chain_asm.mi`). Readers that do not, an
`lea` of the value, are left to the walk: putting those first as well
reshuffled Salsa20's sixteen state words and copied seven of them on its
back edge.

With `carried_intermediates`, look through one link even without a tie.
For example, if `t = x ^ y` and `x.next = t + 1`, the register of `x`
may hold `t` now. Ordering readers of `x` does nothing for another read
of `t`. Order that read before `x.next` if independent, so `t` can die
there. Leave already ordered pairs alone, and use the same waiting-value
budget as below for a reader that would move. This is a preference only:
there is no guarantee that the link inherited the register.

It hurts where the reader's operands are a large shared DAG. SHA-1's loop
is one block of 80 unrolled rounds, and LLVM's reassociation adds the old
hash word into the last round's sum, `((K + h0) + W[79]) + ...`. That
reader starts the walk with `W[79]`, and with it the whole message
schedule, 64 words each read by five later ones, before the first round.
The rounds then run their recurrence with nothing beside it, and the words
wait in spilled registers.

`carried_readers_unreached` (cg_test `--carried-readers-unreached`, on by
default; `--no-carried-readers-unreached` puts every reader first) leaves
such a reader where the walk puts it, by register need,
when it is of a register value and, put first, would compute more values
for later readers than a register bank holds (`_ReachedReaders`). SHA-1's
reader leaves 72 general-purpose values waiting. In SHA-256/512, BLAKE2b,
siphash, adler32 and zstd's Huffman coder no such reader leaves more than
12, and those readers stay first: adler32's `s2 + s1`, whose `s1` the next
link reads as well, cost copies when it was left to the walk. With it,
SHA-1's walk follows the rounds and computes each word just before its
round, as llc does (`test/x86/schedule/carried_reader_reached.mi`).

By default the walk promotes every reader of a carried state. A block
whose stores pass their state along the back edge has every load as such
a reader, and the rule puts the loads at the top of the block. A state
needs no register, but the order affects pressure. In
BLAKE2b's loop moving the message loads down to their first readers cost
spills.

A target can name loads in `defer_carried_loads` that already have to
precede the update of another argument of the same loop, typically their
index. For these the walk undoes only the extra preference it added for
state. The ordinary dependencies still order the loads before any store
that must follow them. A dot product can then read each indexed input at
its multiply-add while independent loads stay together for pairing.
Keep this off on x86. Even restricted to blocks over capacity, it added
12.8 million executed instructions in BLAKE2b.

LLVM's machine scheduler gets SHA-1's order from register pressure. Its
bottom-up list scheduler places a definition once its readers are placed,
and in this block, over the register limit, the excess decides most of its
picks.

An update may reach the header through several join arguments. For an
instruction that reads an argument of its own block, a bounded walk through
result-to-edge-argument transfers finds that connection as well. It visits
at most 64 values and never follows computations. The same dependency checks
order other readers first without introducing cycles. This matters for
non-tied pointer LEAs: reading a character before advancing its pointer lets
the allocator reuse the pointer register. LLVM's two-address pass can obtain
this order when the update was selected as an INC.

Code placement handles the easy case first: a next value that only the back
edge reads sinks into that edge's block after critical edge splitting, below
every use in the latch (`doc/placement.md`). The rule here covers a next
value the latch reads itself, for example in the exit test, or a latch whose
back edge is not critical.

## Examples of the normal order

In `test/inputs/queens.ll` the innermost loop no longer needs a callee-saved
register, so its reloads of the caller's registers go: the `sub` that feeds
the compare now comes after the `cmov` and reuses its temporary register.
Measurements are in `doc/benchmark_log.md`.
`test/x86/schedule/schedule_zext_loop.mi` shows the loop-carried rule:
the exit test reads the next counter, so it cannot sink into the back edge,
but it now increments in place after the last read of the old one, and the
back edge loses its copy and the jump into the loop.

## Limits of the normal order

- **Shared operands.** Sethi-Ullman counts a value read by two operations
  twice, and a value from another block as one register although it is live
  either way. The pressure scheduler, which tracks liveness, reorders this
  result within its limits (below); a block beyond them keeps the estimate.
- **Values used in other blocks.** Roots with results go late, but an
  operation reached from the terminator can still compute a live-out value
  early. The pressure scheduler sees those lifetimes too, within its limits.
- **Latency.** The normal scheduler has no latency objective. The late
  loop pass can separate a load from its first use in eligible loops.
- **Flag producers and `lea`.** Unsupported or pressure-blocked pairs can
  still have an edge-only value between a `cmp` and its branch. Late combine
  then cannot turn an `lea` into `inc`, because EFLAGS is live. The pressure scheduler does the
  same with a zero between `cmp` and `cmov`: it
  stays `movl $0` instead of `xorl`, three bytes more.

## Registers the allocator does not assign

The stack pointer, and the frame pointer where one is reserved, are not
allocated, yet their values are SSA values of their own: a dynamic alloca
defines a new stack pointer from the old one. Like the values of EFLAGS, two
of them must not be live at once, so every read of one has to come before the
next definition. The ordering above does not know this by itself; the same
repair that moves flag definitions (`_fix_unspillable_register_ranges()`)
runs for these registers as well (`single_registers` of `schedule_function()`),
without the flag recomputation, since their values may pass between blocks.

## Flags across an edge

Flag lifetimes normally end in their block: the repair restores a value read
in another block at that block's start. With `across_edges`, which the x86
backend passes, one shape stays as it is. The block reading the value has a
single in-edge, its source defines the value, and nothing writes the register
after the definition there, or before the last read in the reading block.
That is the exit of a compare and branch: `cmp; je` in one block, `seta` in
the exit block it leaves to, which bzip2's `mainGtU` has 28 times over and
which placement's CSE makes by merging the exit's comparison into the
branch's. A lifetime never crosses a join, a back edge, two edges or a block
argument; all of those are still restored.

The repair of a block puts such a group aside rather than deciding at once,
since the predecessor's own repair may still move, clone or split up the
producer, depending on the order of the blocks. Once every block is
repaired, `_restore_or_keep_across_edges()` keeps the groups
`_survives_edge()` accepts and restores the others at their block's start.
The final check (`check_unspillable_register_lifetimes()`) accepts exactly
these lifetimes. The pressure scheduler and adjacency keep them, as they
model unspillable values live out of a block and those read before their
definition. What the target's later passes need to preserve the lifetimes is
in `doc/x86_flags.md`.

LLVM goes further: its flags are ordinary virtual registers that live across
any number of edges once MachineCSE removed a comparison, and its tail
merging then shares a single `seta; ret` among all of `mainGtU`'s exits,
whose flags come from different comparisons.

## The pressure scheduler

On x86 the normal order is the starting point and fallback for
`--scheduler=pressure`. The search builds the block from the terminator
backwards, tracking live values in the GPR and XMM banks. It can change
the order within a block while preserving dependencies, flags and reserved
registers. `--scheduler=current` skips this search. Both modes still run
the [flag producer pass](#flag-producers-ahead-of-a-chain).

### Adaptive pressure retry

If a complete order still exceeds a bank's capacity, a wider search may
recover choices discarded early. It restarts from the original frontier
and keeps the previous winner unless excess falls without more predicted
copies or lost fusion opportunities. A block with bank clobbers or one
already at its unavoidable exit pressure skips the retry.

See [search limits](pressure_scheduler.md#search-and-effort-limits),
[retry acceptance](pressure_scheduler.md#adaptive-pressure-retry) and
[examples of how copies affect the score](pressure_scheduler.md#copy-costs-in-practice).
The [research notes](scheduling_research.md#floating-point-loop-investigations)
show how to distinguish spills from latency in floating-point loops.

## Flag producers ahead of a chain

On x86, step 3 of the [normal order](#the-algorithm) places a flag
producer just before its reader. This keeps flags live briefly, but can
delay work independent of the reader's other inputs. For example, a
`cmov` may need both the result of a long conversion chain
(`cvtsi2ss`, `vfmadd231ss`, `cvttss2si`) and flags from an `andn`.
If the chain fills the processor's scheduler, the reload feeding `andn`
starts late and extends the critical path.

`hoist_flag_producers()` runs after the optional pressure search.

A producer of an unspillable register (EFLAGS) whose register results are
unused moves up past the operations its first reader in the block depends
on, to right after the last operation that touches the flags, reads or
writes memory, or computes one of its inputs. The operations right in front
of it that only feed it, whose flags nothing reads, travel with it: an
`andn` feeding the `or` that sets the flags. With no register result in use
the move lengthens no allocatable value's life, and the inputs it reads die
earlier or as before. It leaves alone a producer that reads the flags (a
link of a carry chain), one that touches memory, and one that forms a pair
with its reader that the target asks to keep adjacent (a macro-fused compare
and branch). The flags then live across operations that leave them alone,
which the later passes see as live flags as they would anywhere else.

FreeBench fourinarow's `value` is 225 such steps per iteration; the
`andn` of each step now comes right after the previous `cmov`, where llc
places it (doc/benchmark_log.md has the measurement). LLVM's machine
scheduler gets there through its latency-driven bottom-up order, which we
do not have ("What is left", latency).

## Loop bodies after allocation

`order_loop_bodies()` in `scheduler/loop_order.py` reorders innermost
single-block loops after allocation. It estimates each operation's
earliest start by the longest path of target latencies from the start
of the iteration. Among operations whose predecessors are already
placed, it picks the earliest start and breaks ties in scheduled order.

An earlier trial before allocation separated definitions from their
uses and caused extra spills. Running after allocation fixes the
register assignments. AArch64 always runs this pass. On x86
`--loop-latency-order` enables it, with Zen 5 on by default.

The reason is the scheduler of an out-of-order processor, not the length
of a chain. The processor dispatches in program order into schedulers of
limited size, from which an operation leaves only when its inputs are
there. A loop whose loads feed long chains of compares and blends, written
chain after chain, fills them with operations that wait for the loads,
while arithmetic further down that waits for nothing cannot enter; dispatch
stops when they are full. Ordering by earliest start puts the operations
that will be ready first in front: the loads of all lookups move up, and
work that depends only on the loop's coordinate comes before the chains.
The total latency of an iteration is unchanged; what changes is how many
waiting operations the schedulers hold at once, and so how far ahead of
the oldest one dispatch can see.

The pass preserves SSA dependencies, including state. For each register
unit, a read follows the last write and a write follows the last write
and all intervening reads. Clobbers count as writes. Loads can pass each
other, but memory accesses cannot cross a store or another side effect.
The terminator stays last. Target pairs such as a macro-fused compare
and branch on x86 or a compare and `B.cc` on AArch64 stay adjacent.

Each target supplies `instruction_latency()`. On x86 reassociation uses
the same table and false-dependency repair sees the final order.

The pass skips blocks containing calls, unscheduled operations or values
without assigned registers, except for state and undefined values. The
dependency search is quadratic, so blocks over 1,000 operations also
keep their order.

Earliest start is a static priority. A model of the processor's schedulers
could distinguish orders that currently tie.
