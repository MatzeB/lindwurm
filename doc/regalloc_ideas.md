# Register allocation ideas

For the current algorithm start with [register allocation](regalloc.md).
Use this page to find the reason behind a choice or the last trial of
an alternative. The [benchmark log](benchmark_log.md) records the measurements.

## Decision index

| Question | Outcome and evidence |
|---|---|
| How should distance affect eviction? | [Charge the store once and spread the restores over the reuse distance](#7-a-store-paid-once-restores-spread-over-the-reuse-distance). Of the [original eight ideas](#ideas), this one became the default. |
| When should a value take a preserved register? | [Count the reloads saved](#the-exchange-by-the-reloads-it-saves-now-the-default). [Cold-call pricing](#cold-call-eviction-pricing) reduced stack accesses but lost cycles. |
| Which incoming location should a join keep? | See the defaults for [return paths](#return-joins-without-a-call-ahead-now-the-default) and [interpreter dispatch](#interpreter-dispatch-a-join-keeps-the-slot-now-the-default). |
| Which values deserve a loop register? | Check [unread entries](#loop-entry-what-the-header-turns-out-unread-now-the-default) and [room for calls](#loop-entry-room-for-the-values-crossing-a-loops-calls-now-the-default). [Pricing a borrowed register](#clobbered-registers-pricing-the-borrowed-surviving-one-parked) is parked. |
| Should fixed inputs move before another argument takes their register? | AArch64 enables this. See [the x86 trial](#ordering-fixed-call-inputs-on-x86) for the tradeoff. |
| How can I check a scheduling change after allocation? | See the validation records for [back-edge copies](#backedge-copy-investigation-validation-ledger) and [pressure retries](#adaptive-pressure-search-retry-validation-ledger). |

## Historical switches

Prototypes used `cg_test.py --regalloc-experiment NAME` to opt in.
The [current switches](regalloc_costs.md#experiment-switches) cover only
the experiments still in the compiler.

The experiments that only brought back a behaviour a default had replaced
were removed together with that behaviour; 63bd04095 is the last commit
that has them: `legacy-evict` (the ranking below), `no-call-exchange`,
`join-vote`, `keep-filled-stores`, `store-on-edges`, `no-back-edge-header`,
`no-argument-homes`, `no-header-keeps-recipes`, `no-join-free-register` and
`no-join-displaces-live-in`.

Allocation is a web of heuristics, each added for a program it helped
(doc/regalloc.md names many of them). So the main constraint on any change is
proof that it does not make other code worse; "Regression safety" below says
what that proof consists of. "Combining proposals" lists what a second set of
proposals, worked on independently (gobmk's arguments on its hot path, GCC's
`bitmap_operation`), has to be checked against before the two are merged.

## How the allocator chose what to spill

This is the ranking before idea 7 became the default, `legacy-evict` until
63bd04095; its consequences are what the ideas below address.
`regalloc/regalloc.py` allocates in one forward pass over the blocks in
reverse postorder (doc/regalloc.md). When an instruction needs a register and
none is free, `_evict_register()` turns out one occupant. It ranks them by

```
(doomed, dormant, -cost, distance)
```

- `doomed`: a clobber evicts the value before its next use anyway.
- `dormant`: the value lives through the current loop without being read in
  it.
- `cost` (`_spill_restore_cost()`): `2 * (store + use_weight)`, in
  block-frequency weighted instructions. `store` is zero when the value has a
  valid stack copy already, and otherwise the frequency of the cheaper of its
  definition and the current block. `use_weight` is the frequency of the
  hottest first use on the paths ahead: one restore.
- `distance`: instructions to the next use, from the lookahead of
  `regalloc/flow.py`. It only breaks ties between equal costs.

Two consequences follow, and both show in the benchmarks:

- A value that has a stack copy costs half as much to evict as one that does
  not, however soon it is needed again. Once a value has been spilled and
  reloaded, it is the cheapest victim for the next register anyone needs, then
  reloaded at its next use and turned out again: the same slot is loaded
  before every read.
- The cost counts one restore. A value the loop reads six times per round,
  and that is the victim each time, pays six restores per round, against one
  for a value read once.

At a loop header, `_entry_state()` first lets every live-through value that
arrives in a register keep it, whatever the loop's pressure budget says
(doc/regalloc_entries.md, "Choosing loop-entry values": siod's `leval` paid a
store and a reload per call for a peak on a rare path). Values the loop
computes itself then have to evict on every round. `carry_loop_invariants()`
chooses the invariants a loop reads most often for header arguments, within
the room that its pressure leaves, but that choice is not consulted again
when the body evicts. At a boundary, `_displaced_live_in()` picks its victim
by the nearest next use alone.

## How LLVM and libfirm decide

LLVM's greedy allocator gives each live range a spill weight: the sum, over
the instructions that read or write it, of their block frequency, with a
bonus for copy hints and half the weight for a rematerializable value,
divided by the range's size (`VirtRegAuxInfo::weightCalcHelper()`,
`normalizeSpillWeight()`). Ranges are assigned in priority order, a range may
only evict ranges of lower weight, and before spilling one it tries to split
it: around the region where it is needed in a register
(`SpillPlacement` solves for the edge bundles that are best in a register or
in memory, by frequency), within a block, or per instruction. The inline
spiller then folds reloads into their instructions where it can, rematerializes
where it can, and hoists stores to colder blocks that dominate them. The
decisions are per live range and global: a pointer read six times per round
weighs six times one read once, and a value that is in memory stays in memory
for the region it was split off for, with one reload per use.

libfirm spills before it colours. Its Belady spiller works through each
block with a working set of the values in registers, and when it needs room
turns out the value whose next use is farthest away, loop exits penalized
(`belady.c`). The working set at a loop header comes from the loop's
measured pressure (`beloopana`). Where the stores go is decided afterwards, by
frequency (`bespillutil.c`). Store costs do not enter the victim choice at
all. That keeps Belady's guarantee: it never turns out a value needed three
instructions ahead while another is not needed until the next round.

Our allocator took Belady's distance from libfirm and frequencies from LLVM,
but put the store/restore cost ahead of the distance. That loses Belady's
guarantee without gaining LLVM's per-range weight.

## Ideas

### 1. A loop's reads price the victims that live through it

Experiment `loop-read-weight`, removed after the ledgers.

**Evidence.** 456.hmmer's `P7Viterbi` executes most of its gap to llc in one
inner loop. The loop reads about twenty values
that are invariant in it, which with the induction variable and two
temporaries make 23 against 15 registers. `carry_loop_invariants()` makes
header arguments of the eleven read most often, among them `mc`, the row the
loop stores to six times per round. `mc` enters the loop restored from its
stack slot (`R8+mem` in `-d regalloc.regalloc`), and with all fifteen
registers taken at the header, the first temporary of the round evicts it: it
costs no store, while each pointer read once per round has no stack copy and
would cost one. Each later temporary does the same, so `mc` is reloaded before
four of its stores and copied into the register it was just turned out of.
llc keeps the stored-to rows in registers and reloads read-only pointers
instead.

zstd's `HUF_decompress4X1_usingDTable_internal` shows the same pattern in its
four-stream loops, where the same slots are loaded up to five times in one
pass over the loop body, and `ZSTD_decompressSequences` loads each of its
three table bases into R12 before every one of their eight accesses. llc
loads each base once per round there and spills decoded fields instead.

**Mechanism.** The allocator records, before it changes anything, the
weighted reads of every value in every loop (a helper module that went
when the experiment did not become the default). A read is
what a reload would serve: each operation that reads the value counts once,
however many of its operands name it (an address's base and index,
`xor %x, %x`), and so does each edge passing it to block arguments, however
many, except a back edge that passes a header argument to itself, as a
carried value's does. State operands are not reads. Inside a loop, a victim
that lives through it (defined outside it, or an argument of its header)
costs `2 * (store + max(reads, use_weight))`: what keeping it in memory for
the rest of the loop costs, rather than one restore. Values defined in the
loop keep the old cost.

**Expected effect.** Values read often in a loop keep their registers; the
victims become values read once per round, which pay one reload per round
either way. In `P7Viterbi` the hot path of the inner loop loses most of its
reloads of `mc`; the repeated reloads of the zstd Huffman loops mostly go away.
It does not help `ZSTD_decompressSequences`, where the fields decoded in the
round are evicted instead and the code grows.

**Risk.** The weight counts a read that the target can fold into its
instruction (`RELOAD_FOLDS`) as a reload, so it overprices values read only
by foldable operands (idea 3). It looks at the innermost loop of the current
block only. It also changes `_try_preserve()`, which compares a copy against
the same cost: preservation becomes more willing for values a loop reads
often. With the experiment on, the test suite's expected output is unchanged.

**Measure.** The ledger below, against `base` and against `evict-density`.

**Result.** Measured on its own it loses (doc/benchmark_log.md, "spill-choice
experiments, first ledger"): `ZSTD_decompressSequences`, where the values
the loop decodes lose their registers to invariants weighed by all their
reads, and flops-5/6/8, whose XMM invariants all weigh their reads and
leave the hot loop's own values to be spilled. Pricing every read as a
reload overprices invariants whose reads cluster or fold; it stays an input
to idea 7 rather than a cost of its own.

### 2. Rank victims by cost per distance

Experiment `evict-density`, with the variants `evict-density-body` and
`evict-density-loop`; all three removed after the ledgers.

**Evidence.** As idea 1. In `ZSTD_decompressSequences` it is the distance,
not the loop weight, that tells the table bases (needed again a few
instructions later) from the decoded fields (needed at the end of the round).

**Mechanism.** The victim key divides the cost by the distance to the next
use, as LLVM divides a range's weight by its size: the cost of freeing a
register per instruction it stays free.

**Expected effect.** Fewer reloads wherever a value with a stack copy has
been the victim right before its next use; the static size of
`ZSTD_decompressSequences` comes closer to llc's.

**Risk.** It undervalues an eviction whose store and reload both run every
round. In `test/x86/regalloc_loops/regalloc_loop_dormant_exchange.mi` it turns
out two header arguments, the array base and the bound, which are then stored
at the top of the loop and reloaded on the back edge every round, where the
baseline evicted two values whose reads fold into `xor` from the stack. It
also changes `test/x86/frame_layout/dynamic_stack_arguments_asm.mi`, for the
better as far as can be seen there. Not a candidate on its own: it needs ideas
3 and 4, or a bound on the division.

**Measure.** The ledger; the test suite with the experiment as default.

**Result.** The largest gains of the ledger: the zstd sequence decoder keeps
its table bases and spills the decoded fields, as llc does, and libquantum,
the Huffman decoders and P7Viterbi lose most of their repeated reloads. Its
losses fall into two classes. A value that only waits for the return, the
caller's value in a callee-saved register, has a distant next use and
becomes the first victim, which costs a save and a restore on paths that
need no register (gobmk's `trymove`); `evict-density-body` keeps the plain
cost for such values, `evict-density-loop` divides by distance only inside
loops. And a loop argument that the body evicts is stored at the eviction
on every round, a cost the division by distance spreads thin
(sphereflake's running best hit, `regalloc_loop_dormant_exchange.mi`).

The second ledger measured the two variants. `evict-density-loop` avoids
the first class, which lies outside loops, but gives back much of the
decoder's gain, whose victims are chosen in a loop. `evict-density-body`
avoids it too, but makes new losses where the baseline and
`evict-density` agree: it ranks values waiting for the return by their
plain cost and all others by cost per distance, two scales that do not
compare, so whole classes of victims swap places. Neither is a
candidate; idea 7 keeps one scale.

### 3. Folded reloads cost no instruction

**Evidence.** `regalloc_loop_dormant_exchange.mi` above: the baseline's
victims were read by `XOR64rm` from their slots. `_fold_reload()` turns such a
read into the memory form whenever nothing later in the block reads the value,
yet `_spill_restore_cost()` charges two units for the restore all the same.

**Mechanism.** Let the lookahead of `regalloc/flow.py` record, per value,
whether its next use (or each read counted by idea 1) is an operand the target
can fold: a `can_fold_reload(operation, index)` query that the x86 hook answers
from `RELOAD_FOLDS` without building the memory form. Such a use costs a load
micro-operation but no instruction; count it at a fraction of a restore.

**Expected effect.** Victims whose next reads fold are preferred, which is
what llc's inline spiller arrives at by folding at every use.

**Risk.** The fold must still happen: `_fold_reload()` declines when a later
read in the block needs the value in a register, or when the value lives out
on an edge, so the lookahead's answer has to make the same distinction, or
the cost is underestimated. Memory operands are not free in cycles, only in
instructions. Needs a change to the flow summaries, which all lookahead
consumers share.

**Measure.** Static `(%rsp)` loads per function from `bench_diff.py run`, since
a folded load stays a stack access; the instruction counts of the ledger.

**Tried and removed** (experiment `folded-reads`, commits 0f9970c5 and
5ec0366e; doc/benchmark_log.md, 2026-11-10). The lookahead carried, beside
the next use, the next read that needs the value in a register: a read
folds where it is the operation's only operand of the value, untied, and
nothing later in its block reads the value, and the predicted folds all
took place. What went wrong was around them:

- The loop header decides its registers from the pressure count, not from
  this cost. `regalloc_loop_dormant_exchange.mi` turned out in its entry
  the values its loop reads by `XOR64rm`, and the header reloaded them on
  the way in. Folds therefore could not count from an edge into the header
  of a loop that reads the value. A rule for that which compares the reload
  with the use feeds on its own answer around a loop with a shorter way
  round than through the fold, and the worklist never settles; setting the
  reload to the use there does.
- Pricing each victim by its next read that does not fold, at that read's
  distance, makes a value read by a fold first and by something else later
  cheaper than its neighbours by the distance alone. Loops turned such
  values out and brought them back within a round.
- Dropping the restore only for values whose remaining reads all fold
  avoids that, saves a reload per round in `dispatch_out_slot.mi`, and
  still gained nothing measurable: the values it applies to are few, and
  the other choices it shifts cost as much as they save.

A cost that counts folds needs the loop header to share it, which is the
loop residency plan (TODO.md), and then decides about cycles as much as
about instructions.

The default allocator also revisits adjacent single-reader local restores
once allocation and reconciliation are complete. This proves that the
particular reload was not shared with a later read, without changing the
victim cost or predicting how long a new register would survive. The cost
model proposal above remains separate.

### 4. Store a header argument on the way into the loop

Experiment `carried-entry-store`, removed after the ledgers.

The default deferred-spill placer considers a narrower alternative: a
carried argument may spill at its entering value's definition when slot
coalescing proved they share a home and that definition runs less often.
This uses a known-valid defining register, rather than finding one on every
entry edge. It does not change victim costs or header register obligations;
removing the remaining backedge reloads needs a separate residency decision.


**Evidence.** When a loop body evicts one of its header arguments that has no
stack copy, `_emit_deferred_spills()` stores it at its definition, the header,
or at the eviction point: once per round, inside the loop
(`regalloc_loop_dormant_exchange.mi` under `evict-density`). For a carried
invariant the back edge passes the argument to itself and the argument
shares its slot with the value entering the loop (doc/regalloc_entries.md, "Carrying
invariants through loops"), so one store on the entry edge would fill the slot
for every round.

**Mechanism.** In `_emit_deferred_spills()`, a carried header argument gets
one more placement: a store, on each edge into the loop, of the value that
edge passes, which after reconciliation is in its register in front of the
branch (`_carried_entry_edges()`). Its back edges pass the argument itself,
by construction, and the slot is shared, so the store fills the slot for
every round and for the reads after the loop. `_spill_restore_cost()` prices
`store` by the entry edges' frequency. With `evict-density`,
`regalloc_loop_dormant_exchange.mi` keeps the base and the bound in memory
through the loop with their stores in front of it: one reload per round
remains, against the two stores and two reloads without this placement.

**Expected effect.** Evicting a carried invariant costs one store per entry of
the loop and a reload per round, as for a value defined before the loop.
Ideas 1 and 2 then choose among invariants by their reads alone.

**Risk.** The entering value must still be in its register at the end of
each entry edge, or the store has to read the slot it came from; a
non-carried argument (an induction variable) changes on the back edge and
keeps the current placements. Stores move out of the loop onto paths that
previously had none, where the loop is entered and immediately left.

**Measure.** Static stores per function; dynamic `(%rsp)` stores in the
ledger's class tables.

**Result.** With `evict-density` (the second ledger's `edces`), it saves
markedly more than `evict-density` alone and loses in few functions: in
P7Viterbi the inner loop's carried argument is stored in front of the
loop, which takes the function below llc's count, and flops-5's
`evict-density` loss turns into a gain. It does nothing for sphereflake,
whose best hit is no carried argument; that needs idea 7's slot validity.

### 5. Reserve the loop's own demand at its entry

The same issue showed up in flops-5/6/8 for XMM.

**Evidence.** `P7Viterbi`'s inner loop starts with all fifteen general
registers holding live-ins, so every temporary of the body evicts one. In
flops-5/6/8 the loop-used invariants fill the XMM bank and a tied FMA's copy
evicts one inside the body.

**Mechanism.** At a loop entry, after the residents have kept their
registers, compare what is left with the loop's own demand on its hot path
(the pressure peak of blocks running at least half as often as the header,
less the values live through), and turn out at the entry the residents with
the least weighted reads in the loop (idea 1's weights) until the demand
fits. They are stored once on entry, if they have no stack copy, and reloaded
or folded at their reads.

**Expected effect.** The evictions the body makes on every round move to the
entry; the body's own choice of victims matters less. With ideas 1 and 2 the
victims are mostly right already, so the gain over those is in stores and in
back-edge restores.

**Risk.** siod's `leval` is why residents ignore the budget: the peak was on
a rare path. Restricting the demand to hot blocks addresses that one, but the
pressure estimate is bank-wide and ignores fixed registers and subclasses.
`regalloc_loop_bound_residency.mi`, `regalloc_loop_dormant_exchange.mi` and
`regalloc_loop_room.mi` pin the current admission. Admitting a value at
the entry is worth nothing if the header's own demand turns it out before
its first read: under `call-region-residency`, zstd's
`ZSTD_decompressSequencesSplitLitBuffer` admits a pointer that a load in
the loop header evicts before any call, and the function's stack traffic
grows. Whatever is kept at the entry has to fit the demand of the blocks
before its first read, not only the loop's peak or its call crossings.

**Measure.** The ledger; per-loop static spills of the hot loops it touches.

### 6. One cost for boundary victims

**Evidence.** In 403.gcc's `bitmap_operation`, `_displaced_live_in()` turns
the destination pointer out at a loop header for an argument, by the nearest
next use, although registers that the argument's call-survival preference
excludes are free; the pointer is then reloaded on the insertion paths
(investigated with the other proposals).

**Mechanism.** Boundary victim choices (`_displaced_live_in()`,
`_exchange_dormant_live_in()`) use the same per-loop read weights and the same
store pricing as instruction-level eviction, instead of next use alone.

**Risk and measurement.** As idea 1.

### 7. A store paid once, restores spread over the reuse distance

Experiment `evict-two-part`, for the cost split, now the default; the
slot-validity analysis is not part of it.

**Evidence.** Ideas 1 and 2 each fix one half of the problem and break the
other. Ranking by cost alone turns out a value needed again a few
instructions later, which then evicts another, and so on; dividing all of
the cost by distance treats the store of a value without a stack copy as if
it, too, were spread over the distance, when it is paid at the eviction,
and on every round when the eviction is in a loop.

**Mechanism.** Split the victim's cost: the store, when there is no valid
stack copy, priced where `_emit_deferred_spills()` will put it (idea 4's
placements included), counts in full; the restores count per instruction of
the distance to the next use, since a nearer use means the register is
wanted back sooner and another eviction follows. A value only waiting for
the return counts its save and restore as a store. Separately, record
where a slot already holds a block argument on every incoming edge: a
running maximum or best hit that only a rare path changes, and stores on
that path, needs no store when the body evicts it. That generalizes
`ctx.filled_on_entry` from carried and demoted arguments to any argument
whose incoming edges all leave its slot filled.

**Expected effect.** The gains of `evict-density` without its two loss
classes: the zstd table bases and the P7Viterbi row stay in registers,
`trymove` keeps the caller's values where they are, and sphereflake's
best hit is evicted only where its slot is valid.

**Risk.** Two units in one key, store and restore per distance, need a
scale; the one chosen decides how far a clean value's near use outweighs a
dirty value's store. The slot-validity analysis must agree with edge
reconciliation and slot sharing, where a coalesced slot may hold another
value on some path.

**Measure.** The ledger, against `evict-density` and its two variants, with
`trymove`, sphereflake and `regalloc_loop_dormant_exchange.mi` as guards.
`evict-two-part` prices a value without a stack copy at
`_spill_store_cost()`, the store `_spill_restore_cost()` also uses, plus
its restores per instruction of distance. A value waiting for the return
pays its store at the entry's frequency: `_spill_store_cost()` puts the
store at the evicting block when that is colder, but every path to a
return needs the slot, so the store lands on the hot paths (gobmk's
`trymove` saved a third callee-saved register on its common path when
that was missing). Its restores stay spread over the distance. Counting
them in full as well puts such values on the plain scale and all others
on the density scale, the flaw of `evict-density-body`: the caller's
values then stay in place while loop values are turned out instead
(gobmk's `do_play_move`, fannkuch). A constant's rematerialization is
divided by the distance as well, its loop weight included, although a
loop that reads the constant in place recreates it every round. The
distance that divides counts instructions only. The lookahead adds
`LOOP_EXIT_PENALTY`, a million instructions, for every loop exit on the
way to the next use, so that the nearest-use ranking prefers values the
current loop still reads; dividing by it makes the restores of every value
read next behind a loop exit look free, and those candidates tie at their
stores. In a cold block in front of a hot loop, where every store is
cheap, the victim among the values the loop reads is then all but
arbitrary (AMGmk's `hypre_CSRMatrixMatvec` stored and reloaded its row
start around the inner loop).

**Result.** On SPEC and zstd the cost split alone beats `evict-density`
and its variants: their gains in the zstd decoder and P7Viterbi, while
`trymove` and `komaster_trymove` execute what the baseline does, and
nothing on `compilerbench/function` gets worse.
Left was `do_dfa_matchpat`, which recreates a global address in its
innermost loop. Pricing the recreation by its loop weight in full stops
that, but its first argument, the pattern automaton, becomes the victim
instead: it is evicted in the innermost loop, which does not read it and
where it is dormant, and reloaded on every round of the loop around that
one, which does. That costs more than the address, and the full price
turns out costlier values in other loops too (gobmk's `order_moves`,
zstd's fast compressors), so it was dropped again. Pricing a value that
lives through a loop by the reads of every loop around the eviction
keeps that pointer, but adds far more stack traffic elsewhere than it
saves, the Huffman decoders' above all, as `loop-read-weight` did. The
next attempt would count only the rounds the eviction adds a reload or a
recreation to: the loops between the eviction and the next use, not
every loop the value lives through.
Counting the distance without its loop exit penalties, the
last change, settles `do_dfa_matchpat` as well, now below the baseline,
and AMGmk's matrix-vector product. The largest loss left on the LLVM
test suite shows the remaining asymmetry of the split. In AMGmk's
`hypre_BoomerAMGSeqRelax` the inner loop needs two more registers. The
baseline saves two more of the caller's callee-saved values, once, in
front of the row loop; `evict-two-part` turns out two pointers the row
loop reads, which have a valid stack copy from an earlier call, and
reloads them after the inner loop on every row. Their restores, once per
row, are divided by the inner loop's length and come to less than the
caller's values' store at the entry's weight, counted in full although
evicting such a value frees its register up to the return.
`test/x86/regalloc_loops/regalloc_loop_room.mi` shows the same in small: a
constant only the outer loop reads is recreated on every outer trip so that
the caller's r12 needs no save. TSVC's
`s343` repeats `do_dfa_matchpat`'s pattern: a global address that its
inner loop carries in a register but reads only after the exit is turned
out by the index temporary of each of the loop's four stores and
recreated before the back edge, once per store, a cost divided by the
distance like any restore. The slot-validity part has not been
prototyped.

**Follow-ups.** The rises left under the default, diagnosed:

- Lua's `luaD_precall` stored its stack offset on every call, though it is
  reloaded on two rare paths only. The value had one eviction point and
  also edges that displaced it at boundaries, and `_emit_deferred_spills()`
  offered no choice for that mix: no block top qualified, so the store went
  to the definition. The eviction's cost had assumed the store at the
  eviction point. A store at each eviction point and edge together, leaving
  out those another dominates, is now offered as well; it loses ties with
  the definition, since gobmk's `order_moves` otherwise stored a
  callee-saved register on two branches that are not exclusive instead of
  once. Lua's interpreter loop and sqlite3's `sqlite3VdbeExec` gain from it
  most.
- minisat's `Solver::propagate` evicts, in its innermost loop where every
  candidate is dormant, a literal defined in the outermost loop and read
  after both inner loops exit. Its restores at the middle loop's exits run
  every round, but the loop exits on the way to the next use make the
  distance large and the restores look free; the old ranking turned out
  the conflict's block argument instead.
- paq8p's `contextModel2` stores and restores a value the outer loop carries
  around two vector loops that the static weights take for hot but that
  rarely iterate: more stack traffic per outer round, fewer moves per call.
  Static block frequencies mislead here, not the cost split.
- `s343` and `hypre_BoomerAMGSeqRelax` are the two cases above.

Tried and rejected, each measured on the full ledger:

- Restores at full weight for every dormant victim (`dormant-full`), or for
  every victim whose next use lies behind a loop exit (`exit-full`): both
  lose on SPEC and zstd. The first reshuffles the registers of the zstd
  decoder's hot loop, the second adds stack traffic to the optimal parser
  and gobmk's `approxlib`, and both to gobmk's pattern matcher.
- The same for clean or rematerializable victims only (`exit-full-clean`):
  it settles `s343` and `hypre_BoomerAMGSeqRelax` and gains on the LLVM
  test suite, but loses on every SPEC and zstd workload, the optimal
  parser and gobmk's `approxlib` most, with more stack traffic and
  moves.
- The store of a value waiting for the return divided by the distance as
  well (`ret-spread`): `trymove` again saves the caller's values on its
  common path, and the zstd decoder and gobmk lose more.

### 8. Free registers in encoding order

Investigated and not pursued: neither a tie-break nor a different class order
pays.

**Evidence.** Three encodings cost a byte that another register would not: a
base of r13 or rbp without displacement takes a zero disp8, a base of r12
without an index a SIB byte, and r8 to r15 a REX prefix where no other
operand needs one. floyd-warshall's innermost loop addresses through r13, and
the executed disp8 bytes of that one loop dominate the suite's. A tie among
free registers is decided by `RegisterClass.members` order
(`_available_from_class()`, `_take_register()`, the `max()` of
`_loop_entry_register()`), and the GR64 order is LLVM's: the caller-saved
registers, then rbx, r14, r15, r12, r13 and rbp. LLVM gives no x86 GPR a cost
per use, so it has no encoding-aware choice either.

Traced through the allocator over the corpus, counting only exact ties:

- floyd-warshall's r13 is a block argument of the inner loop's header, where
  r13 was the only free register: the outer loops' values, unused in the
  inner loop, hold all the others. Moving them out of the way is a question
  of the holders' earlier choices or of a shuffle at the loop entry, not of a
  tie-break.
- Across the corpus, almost every penalized base had no penalty-free
  register in its tie; the few that had one carry a negligible share of the
  executed penalty bytes.
- Values in r8 to r15 rarely tied with a low register, and then only with
  the callee-saved rbx or rbp. The REX prefix is often needed anyway, for an
  extended index or 64-bit operand size.

**Mechanism tried.** rbx moved in front of r8 in the GR64 order, so that a tie
between them takes rbx. Code size barely moves on any suite, and the
functions' stack accesses rise: rbx taken early is not free for a value that
lives across a call, which then is spilled or takes a later callee-saved
register.

**What would help.** For floyd-warshall, an inner loop entry that moves the
values it does not read out of the registers the loop's addresses want, or
evicting by the encoding cost of the loop's uses. Both are spill decisions,
with the ledger below, not tie-breaks.

### 9. A hint that displaces a recreatable value

A result's fixed-register hint never takes a register from a live value,
even one that costs nothing to give up: a recipe, which its next reader
can recreate wherever it is free. In curve25519's
`ge_double_scalarmult_vartime` on AArch64, one frame address was the
first argument of a call and the base of the first arguments of the next
calls (`add x0, sp, #440` for one call, then `add x3, x0, #80; mov x0,
x3` for the next): the address sat in x0 for a later reader, so the sum
wanted in x0 went elsewhere and was copied there. Letting a fixed hint
evict a recipe, when the recipe's next read is not before the hinted
use, would save the copy. Whether it pays is a cost question in the
shared preference code (`regalloc/operation.py`): the recipe is recreated
later, perhaps more than once. AArch64 now folds such constant ADDs into
addresses of their own before allocation (`fold_frame_offsets()` in
aarch64/placement.py), which removes this example; the general case
remains.

## Call preservation: sqlite3 and zstd investigation

The sqlite3-on-Genoa investigation in `doc/benchmark_log.md` distinguishes
opening an unused callee-saved register from replacing a useful resident.
No allocator behavior or experiment default changed in this investigation.
The tracer of `_try_preserve()` decisions used here (call, value, free
candidates, costs, occupants of each callee-saved register) is
`analysis/call_preservation.py` in git history (5f7ea696); it was removed
afterwards. `--capture --stop-before=x86_allocate_registers` gives an
independent input MIR snapshot. The value-flow checker proves that the
actual allocation preserves values; it does not judge the spill policy or
prove an alternative allocation profitable.

### The decisions in the requested functions

| Function and call | Decision and resulting assembly | What llc keeps |
|---|---|---|
| `sqlite3BtreeDataSize`: `sqlite3BtreeMoveto`, `free`, `sqlite3BtreeParseCellPtr` | Cursor and output pointers arrive in fixed caller-saved arguments. Every surviving register still holds the caller's entry value. Preservation passes its copy-versus-spill cost test but finds no free register; pointers store to the frame and reload after calls. | Cursor in RBX and output in R14, saving those registers once. |
| `sqlite3ValueText`: `sqlite3VdbeMemGrow`, then `memset` | The Mem pointer and encoding argument spill at the first call while all callee-save entry values remain resident. The pointer is restored for several later calls. RBX becomes available and is used later on the stringify path; the allocator is capable of preservation but opens it too late for the earlier region. | Mem pointer in RBX and encoding in EBP. |
| `sqlite3BtreeParseCellPtr`: `sqlite3GetVarint` | RBX/R14 hold decoded payload/header information, while the other surviving registers still carry their entry values. Page and CellInfo pointers spill when call arguments displace RDI and the call clobbers RDX. | Page and CellInfo pointers in R14/RBX; decoded fields use the other saved registers. |
| `sqlite3VdbeRecordCompare`: `sqlite3VdbeSerialGet`, `sqlite3MemCompare` | All surviving registers hold useful data: record offsets, varint positions, the field limit and a materialized global table base. KeyInfo and record pointers spill. Preservation again finds no free candidate, but entry-value exchange cannot help this region. | llc also spills record and KeyInfo pointers. It uses saved registers for offsets and call results; this is a choice among live values, not evidence that every pointer should be preserved. |
| zstd `ZSTD_compressCCtx`: `ZSTD_getCParams_internal`, `ZSTD_resetCCtx_internal` | Context, destination and size arguments spill while the caller's callee-save entry values remain resident. RBP is reserved for the frame, not an available register. | Context in R13, destination in R12 and source size in RBX. llc still spills other arguments. |
| zstd `ZSTD_createCCtx_advanced`: `memset` | The allocated context pointer spills because surviving registers hold entry values. A later call can preserve it in RBX after that register has opened. | Newly allocated context retained in a saved register across initialization. |
| zstd sequence decoder and fast external-dictionary matcher | The decoder successfully preserves several values across memmove before running out of surviving registers. The matcher has useful residents across `ZSTD_count_2segments`, with an existing memory copy for one of them. Both compilers still spill values. | llc makes region-specific copies into saved registers and spills other useful residents. These are pressure and residency controls for any proposed exchange policy. |

### Concrete proposals, all requiring default-off experiments

**Open entry-value registers at a bounded call region.** Extend the existing
TODO proposal for `call-preserve-exchange` to recognize a surviving register
whose original value is the caller's callee-save entry value, read only at
returns/unwind exits. Compare the complete cost of saving that entry value
once, restoring it on the region's exits, and copying the displaced pointer
with the stores/reloads the pointer will otherwise require until its death.
An already opened register should pay only its incremental cost. Plan the
region before inserting spill stores, so every later call does not make the
same decision independently. Preserve slot validity and unwind recovery on
all exits. DataSize, ValueText, ParseCellPtr and the zstd wrappers are direct
seeds; tak, gobmk and FixAndPrintObject remain regression controls.

**Choose residents across consecutive calls together.** In RecordCompare,
opening another callee-save register is impossible. Compare the record
pointers, offsets, returned lengths and cheaply rematerializable table base
over the whole SerialGet/SerialGet/MemCompare region, including uses before
the next call. A register is useful only if its value reaches the first use
without another forced eviction. Price a resident with a valid stack copy
by its additional restores, and count folded reloads differently from extra
loads. The zstd decoder and dictionary matcher guard against moving spills
from one frequently used value to another or admitting a resident that the
header immediately evicts. This refines the removed `call-region-residency`
experiment; its earlier failures still apply.

**Improve the diagnostic before changing policy.** Retain rejection reasons
and occupant origins in any experimental trace: rematerializable, copy cost,
reserved register, fixed call operand, entry value or useful resident. A
missing free register and an unprofitable copy demand different fixes.
Weighted allocator costs are hypotheses, not dynamic performance evidence.

Any prototype must stay behind `--regalloc-experiment`, use
`--check-regalloc`, and satisfy the complete regression ledger below:
sqlite3, all zstd workloads, SPEC and the LLVM suite, with total counts and
every losing function, code size, quiet-machine cycles and compile time.
Local pointer-spill reductions alone cannot justify a default change.

### The `call-exchange` experiment

The first proposal was measured as the experiment `call-exchange`
(doc/regalloc_operations.md, "Exchanging a caller's value at a call"). Unlike
`call-preserve-exchange` it only turns out a caller's entry value, never a
useful resident, and it prices the save where shrink-wrapping puts it. It
is not planned per region: each call decides alone, with the reloads after
the calls reachable from it as the benefit. Three versions were measured;
each fixed what the one before broke, and the ledger in
`doc/benchmark_log.md` (2026-10-28, "call-exchange") lists what the last one
still breaks. It stayed off: fewer executed bytes in SPEC and the LLVM
suite, but more instructions, and every guard above got worse again. The
next section's pricing replaced it as the default; `call-exchange` keeps
this one selectable.

- **A join that restores the entry value undoes the exchange.** The
  first version made every join with an exchanged predecessor take the
  entry value in memory. At return joins and on paths without a call
  that made the other edges store it and the frame setup cover paths that
  never needed it (sqlite3's `MemRelease`, `applyNumericAffinity`,
  `DataSize`): pushes executed for nothing. The join now takes the
  memory state only with a call ahead and when the edges bringing it in
  memory are at least as frequent as the others.
- **The save lands at the dominator of its points, out of loops.** Pricing
  the save at the call's block undercounted it whenever the store moved up
  to a block that runs more often.
- **Register choice matters for bytes.** zstd's `ZSTD_compressBlock_opt2`
  exchanges three pointers at its first call, into R12, R13 and RBP, and
  its hot loop then addresses through R13 and RBP with a displacement
  byte each: fewer instructions, more bytes. Taking the first paying
  register in class order rather than the cheapest keeps RBP and R13 for
  last, but there all three entry values pay and go. Neither pricing,
  by instructions or by bytes, sees what a register costs as an address
  base.
- **Push and pop instead of stack accesses is a byte win and an
  instruction loss.** gobmk's `approxlib`, `is_self_atari`, Pathfinder's
  `findNextLabel`, `tak`, sqlite3's `sqlite3ValueText`: the stack stores
  and reloads go, the copy, the push and the pop come, on every call of
  the function rather than on the paths that reload. The benefit counts
  each reachable call's reload once, so calls on alternative paths add
  up as though they all ran.
- **A save on the early-out path.** Lua's `luaV_settable` and its
  argument checkers (`luaL_checknumber`, `luaL_checktype`, `lua_concat`)
  push and pop a register on the fast path, for a value kept across a
  call on a conditional path; the same functions failed under
  `call-preserve-exchange`. Static branch weights put that path closer to
  the fast one than it runs.
- **The register is gone for a later, hotter value.** gobmk's `trymove`
  and `do_attack`, sqlite3's `moveToChild` and `reparentPage`,
  Fhourstones' `ab`, Lambda's `var_node::bind` and `reduce`: no pushes
  change, but other values spill instead, since the exchange decides at
  the call without seeing what wants the callee-saved register later.

The motivating cases did improve: life's `living::sums`, gobmk's
`order_moves` and `do_trymove`, sqlite3's `sqlite3BtreeMoveto`,
`sqlite3PagerAcquire`, `sqlite3VdbeMemDynamicify` and `likeFunc`. A
version worth another try plans the region: which values are read after
which calls on which paths, with path frequencies rather than reachability,
choosing the callee-saved registers for the region's values together, and
leaving out a function whose fast path has no call. The bytes-priced variant
(`call-exchange-bytes`) favours the exchange more and lost instructions in
sqlite3 in both versions it was measured in.

It was measured once more in functions compiled for size alone, where
bytes are what counts, on top of the pushes of doc/x86_isel.md ("Pushing
callee-saved registers"), and left out with the experiment
(doc/benchmark_log.md, 2026-12-28; b78886574 is the last commit with
`call-exchange-bytes`). It saved most in OpenSSL, whose functions keep
values across several calls on separate paths, and little elsewhere, and
it lost both ways:

- **Homes diverge per path.** The exchange moves values into RBX, R14 and
  R15 on one path and back before a join, and the next path takes R12, R13
  and RBP: the function saves more callee-saved registers than with spills
  (OpenSSL's `ossl_cipher_cbc_cts_block_update`, `OBJ_create`,
  `asn1_item_print_ctx`, the RSA-PSS parameter decoder grow).
- **Its saves do not become pushes.** They sit below early exits, so the
  pushes' half rule refuses them and they stay stores and reloads at
  several places, where the pricing counted a push and a pop.
- **Training-gap functions run more instructions.** In CPython, functions
  training missed but the timed input runs (`array_ass_subscr`, the JSON
  scanner and encoder, `_PyEval_GetAwaitable`) push the exchanged
  registers on every call.

Counting the later calls costs no measurable compile time any more, since
the reachable blocks are bit sets. A version for size would need the
region plan above, one home per value across the paths.

### The exchange by the reloads it saves, now the default

For disjoint results each crossing one call, sharing one save did not
pay on Zen 5 (doc/benchmark_log.md, 2026-12-30, "Disjoint results").

Placing last-use call inputs from the free end of a copy chain before
a reload avoids a spill but barely changed executed code on AArch64.

The default exchange, measured as the experiment `call-exchange-local`,
keeps call-exchange's pricing but counts as the benefit only the reloads
after the calls of the call's own block, which every path through the call
runs: the calls of alternative paths no longer add up as though they all
ran. Its ledgers changed it twice:

- **A frame charge that could not be priced.** A first version also
  credited the exchange with the frame setup it avoids where the spilled
  value would be the function's only stack slot, as at McCat's stepminB,
  which pushes and pops RAX besides the store and the reloads. Whether the
  slot stays the only one is not known at the call, since later spills make
  more, and the credit went to every exchange of a function: where other
  spills set the frame up anyway, reloads that folded into `imul` and `add`
  became a push, a pop and a copy each. Without it stepminB and life's
  `sums` still exchange, since a tie goes to the exchange.
- **Reloads that the register does not save.** tak, Lua's `luaV_settable`,
  `auxresume`, `luaH_new` and `str_sub`, Lambda's `var_node::bind`,
  paq8p's `recordModel` and gobmk's `get_read_result` read the value after
  the call in a comparison that folds the reload, as a call's argument or as
  a loop's block argument: the exchange turned each reload into a copy and
  added the push and the pop. Only a read that needs the value in a register
  counts now, as often as the first such read on each path runs, so a read
  on a path that seldom follows the call counts little (`luaV_settable`).

The ledger of the final version, alone and together with the call-free
joins of the next section, still lists four kinds of regression:

- **A join that takes the caller's value in memory for nothing.** After an
  exchange on one path, `_exchanged_on_entry()` takes the caller's value in
  memory at a join with a call ahead, even where no value after the join
  needs its register across that call: gobmk's `close_pattern_list` only
  calls `free` before returning. The other predecessors store the value,
  among them early exits, and once those stores run as often as the frame
  setup, frame layout turns them into a push and a pop on every path: gcc's
  `note_stores`, Ptrdist's `get_array_num`, Bullet's `processCollision` and
  `collideSingleContact`, espresso's `tautology`, Lua's `subexpr`, MiBench's
  `SearchEnv`. Static weights put the early exits, which these workloads
  take nearly always, at a few percent. On gcc's `ggc_alloc` the stores
  land on the hot path without a push; the call-free join gives that join
  its hot edge's bundle, and the loss goes. Dropping the rule returns half
  the losers to the code without the exchange, but loses larger wins:
  gobmk's `do_find_defense` and `order_moves`, gcc's `mark_set_1` and
  `cse_insn`, zstd's `HUF_decompress4X1`. Taking memory only where more
  values live into the join across a call ahead than callee-saved registers
  are spare keeps those and fixes most of the push cases, but loses SPASS's
  `top_GetLiteralsForSplitting`, where the memory state leaves the
  registers to a loop after the join rather than to a call; counting the
  values that cross each call ahead fixed fewer. A version that pays needs
  the register pressure after the join, not only the calls.
- **A store into a slot that already holds the value.** sqlite3's
  `sqlite3ExprDelete` and SPASS's `subst_ApplyIntern` keep a value in a
  callee-saved register across two calls, where it was reloaded after each,
  and the edge into a join that wants it in memory stores it back, although
  its slot holds it from before. Edge reconciliation stores at once, where
  deferred spill placement (`_emit_deferred_spills()`), which sees that the
  slot is filled through the entering value of a carried argument, would
  not. The fix belongs to reconciliation, not to the exchange: such an
  edge now is a place the slot is needed by, and deferred placement puts
  the store (doc/regalloc_spills.md, "Shared phi spill slots").
- **The register is wanted later by a hotter value.** Lambda's `reduce`,
  gobmk's `matchpat_goal_anchor`, gcc's `propagate_one_insn`, Ptrdist's
  `bc_divide`: the exchange decides at the call without seeing what wants
  the callee-saved register afterwards. Pricing every save at least at the
  entry's weight fixed `matchpat_goal_anchor` and `reduce`, but lost
  `reduce_vars`, a larger win.
- **Static weights over a loop that rarely runs.** hexxagon's `addMove`
  exchanges at a call in a growth loop the workload almost never enters.

Together with the call-free joins the two changes add up to about the sum
of each alone: `do_find_defense` keeps most of its gain, and `ggc_alloc`'s
loss goes.

## Return joins without a call ahead, now the default

McCat's bintr searches a tree recursively; its return join is reached from
the empty tree, which never touched the callee-saved registers, and from
the loop's exits, which saved them. The vote by edge frequency
(`_join_model_edge()`) gave the join the exits' bundle, the caller's values
in memory, so the empty-tree edge stored them and the frame setup could not
move below the null test, where llc shrink-wraps it. The allocator now
prices the bundles by the reconciliation each costs (doc/regalloc_entries.md,
"Joins without a call or a loop ahead"), as the experiment
`call-free-join` did first. Its first version, at
every join outside loops without a call ahead, fixed bintr and shortened
gobmk's `trymove` and `popgo`, hmmer's `sre_random` and gcc's `ggc_alloc`,
but its ledger listed three ways the price goes wrong:

- **A restore priced at the join.** A value the bundle keeps only in
  memory was charged a restore at the join's weight. The restore runs
  before the next use, which may be on a path most executions skip or
  fold into a comparison: gobmk's `komaster_trymove` and `is_ko` took a
  cold edge's bundle and restored on the hot edges, before a read most
  paths never reach. The restore is now priced at the next use's weight.
- **A loop ahead.** A join before a loop hands the loop the registers its
  bundle leaves, which the price does not see: zstd's
  `ZSTD_btGetAllMatches` and `ZSTD_RowFindBestMatch`, CrystalMk's
  `Crystal_Cholesky`, Lua's `luaH_next`. The join must reach neither a call
  nor a loop.
- **A cold path's registers.** paq8p's `ContextMap::mix1` and obsequi's
  `pack_safe` and `pack_vuln` return early when a loop does not run. The
  static weight of that path made its bundle, with ordinary values in
  registers, cheaper than restoring them at their uses after the loop; the
  hot edges then restored and copied them into the early path's
  registers, while the path itself almost never runs, and the restore it
  replaced folded into its reader. A bundle may not keep in a register an
  ordinary value that the vote keeps only in memory; the caller's values,
  rematerializable values and values the hot path would store only for
  the join (`ggc_alloc`) still may move.

After these restrictions the wins above keep their code and those
regressions compile as with the vote. The full ledger of the narrowed
version still lists regressions of three kinds, each the price of a win;
two further restrictions were tried on the functions involved and dropped:

- **A rematerializable value moved into a register.** At gobmk's `fastlib`
  and `do_play_move`, smg2000's `hypre_BoxArrayArrayDestroy` and sqlite3's
  `sqlite3VdbeHalt` the join takes the bundle of an edge that has a
  constant address or a zero in a register, and the value is then recreated
  at the join or above a branch, on paths that never read it. Restricting
  rematerializable values like ordinary ones gives these the vote's code
  back, but loses `trymove`, `is_suicide` and `is_edge_vertex`, whose wins
  are larger.
- **One caller's value kept in its register.** zstd's `FSE_readNCount_bmi2`
  and `ZSTD_compressStream2`, Bullet's `refreshContactPoints`, VersaBench's
  `deleteEntry`, gcc's `bitmap_copy` and hmmer's `DigitizeSequence`: the
  chosen edge brings one caller's value in its register while its path
  saves the others, so the frame is set up there anyway. Its saves become
  stores in the body rather than pushes, or the value is restored again
  after the join. Moving a caller's value only from an edge whose path
  saved none of them fixes these and `fastlib`, but loses `popgo`,
  `is_suicide`, `is_edge_vertex` and `edge_clamp_moves`.
- **Static weights at early returns.** espresso's `sf_free` and CrystalMk's
  `Crystal_div`: the price follows the static estimate of a null test or
  an empty-loop guard that the workload never takes, and the saves move
  off a path that never runs.

Statically the rule adds instructions: early returns get their own
epilogues, and saves that were pushes become stores where the frame's users
begin.

## Interpreter dispatch: a join keeps the slot, now the default

SQLite's bytecode interpreter `sqlite3VdbeExec` executed more instructions
with llpc than with llc, all of it allocation. Attributed to its opcodes
through the jump table both compilers emit, the dispatch itself was even;
OP_Column and the comparison opcodes' shared tail held the difference. Their
extra stores went into one slot: the output operand pointer `pOut`, which
the loop carries and the header keeps in memory, since more values live
through the loop's calls than there are callee-saved registers. The dispatch
join in front of the jump table takes the last round's pointer, reloaded
from that slot, on every edge but the one of the opcodes that compute a new
one. Its argument got a register and no stack copy: `_entry_state()` kept
the copy an edge brings only where every register would be clobbered before
the next use. So the back edge stored the pointer on every round, and
OP_Column and the comparisons stored it again when they took its register.
llc keeps these pointers in memory and stores them where dispatch computes
them.

`_join_keeps_slot()` (doc/regalloc_spills.md, "Shared phi spill slots") keeps the
copy when the edges that would have to store, by frequency, cost less than
the stores due on the back edges of the loops around the join through which
the argument reaches a header argument demoted into the same slot.
`join-drops-slot` leaves it out. Three narrowings came from measurements:

- **Edges into a loop.** Counting every downstream store into the slot,
  edges entering a loop included, made a join before a loop take the copy
  where the store on the entry was no more frequent than those into the join
  (sqlite3's `sqlite3WhereBegin`, whose loops run once per call). The copy
  changed nothing there except that the value now looked cheap to evict, so
  a mask the loop updates moved to the stack. Only back edges of loops
  around the join count now.
- **An edge block that only jumps.** In zstd's `ZSTD_btGetAllMatches`, the
  binary-tree search stores the smaller or the larger child's position on
  either branch. The rule moved one store onto an edge whose split block was
  empty: layout had removed it, and the branch reached the latch without a
  jump. Kept for the store, the block fell through to the latch and the
  other branch jumped, more jumps than stores saved. A store on an edge out
  of a block that only jumps now costs twice.
- **A chain of joins.** HPCCG's `generate_matrix` appends the entries of a
  27-point stencil row one neighbour at a time: each in-bounds neighbour
  stores the value and the column, advances both pointers and counts, and a
  join after it takes the old values or the new ones. The pointers and the
  count live in their slots across the row loop's calls. Each join compared
  its own stores against the back edge's and took the copy, so every append
  stored three values to save three stores per row. The rule first capped
  the saving at the join's frequency; now the joins further down the chain
  add their stores to the price, those of edges that bring a value already
  in the slot excepted, and the cap is gone, since a rare case of the
  interpreter whose pointer reaches the latch with the others was otherwise
  priced out (`test/x86/regalloc_loops/update_chain_slot.mi`).

The ledger, `join-drops-slot` against the default with llc beside it (zstd,
the function kernels, the SPEC subset and the LLVM suite of every size), has
fewer instructions in every suite, with fewer stack stores the largest
class. sqlite3's interpreter executes slightly fewer instructions than
llc's. The other large wins, sim's `big_pass` and `small_pass`, Ooura's
`cftmdl`, zstd's block compressors, gobmk's `compute_connection_distances`
and fannkuch, likewise store less to the stack. Statically every suite
shrinks too.

The regressions all come from static weights, which the price follows:

- **Updates that run on most rounds.** The stores move off the back edge
  onto edges that run more often than estimated. gobmk's
  `simple_ladder_defend` and `do_find_defense`, lencod's
  `SubPelBlockMotionSearch`, SPASS's `red_RewriteRedClause` and HPCCG's
  `generate_matrix` (the last two joins of its chain) store on the edges
  that compute a new value, which the workload takes on nearly every round
  where the estimate says half, and the back edge does not store on the last
  round either; their loops often run one or two rounds. A handful of
  functions in lencod, smg2000, espresso, gs and miniGMG lose a few thousand
  stores the same way.
- **Loops that run once per call.** sqlite3's `sqlite3WhereBegin` keeps two
  pointers in registers through loops that the estimate repeats and the
  workload enters for one round, and pays a reload and two increments more
  per call.

## Resumed loops: only joins that reach the back edge count, now the default

bzip2's `BZ2_decompress` is a state machine that can suspend and resume in the
middle of its loops: every `case N:` of the state switch sits inside a loop, so
such a loop has a second entry, and each decoder variable gets a phi at the
header and another at the resumption label. The two share a spill group. A
header argument nothing in the loop reads is demoted, as it should be. The join
at the label then has a register only on the cold switch edge and memory on the
hot edge of the loop itself, and took the register. `_join_keeps_slot()` exists
for this case, and would have kept the stack copy, but
`_slot_needed_after()` priced every join the argument feeds on its way, those
behind the loop exit included. In this function all variables end in the
function's return block, which saves them back to the state and has dozens of
incoming edges at the function's full frequency, so the price always won. The
back edge stored what the slot already held, and an eviction on the refill path
stored it once more.

`_reaching_priced_edges()` restricts the chain to joins on a path of block
arguments to the source of a back edge that is priced: the joins "on the way",
those of enclosing loops included, since the demoted slot can be the outer
loop's. `join-slot-whole-chain` restores the walk over every join.
`test/x86/regalloc_loops/resume_join.mi` holds the shapes, with
`resume_join_whole_chain.mi` beside it; `update_chain_slot.mi` keeps the chain
inside a loop priced as before.

The ledger, `join-slot-whole-chain` against the default with llc beside
it (bzip2, zstd, the function kernels, the SPEC subset, gobmk's and gcc's
other inputs and the LLVM suite of every size), lowers bzip2's decoder clearly
and moves little else, and what it saves are stack accesses.
gobmk's `compute_primary_domains` and `attack2` gain the most of the rest. The guards of the earlier join rules (`sqlite3VdbeExec`,
`sqlite3WhereBegin`, `generate_matrix`, `ZSTD_btGetAllMatches`,
`komaster_trymove`, `simple_ladder_defend`, `ContextMap::mix1`,
`SubPelBlockMotionSearch`) are unchanged or better.

What gets worse:

- **Padding on the path.** sqlite3's `lookupName` executes the alignment `nopl`
  of a moved loop, which is nearly its entire increase; the allocation itself
  adds a handful of instructions. consumer-typeset's `MinSize` has no more stack
  accesses and fewer jumps, and rises by a few dozen instructions that no class
  of memory or move accounts for.
- **A join off the way to the back edge.** Its stores no longer count against
  the copy, although they are still due (`dead_end_join` in `resume_join.mi`):
  the latch's stores move to the cold resumption edge, which is the point, and
  the side path that does not reach the latch pays a store and a few reloads
  more. No function of the ledger loses more than a few instructions this way.

An experiment that went further and kept an argument its loop does not read in
memory at such a join is gone again. On top of this change it saved next to
nothing in bzip2 and cost instructions in `BZ2_hbMakeCodeLengths` and in
`ZSTD_compressBlock_doubleFast`; it is in the git history (2f59fb79).

The rest of the decoder's stack traffic is another matter: most of it sits on
header arguments of the Huffman loops, where `_join_keeps_slot()` is not
consulted at all, and the block frequencies say the exchange edge between its
phases is far colder than it is at run time. That is a question of which values
stay resident in the loop, not of this rule.

Placing the entries of such a cycle together, one register per value at all
of them, does not help: only the cycle's header is placed as a loop entry, and
the other resumption labels are ordinary joins whose predecessors are all
allocated by then. In xz's `lzma_decode` the values move between registers
inside the cycle, and the cold switch arms copy into what the hotter edges
bring, as they should; keeping the arriving registers at the header changed
nothing.

## Dispatches: a value few handlers read stays out, now the default

CPython's `_PyEval_EvalFrameDefault` and `sre_ucs1_match` end every handler in
a jump to one block with hundreds of successors. That block is allocated as a
loop entry, and the live-in values compete for its registers by nearest next
use. Next use is the minimum over the successors, so a value that one handler
of hundreds reads in its first instruction ranks ahead of one that most
handlers read further in. The registers went to slots and to an address
rematerialized by `lea` that hardly any handler needed, and each round put them
back: the back edge of every handler restored them, and the handlers then
mostly ignored them.

`_rarely_read_after_dispatch()` measures what next use cannot, the share of the
outgoing frequency whose successors read the value before the dispatch runs
again. Below a quarter, a value with a stack copy or a recipe is left out; the
few handlers that read it reload it. The block itself reading the value, a
block with few successors, and an argument of the block without a home in
memory all keep today's behaviour. `dispatch-keeps-rare-reads` restores the old
filling. `test/x86/regalloc_loops/dispatch_rare.mi` holds the shape and the
negatives, with `dispatch_keeps_rare_reads.mi` beside it.

The ledger, the rule against the old filling with llc beside it
(all CPython kernels, zstd, the function kernels, the SPEC subset and the LLVM
suite of every size), changes the code of those two functions and of nothing
else, in any program. Both fall on every CPython kernel. The saving is reloads
from the frame and `lea` of the recipes; the evaluator spends some of it again
on register moves, a constant now living in a freed register among them. The
other interpreters of the corpus (Lua, sqlite3's `VdbeExec`) keep their code, so
the rule is narrow, and its reach beyond CPython's dispatch has yet to be shown.

What gets worse, every regression of the instruction ledger and of the cycle
measurement, with what it was traced to:

| Regression | Size | Cause | Verdict |
|---|---|---|---|
| `regex_dna` cycles | +1.0%, 2.4% fewer instructions | The hottest loop of `sre_ucs1_match`, unchanged code, starts elsewhere in the function; moving it alone by 16 to 48 bytes spans three times the change | placement |
| `unpickle` cycles | +1.0%, same instructions | Later functions move; relinked at base's addresses it is not slower | placement |
| `json_loads`, `scimark-fft`, `richards`, `unpack-list` cycles | +0.06% to +0.38% | Change sign with the code offset | placement |
| Unchanged code in 238 function/kernel pairs | +28,693 instructions in sum | Different paths and environment of the two runs, which CPython hashes into dicts; one binary with one path and environment repeats exactly | input of the measurement |
| Evaluator handler 180 | +1.6M in `richards` | Copies of the instruction pointer for a shared deoptimization exit whose register changed | accepted side effect |
| Evaluator handler 159 | up to +1.2M per kernel | Its own spills reshuffled, three frame stores more per execution | accepted side effect |
| Evaluator register moves | +0.72G | One `mov $1` per dispatch in place of a `lea`, beside about three frame loads fewer | not a regression |

No handler group executes more reloads of any kind, so the handlers that read a
value left out are rare at run time too. The edge shares are static, uniform
over an indirect branch's targets, and a workload whose few hot handlers all
read a left-out value would pay a reload in each; none of the corpus does. The
threshold is not on an edge: the shares are at most 0.14 for the values left
out and at least 0.82 for those kept, and 0.15 and 0.40 give the same code. Only
these two functions, with 228 and 37 successors, change under the rule; a lower
successor limit was not tried.

## Dispatches under a profile: readers by frequency, now the default

With a profile and ThinLTO, CPython's evaluator lost the registers of its
dispatch again, on every workload (doc/benchmark_log.md, 2026-11-14). The
profile inlines the callees of the handlers and promotes their indirect
calls: a deallocation compares the type's function pointer with the
address of the function the profile saw, and the evaluator ends up with
several hundred such comparisons against a few dozen addresses, on paths
that hardly run. Three things then went wrong at the one block all handlers
jump to, and each has its rule now.

- **Any read counted as a round that reads.** `_dispatch_reads()` added a
  successor's whole frequency for a value read on any path from it. The
  compared addresses are read on some path of nearly every handler, so
  their share was high and the rule of the section above kept them. They
  have recipes, the handlers' calls clobber their registers, and every
  handler made them again in front of the dispatch. Now a successor
  counts by the frequencies of the blocks that read the value, relative
  to its own, at most one.
- **A recipe needs no register here at all.** Made where it is read, an
  address costs one instruction in the rounds that read it. Held at the
  dispatch it costs a register every round, and its recipe behind every
  handler that lost it. No value with a recipe takes a register of the
  dispatch any more. llc's code agrees: it makes even the address of the
  dispatch table again in front of each jump.
- **The nearest reader stood for all.** `_lost_before_use()` rejects the
  register of an argument whose next reads run less than a quarter as
  often as the join, where a clobber may reach it first. The lookahead's
  weight is that of the nearest readers: at a dispatch one successor of
  hundreds. The instruction pointer and the frame, which every round
  reads, were demoted into slots that way: stored behind every handler and
  loaded at the start of the next. For a dispatch, the share of the rounds
  that read the argument now says how often its next reads run. The
  argument keeps its register, and the calls that clobber it, on paths
  that the profile says are rare, save it around themselves.

The three were the experiments `dispatch-read-frequency`,
`dispatch-drops-recipes` and `dispatch-use-share`; the off-switches
`dispatch-counts-any-read`, `dispatch-keeps-recipes` and
`dispatch-nearest-reader` restore the earlier decisions one by one.
`test/x86/regalloc_loops/dispatch_profile.ll` has the shape in small:
seven handlers alike and a rare one, more loop state than callee-saved
registers, and an address compared on a path taken once in 100,000
rounds. `dispatch_profile_asm.mi` holds its code,
`dispatch_profile_before_asm.mi` that with all three switches, and
`dispatch_profile_recipes_asm.mi` that with the rule for recipes alone.

The ledger, the three rules against the same checkout without them
(doc/benchmark_log.md, 2026-11-14, has the numbers): the LLVM suite of
every size, the SPEC subset, zstd and the function kernels compile to the
same assembly, file for file, so the rules reach no dispatch of theirs.
Only CPython changes. With a profile and without, every one of its
workloads executes fewer instructions and its evaluator is shorter in
each; none takes more cycles than its code offsets vary by. The functions
that execute more are the dict and set lookups whose path through the
table follows the executable's path and environment, a few thousand
instructions each, as in the ledger of the section above. Compile time
does not move.


Not tried: a dispatch block also stores an argument it keeps in a
register into its slot every round where some handler's call needs the
copy, which a store in front of those calls would replace; and a value
without a recipe or a stack copy that few rounds read still keeps the
register it arrives in. A fourth experiment, filling registers with
values in memory whose next use lies behind the loop where enough rounds
read them, was worse: the loop tree is right about those, they are the
callee-saved values that only the return reads.

## Dispatch latch: header registers at the handler tails, now the default

**Evidence.** CPython's evaluator under a profile: every handler ends by
decoding the next instruction and jumping to the latch, one block in
front of the dispatch that all handlers share. The tail of the handler
that stores two locals computes the next argument and the Python stack
pointer into each other's registers and exchanges them through a third,
and the latch itself copies the opcode into the register the dispatch
indexes with, on every round. Which handlers pay such exchanges changes
with anything that changes the registers the dispatch holds its values
in; a change of constant placement in front of the loop moved them
(doc/benchmark_log.md, 2026-11-14).

**Cause.** A handler tail is allocated before the latch, which has no
entry state yet. The registers of the dispatch, the loop header, reach
the definitions in the tail through the latch's arguments
(`_allocated_header_preferences()` in `_desire()`), unless another
argument of the latch arrives in the wanted register on any edge
allocated so far (`_join_register_conflicts()`). That guard is for a
join of a few edges, whose arguments take the registers they arrive in:
claiming a header's register for one argument while another sits in it
makes a permutation. Among the hundreds of edges into the latch one
handler always leaves some argument in some other argument's register,
so after the first few handlers no tail gets a hint. The tails then take
free registers in their fixed order, and whether that is the header's
register is chance.

**Mechanism.** The register is withheld only where the join is expected
to give it to another argument (`_join_claims()`):

- Another argument that feeds an allocated header itself claims that
  header's register and no other. The header's vote carries the back
  edge's frequency, all that flows through the join, so it decides the
  join for that argument too; the registers it arrives in on the edges
  allocated so far do not predict where the join holds it.
- An argument without a header claims the registers it arrives in on
  most of the allocated edges, by frequency. An edge that deviates from
  the rest pays its own transfer whatever the hint does.

Two variants were measured. The second rule alone for every argument
(`join-hint-plurality`) changed nothing where the deviating handler is
the first to be allocated, which the order of the blocks decides: the
test `latch_header_hint_asm.mi` (test/x86/regalloc_loops) has a handler
that swaps two carried values in front of the others. Both rules together
(`join-hint-claims`) are what went in; `join-hint-any-edge` restores the
earlier guard.

**Effect.** Handler tails decode into the dispatch's registers: fewer
moves in front of the jump to the latch, and none in the latch. Outside
interpreters little changes: a join of two or three edges rarely has an
edge that deviates before its other arms are allocated.

**Ledger** (doc/benchmark_log.md, 2026-11-14 and 2026-11-15): CPython
with and without a profile, the SPEC subset, zstd with the function
kernels, and the test suite at every size, executed instructions of
both variants against the earlier default; the test suite with each as
the default. Every function that rises is listed there. The earlier
variant changes only the evaluator; the one that went in also moves
small joins elsewhere, by little in either direction.

**Left.** The jump handlers still exchange the next instruction pointer
with the next argument (TODO.md): the pointer is computed while the old
one waits for its store, which is the order of the block, not a hint.
Compile time is kept by the sums per join, held until another block is
allocated.

## Loop entry: what the header turns out unread, now the default

**Evidence.** zstd's sequence decoders (`ZSTD_decompressSequences` and
the variant with a split literal buffer). The sequence loop carries
eleven values as arguments of its header. The header block reads six of
them, the three table indices and the three table bases, and its own
temporaries take every register of the bank: the other arguments it
turns out before any read. Since the header's entry state has them in
registers, every back edge has to bring them back, a load each round,
and where the header turned out a value that changed, a store as well.
The allocation depended on how many registers were free when the loop
was entered: with one more, one more such argument was admitted. A
constant defined in front of the loop and never read in it held that
register before the sites of constants changed, and the decoders lost
when it went (doc/benchmark_log.md, 2026-11-14).

**Cause.** A value read inside the loop is admitted at the entry while a
register is free, whatever the loop's budget says: the budget is the
peak over all blocks of the loop, which may be on a rare path
(doc/regalloc_entries.md, "Choosing loop-entry values"). The header block is on
every path. What it does to a value that enters in a register and is not
read there is known before the loop is allocated.

**Mechanism** (measured as `entry-header-budget`; `entry-admits-unread`
restores the earlier admission). The registers left for the
arguments the header does not read are the bank less what the header
block needs at once, counted on the block (`_header_demand()`): the
values it defines while they are live, and the arguments it reads, each
from the start of the block to its last read there, or to the end if it
lives on.
Such an argument takes one of them, and one that finds none takes the
path of a value only needed after the loop: an exchange with a dormant
resident, or memory, where the back edge stores it once instead of
loading it for the header to store.

Only arguments use up that count. A first version let every value
admitted earlier use it up, the residents among them, and took registers
from arguments in loops whose headers do not run short (zstd's
compress loops): a resident yields to the header's temporaries more
cheaply than an argument does, it has no store on the back edge.

What does not count, found with earlier versions that took the block's
measured pressure less the entering values, and then every entering
value the block reads for the whole block: a value with a recipe,
defined in the block or entering, which yields its register at no cost
(the block in front of CPython's dispatch loop defines a dozen hoisted
addresses and constants, and the arguments it passes on lost their
registers to them; zstd's double-fast matcher carries its hash
multiplier as an argument); an entering value behind its last read;
anything in a block that clobbers registers, where the question is
which registers survive and not how many are left (such a header has no
count and admits as before); and every value that lives through the
header, read there or not. The last came out of the test suite at every
size: SIBsim4's `align_get_dist` and lencod's `dct_chroma` have headers
that read invariants which arrive in memory or can go there, and the
allocator had kept the unread arguments and restored an invariant for
its read, one load on a round where an argument kept out costs a store
and a load.

**Ledger** (doc/benchmark_log.md, 2026-11-15, two entries): zstd, the
SPEC subset, the function kernels, the test suite at every size and both
CPython builds, executed instructions against the allocator before the
rule, with every function that rises and every function with more
executed stack accesses. zstd's decoders and hmmer's `P7Viterbi` are
what it gains; the test suite at every size is even, six functions
changing by little.

**Left.** An argument past the count still tries the exchange with a
dormant resident before it goes to memory, and gets that register where
the resident is cheaper in memory. The header takes it back all the
same: the count had no register for the argument even with every
dormant resident out. The fixture `loop_entry_unread_arguments_asm.mi`
shows it, six of its nine unread arguments enter in the caller's
callee-saved registers and are stored in the header.
`entry-unread-to-memory` sends such an argument to memory at once. By
the estimated cost it helps the fixture and costs the split-literal
decoder a little; it widens what the rule changes and wants its own
counts.

**Risk.** The count is of the header block alone. An argument first read
in the block behind the header, with the header short of registers for
a few instructions, enters in memory and is reloaded where a register
might have survived; and an argument read late in a long header block
counts as read although the block may turn it out before. Both need to
know when a block runs short, which the peak does not say.

## Clobbered registers: pricing the borrowed surviving one, parked

**Evidence.** Lua's interpreter under PGO (`luaV_execute`). An opcode
handler defines a value it reads after a call. When the value is placed,
the only free registers are ones the call clobbers, so `_take_register()`
turns out a value from a surviving register, any value read later than
the one being placed ("Choosing locations" in doc/regalloc.md). The value
it turned out was one the dispatch reads every round, and the dispatch
stored it on every round.

**Mechanism** (measured as `crossing-prices-clobbered`). The lookahead
gets a `crossing_weight`: the weight of the hottest first read behind a
clobber, on the paths that cross one, the maximum over paths and, like
`affinity_clobbers`, followed through phis. Keeping the value in a
clobbered register costs a store before the clobber and a restore after
it at that weight. The eviction takes only an occupant whose own store
and restores (`_spill_restore_cost()`) cost less. Otherwise the value
takes the clobbered register and is stored around the clobber. Doomed
occupants stay free to take.

**Copies at joins.** Unrestricted, the rule lost where the placed value
feeds a block argument ahead. Its register is then the value's home at
that join, and a register its clobbers take costs copies on the join's
edges on every round, which the crossing weight does not count. In zlib's
`inflate`, `hold` moved from RBX to RAX at a join entered 158M times, and
copied on its edges. In CPython's `_PyEval_EvalFrameDefault`
register-to-register moves under unpack-list rose from 488M to 969M. Both
had no extra stack traffic. The second version leaves such a value to the
uncosted rule (`Summary.transfers`), and that removed the CPython loss.

**Ledger** (executed instructions, DynamoRIO, the rule against the
allocator without it; per suite the geomean of the workloads).
Unrestricted, against 2fe3852d: Lua PGO −1.86%, CPython PGO −0.80%
(unpack-list and unpack-tuple +4.6% and +4.9%), zlib plain +1.12%, zstd
plain +1.02% (`ZSTD_decompressSequences` +1.38G), the plain
llvm-test-suite programs −0.85%, the rest within 0.4%.
Restricted, against 2ba21a36:

| suite | PGO | plain |
| --- | --- | --- |
| Lua | −1.71% | −1.75% |
| CPython (26) | −1.07%, all lower | |
| sqlite3 | +0.27% | +0.52% |
| spiff | +0.43% | 0.00% |
| zlib (4) | +0.01% | +2.19% (inflate +3.41%) |
| zstd (4) | −0.01% | −0.02% |
| bzip2 (3) | −0.09% | −0.05% |
| xz (5) | +0.01% | +0.18% |
| function (39) | | −0.09% (fannkuch −1.18%) |

The rises of single functions: zlib's `inflate` +0.50G to +1.57G per
plain workload, Lua's `match` +169M (plain), `sqlite3VdbeExec` +125M
(plain), xz's `lzma_lzma_optimum_normal` +86M (plain), spiff's
`G_do_miller` +41M (PGO).

**What zlib's plain `inflate` pays.** Under the restricted rule, its
LEN state, entered 104M times, stores `bits`, `have` and `next` to the
stack in front of the refill loop, three stores on 71M passes, which the
loop's exit to `inf_leave` reads back. In the refill loop the values move
through more copies, and an `xchg` appears. The function executes 410M
more stack stores, 252M more stack loads, 232M more register copies and
96M `xchg` in the inflate workload. The refill loop has one register fewer than without the rule:
RBX, which main uses there.

The cause is not verified. The likely one is that the comparison is
local: a refused eviction leaves the caller's value in its callee-saved
register at the colder placement. The hotter demand behind it then turns
out loop values instead, although the caller's value had to go at some
point and its store at the entry is paid once. Under PGO the same
function is even (+0.01% to +0.03%), so the static estimates of the plain
build add to it.

**Left.** Two follow-ups:

- Price the borrowed register with what keeping it in place costs later.
  An occupant that a hotter placement in the same region will turn out
  anyway is free to take now.
- Count the copies at joins into the crossing weight, so that values
  feeding block arguments need not be excluded.

The fixture is a function that keeps five loads summed and one more
loaded value across calls to `g` and `h`. Under the rule both stay in
RCX and RAX and are stored around the calls, rather than taking RBX and
R15 from their caller's values.

**Patch** (against 2ba21a36; the experiment is not in the code):

```diff
diff --git a/regalloc/flow.py b/regalloc/flow.py
index 70a38173..b6ea8264 100644
--- a/regalloc/flow.py
+++ b/regalloc/flow.py
@@ -77,6 +77,10 @@ class Summary:
     next_use: int = _NEVER
     transfer: int = _NEVER
     use_weight: float = 0.0
+    # The weight of the hottest first use behind a clobber, on the paths
+    # that cross one: what keeping the value in a register the clobber
+    # takes costs in restores. It follows affinity_clobbers through phis.
+    crossing_weight: float = 0.0
     may_clobber: RegisterUnits = 0
     # Soft coalescing preference across phi edges, not this lifetime's hazards.
     affinity_clobbers: RegisterUnits = 0
@@ -87,6 +91,11 @@ class Summary:
     def distance(self) -> int:
         return self.next_use // 4
 
+    @property
+    def transfers(self) -> bool:
+        """Whether the value feeds a block argument on some path ahead."""
+        return self.transfer < _NEVER
+
     @property
     def desired_register(self) -> Register | None:
         hint = min(
@@ -107,6 +116,7 @@ def _shift(summary: Summary, distance: int) -> Summary:
         min(summary.next_use + distance, _NEVER),
         min(summary.transfer + distance, _NEVER),
         summary.use_weight,
+        summary.crossing_weight,
         summary.may_clobber,
         summary.affinity_clobbers,
         summary.local_before_use,
@@ -128,6 +138,9 @@ def _merge(first: Summary, second: Summary) -> Summary:
         # rare opcode right away is hot (SQLite's sqlite3VdbeExec). A sum
         # would count a use twice where the paths join before it.
         use_weight=max(first.use_weight, second.use_weight),
+        # By the hottest path for the same reason: a path without a clobber
+        # costs nothing.
+        crossing_weight=max(first.crossing_weight, second.crossing_weight),
         may_clobber=first.may_clobber | second.may_clobber,
         affinity_clobbers=first.affinity_clobbers | second.affinity_clobbers,
         # A union across successors is not an unavoidable clobber.
@@ -337,6 +350,7 @@ class FlowInfo:
             if event.kind is _Kind.CLOBBER:
                 summary = replace(
                     summary,
+                    crossing_weight=max(summary.crossing_weight, summary.use_weight),
                     may_clobber=summary.may_clobber | event.units,
                     affinity_clobbers=summary.affinity_clobbers | event.units,
                     local_before_use=summary.local_before_use | event.units,
diff --git a/regalloc/regalloc.py b/regalloc/regalloc.py
index b5631a5d..9272eef4 100644
--- a/regalloc/regalloc.py
+++ b/regalloc/regalloc.py
@@ -161,6 +161,11 @@ DEBUG = False
 #   register the loop clobbers before its next read also where its slot is
 #   filled and every read in the loop has a memory form, rather than
 #   entering in memory (_slot_serves_loop()).
+# - crossing-prices-clobbered: a value placed where only registers that
+#   its clobbers take are free evicts a value out of a surviving one only
+#   where that eviction costs less than the stores and restores the
+#   clobbers cost it on the hottest path through one, rather than whenever
+#   the evicted value is read later than the placed one (_take_register()).
 # Successors from which a block counts as a dispatch.
 DISPATCH_SUCCESSORS = 8
 
@@ -185,6 +190,7 @@ REGALLOC_EXPERIMENTS: frozenset[str] = frozenset(
         "unread-out-first",
         "keep-addresses",
         "entry-takes-clobbered",
+        "crossing-prices-clobbered",
     }
 )
 
@@ -1614,6 +1620,7 @@ def _evict_register(
     avoid_units: RegisterUnits = 0,
     farther_than: int = -1,
     loop: Loop[Block] | None = None,
+    cheaper_than: float | None = None,
 ) -> Register | None:
     """Free a register in `register_class` by spilling whoever holds it.
 
@@ -1627,7 +1634,9 @@ def _evict_register(
     preheader.
     `farther_than` narrows that to values used further away than the one asking,
     for callers that would rather not evict at all than evict something needed
-    sooner than what they are placing.
+    sooner than what they are placing. `cheaper_than` narrows them to values
+    whose spill and restores (_spill_restore_cost()) cost less, for callers
+    that have a cheaper way to place their value.
     """
     victim: Value | None = None
     victim_register: Register | None = None
@@ -1644,6 +1653,12 @@ def _evict_register(
         doomed = _doomed(state, occupant)
         if not doomed and distance <= farther_than:
             continue
+        if (
+            cheaper_than is not None
+            and not doomed
+            and _spill_restore_cost(state, occupant) >= cheaper_than
+        ):
+            continue
         dormant = (
             loop is not None
             and loop.depth > 0
@@ -1734,11 +1749,14 @@ def _take_register(
     avoid_units: RegisterUnits = 0,
     distance: int = 0,
     loop: Loop[Block] | None = None,
+    crossing: float | None = None,
 ) -> Register:
     """A register from `register_class`, spilling someone out of one if needed.
 
     `distance` is how far off the next use of whatever is being placed is, which
-    decides who is worth turning out for it.
+    decides who is worth turning out for it. `crossing` is the placed value's
+    crossing weight (regalloc/flow.py), under crossing-prices-clobbered: what
+    a free register that `avoid_units` clobbers costs it.
     """
     available = _available_from_class(
         state.assigned_units,
@@ -1754,6 +1772,12 @@ def _take_register(
         # value that is needed later out of one it may keep is the cheaper
         # trade: it pays for itself once and leaves this value in a register
         # throughout.
+        cheaper_than = None
+        if available is not None and crossing is not None:
+            # Unless the eviction costs more: a store before the clobber and
+            # a restore after it on the paths that cross one, on the scale of
+            # _spill_restore_cost().
+            cheaper_than = 2.0 * (2.0 * crossing)
         register = _evict_register(
             state,
             register_class,
@@ -1762,6 +1786,7 @@ def _take_register(
             avoid_units,
             farther_than=distance,
             loop=loop,
+            cheaper_than=cheaper_than,
         )
         if register is not None:
             return register
@@ -1778,6 +1803,23 @@ def _take_register(
     return register
 
 
+def _crossing(state: RegAllocState, value: Value) -> float | None:
+    """What taking a register its clobbers take costs `value`, by the
+    weight of its hottest read behind one, under crossing-prices-clobbered;
+    None otherwise, which leaves _take_register() to evict uncosted.
+
+    Not for a value that feeds a block argument ahead: its register is a
+    home at that join, and one its clobbers take there costs copies on the
+    edges every round, which the crossing weight does not count (zlib's
+    `inflate`, CPython's `_PyEval_EvalFrameDefault`)."""
+    if "crossing-prices-clobbered" not in state.ctx.experiments:
+        return None
+    ahead = state.next_uses.lookahead(value)
+    if ahead.transfers:
+        return None
+    return ahead.crossing_weight
+
+
 def _try_preserve(
     state: RegAllocState,
     original: Value,
@@ -2437,6 +2479,7 @@ def _pin_fixed_and_tied(
                     pinned,
                     tied_avoid_units,
                     _next_use_distance(next_uses, tied_result),
+                    crossing=_crossing(state, tied_result),
                 )
 
             if current_register is None:
@@ -2489,6 +2532,7 @@ def _place_arbitrary_tie(
             pinned,
             avoid_units,
             _next_use_distance(state.next_uses, result),
+            crossing=_crossing(state, result),
         )
     _assign_register(state, result, register)
     pinned.add(result)
@@ -2911,6 +2955,7 @@ def _assign_results(
                     loop=next(
                         iter(state.ctx.loop_rematerialization.get(result, {})), None
                     ),
+                    crossing=_crossing(state, result),
                 )
             _assign_register(state, result, register)
             pinned.add(result)
```

## Loop entry: room for the values crossing a loop's calls, now the default

**Evidence.** BitBench's five11 on AArch64: a nested loop whose inner loop
calls malloc for each word it unpacks. All of x19 to x28 hold values at
the inner loop's entry, four of them living through it unread: the outer
loop's counter, bound and list head, and the constant 256. The word
crosses the call and finds no surviving register free, so it is stored
before and reloaded after malloc on every round. `_spill_across_call()`
only exchanges a caller's value waiting for the return; it never evicts
an ordinary dormant occupant. llc keeps the word in the constant's
register and recreates the constant once per outer round.

**Mechanism** (measured as `entry-call-room`; doc/regalloc_entries.md, "Room for
the values crossing a loop's calls"). The
decision is made at the loop entry, where the header state is chosen and
the back edges follow it, rather than at the call, where an eviction
would have to be repaired on every back edge. The demand per call is
counted once per loop in one backward walk (`_prepare_call_demand()`);
the entry weighs it against the surviving registers and turns out only
as many unread live-ins as calls are short, each only if it pays for
itself at those calls' frequency (`_make_call_room()`).

AArch64's FP bank lists Q registers, of which calls keep only the low
halves of V8 to V15: a register counts as surviving where a part of it
does, and holds across the calls a value whose own register fits in that
part, a double in D8 but no vector in Q8. A vector crossing a call is
therefore demand the surviving registers cannot meet; S and D demand are
not told apart from Q demand yet.

**Static weights.** In richards' `schedule`, a call on the tracing path,
which never runs, gets half the loop's frequency from the static
estimate. Turning out a caller's entry value for it leaves the cheapest
eviction for a later definition to the loop's constant: `_two_part_cost()`
divides a recreation by the distance to its next read, so a constant
read every round costs less than the values around it, and it is
recreated after the hot call each round. With a measured profile the
experiment changes nothing there. Pricing a recreation in full where the
current loop reads the value fixes the function alone but not in the
program, and loses elsewhere; restricting the demand to calls that run
on every round loses the gain of aha's `search`, whose calls are on
conditional paths.

**Dispatch loops.** The room is sized per call, yet the values crossing
different calls can be live together at a join. In a loop of a computed
goto whose two handlers each call, the header of one handler counts one
crossing value per call and turns out one caller's value; the dispatch,
a loop entry of its own, then carries both values and has a surviving
register for one only. Without the turn-out, Belady at the dispatch had
turned out a second caller's value; with the free register taken, the
second argument's next use lies beyond the caller's value and it goes to
memory, a store and a reload per round. Counting the entering values
together at the header (the k-th turn-out pays for the next of them in
order of the calls they cross) does not reach it: the second value is a
header argument of the dispatch, and the room is made at the end of
_entry_state(), after the arguments are placed, when it is already
demoted. Making the room before the arguments are placed would; until
then a loop holding an indirect branch records no demand. Naming the
freed register as the crossing value's preference did not change the
dispatch either.

**Left.** The register a turn-out frees goes to whichever value the walk
places next; in a loop whose crossing value is the next round's header
argument, it may take a different register than the argument and copy on
every round (Shootout-C++/moments under PGO, luaL_findtable). AArch64's
`sums_call` in test/aarch64/float_pressure_asm.mi shows the same with
recipes: the four sums placed before the room turns out the constants
arrive in D3 to D6 and are copied into D8 to D11 on the back edge each
round. Making the room between the values that arrive in registers and
the others removed the copies there, but over the corpora it stored
more than it saved, and --check-regalloc rejected two functions (the
caller's frame pointer lost at a call; a reload from a slot with no store
on one path), which were not examined further.

## Mandel: invariant residency and scalar spill carriers

These are proposals for default-off experiments. The Mandel follow-up changes
constant selection and layout; it makes no allocator changes. Paired assembly
and the complete move accounting are in the dated entry in
`doc/benchmark_log.md`.

**Fold an invariant at its consumer instead of restoring it on the edge.**
Mandel's row coordinate is stored once, then restored by `VMOVUPSrm` in the
pixel loop's incoming edge block. The pixel block receives an ordinary
register argument and adds it to a product. LLVM leaves the invariant in its
slot and uses `vaddsd slot(%rsp), product, result`. The allocator's
`_fold_reload()` only considers values currently resident solely in memory,
so the edge restore has already removed the opportunity. At the inner loop's
join, coordinate arguments similarly arrive in registers; LLVM folds their
stack reads into the adds preparing `hypot`.

A candidate experiment would retain a stack-resident boundary value when its
first consumer can read memory, pricing all incoming paths and later uses
together. It must not add an instruction to a path already carrying the value
in a register. Scalar add also needs to fold either input: the target's
natural commutation table currently covers legacy SSE scalar add/multiply,
not their untied VEX forms, and `fold_reload()` only tries a commuted fold for
integer comparisons. A correct target extension must preserve unobserved
upper-lane facts, update the original-to-replacement operand mapping and teach
the allocation checker about the commuted fold. Adding a target swap alone
does not address the edge residency decision. Measure this separately from
admission and victim-choice work already underway.

**Move scalar spill carriers at their observed width.** Selected scalar FP
values use `x.vr128`, the same carrier as packed values. `make_spill_slot()`,
`spill()` and `reload()` therefore preserve the whole XMM value with
`VMOVUPS`, while LLVM uses `VMOVSD` for the corresponding scalar slots. Most
of the opcode-count difference is this replacement of one move by another;
it is not additional spill traffic. The row-coordinate restore above is an
actual extra move and must be accounted for separately.

A lane-demand fixed point, analogous to GPR `narrow_reads()`, could prove that
only the low scalar lane is observed through copies, block arguments, ABI
operands and scalar operations. Scalar arithmetic can carry its first input's
upper lanes into its result, so opcode spelling alone is insufficient.
Packed readers, insert/extract operations and full-width escapes must retain
the full carrier. The slot, stores, reloads, folded accesses, stack contents
SSA and checker transfer widths must change together. Replacing `VMOVUPS` by
`VMOVSD` after allocation without those proofs can destroy live upper lanes
or leave stack coverage inconsistent. Start behind an experiment, with
upper-lane observation fixtures and suite-wide instruction, byte, frame-size
and memory-access ledgers; a smaller slot is not automatically a speedup.

## Carried values beyond the bank: KeccakF1600

With PGO+ThinLTO, OpenSSL's `KeccakF1600` inlines `Round` and carries the 25
lanes through one loop block of two rounds; the block needs about 41 GPRs
at once. The loop-entry rules keep 14 lanes and nothing else in registers
and demote 11 lanes and the round counter to their slots. The body is then
allocated by the forward walk, whose evictions decide on their own where
each next lane ends. At the back edge the two placements differ: the edge
stores some next lanes the header wants in their slots, reloads others it
wants in registers, and permutes the rest with register moves, all in a
block in front of the header. The body also spills more values than llc's
does. Counts, llvm-mca figures and the comparison with llc are in
doc/benchmark_log.md (2026-11-18, the openssl entries).

What was tried, none of it kept:

- **Honour the header at the next values** (experiment `carried-homes`,
  removed): a next value whose remaining job is to fill its argument's slot
  (`_only_stored_ahead()`) is turned out first, like a doomed one, and one
  sitting in its argument's header register costs the back edge's reload
  to evict. The block compiled byte-identically: the header's votes do
  reach the definitions (the loop is one block, and
  `_inherit_tied_preferences()` carries them through the `andn`/`xor`
  chains of chi); they lose because the wanted register is occupied when
  the next lane is defined.
- **Belady ranking** (farthest next use first, cost only breaking ties):
  more stores and fewer reloads, slower under llvm-mca.
- **Recolouring after allocation**: coalescing each back-edge move with the
  range it copies, keeping the loop colourable with its registers, removes
  one move of fourteen. Pressure is at the bank almost everywhere around
  the back edge, so the permutation follows from which values are in
  memory, not from the registers chosen.

So the gap is the choice of what to spill, under demand far over the bank,
not the alignment of the back edge. The forward walk splits ranges as it
chooses values: an eviction ends a value's register range and the reload
at its next read starts the next one. What it lacks here is a view of the
stretch ahead when it picks a victim: each eviction is weighed alone, by
the victim's own store and next read. A lane read densely in the next few
instructions and one left alone until the other round look alike to that
cost once both have slots. The lead is victim choice that weighs the
demand of the region ahead, within the walk: keep a lane in its slot
through a stretch where it is read once (`_fold_reload()` serves its `xor`
reads), and give its register to one about to be read several times.
`unread-out-first` is such a choice at a block boundary. BLAKE2b's
remaining spills are the same shape on a smaller scale.

## Guarded rematerialization at loop headers

The `defer-guarded-recipes` experiment leaves a rematerializable live-in
out of a loop header if a rare profiled successor dominates all of its
reads. In Gobmk's pattern scan, the failed comparison goes straight to
the latch. Giving the transformation-table address and a vector
constant registers at the header makes the backedge recreate them
before that comparison. The deferred form computes them where the
successful branch reads them. The rule needs a recipe and never creates
a stack slot for the deferred value.

Keep this opt-in until the regression ledger is green. Include loop
headers under both plain and PGO builds, especially the interpreter
dispatches, Puzzle's `Trial`, and zstd's search and decode loops. A
header that can retain a register across every backedge may be better
off carrying the value than recreating it on each trip through the
guard. Record saves and restores, moves and rematerializations on the
regressing path separately.

## Regression safety

A proposal is ready for a default when its ledger lists every function that
gets worse and each of them is explained. The ledger:

- **Configurations from one snapshot.** `scripts/bench.py` takes cg_test.py
  options as `@ARG` suffixes of an llpc configuration, part of the assembly
  key, so `base=llpc` and `exp=llpc@--regalloc-experiment=NAME` compile from
  the same commit; a combination is its own configuration. llc runs beside
  them for the remaining gap.
- **Corpus.** SPEC CPU2006's 403.gcc, 445.gobmk, 456.hmmer and 462.libquantum
  train workloads (`~/dev/compilerbench/spec2006-redist`), zstd
  (`~/dev/compilerbench/zstd`), the function kernels
  (`~/dev/compilerbench/function`) and the LLVM test suite, each with its output
  check. The test suite's default set is a smoke test; a change of default needs
  its SingleSource and MultiSource programs of every size (`--code-size all`).
- **Inputs.** A function that improves on one workload is checked on the
  program's other inputs too (SPEC test and ref, zstd's four), since block
  frequencies are static and the loop that a spill choice favours need not be
  the hot one for every input.
- **Dynamic counts.** DynamoRIO instruction counts (`-e '' --profile`),
  deterministic and independent of machine load, per function
  (`bench_diff.py dynamic RUN --a base --b exp`). List every function whose
  count rises, ranked by the absolute change, with the class deltas (stack
  loads and stores, moves) that explain it.
- **Static counts.** Per function, instructions and `(%rsp)` loads and stores
  (`bench_diff.py run`), which cover code that the workloads do not run.
- **Tests.** The test suite with the experiment as the default (a scratch
  worktree that flips it), listing each changed expectation and whether the
  change is better or worse; then a fixture for each mechanism that fails
  without it.
- **Cycles.** For the programs whose counts move by more than noise, perf on a
  quiet machine, since instruction counts do not see the latency of the loads
  that replace registers.
- **Compile time** of the largest units (403.gcc), since idea 1 adds a pass
  over each loop and idea 3 adds lookahead state.

## Backedge-copy investigation: validation ledger

Backedge-copy analysis distinguishes an avoidable register-home choice
from a genuine overlap between the old and next carried value. An exit
that reads the old value prohibits overwriting its register; changing
allocation cannot remove that overlap. Check recurrence expansion,
constant reassociation, placement and scheduling first. Generic rewriting
and initial address matching preserve a branch-tested carried update
used by an exit expression. This avoids creating an artificial overlap;
it does not introduce a new eviction or home-selection policy.

Before an allocator or copy-placement prototype is promoted, the focused
ledger covers these known failure mechanisms, with the same IR and frozen
compiler snapshots before and after:

| Workload or case | What could flip |
|---|---|
| salsa20 | Commutable tied results compete for carried homes under pressure; fewer edge copies can add spills. |
| SciMark2 SOR | Reassociation can rebuild an exit index from the old induction. Retaining the tested update must preserve actual old-value exit reads too; pointer setup and FP carries also compete for registers. |
| TSVC Searching `s332`, both precisions | Post-increment exit tests and joined branch conditions can keep the old counter live or change taken paths. |
| SQLite `patternCompare`, netbench URL and existing copy-coalescing fixtures | Join homes and early preferences can move a copy onto the busier arm or prevent an empty edge from disappearing. |
| `Misc/flops-5`, `flops-6`, `flops-8` | Reusing an invariant's register can turn an entry store into a store or restore on each iteration. |
| Adobe functionobjects quicksort exit | An exit read of the old induction value must survive destructive updates. |
| Nussinov | Carried max defaults and join hints must preserve the common path's accumulator. |
| evalloop | Indirect-dispatch duplication and edge reconciliation can expose new copies or jumps. |
| Lua `luaV_execute` | Dispatch residency can trade a local copy for repeated saves, reloads or extended address lifetimes. |

The assembly guard uses a substantially larger cached corpus than the
minimum guard. Record every changed function's static instruction and byte
counts, moves and stack accesses. Run `--check-regalloc` on changed outputs;
profile every changed runnable program that is practical and list all
uncovered functions separately. Compare raw instructions, alignment padding
and body instructions, and rank regressions individually rather than hide
them behind a net saving. An unexplained regression blocks promotion.

The focused ledger is the iteration loop. The final general candidate may
have one default-set LLVM test-suite comparison after that ledger is green;
no larger round, optional external suite or repeated broad iteration is
part of this task. It supplements the focused workload and assembly
accounting rather than replacing them. Results and measured snapshot
identities belong in the benchmark log; no cycle claim follows from
instruction counts. Other allocator proposals retain the broader safety
requirements above unless separately authorized.

## Adaptive pressure-search retry: validation ledger

Changing an order before allocation can change tied copies, loop homes,
spill placement and frame activation even when no allocator policy changes.
The adaptive beam retry therefore uses this allocator-visible ledger. Its
scope is the LLVM default set and the focused controls below; no larger
round or optional external-suite profiling is included. Large cached GCC
units are compile-time inputs only. This task-specific boundary follows the
user's approval rather than the broader corpus proposal above.

| Control | Failure mechanism to check |
|---|---|
| Ooura `cftmdl` | Butterfly temporary overlap displaces invariant factors; a complete lower-pressure order must remove the hot spills, preserve arithmetic and pass the reference. Inspect coefficient restores on vector-to-scalar transitions as more factors gain scalar register homes. |
| Isolated LU and SciMark SOR | Pointer/bounds/remainder spills, carried values and code-position frontend modes; distinguish real work from padding and layout. |
| flops-5/6/8 and changed Misc/Polybench loops | An invariant's valid slot must not become a repeated loop store or restore. Use the fixed-work variants. |
| TSVC `s332`, salsa20 and copy-coalescing fixtures | Loop-carried ties, exit reads and backedge permutations must not acquire copies. |
| functionobjects quicksort and Nussinov | Common-path guards, old induction uses and accumulator homes must survive changed order. |
| evalloop and Lua | Indirect-dispatch homes can trade a local copy for repeated saves or reloads. |
| huffbench | Keep the hot increment/compare/branch group adjacent. |
| Frame-record, dynamic-alloca and unwind fixtures | Reserved RSP/RBP lifetimes, real save/restore operations, final epilogues and CFI remain valid. |
| SQLite and GCC large units | Retry eligibility, search work, budget exhaustion, scheduling and total compile time stay bounded. |

The static guard lists every changed function's instructions, bytes, moves
and stack accesses, with checker-enabled compilation. The focused dynamic
ledger explains every regression individually before the final candidate
gets one default-set DynamoRIO comparison. Raw, padding and body counts
remain separate. Quiet-window cycles cover the affected FP workloads;
compile-time measurements alternate baseline and candidate processes.
No unexplained regression is a default candidate. Measured snapshots,
results and coverage limits are recorded in `doc/benchmark_log.md`.

## Combining proposals

Both sets of proposals change the same few functions. Before they are
combined, check:

- Every experiment is a name in `REGALLOC_EXPERIMENTS`; combinations are
  measured as their own configuration, not inferred from the parts.
- Eviction ranks victims by `_two_part_cost()`, not by
  `_spill_restore_cost()`; a proposal written against the old ranking is
  measured against 63bd04095 with `legacy-evict` as well as the default.
- `_spill_restore_cost()` is shared by `_try_preserve()` (whether a copy
  beats a spill) and, through its units, by `_argument_memory_cost()` and
  `_dormant_eviction_cost()` at loop entries. A change made for one consumer
  reaches the others; say which ones it is meant for.
- Store pricing has to match where `_emit_deferred_spills()` actually puts
  the store: the definition, a single eviction point, the recorded edges,
  the eviction points and edges together, or a dominating block top. Idea 4 adds a placement; a proposal that prices
  stores at call boundaries has to agree with it.
- Carried invariants (`ctx.carried`, `ctx.filled_on_entry`) arrive with a
  filled slot; anything that ranks by "has a stack copy" sees them as cheap.
- Join residency (`_join_model_edge()`) and loop-entry admission
  (`_entry_state()`) decide which values are in registers before any eviction
  ranking runs; a change there moves which victims the body sees. Join
  bundles also couple banks: a vector value kept or dropped on one edge
  changes which edges count as the same bundle, and so where the
  general-purpose values live after the join (lemon under
  `join-bundle-cost`).
- The tests that pin current choices: `test/x86/regalloc_loops/` (in
  particular `regalloc_loop_dormant_exchange.mi`,
  `regalloc_loop_bound_residency.mi`, `regalloc_loop_room.mi`,
  `regalloc_loop_constants.mi`, `regalloc_loop_cold_pressure.mi`), and
  `test/x86/regalloc/` (`spill.mi`, `spill_branch.mi`, `regalloc_preserve*.mi`,
  `regalloc_fold_reload.mi`).
- `regalloc_loop_dormant_exchange.mi` reacts to both sets: `evict-density`
  stores two header arguments every round, and the boundary proposals'
  call-preservation exchange replaces those stores with preservation copies
  but restores the displaced invariants on the back edge and adds a copy
  on the way back to the header. Neither local cost model sees the edge
  reconciliation copies its choice causes; a combined cost has to.
  `regalloc_carry_fixed.mi` and `regalloc_loop_restore_uncarried.mi` change
  under the exchange as well, and all three serve as guards.
- The boundary experiments (`join-bundle-cost`,
  `call-preserve-exchange`, `call-region-residency`) and these are measured
  in combination as configurations of their own. `call-region-residency`
  and idea 5 both decide at a loop entry which values stay in registers and
  should rank by the same read weights.
- Every cost model in either set prices three things the local models
  miss: a read folded into its instruction costs no instruction, a newly
  opened callee-saved register costs its save and restore and maybe a
  frame realignment (tak under `call-preserve-exchange`: a folded
  comparison against a stack copy became a register in RBX, with more
  frame work and no instruction fewer in the loop; Lua's `luaV_settable`
  under it opens RBP for a call result kept on conditional paths only,
  and every epilogue pays for it; Lambda's `var_node::bind` pays the same
  as stack moves of RBX rather than pushes and pops, so counting pushes
  alone misses it), and an edge
  reconciliation copy runs as often as its edge. A restore or copy that
  lands in a split edge block also keeps that block from being forwarded,
  so it costs a jump to the shared continuation as well: Spirit under
  `join-bundle-cost` executes more jumps and no more stack traffic, and
  `evict-density` adds direct jumps across the SPEC and zstd programs.
  The copies count wherever they land: a preserved value that a call
  then takes as a fixed-register argument goes through one more register
  on its way there, and its neighbours' home copies follow (zstd's
  `ZSTD_compressBlock_doubleFast_extDict_generic` under
  `call-preserve-exchange`, across `ZSTD_count_2segments`: fewer stack
  accesses, more moves). Both values have reads in the loop there, so
  rejecting values without loop reads does not catch it.
- The read weights count potential reloads, not certain ones: once a
  restored value is in a register, several reads can share it until
  pressure or a call turns it out again, and a folded read adds no
  instruction. A consumer that charges every read as a reload overprices
  keeping a value in memory; that is a property of the consumer's cost,
  not of the counting, which stays as agreed. The reverse holds as well: a
  value a loop never reads has nothing to gain from a register inside it,
  and keeping it there costs whatever moves it around the loop's own
  values. 403.gcc's `mark_set_1` under `call-preserve-exchange` keeps an
  outer argument across the `bitmap_bit_p` calls of two inner loops,
  neither of which reads it, by copying it between two registers every
  round, evicting carried arguments whose slots were filled on entry,
  where a stack copy until the loop exit would cost nothing per round. A
  residency or preservation benefit needs the same loop reads as a victim
  cost.
- Evicting a cheap rematerializable value, such as a GOT address, can
  still cost copies into its successors' homes (seen under
  `call-preserve-exchange`); the rematerialization cost alone does not
  show that.
- The loop weights of ideas 1 and 6 say nothing about call regions: whether
  a value lost across calls should take a callee-saved register from the
  caller's entry value depends on the save and restore on every return
  path, not on reads in a loop (403.gcc's `recog_16`). Call-region and join
  costs stay a separate mechanism, and static push/pop counts rank them
  poorly where shared and duplicated epilogues differ: judge them by dynamic
  paths.
- Functions where llpc already executes less than llc despite more static
  stack traffic, 403.gcc's `recog_16` among them, are kept in the ledger
  as ones a change must not make worse. 403.gcc's `htab_traverse` has no
  spill in its loop; its gap is address updates and is no evidence for
  spill weights.
- One ledger for the combination, with each function that either proposal
  alone made better and the combination makes worse: compare the
  combination with each of its parts, not only with the base.
- A workload that timed out or lost its profile in a configuration is
  listed as uncovered; it certifies nothing about that configuration.
  The same holds for code a passing workload never reaches:
  TimberWolfMC's test runs without a circuit, prints its usage and
  exits, so its placement functions stay unexecuted and a change to them
  is covered only statically.
- Instruction counts are deterministic only where the program is: 7zip's
  benchmark takes its thread count and dictionary from the host and
  branches on elapsed time when it rates and prints, so its counts can
  move without a code change. A change there needs repeats of the same
  executable before it counts. RSBench
  seeds its random lookups with `time(NULL)`, and SimpleMOC its generated
  tracks, so their counts are evidence of nothing unless a fixed seed is a
  separately labelled input. Misc/flops doubles its work until
  `gettimeofday` reports `TLimit` seconds, so its count measures how much
  work fit, not the cost of equal work; flops-1 to flops-8 set `TLimit`
  but never read the clock and do fixed work. nbench in this suite does
  fixed work too: its stopwatch functions have constant bodies and its
  loops are bounded by `BASE_ITERATIONS`, whatever its comments say about
  calibrating to time.
- A function whose code a variant leaves unchanged can still execute a
  different count: 403.gcc hashes pointers (`hash_pointer`), so a change in
  text size that moves the data segment changes its hash tables' paths.
  Before a function counts as worse, compare its assembly between the two
  configurations; an unchanged body points to such a layout effect.
- gobmk's `trymove` (a save and restore on the entry and early-return
  paths under `evict-density`) and tak (under `call-preserve-exchange`)
  guard against opening callee-saved registers on paths that do not
  pay for them. FixAndPrintObject (under `call-preserve-exchange`) is a guard
  of its own: its exchanges displace ordinary block arguments and local
  results, neither carried nor filled on entry, so keeping the caller's
  entry values in place does not cover it.

## Cold-call eviction pricing

Pricing a new result's preservation across cold calls saved stack
accesses and executed instructions, but the cycle losses outweighed
the gains in the timing checks.

## Costs beyond the immediate use

A byte SETcc can remove a local extension but keep a value live across
a call. The extension can split the interval and save a spill. Likewise
a join argument winning a register from a live-through value with a slot
on every edge can merely move the copies to the next join. Price downstream
reconciliation before changing a live-through home. See the earlier probe
and register trials in doc/benchmark_log.md.

## Scope of the residency experiments

Keep the forward SSA walk and its callee-save decisions. The call-region
trials lost even where the allocator already did well. Price by bytes
only after isolating which sizes cost cycles in sqlite3. Scalar spill
carriers belong with vector work. EVEX widening already includes
block arguments (doc/x86_vectors.md).

Changing who keeps a register across a call does not eliminate the cost
of storing a value cheaply reconstructed afterwards. Conversely a reload
can overlap work that a reconstructed address depends on. Count stores
and time both paths. For loop reserves, freeing low registers for VEX
users can remove a splat reload without relieving the busy FP scheduler.
The loop-wide reserve trial therefore stayed off (benchmark log, 1fc8e455f).

### Guards for loop entry and frame size

Reserving freed homes only for values carrying their own register
hurt other loops. Restricting the clobber test to blocks dominating
every back edge missed the rare callbacks entirely. Comparing total
clobber weight with read weight lost under profiles. The relevant
distinction is which reads a path reaches after its clobber.

Keep slot density as the frame order. Optimizing the first slot for
estimated displacement savings pushed frequently accessed spills out
of short reach behind a large local in find_connection_moves. A full
short displacement window in order_moves or komaster_trymove calls for
reducing the frame before reordering slots.

## Ordering fixed call inputs on x86

AArch64 uses `order_call_inputs` to copy arguments out of the way before
another input takes their register. The x86 trial on fd03ca7e8 changed
833 functions across 1,100 modules (Haswell, tuned for znver4, PGO and
ThinLTO). Each cell gives functions and the sum of the changes. Weighted
counts use estimated block frequencies relative to function entry.
These are compiler estimates. No timing run was made.

| Count | Fewer | More | Net |
| --- | ---: | ---: | ---: |
| Instructions | 397 / −696 | 158 / +359 | −337 |
| Register copies | 239 / −357 | 454 / +718 | +361 |
| Spill accesses | 383 / −866 | 50 / +140 | −726 |
| Weighted instructions | 383 / −425.068 | 142 / +76.101 | −348.967 |
| Weighted copies | 221 / −251.278 | 426 / +388.918 | +137.640 |
| Weighted spill accesses | 400 / −542.128 | 38 / +7.354 | −534.774 |

Keep the existing order on x86. In CPython's `builtin_compile`, another
argument setup already needed the spill. Moving the value early turned a
reload into a permutation using R10 and added two instructions. In
`indirect_tail_asm.mi`, a push for alignment saved the target too, and the
call read it directly through RSP. Copying it to R9 lost that folded
reload and still needed a push for alignment.
