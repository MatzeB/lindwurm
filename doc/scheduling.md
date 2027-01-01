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

Where two operations are equal to it, the scheduler goes by their place in
the function's definition order (mir/definition_order.py), which it puts
the lists into first. The lists of unscheduled MIR hold whatever order
selection and the passes behind it left, a dump does not keep that, and a
use list holds its uses in the order they were made: the scheduler reads
neither, so that it orders a function the same after its dump was read
back.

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

5. **Flag chains** (`_add_flag_chain_order()`). An operation that reads the
   flags and defines them again, as x86's `adc` and `sbb` do, links a chain:
   `add`, `adc`, `adc` adds wide integers limb by limb. Nothing that
   clobbers the flags may come between two links, and the repair cannot
   help, since a link cannot be repeated without the flags it read. Step 3
   keeps the links together when the walk reaches the chain from its end,
   each link putting the one before last. But another result of a link,
   such as a limb of the sum that the next chain adds to, is read by
   operations outside the chain, and a walk reaching such a reader first
   computes the link early and leaves the rest of the chain for later, with
   the next chain's links, which clobber the flags, in between; so does the
   state a link that reads memory hands on, to a call after it. So each
   reader of a link's results but its flags depends on the chain's last links,
   and first, unless they depend on the reader already: the walk then
   reaches every chain from its end.

   Two chains may start with the same links once CSE has merged them, such as
   the sums of one value with two constants of the same low limb. The links
   behind the shared one both read its flags and overwrite them, so no order
   keeps both chains together: before the walk, `_split_flag_chains()` gives
   each chain its own copy of the shared links.

6. **Schedule.** A depth-first walk from the roots, the operations that
   nothing in the block depends on, emits each operation after its
   dependencies (postorder). Roots come in libfirm's order: the terminator
   last, and operations whose results leave the block after those without
   any. One exception is an unread state join. The walk visits it after
   the terminator so its dependencies cannot bring a chain of memory
   accesses forward and keep their inputs live. The terminator itself
   still ends the scheduled block. The terminator reads the edge values,
   so nearly everything is reached from it and the walk is mostly the
   terminator's operand order, applied recursively.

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

## Flag producers ahead of a chain

Step 3 puts the definition of the flags right in front of their reader, and
the pressure scheduler, which keeps live ranges short, leaves it there or
moves it there. Where the reader's other operands come out of a chain of
long-latency operations that the producer does not depend on, the producer
then issues behind the chain: a `cmov` at the end of `cvtsi2ss`,
`vfmadd231ss`, `cvttss2si` waits for an `andn` and its reload that an
out-of-order core, its scheduler full of the chain's waiting operations,
starts only when the conversions have been issued. The reload's latency
lands on the chain's critical path.

`hoist_flag_producers()` runs last, on the schedule both have made. A
producer of an unspillable register (EFLAGS) whose register results are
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

## Effect

In `test/inputs/queens.ll` the innermost loop no longer needs a callee-saved
register, so its reloads of the caller's registers go: the `sub` that feeds
the compare now comes after the `cmov` and reuses its temporary register.
Measurements are in `doc/benchmark_log.md`. The
`test/x86/schedule/schedule_zext_loop.mi` shows the loop-carried rule:
the exit test reads the next counter, so it cannot sink into the back edge,
but it now increments in place after the last read of the old one, and the
back edge loses its copy and the jump into the loop.

## What is left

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

## Floating-point loop investigations

Separate extra work caused by an order from latency at the same instruction
count. A butterfly can keep an output temporary live while computing other
outputs, displacing an invariant factor and adding a spill or a reload on
every iteration. That is a scheduling/allocation interaction, even when the
arithmetic matches another compiler. In contrast, grouping independent loads
before several FMAs changes available overlap without necessarily changing
pressure or the emitted instruction count. Out-of-order execution can hide
that difference; instruction order alone does not establish a cycle loss.

Ooura's `cftmdl` illustrates the first case. Its scalar butterflies compute
differences for later output pairs before the earlier pairs have been stored.
Those values overlap with the twiddle factors and the remaining butterfly
inputs. The normal scheduler visits a store's value and state definitions by
register need; it does not give the preceding store a special completion
priority. The pressure scheduler prices bank demand, copies and live area,
which are estimates of allocation cost rather than the actual choice of
which invariant remains resident. Delaying a difference alone can keep both
of its inputs live longer; evaluate the complete output group rather than
assuming that a later computation always lowers pressure. Follow an apparent
improvement through allocation and inspect the executed scalar paths: large
vector paths can be present in the static function without running on the
selected workload.

For this butterfly, the existing pressure objective already recognizes a
spill-free order. The narrow beam discards the needed prefixes; a wider
beam finds an order that keeps the factors resident. Explicit
pre-allocation permutations that finish input pairs and output groups also
avoid the hot-loop spills. This is a search-breadth issue within the pressure
model. The adaptive retry described below reuses that objective and graph.

SciMark's `LU_factor` needs a different diagnosis. The main packed update
body interleaves loads and FMAs, while llc groups the independent loads
before the FMAs. Its instruction-count gap also includes row-pointer,
bounds and remainder setup outside that body. Whole-program SciMark cycles
cover several numerical kernels, so they cannot assign a timing difference
to LU or prove that its load grouping is the cause. Its hot packed loop
already advances its index in place. SciMark's sparse multiply is a useful
control: its index-load/data-load/FMA order already matches llc despite
different FMA register ties. Use per-function and per-instruction counts to separate that setup from the update body before
considering a latency policy.

The isolated LU comparison confirms extra stack/setup work: hardware retired
loads and stores agree with the instruction-class deltas when stack RMWs
count as both a read and a write. Frontend and branch-recovery events do not
explain its loss. Inspect that glue before changing an already-overlapped
load/FMA body.

Manual assembly experiments can test an order before adding a scheduling
policy. Copy the assembly, preserve register dependencies and memory order,
and check that instruction sizes, function and branch addresses, and dynamic
counts remain matched. Use an isolated kernel harness when whole-program
timing would include unrelated work. Grouping LU's independent loads and
moving Ooura's first completed output stores earlier did not demonstrate a
consistent cycle improvement in the measured inputs. The latter experiment
retained every existing spill: it tests the order after allocation, not
whether an earlier scheduling decision could keep more factors resident.
That allocation-pressure question remains separate from equal-count latency.

Code position can instead affect instruction delivery. SciMark's sparse
multiply has a decoded-uop-cache/decoder-switch penalty in one position,
despite an instruction order matching llc. An alignment-only control removes
the slow mode without moving the other hot kernels. It moves the short loop
and its preceding guard, so it does not establish which boundary or cache
mapping is responsible. Keep this frontend/layout diagnosis separate from
instruction scheduling; see [block_layout.md](block_layout.md).

A latency-aware scheduling extension is a separate project. It needs a
target model for operand latency and execution resources, a bounded search
that accounts for loop-carried dependencies, and explicit pressure/copy
limits. Keep the current memory-state and unspillable-register dependencies,
and preserve accepted macro-fusion pairs and frame-pointer lifetimes.
Evaluate final allocated code at multiple code positions with repeated cycle
measurements; pressure estimates and instruction counts alone do not predict
latency. The dated evidence and the deferred leads are in
`doc/benchmark_log.md` and `TODO.md`.

## Loop bodies after allocation

`order_loop_bodies()` (`scheduler/loop_order.py`, `--loop-latency-order`)
orders the body of each innermost one-block loop once more, after
allocation, by the time its inputs are ready at the earliest: the longest
path of target latencies to it, counted from the start of the iteration.
Among the operations whose predecessors are placed the earliest goes first,
and ties keep the order the scheduler above chose. It is the "latency pass
after allocation" that an earlier attempt before allocation left as its
lead: that one moved values apart and so needed registers, and added stack
accesses in a few functions. With the registers fixed the order can change
nothing else. On x86 it is on by default when tuning for Zen 5, the
processor it was measured on, and an option elsewhere; on AArch64 it is
always on (doc/aarch64_isel.md).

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

Dependencies are those of the allocated code: the SSA operands, state
among them; for each register (by its units) the last writer before a read
or write and the readers before a write; clobbers; and memory, where loads
pass each other but nothing passes a store or another side effect. The
terminator stays last, and a pair the target wants adjacent, macro fusion
on x86 and compare with B.cc on AArch64, stays adjacent. The latency
is the target's table (`instruction_latency()`), which reassociation
uses too on x86, so there is one table per target. False dependencies come after it and see the final order.

The pass leaves alone a block with a call, an unscheduled operation, a
value without a register (only state and undefined values pass) or more
than 1000 operations: the dependency search is quadratic.

What is left: the order by earliest start is a static priority; a model
of the processor's schedulers could choose among orders that it ranks
equal. Loops of more than one block, and loops with calls, keep
their order.

## The pressure scheduler

On x86, `--scheduler=pressure` (the default) reorders the result of the scheduler
described above: a bottom-up DAG ordering engine with live-value tracking,
separate GPR/XMM demand and bounded beam search. The order above is its
incumbent and fallback; it reorders only within blocks and protects flags and
reserved stack/frame pointers. See
[scheduling_research.md](scheduling_research.md) for the literature review and
[scheduling_plan.md](scheduling_plan.md) for the design and limitations.
`--scheduler=current` stops after the order above.

A candidate shares the scheduled suffix with its parent and prepends
one operation. Search scoring reads the register-bank footprints from
one cached record per operation and set of crossing operands.

### Adaptive pressure retry

The ordinary greedy search and narrow beam run first. A block whose best
complete order fits both register banks keeps that result. For a block of
at most `beam_max_operations` operations, still over capacity and without
bank clobbers, the scheduler can restart from the original frontier with
`retry_beam_width` candidates. The defaults are 48 operations and widths
four and sixteen. `retry_beam_width=0` disables this additional search.
A longer block, which the narrow beam leaves to the greedy run, restarts
with each of `large_retry_beam_widths` in turn while excess remains, four
and then sixteen candidates by default; none disables that.
Clobbering blocks keep the ordinary path: a call can force excess even when
its order is already satisfactory. So do blocks whose excess is that of
their exit, the values that leave them: every order has it.

The retry uses the existing dependency graph, liveness, ties, pressure
footprint cache and unspillable checks. It changes operation order only.
Restarting is necessary because widening the surviving narrow beam cannot
recover paths already pruned. The ordinary winner is the retry's complete
incumbent and componentwise bank-peak bound. A new result must strictly
reduce excess pressure without adding predicted copies, loop-carried copies
or fusion separation. A lower live area alone is insufficient.

The retries of a block share `retry_max_evaluations`, 100,000 candidate
evaluations by default, apart from the ordinary searches' own limits. The
bounded call-hoisting search is separate. Exhaustion or an incomplete order
retains the incumbent. Blocks beyond `max_operations` keep the input order.

`PressureScheduleStatistics` reports retry blocks, accepted improvements and
evaluations, alongside the existing counters. Decisions depend on stable
operation indices and scores, with the input order breaking ties. A wider
search does not prove a better physical assignment or faster execution;
the allocation-visible regression ledger, compile-time comparison and
measured results belong in `doc/regalloc_ideas.md` and
`doc/benchmark_log.md`.

A changed local order can alter register homes on other paths of the
function. An unchanged predecessor order can then need extra restores at a
join. Inspect those transitions alongside the pressure winner, including
paths with zero executions in the measured input. Preserving the ordinary
schedule of a healthy block does not promise identical allocated code for
that block after another block changes.

A tied input that is still live after its instruction costs a copy: the
allocator keeps the value and overwrites a duplicate. Its demand already
counts that duplicate's register, but a register below capacity is free and a
copy is an instruction, so the scheduler also counts these copies. An input
the allocator can commute into the tied position (`CommutationInfo`, from the
target's `can_commute`) costs none when it dies there. The count decides
between complete schedules right after the excess pressure terms, ahead of
the summed peaks; while the search ranks partial schedules it comes last,
since a peak below capacity there still predicts the excess the rest of the
block may add. In Misc/flops-7's loop, an FMA (`vfmadd213sd`) overwrites x,
which two shuffles also read: ahead of them it lowers the peak by one, below
capacity, and costs a `vmovaps` per unrolled copy, so the order with the
shuffles first, which the normal scheduler gives, stays
(`test/x86/schedule/pressure_tied_input.mi`).

A value of a bank that a call clobbers and that lives across the call takes
a callee-saved register, saved and restored, or a stack slot. The demand at
the call counts the clobbered registers, so such values show as excess only
once they outnumber the callee-saved registers; below that the scheduler
counts them as well, together with the copies: each value once, however
many calls it lives across, since a callee-saved register is saved once and
a spilled value is stored once. The search
cannot find most of the orders that need fewer: it builds a schedule from
the bottom and places work behind a call while the call itself is still
unscheduled, and it sees what crossing the call costs only when it reaches
the call. After the search, every call therefore gets a second look: work
behind it moves in front of it, together with whatever it needs from behind
the call, where one of its inputs from in front of the call dies there and
the complete schedule needs fewer spills, copies or saved values; lower
peaks alone do not keep a move. In Prolangs-C++/life's `grass::next`
the comparison of two loaded counts and the `cmov` selecting a vtable go in
front of `operator new`, and the selected pointer crosses it instead of
both counts (`test/x86/schedule/pressure_call_crossing.mi`).

A loop-carried value whose next value cannot take its register costs a copy
on the back edge, which the order above avoids by reading the old value
first (above, "Loop-carried values"). The pressure scheduler counts these
copies too: where the new value is defined while the old one is still live,
and where something defined after the old value's last read lives across
the new value's definition and can take its register first. In
`ZSTD_XXH64` each of four lanes adds its product to its accumulator, rotates
the sum and multiplies it again for the next round, and the rotated sum is
also read after the loop. Computing all four rotations before the four
multiplications leaves each rotation in the register an accumulator freed,
and every back edge then needs four copies; lane by lane, as the normal
scheduler orders it, the new accumulators take their old registers
(`test/x86/schedule/pressure_loop_carried.mi`). Values that pass through a
block unread do not count as its pressure: the allocator gives up their
registers first, and counted they made that loop look overfull, so that
the excess terms, which rank ahead of copies, chose the grouped order.
The header of a rotated loop counts as well when it computes the next
value that the rest of the loop carries to the back edge, as
`Misc/mandel-2`'s iteration counter: `cmp` of the old counter, then the
`lea` of the next one. Moving the `lea` in front would fuse `cmp` with
its branch, but that saves one decode where the copy costs an instruction
on every iteration, so these copies rank ahead of fusion, and the
clustering of fusion pairs keeps an order that avoids one.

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

### Choosing a loop order experiment

For a loop with a separate back-edge block, keep its instructions
before the reordered body when modeling an iteration. Check achieved
FP throughput against the port limit first. A full scheduler alone
also occurs at peak throughput. Similarly, removing rebuilds by using
ternary blends in place of VEX blends frees low registers but need
not shorten the critical path. Revisit only for dependent rebuilds.
For tied copies prefer testing a finished schedule. Pricing them early
in a partial schedule discarded solutions without excess pressure.
