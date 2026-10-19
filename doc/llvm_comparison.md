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
the remaining leading instruction/static wins. Exact selection, ranks, counts,
commands and artifacts are in the benchmark log: [original
audit](benchmark_log.md#2026-10-19-llpc-versus-llc-wins-audit) and
[follow-up](benchmark_log.md#2026-10-19-llpc-versus-llc-next-candidates). No
compiler changes or new regression fixtures are part of these audits.

## What was compared

The local harness feeds the **same optimized LLVM IR** to llpc and LLVM 23's
`llc -O2`. Clang performs frontend optimization and inlining before that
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
results show the same instruction-ranking pattern, but that variant was not
reprofiled here.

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

**Benchmarks:** salsa20, enc-md5, C++ random, bmm and enc-rc4. These examples
have concrete assembly differences but no demonstrated instruction-count
advantage. [Scheduling](scheduling.md), [allocation](regalloc.md) and [x86
selection](x86_isel.md) are investigation points, not causal attributions. A
favorable schedule can emerge incidentally from a simpler selector or
different register assignment.

**Regression guards:** retain semantic tests for division, state-ordered
memory operations and flag lifetimes. Before preserving a specific sequence,
isolate its dependencies or memory traffic with an assembly-only perturbation
and several code positions. There is no demonstrated missing llc fold in these
cases that warrants a new compiler rule.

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

llc duplicates the call/advance/indirect-dispatch sequence into handlers and
folds the target-table load into the indirect jump. llpc retains a shared
call/dispatch block, reaching it with register transfers and direct jumps, and
materializes the target before the indirect jump. This makes llpc's assembly
substantially smaller while executing much more work on the tested interpreter
trace. Different dispatch sites may also help indirect-branch prediction,
which instruction counts do not measure.

This is an implementation limitation with a size benefit, not an established
speed optimization. See [computed gotos](x86_isel.md) and [tail
duplication](tail_duplication.md); our return-block duplication does not
implement llc's general indirect-dispatch duplication. Preserve semantic
coverage for block addresses, not a test that insists on the shared dispatch.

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

Both use branchy bit packing and BMI2 shifts without hot stack traffic. llpc's
last group has separate shift/add operations where llc uses a scaled LEA; loop
cuts and conditional paths also differ. llpc executes more work. The original
local lead is small and code-position ranges overlap, so no better packing
idiom has been demonstrated. Confirm a dependency or layout cause before
protecting this exact sequence.

### Huffbench: extra packing work remains

**Function:** `CoyoteBench/huffbench::compdecomp`.

The encoding loop zeroes a full register, SETNEs its byte and adds that
boolean to the accumulator; llc ORs the SETNE byte into its shifted byte
accumulator. Decoder control flow differs too. The local trace still gives
llpc more executed instructions. The small VM cycle lead consequently does not
validate its longer packing sequence; proving disjoint bits and narrowing
safely remains a candidate to measure, not a promised speedup. The byte and
full-register sequences also have different dependencies. The local sweep
retains a lead, with almost separated position ranges, even though llpc
executes more work. That merits a focused dependency or layout experiment; it
does not establish that the byte idiom itself is slower, nor justify
dismissing the result as noise.

### McGill queens: deferred saves do not outweigh the rest of the function

**Function:** `McGill/queens::find`.

llpc defers callee-save stores until after its solved/empty checks, but still
adjusts RSP at entry and explicitly stores/restores preserved registers. The
recursive path also spills an index across `find` and performs extra
address/register transfers. llc uses pushes and keeps the recurring index in a
preserved register. The local trace has more llpc instructions and memory
references; counting explicit RSP references alone exaggerates the latter
difference because it excludes llc's pushes/pops. This is not another
confirmed Fibonacci-style whole-program win. The local average retains a lead,
with overlapping position ranges. The conditional-loop orientation and
register/stack choices differ, but their individual timing effects have not
been isolated. This remains a measured lead without an established
compiler-design advantage.

The durable test targets are cheap returns, unnecessary copies and recurring
loop bookkeeping. Static sharing, favorable assignment and VM timing luck
should not become permanent code-generation constraints. Instruction savings
establish less work; controlled timing is needed to show that this work limits
execution on a particular machine.
