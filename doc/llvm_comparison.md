# Where llpc beats llc, and what the wins mean

The strongest reproducible instruction savings come from keeping trivial
recursive returns outside the stack frame, coalescing loop counters, and
avoiding work on frequently entered paths. A smaller assembly listing or a
faster VM sample is weaker evidence: several apparent wins execute more
instructions, and some reverse under other layouts or targets.

This audit starts from the two Vultr result sets at `0283f861` and examines
`b2e07d0b` locally. It covers the leading cycle candidates from both halves,
Fibonacci's leading instruction reduction, and the largest static-size
candidates. Rankings, counts, commands and artifact locations are in
[the comparison measurements](benchmark_log.md#2026-10-19-llpc-versus-llc-wins-audit).
That entry also records cases whose speed explanation remains unresolved.

## What was compared

The local harness feeds the **same optimized LLVM IR** to llpc and LLVM 23's
`llc -O2`. Clang performs frontend optimization and inlining before that split;
llpc does not get a separately inlined source program. Both configurations
use the harness's common hardening and frame-pointer settings. The assembly
confirms that the examples below are backend differences, rather than one
compiler retaining stack-protector instrumentation that the other omits.
See [the harness](bench.md) for compilation and cache identity.

The local comparison uses `znver2` on an Intel host. The VM halves used
native targets on different AMD CPUs, and the local suite checkout differs
from the recorded VM revision, which is unavailable locally. Thus this is a
controlled local confirmation of mechanisms, not a bit-identical replay of
the VM experiment. In particular, do not combine the halves into a claim
about one machine, or attribute a changed static count solely to our backend.

Callgrind supplies whole-run counts and per-instruction annotations. Function
counts below mean exclusive work, including recursive invocations; global
counts also include libraries. Explicit RSP-reference counts exclude
push/pop and are not a complete measure of stack traffic. Static instruction
counts are not code bytes and do not measure padding or execution frequency.

## Ackermann: avoid rotating a frequently entered recursive loop

**Function:** `Shootout-C++/ackermann::_Z3Ackii`; the same shape appears in
`BenchmarkGame/recursive::ack`.

Clang has already changed one recursive call into a loop. Most calls take
that loop's exit immediately after the remaining recursive call. llc jumps
into the loop and takes a branch to its exit. llpc enters without that jump
and falls through after decrementing the loop variable. This removes taken
branches on the common path. llpc also uses `lea -1(%rax), %esi` for the next
argument where llc decrements EAX and then copies it to ESI.

This is a real control-flow and instruction-selection advantage, not just a
shorter listing. However, the cycle advantage is not proportional to the
instruction saving: llpc executes alignment padding on entry, and branch
placement matters. The historical rotation experiment in the benchmark log
supports the entry/exit explanation; the present instruction profile confirms
which paths run. The exploratory local position sweep also retains the advantage. It does
not prove that every CPU benefits equally.

**Deliberate policy:** `scheduler/block_layout.py:_compact_loops()` exempts
loops containing calls to their own function from ordinary rotation. See
[block layout](block_layout.md), especially "Rotation". The argument LEA is
ordinary address/arithmetic selection and allocation, not an Ackermann rule.

## Recursive: save the frame only on the recursive path

**Functions:** `BenchmarkGame/recursive::tak`, with smaller contributions from
`ack`; `fibFP` is approximately instruction-neutral in this local comparison.

`tak` is the main instruction saving. llpc tests `y < x` first and returns
`z` directly on the base path. Only the recursive path pushes preserved
registers and allocates stack space. llc pushes its preserved registers
before the test, moves the result through a preserved register, then restores
those registers even when returning immediately.

The local trace shows that the base path is frequent. Avoiding its frame
work outweighs llpc's spill of a recursive intermediate on the slower path.
It would be misleading to explain this benchmark only through Ackermann's
loop layout, or to call llpc uniformly better at spilling: llc keeps more of
`tak`'s recursive intermediates in registers.

**Deliberate design:** callee-saved incoming values participate in allocation,
and `x86/frame.py:save_point()` places the frame where its users require it.
`x86/prologue_epilogue.py` emits matching teardown. See
[callee saves and shrink wrapping](x86_isel.md#pushing-callee-saved-registers)
and [register allocation](regalloc.md). Early-return duplication can expose
such paths, but the profile alone does not assign this entire win to that pass.

## Fibonacci: a strong instruction win without a demonstrated speed win

**Function:** `Shootout-C++/fibo::_Z3fibm`; the supplied C `Shootout/fib2`
results show the same instruction-ranking pattern, but that variant was not
reprofiled here.

The local C++ assembly again puts llpc's base return before any pushes.
llc initializes its accumulator and saves registers before checking the
base case. Both use the same recursive-call/accumulation loop already present
in the shared IR. llpc also forms the returned accumulator adjustment with
LEA; llc adjusts its preserved accumulator and copies it to RAX.

The instruction saving is real. The supplied timings are essentially tied,
so this is not evidence for a corresponding throughput gain. The local timing sweep was heavily disturbed, especially
on llc's runs, so it is rejected as speed evidence. Calls, returns, layout
and prediction can dominate the instructions removed. Preserve the
cheap base case; do not turn the instruction ratio into a promised speedup.

**Deliberate design:** the same frame placement and callee-save model as
`tak`. See [stack handling](x86_isel.md) and [allocation](regalloc.md).

## Mandel-2: eliminate the old-counter copy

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
`regalloc/regalloc.py`, scheduling around flag lifetimes, and x86's flag-preserving
LEA make the in-place update possible. See [allocation](regalloc.md),
[scheduling](scheduling.md) and [strength reduction](strength_reduction.md).
This particular favorable assignment is incidental, not a Mandelbrot policy.

## Yacr2: less work around scans, not a novel scan instruction

**Function:** `MultiSource/Benchmarks/Ptrdist/yacr2::Maze3`.

The hottest byte scans use the same basic operations on both sides: compare
a byte with zero, advance an index or pointer, and compare a bound. The local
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

## Sieve: a layout candidate, not an instruction-count win

**Function:** `Shootout/sieve::main`.

Both compilers emit the same short store/add/compare/backedge marking loop.
llpc puts its exit immediately before the prime-count increment; llc jumps
to that increment. The surrounding candidate scan has different branch
orientation and addresses. llpc also rematerializes the array address around
`memset`, while llc keeps addresses in preserved registers. That reduces
llpc's static prologue size but is not a major saving in the marking loop.

There is no whole-program instruction win in the supplied data; the local
variant has a small saving. That change of sign itself cautions against
treating the VM pair as identical to the local build. The earlier
rotation/alignment experiments make layout a
credible explanation for a timing difference. The local position sweep
retains a lead, with substantial variation by position. This supports a
layout advantage for the tested builds, not a portable arithmetic improvement.
Do not ascribe the win to a missed llc arithmetic fold. See [block layout](block_layout.md), including its
alignment caveats.

## Timing wins whose causes remain unresolved

These are prominent VM cycle wins with **more executed instructions** in
llpc. The hot assembly was inspected and instruction counts reproduced
locally; that does not isolate a CPU timing cause. Local timing sweeps are
exploratory: background load was reported, and the log retains disturbance
and code-position ranges.

| Benchmark and hot function | Concrete local difference | Interpretation |
|---|---|---|
| `Misc/salsa20::salsa20` | Both use scalar LEA/RORX/XOR rounds. llpc orders the independent chains differently, uses an explicit frame instead of llc's red zone, and has different spill/reload and back-edge copies. Its explicit stack-reference count is slightly lower, but total instruction count is higher. | Scheduling and register residency can change dependencies; neither fewer instructions nor a new vectorization explains the VM result. The VM lead becomes a near tie locally. Its cause on the VM is not isolated. |
| `Trimaran/enc-md5::md5_process` | llpc uses more XOR-based boolean work and moves; llc uses ANDN/OR forms. llpc has fewer explicit stack references in this function despite more instructions. Both retain the source's shifts. | The timing lead persists across local code positions. A spill/dependency tradeoff is plausible, but its cause remains unresolved; the LEA hypothesis below was rejected. |
| `Fhourstones-3.1::ab` | llpc's recursive search has more instructions and substantially more explicit stack accesses; the shared input and output check agree. | The VM timing lead is not supported by a reduction in work or stack traffic. The local sweep reverses the VM lead. Branch order, prediction and host effects need isolation; do not present this as superior allocation. |
| `BitBench/drop3::drop_0xx` | Both use branchy bit packing and BMI2 shifts without hot stack traffic. llpc's last group uses separate shift/add operations where llc uses a scaled LEA; loop cuts and conditional paths also differ. | The timing lead does not establish a better bit-packing idiom. The local lead is small and the position ranges overlap. Confirm layout and dependency effects before preserving this exact sequence. |

An analysis-only MD5 perturbation split llc's LEAs combining two registers
and a displacement into a plain LEA followed by ADD, leaving the registers and
memory accesses unchanged. The straight-line function has no flag consumers,
and every tested output matched. The altered binary was slower across the
sampled positions; LLVM's scheduling model also predicted a longer sequence.
Thus "llc uses slow complex LEAs" is not a supported explanation for this
local win. The experiment ran under background load and is evidence against
that simple rewrite, not a precise latency measurement. It changed no
compiler source.

The relevant owners are [scheduling](scheduling.md), [allocation](regalloc.md),
[block layout](block_layout.md) and [x86 selection](x86_isel.md). Those are
places to investigate, not causal attributions. A deliberately simpler
allocator or selector can happen to make a favorable schedule on one CPU;
that is different from a tested design advantage.

## Static wins: shared dispatch has a runtime price

**Function:** `Misc/evalloop::eval`.

llc duplicates the call/advance/indirect-dispatch sequence into handlers and
folds the target-table load into the indirect jump. llpc retains a shared
call/dispatch block, reaching it with register transfers and direct jumps,
and materializes the target before the indirect jump. This makes llpc's
assembly substantially smaller while executing much more work on the tested
interpreter trace. Different dispatch sites may also help indirect-branch
prediction, which instruction counts do not measure.

This is an implementation limitation with a size benefit, not an established
speed optimization. See [computed gotos](x86_isel.md) and
[tail duplication](tail_duplication.md); our return-block duplication does
not implement llc's general indirect-dispatch duplication. Preserve semantic
coverage for block addresses, not a test that insists on the shared dispatch.

The supplied `Prolangs-C++/fsm` static win does **not** reproduce in the local
build. Its constructor/destructor and state-machine function listings are
slightly larger with llpc, and the local test mostly exercises a trivial
`main` path. The original assembly is unavailable here. A different suite,
frontend or target can account for the changed listing; choosing one cause
without those artifacts would be speculation.

## What to protect and what to investigate

- Keep base-case returns free of frame setup and callee-save transfers.
  Extend `.ll`/`.mi` coverage around `tak`/Fibonacci shapes, including slow-path
  calls and a shared exit. Existing `test/x86/frame_layout/shrink_wrap_cursor_asm.mi`
  and `test/x86/loops/induction_asm.mi` cover related behavior.
- Preserve recursive-loop entry/exit policy with a small Ackermann-shaped
  fixture. `test/x86/frame_layout/loop_rotation.mi` and `loop_rotation_asm.mi`
  are the natural home; test branch structure, not particular padding bytes.
- Add a Mandel-shaped counter fixture that checks both exit values and the
  absence of an avoidable counter copy. Cover flag-preserving updates and
  the floating-point exceptional path; do not freeze physical registers.
- Keep scan bounds in registers where profitable, and limit frequently
  executed alignment padding. Existing block-layout and loop-allocation
  fixtures are a starting point; benchmark cycles across code positions
  before changing these policies globally.
- Do not protect salsa20/MD5/Fhourstones/drop3 VM timing ratios with assembly
  snapshots. First isolate a dependency, spill or branch-layout cause.
- Track static and dynamic dispatch costs together. A smaller `evalloop`
  listing should not block a future improvement that duplicates dispatch
  and reduces executed work.

These are regression-test proposals, not new tests added by this audit.
Instruction savings establish less work; only controlled timing establishes
that the saved work limits execution on a particular machine.
