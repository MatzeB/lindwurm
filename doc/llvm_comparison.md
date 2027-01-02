# Where llpc beats llc, and what the wins mean

The recurring advantages are less work on cheap return paths, fewer copies,
and avoiding loop-carried state whose upkeep costs more than computing its
value at an exit. Some are intentional policies; others are favorable outcomes
of a general allocator or of a transformation we do not implement. A smaller
listing and a faster VM sample are separate claims. Several apparent wins
execute more instructions or reverse on another host or layout.

This note groups the original leading candidates and a follow-up audit by
mechanism. The follow-up covers the next ten unexamined cycle-ranked entries
from both VM halves, with functionobjects, C++ heapsort and primes added for
the remaining leading instruction/static wins. Two later rounds recheck
the cycle leaders and the instruction leaders of the full LLVM 23 run, and
a headroom section records code faster than both backends. Exact
selection, ranks, counts, commands and artifacts are in the benchmark log:
[original
audit](benchmark_log.md#2026-10-19-llpc-versus-llc-wins-audit),
[follow-up](benchmark_log.md#2026-10-19-llpc-versus-llc-next-candidates),
the [cycle leaders](benchmark_log.md#2026-11-06-the-cycle-leaders-versus-llc)
and the [instruction
leaders](benchmark_log.md#2026-11-06-the-instruction-leaders-versus-llc).
No compiler changes or new regression fixtures are part of these audits.

## What was compared

The local harness feeds the **same optimized LLVM IR** to llpc and LLVM 23's
`llc -O2`, its llc configuration until 2026-10-28 (`-O3` since; see
[the harness](bench.md#configurations)). Clang performs frontend optimization and inlining before that
split; llpc does not get a separately inlined source program. Both
configurations use the harness's common hardening and frame-pointer settings.
The assembly confirms that the examples below are backend differences, rather
than one compiler retaining stack-protector instrumentation that the other
omits. See [the harness](bench.md) for compilation and cache identity.

Both local audits use `znver2` on an Intel host. The VM halves used native
targets on different AMD CPUs, and the local suite checkout differs from the
recorded VM revision, which is unavailable locally. Thus this is a controlled
local confirmation of mechanisms, not a bit-identical replay of the VM
experiment. In particular, do not combine the halves into a claim about one
machine, or attribute a changed static count solely to our backend.

Callgrind supplies whole-run counts and per-instruction annotations. Function
counts below mean exclusive work, including recursive invocations; global
counts also include libraries. Explicit RSP-reference counts exclude push/pop
and are not a complete measure of stack traffic. Static instruction counts are
not code bytes and do not measure padding or execution frequency.

The first audit examined `b2e07d0b`; the follow-up examines `38520c6e` with
the same local harness and target. LLVM's LSR before/after dump additionally
identifies the origin of functionobjects' extra scan counter. Cycle sweeps are
reported separately from instruction profiles. They are exploratory: the
machine was not reserved exclusively, and the log retains sibling activity and
position ranges. A local reversal establishes that the VM lead is not
portable; it does not by itself prove that the original measurement was noise.

The pseudo-assembly below abstracts the saved local assembly, not a proposed
rewrite. Operands are destination-first; named registers describe their roles,
`[address]` denotes memory, and `cmp a, b` sets flags for `a - b`. Each column
has its own labels and runs downward unless a branch transfers control.
Ellipses omit unrelated work; frame operations abbreviate several instructions.
Padding and most ABI moves are omitted, so these are explanations of paths and
dependencies, not instruction-count listings.

## FLOPS instruction-count wins

This comparison uses the same optimized LLVM IR for llpc and LLVM's
`llc -O3`, with the laptop's native AVX2 target. DynamoRIO counts executed
instructions; the paired assembly explains the differences. The
[FLOPS ledger](benchmark_log.md#2026-11-03-flops-instruction-wins-versus-llc)
records the compiler revisions, exact counts and retained artifacts.
Every workload passes the suite's reference check. Cycles were not measured
in this round, so these are instruction-count wins.

| Workload | Observed advantage | Assembly explanation |
|---|---|---|
| flops-3 | Fewer loop-control instructions | Rotation replaces a conditional exit followed by an unconditional backedge with a conditional backedge. |
| flops-5 | Less accumulator spill traffic | The running sum stays in a register across polynomial evaluations; llc stores it between evaluations. |
| flops-1, -2, -4, -6, -7, -8 | Essentially equal executed instruction counts | Differences are confined to a few setup, exit and padding instructions. |

### flops-3: rotation removes the extra backedge jump

Both backends evaluate the same unrolled floating-point recurrence. llc
tests for exit before the last portion of the body, then executes that
portion, updates the counter and jumps back unconditionally. llpc puts
that portion before the test block in layout, enters the test block
directly, and branches conditionally to the rotated portion on another
iteration. The backedge falls through to the test block:

```text
llc                                  llpc
head:                                  goto test_body
  floating-point body                rotated_tail:
  if done goto exit                    remaining floating-point work
  remaining floating-point work        remaining -= unroll
  remaining -= unroll                test_body:
  goto head                            floating-point body
exit:                                  if not done goto rotated_tail
                                     exit:
```

The saving comes from the missing unconditional jump, not fewer arithmetic
operations.
The FMA sign forms and register names also differ, without changing the
number of floating-point operations. See [block layout](block_layout.md)
and its loop rotation, with `test/x86/frame_layout/loop_rotation.mi` as a
structural guard.

### flops-5: keep the running sum out of the spill slot

The loop evaluates numerator and denominator polynomials, divides them and
adds the result to a running sum. llc keeps more coefficients resident and
spills the changing sum between the unrolled evaluations. Its sum update
reads the slot as an arithmetic memory operand and stores the updated sum
back. llpc keeps the sum in a register and reads invariant coefficients
and the scale from slots instead:

```text
llc                                  llpc
  ... polynomial evaluation ...        ... polynomial evaluation ...
  updated_sum = quotient + [sum_slot]   sum += quotient
  [sum_slot] = updated_sum              ... next evaluation ...
  ... next evaluation ...              sum += next_quotient
```

The memory addition above abbreviates a register-destination scalar add
whose source is `[sum_slot]`. llc also clears a conversion merge register
inside the loop; llpc uses an already available invariant as the merge
source. llpc has more standalone coefficient/scale reload instructions,
which offset part of the store and zeroing savings. The detailed ledger
accounts for both sides rather than treating every memory operand as a
separate load instruction. Its standalone vector restores are wider than
llc's scalar restores, so fewer instructions need not mean fewer memory
bytes transferred.

This is a favorable residency tradeoff, not a universal rule to spill
coefficients instead of accumulators. The carried-invariant store placement
in [allocation](regalloc.md) fills invariant slots outside the loop;
independent-restore folding removes standalone reloads when their actual
allocated uses permit it. The handwritten
`invariant_polynomials.ll` / `.mi` and their runtime checker cover those
mechanisms. Preserve correctness and the broader spill-placement regression
ledger when changing admission, scheduling or register homes. A cycle
comparison still needs a separate measurement.

## The cycle leaders of the full LLVM 23 run

The full local run of 2026-11-05 measured one code position. Its five
largest cycle leads over `llc -O3` that this note had not yet examined were
rechecked at `2c9f8b0c`. The comparison uses the same optimized IR, the
laptop's native AVX2 target and LLVM 23.1.0. The recheck timed four code
positions with five runs each on a P-core whose sibling stayed quiet. The
ranges and executed instructions were then compared function by function;
the [ledger](benchmark_log.md#2026-11-06-the-cycle-leaders-versus-llc)
holds the counts. Every workload passes its reference check.

| Workload | Lead over four positions | Cause |
|---|---|---|
| FreeBench mason | Confirmed: separated ranges, fewer instructions | Recursive searches save one preserved register where llc saves six |
| Rodinia pathfinder | Confirmed: separated ranges, equal instructions | The suite's `rand` replacement: the select-then-add shape of two lagged indices |
| Shootout methcall | Not confirmed: overlapping ranges, equal instructions | One llc position with heavy branch mispredictions; no code difference |
| PathFinder | Not confirmed: llc bimodal around llpc, fewer instructions | Frame placement saves instructions; llc's mispredictions, which depend on code position, decide the cycles |
| BitBench drop3 | Not confirmed: tied, overlapping ranges | See [Drop3](#drop3-small-overlapping-timing-ranges) below |

### Mason: one preserved register on the recursive search

**Functions:** `FreeBench/mason::mu` and `md`, two mutually recursive
searches that pass a nine-field state by value.

llc's `mu` pushes six preserved registers on entry, before the tests that
return at once. Its `md` tests the base case first, but then still pushes
six registers on every other entry. They hold the incoming arguments and
the derived values that outlive the calls to `mu`. llpc's two functions
push one register each. They store the few values that outlive a call in
stack slots, reading them back only on the paths that reach the later
calls; `mu` saves a second preserved register only on its recursive path.
`md` also differs in placement. llc sign-extends the eight table indices
for its third call before the first call and spills them as two 32-byte
vectors. llpc extends them on the edge that leads to that call.

```text
llc md                                llpc md
  cmp; jle return                       cmp; jle return
  push six registers                    push one register
  move arguments into them              store three arguments in slots
  extend indices, spill 64 bytes        ... first call ...
  ... first call ...                    usually return
  usually return
  pop six registers
```

llpc pays elsewhere: it copies the by-value fields into its own slots and
tests the goal configuration with a chain of `sete`/`and` where llc folds
it into `xor`/`or`, and it makes more explicit stack accesses. The saved
pushes and pops still dominate. The cycle saving is about as large as the
instruction saving, at every position.

**Deliberate design, and it generalizes:** the [frame and stack
placement](#frame-and-stack-placement) mechanism of `tak` below. Incoming
callee-saved values are ordinary allocator values, so keeping a value across
a call in a preserved register costs the save of that register's old
value. A value read once after the call is cheaper in a slot. llc's
shrink wrapping moves all saves to one point and cannot reach past the
entry block of `mu`, where it computes the argument pointer in a preserved
register. Its allocator treats a preserved register's first use as free
(LLVM's `-regalloc-csr-first-time-cost` defaults to 0). A nonzero cost, or
saves split per path, would close most of it. The extension sinking is
[placement](placement.md).

### Rodinia pathfinder: the rand replacement, not the kernel

**Functions:** `Rodinia/pathfinder::glibc_compat_rand`, called once per
grid cell from `main`; `pathFinderKernel` is as fast in both builds.

The suite replaces libc's `rand` with a lagged additive generator over a
table: each call loads an index `next` from memory, reads the table at
`next - 3` and `next - 31` (wrapping around), stores their sum at `next` and
stores the incremented index. The executed instructions are equal overall:
llpc's `main` computes the remainder by 10 with `imul` where llc uses `add`
and `lea`, one instruction fewer per cell, its kernel executes slightly
fewer, and its `rand` has two more.

Linking the units crosswise localizes the difference. llpc's `rand` with
llc's `main` and kernel runs as fast as llpc's program, and llc's `rand`
with llpc's `main` and kernel as slow as llc's. The IR forms each wrapped
index as a select of two constants and an add. llpc selects the constant
with a `cmov` between immediates and adds `next` afterwards. llc moves
the add into both arms: two `lea`s, then a `cmov`.

```text
llc                                   llpc
  lo = lea [next - 3]                   lo = -3
  hi = lea [next + 341]                 hi = 341
  cmp next, 3                           cmp next, 3
  index = next >= 3 ? lo : hi           offset = next < 3 ? hi : lo
                                        index = next + offset
```

Replacing only those instructions in llc's assembly with llpc's form
recovers most of the difference, at each of four function alignments. Which
resource it relieves is not established. llpc's form is longer and has the
longer dependency chain on paper. Store-forwarding blocks and memory-ordering
machine clears are the same in both builds. The loop-carried dependence
runs through `next` in memory: an llc variant that computes and stores the
new index before the table accesses is faster than both builds. Neither
compiler schedules that store early.

**Incidental:** this is a selection form llpc keeps because it does not
perform llc's add-into-select rewrite, not a policy. It is not shown to
generalize: other selects of constants may favor llc's form. llc could
close it by keeping the select of constants, or both by storing the
loop-carried index early, which is a [scheduling](scheduling.md) question.
Measure several programs before adopting either form as a rule.

### Methcall: one slow llc position

**Function:** `Shootout/methcall::main`, a loop of indirect calls through
function pointers into two small methods.

Both builds execute the same instructions, to within one. Over four code
positions llc is slow at one, with mispredictions far above those of its
other positions; llpc has its own slow position without them. The ranges
overlap. The single-position lead in the full run was that llc position.
There is no code-generation advantage to explain or protect.

### PathFinder: frame placement saves instructions, not cycles

**Functions:** `DOE-ProxyApps-C/Pathfinder::findNextLabel`,
`NodePtrVec_push`.

llpc executes fewer instructions, mostly in `NodePtrVec_push`, which
appends a pointer to a growable array. The array rarely needs to grow, so
almost every call stores the pointer and returns. llc pushes four
preserved registers before it knows which path it takes, for the values
the `realloc` call needs afterwards. llpc pushes one, and saves a second
preserved register and the values it needs after the call only on the
`realloc` path:

```text
llc                                   llpc
  test array; je return 0               test array; je return 0
  push four registers                   push one register; allocate slots
  count, capacity, data = [array]       count, capacity, data = [array]
  cmp count, capacity; jne append       cmp count, capacity; jne append
  keep pointer, array in registers      save a register, pointer, array
  data = realloc(data, twice the size)  data = realloc(data, twice the size)
  ... check, update capacity ...        reload them; restore the register
                                        ... check, update capacity ...
append:                               append:
  data[count] = pointer                 data[count] = pointer
  [array] = count + 1                   [array] = count + 1
  pop four registers                    release slots; pop one register
  ret                                   ret
```

On the common path llc executes five pushes (one only to keep the stack
aligned) and four pops; llpc one push, one pop and two stack adjustments,
six instructions fewer per call. This is shrink wrapping per register.
llc shrink-wraps too: its saves come after the null test. But LLVM's
ShrinkWrap gives all preserved registers one save point, and the common path
already keeps the count in one of them. llpc's callee-saved values are
ordinary allocator values, so each preserved register is saved only where
it is needed: `%rbx` on both paths, the second register only before
`realloc`. That is the [frame placement](#frame-and-stack-placement) of
`tak` and mason. `findNextLabel`, the search itself,
trades llc's pushes and pops for more stack loads and stores and more taken
branches. `Bitfield_nodeVisited` executes a few more copies in llpc.

The cycles do not follow the instruction count. llc is bimodal over code
positions: two positions are faster than llpc and two slower, and its
branch mispredictions rise and fall with the cycles. llpc's positions are
almost equal, between llc's two modes. The single-position lead was one of
llc's slow positions. The instruction saving is real; the timing advantage
is not established, and a branch-placement cause in `findNextLabel` would
need isolating first.

## The instruction leaders of the full LLVM 23 run

A second round took programs by their executed-instruction lead in the same
2026-11-05 run, rechecked at `2c9f8b0c` with the same method and target as
the round above. The [ledger](benchmark_log.md#2026-11-06-the-instruction-leaders-versus-llc)
holds the counts. Every workload passes its reference check. Most of these
leads come from mechanisms documented elsewhere in this note. Fewer
instructions turned into fewer cycles in only two of them.

| Workload | Over four positions | Cause of the instruction lead |
|---|---|---|
| sqlite3 | Not a timing win: ranges overlap, llc ahead on average | Per-register shrink wrapping in many small functions |
| n-body | Small, separated lead | No preserved registers in `advance`: one counter and offset addressing instead of llc's extra pointer and counter |
| huffbench | Small, separated lead | The decoder's table search folds its load into the compare; see [Huffbench](#huffbench-a-shorter-search-the-packing-still-costs-more) |
| Shootout fib2 | Not a timing win: both compilers swing a quarter with code position | The base case returns before any save, as in [Fibonacci](#fibonacci-a-strong-instruction-win-without-a-demonstrated-speed-win) |
| Olden treeadd, bisort, voronoi | Tied | Values across calls in stack slots instead of pushed registers, as in [Primes](#primes-smaller-wrappers-around-the-same-hot-filter) and mason |
| Ptrdist ft (in place of a fourth Olden program) | Not a timing win: overlapping ranges | `DeleteMin` folds a load into an `add` |

### Sqlite3: one mechanism in many small functions

**Functions:** the instruction lead is spread over more than two hundred
functions; the largest are `sqlite3MemCompare`, `patternCompare`,
`sqlite3VdbeRecordCompare`, `sqlite3BtreeParseCellPtr`,
`sqlite3VdbeMemGrow`, `sqlite3PagerAcquire` and `freeP4`.

One mechanism dominates. llc executes far more pushes and pops: its small
functions save their preserved registers at entry for paths that most calls
do not take. `sqlite3MemCompare` is the clearest case. Its integer and null
comparisons return without a frame in llpc. llc pushes six registers and an
alignment slot first, because its string comparison path needs them:

```text
llc                                   llpc
  push six registers; align             flags = a.flags | b.flags
  flags = a.flags | b.flags             test null bit; jne null path
  test null bit; jne null path          ... integer comparisons ...
  ... integer comparisons ...           ret
  pop six registers                   string path:
  ret                                   allocate slots; save one register
                                        ...
```

That is [per-register shrink wrapping](#pathfinder-frame-placement-saves-instructions-not-cycles)
again. More than half of the removed pushes and pops come back as stack
loads and stores in functions where the values outlive calls, as in
treeadd below. `patternCompare`, the `LIKE` matcher, executes fewer
instructions for another reason: it reloads less from the stack, and its
loop branches fall through more often ([allocation](regalloc.md),
[layout](block_layout.md)). `sqlite3VdbeExec`, the bytecode interpreter,
executed more instructions in llpc: its dispatch join took the operand
pointers it carries in stack slots without their stack copy, so the back
edge stored them on every round. The join now keeps that copy where its
edges mostly bring the pointer in the slot
([allocation](regalloc_spills.md#shared-phi-spill-slots)), and the interpreter
executes about as many instructions as llc's.

The timing does not follow. Over four positions the two compilers'
ranges overlap and llc is ahead on average. At one position a cycle
profile shows llpc faster in `patternCompare` and `sqlite3MemCompare`, and
slower in `sqlite3VdbeExec`, `sqlite3BtreeMoveto` and
`sqlite3VdbeSerialGet`. Pushes and pops are cheap on these cores, since the
stack engine tracks RSP; removing them saves fewer cycles than
instructions.

### N-body: no preserved registers in the force loop's function

**Function:** `BenchmarkGame/n-body::advance`.

Both builds unroll the inner pair loop by two with the same arithmetic; llpc
picks `vpsrldq` where llc picks `vshufpd` for the same lane swap. The saving
is around the loop. llc keeps a pointer to body `i` and a second counter for
the inner loop's starting index, and with them uses two preserved registers,
pushed and popped on every call. llpc addresses body `i` as the base plus an
offset and derives the start from the outer counter. It needs no preserved
register and no frame. The cycles drop by much less than the instructions:
square root and division latency bound the loop. The lead is small but holds
at every position. It is a register-pressure outcome of [strength
reduction](strength_reduction.md) and [allocation](regalloc.md), not a
dedicated policy.

After LTO (`scripts/bench.py --lto`, [bench_lto.md](bench_lto.md))
`advance` is inlined into `main`, and the lead first turned around: llpc
executed more instructions than llc under ThinLTO and full LTO. ThinLTO
unrolls the force loop over all ten pairs, with more values carried than
there are XMM registers; llpc copied velocities into the FMAs that move
the positions and permuted the positions' registers on every back edge.
Full LTO keeps the loops, and vector legalization took the positions the
loop leaves with apart on every round, for the energy computed after it.
Three allocator rules and a frequency-weighted lane decision (see the
[benchmark log](benchmark_log.md), 2026-11-06, "n-body under LTO") remove
both: under ThinLTO llpc's round now matches llc's, and under full LTO it
is shorter.

### Fib2: fewer instructions, and both compilers depend on code position

**Function:** `Shootout/fib2::fib`.

The code is the C version of [Fibonacci](#fibonacci-a-strong-instruction-win-without-a-demonstrated-speed-win):
llpc tests the base case before saving anything and returns 1 directly,
llc pushes three registers first. Every call pays it, so a quarter of the
instructions go.

The one-position full run had llpc slower. Over four positions the two
compilers' ranges overlap completely, and each one swings by about a quarter
of its time with the position of the code. The swing is in fetch latency,
the top-down front-end category; llpc's branch mispredictions also triple at
three positions, on the base-case branch. Moving only `fib` within a 64-byte
line, with everything else fixed, separates the two compilers. llc's `fib`
takes the same time at all four places. llpc's is faster than llc's at three
and slower at the fourth. The shorter code is not slower as such: it is more
sensitive to where it sits. The cause of the sensitivity is not isolated.
llpc's base path (compare, taken branch, load of 1, return) puts three taken
branches, with the call, within a few bytes; llc's spreads over more bytes.
The next step is the front-end resteer and DSB events by position.

### Treeadd and the other Olden codes: the same trade as Primes

**Functions:** `Olden/treeadd::TreeAdd`, `TreeAlloc`; bisort's `RandTree`
and `Bisort`; voronoi's `get_points` and `connect_left`.

Both compilers return from the empty-tree case before any frame work: llc
shrink-wraps these functions too. On the recursive path llc pushes and pops
preserved registers for the node and the left sum; llpc keeps them in
stack slots and reloads them after each call. That saves a few
instructions per call and moves the same memory traffic. It is the
[Primes](#primes-smaller-wrappers-around-the-same-hot-filter) trade, not
mason's: mason also saves on the paths that return early. Timing is tied
over four positions in all three programs.

### Ft: a load folded into an add

**Function:** `Ptrdist/ft::DeleteMin`, which links equal-rank trees of a
Fibonacci heap.

When it links two trees, the function adds one rank to the other plus one.
llc loads both ranks into registers and adds them; llpc adds the second
from memory. That is one instruction fewer per link, an
[x86 selection](x86_isel.md) fold that LLVM's selector usually makes too;
why it did not here was not examined. The program is
bound on memory latency, and over four positions the ranges overlap; the
one-position lead does not hold.

## Novel / unique: what llpc does that llc does not

Some advantages above come from rules LLVM's backend does not have, not from
a different outcome of a shared algorithm. This section lists them, with the
pass that owns each and its design document; the sections above and the
[benchmark log](benchmark_log.md) hold the evidence.

- **A compare rebased past an increment, to fuse with its branch.** Where the
  scheduler reads a loop index before its `lea` increment, the `lea` splits
  the compare from its branch. llpc lets the compare's address read the
  incremented index, with the step taken off the displacement. The
  increment then goes first and the compare and branch fuse, with no extra
  instruction and no copy on the back edge. LLVM fuses such a loop only by
  unfolding the load, one instruction more. Owner: the pressure scheduler's
  adjacency pass with the x86 macro-fusion policy
  ([macro fusion](x86_macro_fusion.md#rebasing-a-compare-past-an-increment)).
  It came from [huffbench](#huffbench-a-shorter-search-the-packing-still-costs-more).
- **Per-register shrink wrapping.** Callee-saved incoming values are ordinary
  allocator values, so each preserved register is saved only on the paths
  that need it. LLVM's ShrinkWrap moves all saves to one point. See
  [PathFinder](#pathfinder-frame-placement-saves-instructions-not-cycles),
  [mason](#mason-one-preserved-register-on-the-recursive-search) and
  [sqlite3](#sqlite3-one-mechanism-in-many-small-functions); owner
  `x86/frame.py:save_point()` and [allocation](regalloc.md). See also
  [how to count the saves](#counting-stack-accesses).
- **Lanes or vectors decided across blocks, by how often they run.** Vector
  legalization chooses for a whole graph of vector values, block arguments
  included, which operations go lane by lane, by a minimum cut whose costs
  count as often as their blocks run. A loop that sums lanes a division
  makes keeps the sum as lanes, with no inserts on any round, while a
  vector the loop leaves with stays whole until its exit takes it apart.
  LLVM's DAG combiner scalarizes within one block and keeps a vector phi a
  vector. Owner: `isel/vector_legalize.py:_decide()`
  ([unrolling](vector_legalization.md#unrolling)); see
  [n-body](#n-body-no-preserved-registers-in-the-force-loops-function).
- **Small innermost loops aligned to 32 bytes.** A loop of up to eight
  instructions that is jumped to starts at a 32-byte boundary, so it never
  straddles a 64-byte line; llc aligns every loop to 16 bytes. Owner: block
  layout ([loop alignment](block_layout.md)); see
  [yacr2](#yacr2-align-a-small-hot-loop-to-32-bytes-taken).

## Counting stack accesses

Suppose a function usually returns immediately. On either of two rare
paths it needs to borrow RBX, which it must give back unchanged. A push
at entry and a pop at a common exit cost two instructions on every call.
Saving and restoring RBX separately on each rare path puts four
instructions in the file. The early return executes none of them, and
even a call that takes a rare path executes only one pair.

For an x86 comparison, report both counts side by side, once for sites
in the binary and once weighted by how often each instruction ran.

- **Explicit stack accesses** count instructions that read or write
  memory through RSP or through RBP when it is the frame pointer.
  A compare that reads a slot counts once, as does a read-modify-write.
  An LEA only computes an address.
- **Including pushes and pops** adds one for each push or pop, including
  pushes for alignment. Otherwise replacing a push with a store looks
  like an extra access. Both counts omit the implicit stack effects of
  calls and returns.

Both include locals and arguments alongside spills. To explain a difference,
check which paths reach the accesses and what the instructions preserve.
A smaller instruction count can also come from fewer copies or branches,
even when the program accesses the stack more often.

## A win that is llc's tuning gap: scatter on Zen 4

On an AVX-512 Genoa host, llpc finishes SPEC's 462.libquantum about a third
faster than llc (cycles 0.66 to 0.71 of llc's) while executing about three
times as many instructions. The cause is not an llpc rule. clang vectorizes
the gate loops (`quantum_toffoli`, `quantum_cnot`, `quantum_sigma_x`) with
masked 8-lane scatters into 64-bit fields spaced 16 bytes apart, and llc
emits `vpscatterqq`. Zen 4 microcodes it at about 48 internal operations
per scatter, so one architectural instruction hides most of the loop's
work. llpc lowers the same masked write to a predicate test and ordinary
scalar stores.

llc has the switch for this: `prefer-no-scatter` (and `prefer-no-gather`).
With `-mattr=+prefer-no-scatter` on the same IR llc matches llpc's time and
keeps its 512-bit arithmetic; `+prefer-256-bit` doubles the scatters and is
slower than plain llc. But the generated LLVM 23 tables set the two flags
only for `c86-4g-m7` and `c86-4g-m8`, not for `znver3` to `znver5` or for the
Intel server CPUs, so `-march=native` on Genoa never gets them.

The Zen 4 lead comes from llc's default tuning. Use
`+prefer-no-scatter` for a tuned llc reference on znver4. llpc selects
native constant-mask scatters on suitable targets and scalarizes them
under Zen tuning, where the microcoded instructions can lose cycles even
when they reduce the instruction count. The Zen 4 evidence (counters,
variants, offsets) is in the
[benchmark log](benchmark_log.md#2026-11-11-1617-utc-libquantum-llcs-scatter-lowering-on-genoa).

The same mechanism explains part of 445.gobmk's short test inputs on Genoa,
where llpc's cycles are 0.83 to 0.95 of llc's (`reading_cache_clear` and
`reading_cache_init` zero strided fields with `vpscatterqq` and
`vpscatterqd`). With `+prefer-no-scatter` llc ties llpc on `connect` and
`connect_rot`, and llpc keeps about a 5% lead on `capture`. The long
training inputs go the other way: llpc needs about 4% more cycles for the
same instruction count, and without scatters the gap is 5%, so scatter is
not what costs llpc there; its scatter penalty only hides other losses.
The scalar losses are spread over `approxlib`, `matchpat_loop`,
`order_moves` and `popgo`, each below 0.6% of the run.

## Doom: the lead is the benchmark's frame checksum

On Genoa llpc is about 6% faster than llc on the doom suite (cycles 0.93
to 0.95), executing 11 to 13% fewer instructions. Most of it is one
function, the harness's `xxh64` over each frame. Its main loop has 7
instructions in llpc and 66 in llc: llpc's
[byte combining](load_store_combining.md) turns the 32 adjacent byte reads
of the four hash lanes into one wide load, while LLVM 23 keeps masked byte
loads, extensions, unpacking, shifts, blends and `insertq`. The function
carries -9 points of llc's cycles. A copy of llc's executable with only that
region replaced by a contiguous load makes llc 9 to 10% faster and llpc 3
to 4% slower, so without it llpc would trail. It is neither the scatter
effect (`+prefer-no-scatter` does not close the gap) nor a 512-bit effect
(the loop uses 27 ZMM instructions in all). It is an LLVM combining gap and
an llpc combine to keep; report the checksum separately from the renderer.

The renderer loses: `R_DrawSpan` (+2.3 to 2.8 points) and `R_DrawColumn`
(+1.1 to 1.9) have the same loop instruction counts (51 and 53 per
iteration, no stack access in the loops) but lower IPC in llpc. The cause is
instruction order, shown by edits to copies of llpc's executable that keep
all other bytes, with identical output at four offsets:

- Column: llpc computes the next carried coordinate late through a serial
  chain of six adds. Moving the adds earlier saves 1.7% of the whole
  program; computing the next eight-step value from the live seven-times
  step (7 instructions become 2) saves 2.3 to 2.4%.
- Span: llpc loads each lookup pointer right before use. Loading the
  independent pointers ahead of the index arithmetic saves 1.3 to 1.4%.
- Both together: 3.7 to 3.9%. Replacing `add` by `or`, the loop test form
  and the setup stack accesses change nothing (+-0.2%).

Owner: [scheduling](scheduling.md) (latency-aware priority for independent
loads feeding dependent lookups, within the pressure budget; no hoisting
over possibly aliasing stores) and [strength reduction](strength_reduction.md)
(reuse a live scaled step). Smaller wins in `R_DrawPlanes` come from fewer
stack accesses.

## bzip2: llc converts selects into branches that mispredict

llpc leads llc on bzip2 by about 10% in cycles in plain mode and about 14%
with PGO and ThinLTO (decoder: 0.89 and 0.84), with only 4% and 8% fewer
instructions. The rest is not IPC magic. LLVM's late cmov-to-branch
conversion (`X86CmovConversion`) turns the two data-dependent selects of
`BZ2_indexIntoF`, the binary search of the Huffman decoder, into branches,
and the decoder mispredicts them: whole-workload branch misses are 236.8M
for llc and 171.3M for llpc, while the decode function's instruction count
differs by 0.19%. `-mllvm -x86-cmov-converter=false` for that one unit
recovers 8.8% (plain) and 10.5% (PGO) of the decode cycles and removes about
64M and 67M misses. Layout is not the cause: with the executable section
padded to equal size, the 63 hot symbols at identical addresses keep the gain.

llpc has the same conversion
([x86_cmov_conversion.md](x86_cmov_conversion.md)) and does not apply it
here, but by accident of a guard, not through a better model of the search:
its conservative eligibility guard (upper bits of 32-bit CMOVs and loop-edge
uses; a branch does not zero-extend as CMOV32 does) rejects these groups.
This also means the win is a data-dependent choice:
where the selected side is predictable, as in most loops, the branch is
right and keeping the CMOV would lose.

Two further points. The PGO Huffman loop is partly downstream of the
conversion: with the option off in the other unit alone, LLVM keeps `zn` in
`%ebp` instead of a stack slot and saves 3.0% with unchanged branch misses.
Against LLVM with the option off in both units (0.867 of default llc), llpc
(0.837) retires 0.893 as many instructions at a 1.081 times higher
aggregate CPI, so what remains is fewer instructions, not better IPC. The
sorter adds little (plain -1.8%, PGO +0.25%); failed store forwards and L1
misses do not differ.

What this means for the comparison: the lead is largely llc's heuristic
paying for a hard-to-predict search, which its fixed 75% predicted-side
model does not capture, and llpc's share is a guard that happens to hold. Do not copy a conversion rule from this
case; if the guard is ever relaxed, a cmov whose condition comes from loaded
data and feeds the next address needs a misprediction estimate, not the
fixed 75%. Counters, offsets, controls and the per-function table are in the
[benchmark log](benchmark_log.md#2026-11-20-0117-utc--bzip2-branchless-search-explains-the-cycle-win-049552da).

## zstd: fewer instructions, no single cause

llpc leads llc on zstd by 1.8% in cycles with 3.9% fewer instructions
(geomean over the four workloads; lead present at all four code offsets).
Instruction economy is the broad cause: instructions per cycle are 2% lower.
It is not scatter or AVX-512 (both controls leave it in place).

- `ZSTD_decompressSequences` carries the largest part (-0.9 points): fewer
  stack accesses, and no `seta`/`test` pair for conditions, though removing
  that pair in llc's code alone changes cycles by only 0.05%.
- `ZSTD_compressBlock_opt2` (-0.6): a multiply by 28 where llc builds it from
  two `lea` and an add, and 312M self-`mov32` zero extensions in llc against
  2.6M. Not isolated by ablation.
- Verification `ZSTD_XXH64` (-0.3): the benchmark's own call from `main`.
  llc interleaves the four hash lanes; with only the loop reordered to
  serial lanes the function takes 0.72 of the time. A scheduling effect on
  that function, not a library lead.
- Offsets: `ZSTD_compressBlock_lazy2_row` loses +0.6 points (+1.5 on train;
  more `mov` and unconditional jumps) and `HUF_decompress4X1` +0.1 to 0.4.
- llc's `call [rsp+offset]` is microcoded (one microcoded instruction, four
  ops per call), but costs the same as a register call in a probe.

## zlib and xz: instruction economy, a checksum and small switches

zlib (llpc/llc cycles 0.970, instructions 0.947) and xz (0.983 / 0.961)
lead for different reasons.

- zlib: `inflate` (-1.7 points of llc's cycles, 10% fewer instructions),
  `deflate_fast` (-0.5) and `inflate_fast` (-0.4) carry it. llc reloads
  the state pointer in `deflate_fast` (17.5M times in one `inflate` block)
  and passes a carried pointer through a stack slot; llpc keeps both in
  saved registers. The harness's own `xxh64` is another -0.8 points (the
  [Doom](#doom-the-lead-is-the-benchmarks-frame-checksum) effect); the
  suite checksum functions `crc32_z` and `adler32_z` slightly lose.
  `longest_match` wins on two inputs and loses on two, +0.2 net, sensitive
  to placement. Not scatter or AVX-512.
- xz: the largest confirmed cause is `rc_encode` (-1.7 points). llc
  dispatches the range encoder's small switch through a bounds check, a
  table load and an indirect jump; llpc uses a small direct-branch tree.
  A copy of llc's executable with direct branches for cases 0 and 1 (35
  bytes changed) is 1.45% faster on all five workloads and all offsets,
  with 0.03 to 0.13% fewer instructions and no consistent change in
  branch misses. This is llpc's [switch lowering](switch_lowering.md) to
  keep, and an LLVM cost-model gap (the table load and target dependency
  are not charged). `lzma_lzma_optimum_normal` (-0.6) executes 5% fewer
  instructions. llc's scatter in the optimum initialization costs nothing
  measurable (0.998 to 1.0004 with scalar stores in its place).
- Losses: `lzma_mf_bt4_find` (+0.6 points, 10% more instructions and 300M
  more stack accesses), `lzma_decode` (+0.4 at 10% fewer instructions).

## Headroom: code faster than both compilers

Some experiments behind the explanations above produce code that beats both
llpc and llc. They show headroom that neither backend reaches yet. An entry
names the hand change and how it was checked: the reference output, several
code positions, and the [benchmark log](benchmark_log.md) for the counts. It
also names the pass that could produce the change and what that pass would
have to prove. An entry stays until a compiler change takes it, and then
says so. An entry may also record why llpc's own build is ahead of llc's,
naming the passes that earn it, so that a change to them is checked against
it.

### Rodinia pathfinder: store the loop-carried index first

**Function:** `Rodinia/pathfinder::glibc_compat_rand`
([above](#rodinia-pathfinder-the-rand-replacement-not-the-kernel)).

Both builds store the updated `next` last, after the two table loads, their
sum and the table store. The next call's load of `next` waits for that
store's data. The store's value depends only on the loaded `next`: an
increment and a wrap-around. In llpc's assembly, computing it and storing
it right after the load, before the table accesses, makes the program
markedly faster than llpc's own build, and faster still than llc's. The
reference output is unchanged, and the gain holds at four function
alignments. The same move in llc's assembly helps as much.

```text
both compilers                     headroom
  next = [index]                     next = [index]
  ... table loads, sum ...           [index] = wrapped next + 1
  [table + 4 * next] = sum           ... table loads, sum ...
  [index] = wrapped next + 1         [table + 4 * next] = sum
  return sum >> 1                    return sum >> 1
```

**Owner:** [scheduling](scheduling.md). The state chain orders the store
of `next` after the table loads and the table store. Moving it ahead needs
the [alias query](memory_disambiguation.md#the-alias-query) to separate two
distinct globals, which it can already do. The scheduler then needs a reason
to place a store early: its value feeds a load in the next iteration, a
loop-carried dependence through memory, like the [loop-carried
values](scheduling.md#loop-carried-values) it already orders for registers.
Here the iteration is a call, so the dependence crosses function
boundaries and no loop is visible in `rand`. A heuristic would store a
global as early as its value allows when the function also loads that
global. Measure it on the default set before trusting it.

### Huffbench: increment before the compare (taken)

**Function:** `CoyoteBench/huffbench::compdecomp`
([above](#huffbench-a-shorter-search-the-packing-still-costs-more)).

llpc's decoder scans with `cmp code, [table + 8 * i]`, `lea [i + 1]`,
`jb`. Moving the `lea` first and lowering the compare's displacement by
eight keeps the same addresses and lets the compare fuse with the branch.
In llpc's assembly that one edit makes the program markedly faster than llpc's
build, with a fifth fewer micro-operations issued, at each of four code
positions. It is faster than llc's build too, which keeps a separate load
for the same purpose. The reference output is unchanged.

**Owner:** [scheduling](scheduling.md) and the [macro-fusion
policy](x86_macro_fusion.md). The scheduler reads a loop-carried value
before computing its next value, so the compare comes first. An address
operand can read the next value instead, with the step subtracted from its
displacement. When that is all that keeps a flags producer from its
branch, the fusion policy should prefer it: the step must be a constant
and the address must still fit. LLVM gets fusion here by unfolding the
load, which costs an instruction. Taken: the adjacency pass now rebases
such a compare ([macro
fusion](x86_macro_fusion.md#rebasing-a-compare-past-an-increment)).

### Yacr2: align a small hot loop to 32 bytes (taken)

**Function:** `Ptrdist/yacr2::Maze3`. Both compilers left a 17-byte scan
loop at a 16-byte boundary, and at one of four code positions it crossed a
64-byte line, about a fifth slower. Aligning it to 32 bytes made every
position as fast as the best one. Block layout now does this for small
innermost loops that are jumped to (`doc/block_layout.md`, "Loop
alignment"; the benchmark log of 2026-11-06).

### OpenSSL SHA-1: compute each message word just before its round

**Function:** `sha1_block_data_order` (openssl `hash-sha1`, `hmac-sha1`,
`no-asm` C), one loop block of 80 unrolled rounds.

Each round adds `rotl(a, 5)`, `F(b, c, d)`, `e`, a constant and the message
word `W[i]`; the rotate and the additions form a recurrence through all 80
rounds. The message expansion
`W[i] = rotl(W[i-3] ^ W[i-8] ^ W[i-14] ^ W[i-16], 1)` is independent work.
llc keeps the source order, message words between the rounds. llpc's
scheduler computes all of W[16..79] first and then runs the rounds with
nothing beside their recurrence, and is 14% slower than llc with 7% fewer
instructions. With the scheduler visiting each operation's operands in
reverse definition order, each round's message word comes right before
the round. That build is 10% faster than llc in plain and 14% with PGO,
with 10% fewer instructions than llc. The reference output is unchanged.
So far this is measured at one code position.

**Owner:** [scheduling](scheduling.md). The reversed order is no rule: it
costs SHA-256 and SHA-512 5-7%. The cause is the rule for loop-carried
values: the last round's sum reads the old hash word, and that reader went
first in the walk and took the whole message schedule with it
(scheduling.md, "Loop-carried values"). `--carried-readers-unreached`
(on by default) gives llc's order with the normal operand order and makes
SHA-1 faster than llc; its ledger changes no other benchmark. Numbers: the openssl entries of 2026-11-17 and the
SHA-1 scheduler entry of 2026-11-18 in the
[benchmark log](benchmark_log.md).

### imagecodecs PNG decoding: llpc ahead of llc

**Workloads:** `imagecodecs/png-read`, `png-errors`, `png-image` (libpng
1.6 and zlib reading the corpus). llc executes 5-8% more instructions with
PGO+ThinLTO and 9-15% more in plain builds, and takes 2-3% and 2-6% more
cycles; most of its extra instructions are copies and extensions, which
cost little. The functions and counts are in the [benchmark
log](benchmark_log.md) entry of 2026-12-11. Most of the lead comes from
generic MIR seeing a whole function where SelectionDAG sees one block:

- **Paeth filter** (`png_read_filter_row_paeth_*`, inlined into
  `png_read_row` with PGO). Each pixel takes `abs` of differences of
  zero-extended bytes, `abs(sub nsw (zext a), (zext b))` on i32. LLVM's
  DAGCombiner narrows that to an i8 `abdu`, which x86 has no instruction
  for, so the generic expansion gives `sub`, `sbb`, `xor`, `sub` and a
  `movzbl` back to 32 bits for each of two of the three differences, 33
  instructions per byte against our 28. We keep the i32 subtraction, and
  `R_EXPAND_ABS` (`expand_abs_difference()` in isel/expand.py, applied by
  [generic lowering](x86_isel.md#generic-expansion-boundary)) gives both
  differences and a `cmovs`. **Owner:** generic lowering; llc would need
  x86 to lower a scalar i8 `abdu` through its i32 form, as we do.
- **zlib `inflate`**. Its fields of the `code` struct (`op`, `bits`,
  `val`) are loaded as bytes and words in one block and read in others.
  llc extends them again in each reader (`movzbl %cl,%edx` after a
  `movzbl` load, `movzwl %si,%eax`): a value crossing blocks is an i8
  virtual register with unknown upper bits. Scalar legalization gives
  ours a 32-bit carrier whose [known
  extension](x86_isel.md#known-register-extensions) the load already
  establishes. The other half of the gap is copies: llc moves the state
  pointer between `r15`, `rbp` and `r8` around the mode switch, and
  materializes a constant block argument (`mov $0x1,%r12d`) at every
  dispatch, where our allocator keeps the values in place. **Owners:**
  scalar legalization and the extension analysis; the
  [register allocator](regalloc.md).
- **`inflate_fast`**. `lmask = (1 << lenbits) - 1` is computed once at
  the entry; the loop reads `hold & lmask`. Selecting the loop block,
  SelectionDAG cannot see the mask's definition, keeps the mask, spills
  it and reads it with `and -0x8(%rsp)`. Our selection sees the mask's
  form in the entry block and emits `bzhi hold, lenbits` (`_bzhi()` in
  x86/isel/__init__.py). llc also evaluates the loop condition
  `in < last && out < end` with a `setb` it tests later, where
  [branch condition splitting](x86_isel.md#branches-on-an-andor) gives
  two branches. **Owners:** x86 selection, branch condition splitting.
- **The harness checksum `xxh64`**. In plain builds SLP vectorizes the
  little-endian reads of four words into masked byte loads, shuffles,
  extensions, shifts and ORs. [Masked memory
  expansion](isel.md#masked-memory-intrinsics) turns the loads into byte
  loads, and `combine_loaded_bytes()` (isel/loaded_bytes.py, run by vector
  legalization; [isel.md](isel.md#recovering-loaded-words-from-vector-byte-reconstruction))
  recovers the one 256-bit load they tile: one `vpmullq` with a memory
  operand per iteration, against more than 50 shuffles in llc's loop.
  With PGO the function is inlined into `decode_read`, and there llc
  keeps three copies per iteration of the loop (the induction variable
  and the accumulator, live across their redefinition), which our
  allocator coalesces. **Owners:** loaded-byte recovery, the register
  allocator.

llc keeps two advantages here: `png_do_expand` branches where we compute
`setb`, `cmove` and shifts, and `crc32_z` uses AVX-512's `vpgatherqd`
under `kxnorw` where we build an AVX2 gather mask.

## Frame and stack placement

**Benchmarks:** recursive, Fibonacci, richards_benchmark and primes;
functionobjects also benefits in its function-pointer specialization below.
Keeping frame work off common returns is deliberate: incoming callee-save
values are ordinary allocator values, `x86/frame.py:save_point()` chooses
where the frame is needed, and `x86/prologue_epilogue.py` lowers setup and
teardown. [Return duplication](tail_duplication.md) can expose independent
returns. Register residency across calls can instead trade a smaller prologue
for repeated memory accesses; that is not automatically a speed win. See
[allocation](regalloc.md) and [callee saves](x86_isel.md).

**Regression guards:** extend
`test/x86/frame_layout/shrink_wrap_cursor_asm.mi` with a recursive base case
and a leaf fast path whose only call is an error path. Check that the fast
path needs neither a frame nor a preserved-register result transfer, while the
calling path restores the ABI values. Measure across-call residency before
protecting a smaller prologue as an optimization.

### Recursive: save the frame only on the recursive path

**Functions:** `BenchmarkGame/recursive::tak`, with smaller contributions from
`ack`; `fibFP` is approximately instruction-neutral in this local comparison.

`tak` is the main instruction saving. llpc tests `y < x` first and returns `z`
directly on the base path. Only the recursive path pushes preserved registers
and allocates stack space. llc pushes its preserved registers before the test,
moves the result through a preserved register, then restores those registers
even when returning immediately.

The base case is `y >= x`. The important difference is where it meets the
frame operations:

```text
llc                                         llpc
  push preserved registers                    cmp y, x
  mov saved_z, z                              jl recursive
  cmp y, x                                    mov result, z
  jge done                                    ret
  ... recursive work ...                    recursive:
done:                                         push preserved registers
  mov result, saved_z                         allocate locals
  pop preserved registers                     ... recursive work ...
  ret                                         release locals; pop registers
                                              ret
```

The local trace shows that the base path is frequent. Avoiding its frame work
outweighs llpc's spill of a recursive intermediate on the slower path. It
would be misleading to explain this benchmark only through Ackermann's loop
layout, or to call llpc uniformly better at spilling: llc keeps more of
`tak`'s recursive intermediates in registers.

**Deliberate design:** callee-saved incoming values participate in allocation,
and `x86/frame.py:save_point()` places the frame where its users require it.
`x86/prologue_epilogue.py` emits matching teardown. See [callee saves and
shrink wrapping](x86_isel.md#pushing-callee-saved-registers) and [register
allocation](regalloc.md). Early-return duplication can expose such paths, but
the profile alone does not assign this entire win to that pass.

### Fibonacci: a strong instruction win without a demonstrated speed win

**Function:** `Shootout-C++/fibo::_Z3fibm`; the supplied C `Shootout/fib2`
results show the same instruction-ranking pattern; the [2026-11-06
recheck](#fib2-fewer-instructions-and-both-compilers-depend-on-code-position)
profiles and times it.

The local C++ assembly again puts llpc's base return before any pushes. llc
initializes its accumulator and saves registers before checking the base case.
Both use the same recursive-call/accumulation loop already present in the
shared IR. llpc also forms the returned accumulator adjustment with LEA; llc
adjusts its preserved accumulator and copies it to RAX.

The instruction saving is real. The supplied timings are essentially tied, so
this is not evidence for a corresponding throughput gain. The local timing
sweep was heavily disturbed, especially on llc's runs, so it is rejected as
speed evidence. Calls, returns, layout and prediction can dominate the
instructions removed. Preserve the cheap base case; do not turn the
instruction ratio into a promised speedup.

**Deliberate design:** the same frame placement and callee-save model as
`tak`. See [stack handling](x86_isel.md) and [allocation](regalloc.md).

### Richards: cheap task returns, with offsetting costs

**Functions:** `Misc/richards_benchmark::workfn`, `schedule`, `idlefn`.

`workfn` returns its task pointer directly in RAX; only its error-printing
path creates a stack slot. llc pushes RBX before the first test, directs its
results through RBX, and joins them at a copy/pop/return block. The local
profile confirms less work in llpc's `workfn`. In `schedule`, llpc also uses
an unconditional zero materialization before a bit-test branch, avoiding llc's
separate zero-and-jump path. Other paths trade the savings back: `idlefn` is
longer and `handlerfn` slightly more expensive. The whole-program instruction
saving is therefore small. This is a concrete combination of frame/return
placement and layout, not a general advantage in task scheduling. The local
position sweep is effectively tied, with overlapping ranges. The small
instruction saving is real; a corresponding speed gain is not established.

### Primes: smaller wrappers around the same hot filter

**Functions:** `Prolangs-C++/primes::main`, `sieve::out`, `filter::out`.

The static win reproduces. llpc's `main` saves fewer registers, spills the
prime across calls and rematerializes the format address; llc keeps more
values in callee-saved registers. `sieve::out` similarly uses stack slots
rather than preserved registers. The dominant recursive virtual-call filter
has the same load/call/divide/test loop and the same executed instruction
count in both builds. `sieve::out` is not called by this trace: its work was
inlined into `main` before either backend saw it. The wrapper size saving does
not establish a runtime benefit; the supplied timings are effectively tied, as
is the local position sweep. This is an incidental size/residency tradeoff,
not a missed llc fold.

## Register allocation and copies

**Benchmarks:** mandel-2 and C/C++ heapsort; functionobjects also reloads
comparator arguments directly into their required registers (below).
`regalloc/regalloc.py` tries to keep loop-carried values in compatible homes;
[scheduling](scheduling.md) and flag-preserving LEA can let an old value die
before its register becomes the next value. These are general mechanisms, not
benchmark rules. The favorable assignments below are incidental outcomes worth
retaining when their pressure and exit semantics permit them.

**Regression guards:** use the loop-carried fixtures in
`test/x86/regalloc_loops/` and `test/x86/frame_layout/loop_rotation_asm.mi`
for a counter whose old value controls the exit, and for a selected heap child
index reused by the next iteration. Check runtime exit values and absence of
redundant copies without fixing physical register names. Use
`test/x86/regalloc_loops/regalloc_loop_call_args.mi` as a starting point for a
pivot reloaded directly into either comparator argument register.

### Mandel-2: eliminate the old-counter copy

**Function:** `Misc/mandel-2::main`, where Clang has inlined `loop`.

The hot Mandelbrot loop retains both the old iteration count for its bound
check and the incremented result. llc copies ECX to R12D each iteration,
compares ECX, then computes the next ECX from R12D. llpc keeps the counter in
R13D: `cmp %eax, %r13d; lea 1(%r13), %r13d; jl body`. LEA preserves the
comparison flags, so the branch still tests the old count and the updated
value is ready on either successor.

The layouts differ too: llc checks the bound at the body entry, while llpc
uses a bottom test. These excerpts isolate the counter dependencies; omitted
floating-point work includes another exit test.

```text
llc                                         llpc
body:                                       body:
  mov old_count, count                        ... floating-point work ...
  cmp count, bound                            cmp count, bound
  jge exit                                    lea count, [count + 1]
  ... floating-point work ...                 jl body
  lea count, [old_count + 1]                exit:
  ... magnitude test; branch to body ...      ... use updated count ...
```

On llpc's bound-test path, replacing LEA with ADD would destroy the flags
that `jl` needs. The sketch does not equate counters at different points in
the two loop layouts.

The annotated trace attributes essentially the instruction reduction to the
removed recurring copy. The floating arithmetic and exceptional complex
multiply fallback remain; this is not fast-math reassociation or removal of
NaN handling. A frame difference in the standalone `loop` function does not
explain the run, since the hot work is in `main`.

**General mechanism:** loop-carried register preferences in
`regalloc/regalloc.py`, scheduling around flag lifetimes, and x86's
flag-preserving LEA make the in-place update possible. See
[allocation](regalloc.md), [scheduling](scheduling.md) and [strength
reduction](strength_reduction.md). This particular favorable assignment is
incidental, not a Mandelbrot policy.

### Heapsort: reuse the selected child index

**Functions:** `Shootout/heapsort::main` and `Shootout-C++/heapsort::main`;
the heap code is inlined in both local builds.

llc moves the current child index into a separate selected-index register on
both successor paths, then carries it to the next level. llpc keeps the
existing index for the unselected path and only copies a changed selection; it
doubles that register in place for the next pair of children. The trace shows
the saving primarily in integer moves, with smaller jump/padding
contributions. Loads, floating comparisons and index sign extensions remain.
The inlined random generator is not the source of the sorting-loop saving.

The C and C++ local sorting loops and instruction counts agree, although only
the C++ variant was a static-size winner in the supplied VM data. Both local
listings are smaller too, including their uncalled out-of-line heapsort
functions. The VM/local difference in the C static ranking cautions against
equating native-target builds with the local pair. Neither language nor
different frontend inlining explains the local dynamic saving. The local sweep
favors both versions on average, but the C ranges overlap and its lead is
smaller than the C++ lead. Identical hot instruction counts therefore do not
imply identical timings: layout and the surrounding binary still matter. The
copy reduction is confirmed independently of those effects.

### Ooura: keep the butterfly factors resident

**Function:** `Misc/oourafft::cftmdl`.

The hot scalar butterflies compute the same floating arithmetic in both
compilers. A pressure-search order that finishes output groups before
opening later temporaries keeps the twiddle factors in registers. The
executed loops avoid the stack reads that remain in llc's corresponding
loops, and the function executes fewer instructions. The whole function
still has a frame, cold paths and substantially larger static code.

**General mechanism:** the
[adaptive pressure retry](scheduling.md#adaptive-pressure-retry) widens the
search for short blocks that remain over bank capacity. The existing
pressure objective recognizes a better order; the wider frontier preserves
prefixes the ordinary beam discards. Strict pressure/copy guards and a work
budget keep this a bounded local search. It does not change arithmetic,
instruction selection or allocator policy.

The instruction advantage over llc is measured. The adaptive-change cycle
comparison covers whole Ooura against the previous llpc order, so it does
not establish a cycle advantage for this function over llc. The pinned
compiler identities, position sweep and compile-time cost are in the
adaptive pressure-retry entry of [the benchmark log](benchmark_log.md).

## Loop shape and strength reduction

**Benchmarks:** Ackermann, KS, spectral-norm and functionobjects. Reducing
loop instructions is not the same as replacing every multiply by adds. The
cost includes new counters, setup, register pressure and how often a loop is
entered versus iterated. [Block layout](block_layout.md), `_compact_loops()`
and [strength reduction](strength_reduction.md) own these choices. Ackermann's
recursive-loop exception is deliberate; the other wins are favorable choices
or omissions of general transformations.

**Regression guards:** add an Ackermann-shaped entry/exit test to
`test/x86/frame_layout/loop_rotation.mi`; add a nested linked-list scan with
both empty and nonempty lists. Extend `test/x86/loops/` with an exit-only
pointer difference and a triangular-index expression. Check final exit values
and loop-carried state, then measure costs before teaching LSR the missing
nonlinear recurrence. Do not permanently ban strength reduction of that
expression merely because this instance benefits from retaining it.

### Ackermann: avoid rotating a frequently entered recursive loop

**Function:** `Shootout-C++/ackermann::_Z3Ackii`; the same shape appears in
`BenchmarkGame/recursive::ack`.

Clang has already changed one recursive call into a loop. Most calls take that
loop's exit immediately after the remaining recursive call. llc jumps into the
loop and takes a branch to its exit. llpc enters without that jump and falls
through after decrementing the loop variable. This removes taken branches on
the common path. llpc also uses `lea -1(%rax), %esi` for the next argument
where llc decrements EAX and then copies it to ESI.

Here is the physical block order after the initial `m == 0` return and frame
setup. `n` also names the recursive call's result register; `m` survives the
call. Argument moves other than the decrement are omitted.

```text
llc                                         llpc
  jmp test_n                                test_n:
recurse:                                      test n, n
  dec n                                       jne recurse
  mov arg_n, n                                mov n, 1
  call Ack(m, arg_n) -> n                     jmp decrement_m
  dec m                                     recurse:
  je done                                     lea arg_n, [n - 1]
test_n:                                       call Ack(m, arg_n) -> n
  test n, n                                 decrement_m:
  jne recurse                                 dec m
  mov n, 1                                    jne test_n
  dec m                                     done:
  jne test_n                                  inc n
done:                                         restore frame
  restore frame                               ret n
  inc n
  ret n
```

For an entry with `m == 1` and `n != 0`, llc takes the entry jump, the
branch to `recurse`, and the branch to `done` after the call. llpc takes the
branch to `recurse`, then falls through its bottom test to `done`. This
describes the caller's path; the recursive call still performs its own work.
For larger `m`, llpc instead takes the bottom backedge. The layout favors
frequent entry-and-exit over repeated iterations; it does not remove recursion.

This is a real control-flow and instruction-selection advantage, not just a
shorter listing. However, the cycle advantage is not proportional to the
instruction saving: llpc executes alignment padding on entry, and branch
placement matters. The historical rotation experiment in the benchmark log
supports the entry/exit explanation; the present instruction profile confirms
which paths run. The exploratory local position sweep also retains the
advantage. It does not prove that every CPU benefits equally.

**Deliberate policy:** `scheduler/block_layout.py:_compact_loops()` exempts
loops containing calls to their own function from ordinary rotation. See
[block layout](block_layout.md), especially "Rotation". The argument LEA is
ordinary address/arithmetic selection and allocation, not an Ackermann rule.

### KS: combine the nonempty check with loop entry

**Function:** `Ptrdist/ks::FindMaxGpAndSwap`.

The hot nested net scan loads a list and tests whether it is empty. llc
branches out for the empty case, loads the net cost and then jumps into the
inner loop. llpc loads that cost before the null test and branches directly to
the inner comparison on a nonempty list, removing the entry jump. Cost and
link accesses are valid independently, but moving work before the test can be
worse for empty lists. The local profile attributes most of the net saving to
this frequently executed jump; fewer outer-loop pointer copies contribute too.
Both retain the same inner search and floating computation.

The entry fragments below target an inner `scan` block elsewhere in the
function. llpc's empty-list path still needs a jump:

```text
llc                                         llpc
net:                                        net:
  load index, [net + index_offset]            load index, [net + index_offset]
  load list, [nets + index*8]                 load cost, [costs + index*4]
  test list, list                             load list, [nets + index*8]
  je next_net                                 test list, list
  load cost, [costs + index*4]                jne scan
  jmp scan                                    jmp next_net
```

Thus a nonempty list reaches `scan` with a single conditional transfer in
llpc; llc executes its null check and then an unconditional transfer. The
extra cost load for an empty list is the opposing tradeoff.

This is a real instruction saving from placement/layout and allocation, not a
new scan primitive or fewer spills. The emitted functions differ in other
ways, so no single-pass ablation is claimed. A repeat after the harness
flagged interference retains the local lead, consistent with less work, though
some position ranges overlap. It supports the mechanism without measuring an
isolated branch-removal effect.

### Spectral-norm: fewer recurrence registers, a multiply retained

**Function:** `BenchmarkGame/spectral-norm::eval_AtA_times_u`.

The hot transposed half computes a triangular matrix index. llc expands the
quadratic expression into incrementally updated sums with extra counters; llpc
computes the product and shift from the current indices. The resulting llpc
loop has less instruction work and needs fewer preserved registers. The
ordinary, non-transposed half still multiplies in both builds; neither
compiler removes the scalar divide or changes the FMA accumulation.

`llvm_analysis/recurrence.py:_product()` accepts a product only when at most
one operand varies in the loop. This is a limitation that happens to avoid an
expensive recurrence expansion here, not a deliberate spectral-norm
optimization. The local profile confirms fewer instructions, not that a
multiply is universally preferable to additions. The local position sweep is
effectively tied, despite the instruction saving. The divide/FMA loop may hide
the integer-work difference; no bottleneck-isolation experiment is claimed.
Treat this as a cost-model regression candidate, not a demonstrated portable
speedup.

### Functionobjects: compute an exit-only difference at the exit

**Functions:** `Adobe-C++/functionobjects`' function-pointer `quicksort` and
four inlined-comparator template specializations, including
`_Z9quicksortIPd17less_than_functorEvT_S2_T0_`.

LLVM's `loop-reduce` dump introduces a distance phi and an increment in the
backward scan, alongside the pointer already advanced there. The distance is
used after the scan and recursive call to decide whether to continue the outer
loop. llpc keeps the scan pointer alone and subtracts it from the end pointer
at that exit. It avoids a recurring add and the preserved register for the
distance. Both backends guard the inlined-comparator specializations' trivial
return before the frame; their scan-counter saving is distinct from the
Fibonacci base-case optimization.

In this sketch, `p` points just beyond the next element to inspect, `end` is
the fixed end pointer, and each element occupies eight bytes. Only the
backward scan and the eventual continuation test are expanded:

```text
llc                                         llpc
  distance = end - (p + 8)                  scan:
scan:                                         load value, [p - 8]
  load value, [p - 8]                         sub p, 8
  sub p, 8                                    ... compare value with pivot ...
  add distance, 8                             jcontinue scan
  ... compare value with pivot ...            ... remaining partition work ...
  jcontinue scan                            partition_done:
  ... remaining partition work ...            lea next, [p + 8]
partition_done:                               call quicksort(begin, next)
  lea next, [p + 8]                           mov distance, end
  call quicksort(begin, next)                 sub distance, next
  cmp distance, 8                             cmp distance, 8
  jg outer_loop                               jg outer_loop
```

`jcontinue` abbreviates the comparator-dependent branch. If partitioning
starts another backward scan, llc initializes its distance again. The
invariant is `distance == end - (p + 8)` after each scan step, so the final
test agrees with llpc's subtraction. The difference is paying an update on
each step versus computing the value where it is consumed.

The largest function-level saving is actually the function-pointer
specialization, `_Z9quicksortIPdPFbddEEvT_S3_T0_`. In addition to avoiding the
distance counter, it reloads the pivot directly into the comparator's XMM
argument register. llc reloads into XMM2 and copies into XMM0 or XMM1 on every
scan call. llpc also guards this specialization's trivial return before the
frame, while llc saves all its preserved registers first. Unlike the
inlined-comparator specializations, this combines all three mechanisms: LSR,
reload/copy placement and cheap returns. Its llc paths also execute more
alignment padding. The instruction saving is confirmed; assigning all of it to
LSR would be incorrect. The input IR and comparator calls are the same, so
greater frontend inlining or a different sorting algorithm is not the
explanation. The local position sweep retains a modest lead, with separated
position ranges. This supports the combined reduction in work, while neither
the profile nor the sweep separates the cycle contribution of each mechanism.

The argument-reload difference is independent of that counter. On a repeated
backward-scan call, the pivot takes these paths (unrelated loads and pointer
updates omitted):

```text
llc                                         llpc
  call comparator                             call comparator
  load xmm2, [pivot_slot]                     ... test result; take backedge ...
  ... test result; take backedge ...          load xmm0, [pivot_slot]
  mov xmm0, xmm2                              ... load other argument ...
  ... load other argument ...                 call comparator
  call comparator
```

XMM0 is the first floating-point argument register. The forward scan has
the analogous difference for XMM1. These are repeated-call paths; the first
call can use the pivot already in a register.

## Code layout, alignment and branch paths

**Benchmarks:** yacr2, sieve and wc; KS and Ackermann above also remove
specific entry branches. `_align_loop_blocks()` and `_compact_loops()` in
`scheduler/block_layout.py` use deliberate alignment/rotation policies, but
particular predictor or instruction-cache benefits are incidental to the final
addresses. Instruction counts can identify executed padding or jumps; they
cannot establish prediction quality.

**Regression guards:** preserve bound residency and branch structure using
block-layout and loop-allocation fixtures. Add a newline/tab/space scan with
empty and refill paths if changing wc's switch ordering. Use multiple code
positions for timings; do not freeze padding bytes or turn VM ratios into
assembly assertions. See [block layout](block_layout.md) and [branch
probabilities](branch_probability.md).

### Yacr2: less work around scans, not a novel scan instruction

**Function:** `MultiSource/Benchmarks/Ptrdist/yacr2::Maze3`.

The hottest byte scans use the same basic operations on both sides: compare a
byte with zero, advance an index or pointer, and compare a bound. The local
assembly keeps the dominant bounds in registers on both sides. The earlier
historical diagnosis of an llpc bound reloaded on every scan iteration must
not be copied onto this revision.

The current instruction saving is concentrated in `Maze3`. llc executes more
alignment padding on frequently entered scan paths and more explicit stack
references; llpc also has additional jumps elsewhere. The annotations support
a real reduction in work, but do not explain the entire VM cycle advantage.
The benchmark has shown substantial layout sensitivity in previous local
measurements. Cache and predictor effects are plausible contributors, not
established causes from these instruction counts alone. In the exploratory
local position sweep llpc is slower, reversing the VM ranking; those samples
also report sibling interference.

**Mixed deliberate and incidental effects:** `_align_loop_blocks()` limits
padding on frequent fall-through paths ([block layout](block_layout.md));
register placement and spills come from [allocation](regalloc.md). Preserve
the bound-in-register scans and avoid executed padding, rather than freezing
this large function's exact register assignment.

### Sieve: a layout candidate, not an instruction-count win

**Function:** `Shootout/sieve::main`.

Both compilers emit the same short store/add/compare/backedge marking loop.
llpc puts its exit immediately before the prime-count increment; llc jumps to
that increment. The surrounding candidate scan has different branch
orientation and addresses. llpc also rematerializes the array address around
`memset`, while llc keeps addresses in preserved registers. That reduces
llpc's static prologue size but is not a major saving in the marking loop.

There is no whole-program instruction win in the supplied data; the local
variant has a small saving. That change of sign itself cautions against
treating the VM pair as identical to the local build. The earlier
rotation/alignment experiments make layout a credible explanation for a timing
difference. The local position sweep retains a lead, with substantial
variation by position. This supports a layout advantage for the tested builds,
not a portable arithmetic improvement. Do not ascribe the win to a missed llc
arithmetic fold. See [block layout](block_layout.md), including its alignment
caveats.

### WC: different branch order, no instruction-count advantage

**Function:** `Shootout-C++/wc::main`, with generated numeric stdin.

Both use the same stream-buffer byte scan, shifts, newline SETcc and
whitespace comparisons, with substantial library work in both runs. llpc tests
newline before space, whereas llc tests space first; they also place the
whitespace-loop increment and exits differently. The local profile executes
more instructions in llpc, so the VM timing lead is not a cheaper
character-counting operation. The common frame size and buffer handling
exclude a missing stack-protection or frame-pointer explanation. Input
character frequencies and branch placement could matter, but neither has been
isolated as the timing cause. The initial local average favors llpc with
overlapping position ranges but flagged interference. A quieter repeat retains
the lead with separated ranges. The timing advantage merits further
investigation; neither profile isolates branch ordering as its cause.

## Scheduling and residency tradeoffs with unresolved timing causes

**Benchmarks:** salsa20, enc-md5, C++ random, bmm, enc-rc4 and portable
OpenSSL AES CBC/CTR. These examples have concrete assembly differences but
no demonstrated instruction-count
advantage. [Scheduling](scheduling.md), [allocation](regalloc.md) and [x86
selection](x86_isel.md) are investigation points, not causal attributions. A
favorable schedule can emerge incidentally from a simpler selector or
different register assignment.

**Regression guards:** retain semantic tests for division, state-ordered
memory operations and flag lifetimes. Before preserving a specific sequence,
isolate its dependencies or memory traffic with an assembly-only perturbation
and several code positions. There is no demonstrated missing llc fold in these
cases that warrants a new compiler rule.

### Portable AES CBC/CTR: retained gathers and fewer saved registers

On AVX-512 targets, a gather whose data fills an XMM register now stays in
vector form without requiring fast-gather tuning. The portable AES table
rounds no longer extract each index, load each lane and reconstruct the
vector. Selection uses AVX2 gathers and vector masks, while llc uses EVEX
gathers and opmasks. This is a general legality rule, not an AES pattern;
[the gather policy](x86_vectors.md#gathers) describes its bounds and masks.

CBC and CTR measured below llc in the Genoa position-averaged run after
this change, with a focused CBC check agreeing. The selected AES functions
save fewer callee-saved registers and have fewer explicit stack accesses
than llc, but still execute more instructions. The removal of scalarization
explains the improvement over our baseline; the remaining cycle lead does
not isolate gather encoding, index shuffles or scheduling as its cause.
The [OpenSSL measurement](benchmark_log.md#2026-11-07-full-xmm-gathers-close-the-portable-openssl-aes-gap)
keeps the numbers and the remaining gaps. Retain signed-index and masked
invalid-address checks when changing the policy.

### Salsa20: ordering and stack traffic trade against more instructions

**Function:** `Misc/salsa20::salsa20`.

Both use scalar LEA/RORX/XOR rounds. llpc orders independent chains
differently, uses an explicit frame instead of llc's red zone, and has
different spills/reloads and backedge copies. Explicit stack references are
slightly fewer, but total instructions are higher. The VM lead becomes a near
tie in the original local position sweep. Neither new vectorization nor fewer
instructions explains it, and its VM cause remains unresolved.

### MD5: a surviving local lead, with a rejected LEA explanation

**Function:** `Trimaran/enc-md5::md5_process`.

llpc uses more XOR-based boolean work and moves; llc uses ANDN/OR forms. llpc
has fewer explicit stack references despite more instructions. Both retain the
source's shifts. The original local position sweep retains a lead, suggesting
a spill/dependency tradeoff but not isolating one.

An analysis-only MD5 perturbation split llc's LEAs combining two registers and
a displacement into a plain LEA followed by ADD, leaving the registers and
memory accesses unchanged. The straight-line function has no flag consumers,
and every tested output matched. The altered binary was slower across the
sampled positions; LLVM's scheduling model also predicted a longer sequence.
Thus "llc uses slow complex LEAs" is not a supported explanation for this
local win. The experiment ran under background load and is evidence against
that simple rewrite, not a precise latency measurement. It changed no compiler
source.

 ### C++ random: the same remainder chain with an extra copy

**Function:** `Shootout-C++/random::main`.

Both execute the same multiply-by-constant implementation of signed remainder
in the linear congruential generator. llpc adds a register copy when carrying
the remainder back through RDX, the implicit high-product register; llc keeps
the recurrence in RSI and has no such transfer. No hot stack traffic is
involved. A different placement or move-elimination result could affect
cycles, but the extra instruction is not an arithmetic win. The local position
sweep reverses the VM ranking. The instruction regression is reproducible; a
portable speed advantage is not. This is not a reason to preserve the extra
copy.

### BMM: essentially the same innermost multiply-accumulate loop

**Function:** `VersaBench/bmm::matmult`.

Both use a scalar load, memory FMA, index/strided-pointer updates and a
compare/backedge. Instruction order and registers differ, but the innermost
work is the same. llpc saves a row pointer on the stack on each entry to that
loop; llc keeps it in a register. Its explicit stack traffic is therefore
higher even though whole-run instructions are almost equal. This rules out
less loop work or better spilling as an explanation of the small VM lead. It
does not isolate a scheduling, cache or layout benefit. The local position
sweep is slightly slower with llpc, reversing the VM ranking. Neither run
isolates the cause of such a small difference; the same innermost arithmetic
remains the stronger conclusion.

### RC4: profile the inlined key setup, not the unused standalone function

**Function:** `Trimaran/enc-rc4::main`.

The key-setup loop dominates this input. llpc recreates zero inside the loop
for a conditional index reset, where llc carries a zero register; llpc
therefore executes more instructions. Both use the same table swaps and byte
arithmetic. The subsequent crypt loop has small load-width and register
differences. Inspecting only `rc4_crypt` would miss the hot work, since the
input IR has already inlined it into `main`. No novel RC4 fold or lower
instruction count explains the reported cycle lead. The local average retains
a small lead, with overlapping position ranges. The dependence chain, table
layout and scheduling remain candidates rather than established explanations.
Preserve correctness, not the recurring zero.

## Static size from shared control flow

**Benchmarks:** evalloop and fsm; primes' wrapper savings are above. A shared
block occupies less space but can add transfers on every execution.
`scheduler/tail_duplication.py:duplicate_return_blocks()` deliberately handles
short return blocks, not LLVM's general indirect-dispatch duplication. The
resulting size benefit is a limitation's side effect, not a speed policy. See
[tail duplication](tail_duplication.md) and [computed gotos](x86_isel.md).

**Regression guards:** preserve blockaddress/indirectbr semantics and compare
static size with dynamic dispatch work. A shared-dispatch snapshot should not
prevent a future profitable duplication. Do not add a size guard for a VM
listing that cannot be reproduced from the available artifacts.

### Evalloop: fewer dispatch copies, more executed work

**Function:** `Misc/evalloop::eval`.

**Historical comparison.** Today llpc also
[copies computed-goto tails](tail_duplication.md#computed-goto-dispatch-tails) into handlers.
Check the initial dispatch separately. Several paths into the interpreter
can acquire identical copies even when the handlers themselves differ.

In the original comparison llc duplicated the call/advance/indirect-dispatch
sequence into handlers and folded the target-table load into the indirect
jump. In the sketch below the earlier llpc retains a shared
call/dispatch block, reaching it with register transfers and direct jumps, and
materializes the target before the indirect jump. This makes llpc's assembly
substantially smaller while executing much more work on the tested interpreter
trace. Different dispatch sites may also help indirect-branch prediction,
which instruction counts do not measure.

The following abstracts two handlers and their dispatch tails. `pc` points
to the next opcode, and `table` contains handler addresses:

```text
llc                                         llpc
handler_A:                                  handler_A:
  ... prepare argument A ...                  ... prepare argument A ...
  call execute                                ... reconcile registers ...
  load opcode, [pc]                           jmp shared
  add pc, 4                                 handler_B:
  jmp [table + opcode*8]                      ... prepare argument B ...
handler_B:                                    ... reconcile registers ...
  ... prepare argument B ...                  jmp shared
  call execute                              shared:
  load opcode, [pc]                           call execute
  add pc, 4                                   load opcode, [pc]
  jmp [table + opcode*8]                      load target, [table + opcode*8]
                                              add pc, 4
                                              jmp target
```

The repeated tail occupies space at each llc handler. Sharing it saves space
but adds transfers to the dispatch path, and llpc's separate target load is
another executed instruction. This illustrates why the static win is not a
runtime-work win.

Tests should preserve [computed-goto semantics](x86_isel.md) while allowing
the compiler to choose where to share the dispatch.

### FSM: the supplied static win does not reproduce

The supplied `Prolangs-C++/fsm` static win does **not** reproduce in the local
build. Its constructor/destructor and state-machine function listings are
slightly larger with llpc, and the local test mostly exercises a trivial
`main` path. The original assembly is unavailable here. A different suite,
frontend or target can account for the changed listing; choosing one cause
without those artifacts would be speculation.

## Small or reversed timing leads without an established advantage

**Benchmarks:** Fhourstones, drop3, huffbench and McGill queens. The original
VM rankings are observations, not explanations. These builds have more
executed work, and inspecting their concrete differences has not identified a
compensating throughput advantage. Some reverse locally; others remain
unresolved. Noise, prediction and code placement are possible, not
interchangeable diagnoses.

**Regression guards:** use these programs as measurement inputs, not as tests
that require their current assembly. First isolate a cause in
[allocation](regalloc.md), [layout](block_layout.md) or [x86
selection](x86_isel.md). Existing byte-boolean and frame fixtures guard
semantics; they should allow fewer instructions or better residency even if an
old VM ranking favored the previous output.

### Fhourstones: more spills, a local reversal

**Function:** `Fhourstones-3.1::ab`.

The recursive search has more instructions and substantially more explicit
stack accesses with llpc. The shared input and output check agree. The
original local position sweep reverses its VM lead. Neither reduced work nor
superior allocation explains the VM sample; branch order, prediction and host
effects would need isolation.

### Drop3: small overlapping timing ranges

**Function:** `BitBench/drop3::drop_0xx`.

Both use branchy bit packing and BMI2 shifts without hot stack traffic. In
the first audit llpc's last group had separate shift/add operations where
llc used a scaled LEA; loop cuts and conditional paths also differ. llpc
executed more work then. The original local lead is small and code-position
ranges overlap, so no better packing idiom has been demonstrated. Confirm a
dependency or layout cause before protecting this exact sequence.

The [2026-11-06 recheck](#the-cycle-leaders-of-the-full-llvm-23-run) of
`2c9f8b0c` no longer finds more work. Both versions use the same number
of LEAs and shifts, and llpc executes marginally fewer instructions: it
masks with `and` where llc zero-extends 16-bit values, with
inverted branch conditions. The cycles over four positions are tied with
overlapping ranges, so the larger lead of the one-position full run is
layout noise. The earlier conclusion stands.

### Huffbench: a shorter search, the packing still costs more

**Function:** `CoyoteBench/huffbench::compdecomp`.

The encoding loop zeroes a full register, SETNEs its byte and adds that
boolean to the accumulator; llc ORs the SETNE byte into its shifted byte
accumulator. The byte and full-register sequences also have different
dependencies. In the first audit llpc executed more instructions, and the
local sweep retained a small lead with almost separated position ranges.

The [2026-11-06 recheck](#the-instruction-leaders-of-the-full-llvm-23-run)
of `2c9f8b0c` finds llpc executing fewer instructions, in the decoder. To
decode a code word it scans a table of sorted codes for the first entry not
below the code. llc loads the entry, increments the index and compares
registers. llpc compares with the entry in memory and increments the index
with a `lea`, which leaves the flags alone, between the compare and its
branch:

```text
llc                                   llpc
scan:                                 scan:
  entry = [table + 8 * i]               cmp code, [table + 8 * i]
  i += 1                                i = lea [i + 1]
  cmp entry, code                       jb scan
  jb scan
```

llpc has one instruction fewer per probe, but about as many micro-operations
issued: the `lea` keeps the compare from fusing with its branch. The
compare now reads the incremented index, with the displacement one entry
lower, so the increment comes first and the pair fuses. The packing loop
still has its extra zeroing. Over four positions llpc is slightly ahead at every
one, by much less than the instruction difference: the program spends
much of its time on mispredicted branches of the bit-by-bit decoding.

The decoder is a regression control for latency-aware scheduling: keeping its
folded comparison is insufficient if an instruction is inserted between the
compare and its branch. The FP-loop scheduling audit confirms that the
increment/compare/branch adjacency and the whole-program instruction and
cycle advantages survive the focused position sweep. The pinned compiler,
per-position samples and variation are recorded under "FP loop scheduling
attribution" in [the benchmark log](benchmark_log.md).

**Fix lead:**
- Let the compare and its branch fuse. With the increment first and the
  compare's displacement lowered by one entry (`lea [i + 1]`, then `cmp
  code, [table + 8 * i - 8]`, `jb`), the loop issues a fifth fewer
  micro-operations and runs faster than both builds; see
  [Headroom](#huffbench-increment-before-the-compare-taken). The scheduler
  orders the read of the loop-carried index before its update
  ([loop-carried values](scheduling.md#loop-carried-values)). Taken: the
  adjacency pass rebases the compare onto the update ([macro
  fusion](x86_macro_fusion.md#rebasing-a-compare-past-an-increment)).

### McGill queens: padding in front of a loop entered once per call

**Function:** `McGill/queens::find`.

llpc defers callee-save stores until after its solved/empty checks, but still
adjusts RSP at entry and explicitly stores/restores preserved registers. That
costs as many instructions as llc's pushes and pops on the searching path and
fewer on the solved one; counting explicit RSP references alone exaggerates
the difference in memory references, since it excludes llc's pushes/pops.
The loop entry used to shuffle the registers its preheader computed the
diagonal pointers in (doc/regalloc_entries.md, "Choosing loop-entry values"); it now
copies only the values that arrive in registers the recursive call clobbers.
What remains is layout: the search loop around the recursive call keeps the
fall-through entry (doc/block_layout.md, "Rotation"), and the alignment of
its header puts padding on that path, which every call executes. llc rotates
the loop and jumps over its padding. This is not another confirmed
Fibonacci-style whole-program win. The local average retains a lead, with
overlapping position ranges; the timing effects of the loop orientation have
not been isolated.

The durable test targets are cheap returns, unnecessary copies and recurring
loop bookkeeping. Static sharing, favorable assignment and VM timing luck
should not become permanent code-generation constraints. Instruction savings
establish less work; controlled timing is needed to show that this work limits
execution on a particular machine.

## C++ instruction-count follow-up

The [C++ paired-loop attribution](benchmark_log.md#2026-10-23-paired-loop-attribution-of-the-c-application-batch)
uses the separately documented native-target snapshot `16709397` and
DynamoRIO profiles, with shared optimized IR and LLVM 21.1.8 llc. It is
independent of the older cycle-ranked audits above. It adds no wall-time or
cycle claims; exact counts, versions and artifacts belong in the benchmark log.

The strongest additional mechanisms are:

- **Hexxagon `getBit`: cold default placement.** llc initializes the invalid
  index result before the range check; llpc materializes it only on that
  return path. llpc also retains redundant high-half shift arithmetic, so
  the net win is smaller than the removed hot-path constant. A future
  masked-shift combine should preserve the favorable default placement.
- **Hexxagon `addMove`, Lambda `reduce_number`, city and hbd: preserve only
  what the executed path needs.** llc's broad preserved-register prologue
  supports a cold allocation or parsing path. llpc's common return carries
  less preservation work. Alignment padding and unrelated copies also
  contribute in Lambda, so the whole gap is not a pure frame-placement
  estimate. Life demonstrates the opposite tradeoff: repeated reloads around
  virtual calls can cost more than retaining inputs in preserved registers.
- **PAQ8p `ContextMap::E::get`: early matches avoid preservation and
  candidate-index setup.** This function wins inside an application that
  loses overall. A multiply for the record stride also uses fewer instructions
  than llc's address arithmetic, but its latency tradeoff needs separate
  evaluation; the measured instruction win is not a general multiply policy.
- **Simul `pop_around::cycle`: direct zero predicates.** llpc uses
  `test; sete` where llc copies, negates and tests carry. The hot path also
  needs fewer saved registers. This is an instruction-count advantage on the
  observed path, not a prediction about branch or execution-port behavior.
- **ALAC decode `dyn_decomp`: materialize only the selected constant.** llc's
  threshold chain changes the candidate result before successive comparisons;
  llpc puts each constant in its selected exit. The bit-load/shift work is
  otherwise the same. Different taken-branch behavior makes cycle conclusions
  inappropriate without a separate experiment.

Whole-program wins still contain useful losses: Hexxagon's boolean conversion
misses a load/OR/nonzero-test combine, Lambda's `reduce_vars` misses an indirect
tail call, and Obsequi misses a BMI1 idiom. CLAMR's net win is mixed; floating
payloads passed through GPR conditional moves remain a pressure lead. Keep
function-level evidence separate from the direction of the aggregate result.
