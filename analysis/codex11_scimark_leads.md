# SciMark2 / Ooura leads — 2026-11-08 UTC

Measured compiler: `9eaea02370a1d570810d474d7a3d8aaa21b8f612`.
Branch: `codex11_scimark_leads`. Analysis only; no compiler modifications.

Full SciMark2 is **9.43% faster** than llc; Ooura is **1.57% faster**.
No isolated kernel has a repeatable >2% average loss in the requested global
four-offset run. There are nevertheless useful local losses and substantial
instruction headroom. A private, validated RNG assembly control is **4.87%
faster than llpc and 23.79% faster than llc** on MonteCarlo. It is not a
compiler fix. A separate byte-identical SparseCompRow control exposes a
**29.63%** slow position hidden by the global offsets' effective alignment.

## Setup and interpretation

- Fetched `../project laptop-main` and created this branch at the requested
  `9eaea023`; `make generated` passed. No origin/network substitution.
- Genoa / native `znver4`, AVX-512 enabled; pinned CPU 4, SMT sibling 5.
  Controllers excluded CPUs 4/5. No other builds, tests or heavy analysis ran
  during native timing or event recording. Shared default
  `~/llparse_bench_state`; no `--state` argument was used.
- LLVM 23.1.0 from the benchmark's pinned toolchain. Both backends received
  the same optimized IR. Private `selected.toml` enables only SciMark2 and
  Ooura timing; no compiler or repository configuration was changed.
- Main run: `--march native --offsets 4 --all-offsets -r 5 --cpu 4
  --remeasure-perf --profile --profiler dynamorio --code-bytes
  --profile-summary`, JSON + inline HTML. Full exact command, timestamps and
  exit status: `baseline/execution.json`; report: `baseline/benchmark.html`.
  Build, timing and profiling together took 1,656.48 seconds.
- Five LLVM-only selecting drivers link the original optimized kernel IR
  without another optimization pass. Sizes and fixed doubling schedules,
  including preceding random draws, match the suite. `isolation-audit.json`
  verifies exact executed opcode-count equality with full SciMark2 for every
  audited core function in both backends. Isolated cycle sums differ from
  full-program cycles by only about 0.05% / 0.18% (llpc / llc).
- The selecting driver's checksum covers RNG state/input generation, not
  numerical arrays freed by upstream wrappers. Full upstream program checks
  also passed. Padding-only controls preserve the target's exact bytes; the
  RNG edit has a separate LLVM-only numerical/state checker.
- Native cycles are the arithmetic mean of four per-offset five-run medians.
  DynamoRIO profiles are collected at offset 0. `Ir` includes process/library
  work and executed NOPs. `bench_diff` covers the executable image and also
  counts NOPs in its instruction column. Here **body Ir** explicitly removes
  padding; executed bytes exclude padding. These quantities must not be mixed.
- Cycle-sampling estimates below multiply each symbol's sampled period share
  by that binary's native cycle median, then average offsets. They identify
  local budgets, not isolated function timings or causal savings. Call/return
  skid particularly distorts the split between RNG and MonteCarlo's caller;
  use their aggregate and the direct control, not that split.

## Kernel measurements

Ratios are llpc / llc; lower is better. Cycles and Ir are billions.

| Program/kernel | Cycles llpc | Cycles llc | Cycles ratio | Raw DR Ir llpc / llc | Body Ir ratio | Executed bytes ratio |
|---|---:|---:|---:|---:|---:|---:|
| SciMark2 | 68.492 | 75.625 | 0.9057 | 178.149 / 173.336 | 1.0309 | 1.0497 |
| Ooura | 5.429 | 5.516 | 0.9843 | 20.568 / 18.399 | 1.1182 | 1.1528 |
| FFT | 7.211 | 7.178 | 1.0045 | 33.051 / 33.122 | 1.0103 | 0.9738 |
| SOR | 21.586 | 21.677 | 0.9958 | 21.991 / 21.812 | 1.0118 | 1.0086 |
| MonteCarlo | 26.138 | 32.639 | 0.8008 | 59.053 / 56.905 | 1.0377 | 1.0756 |
| SparseCompRow | 8.926 | 9.454 | 0.9442 | 52.433 / 52.433 | 1.0000 | 1.0111 |
| LU | 4.670 | 4.814 | 0.9700 | 11.623 / 9.067 | 1.2868 | 1.4342 |

Actual named offsets, parsed numerically from artifacts:

| Program/kernel | offset 0 | offset 16 | offset 32 | offset 48 |
|---|---:|---:|---:|---:|
| SciMark2 | 0.8927 | 0.9100 | 0.9087 | 0.9115 |
| Ooura | 0.9898 | 0.9878 | 0.9772 | 0.9825 |
| FFT | 1.0054 | 1.0105 | 1.0062 | 0.9960 |
| SOR | 0.9958 | 0.9957 | 0.9959 | 0.9958 |
| MonteCarlo | 0.7999 | 0.8006 | 0.8016 | 0.8012 |
| SparseCompRow | 0.9829 | 0.9820 | 0.9784 | 0.8485 |
| LU | 0.9565 | 1.0124 | 0.9661 | 0.9466 |

An early progress update mislabeled the slow Sparse offset as 32 because
lexically sorted filenames put the unpadded file last. All tables here use
numeric artifact labels: the slow llc offset is **48**.

What is not a demonstrated gap: MonteCarlo (−19.92%), SOR (−0.42%), LU
(−3.00%), and SparseCompRow's normal positions (about −2%) favor llpc.
FFT (+0.45%, offset range 0.9960–1.0105) is close to parity, not a robust >2%
loss. Ooura's `cftmdl` is about 1.55% faster by sampled attribution and
`cft1st` about 12.24% faster. Do not reopen the fixed `cftmdl` spill case
solely because its instruction histogram differs.

## Per-function evidence and cycle budgets

Body counts exclude NOPs. Cycle ratios are **sample estimates**, not bench.py
function timings. Full per-offset values: `function-attribution.json`.

| Function | Body Ir llpc / llc (G) | Body delta (M) | Estimated cycles llpc / llc (M) | Ratio [offset range] |
|---|---:|---:|---:|---:|
| FFT_transform_internal | 32.274 / 32.011 | +263.701 | 6995.84 / 6940.88 | 1.0079 [0.9894, 1.0182] |
| FFT_inverse | 0.163 / 0.097 | +66.581 | 63.41 / 66.39 | 0.9551 [0.8029, 1.0903] |
| SOR_execute | 21.965 / 21.708 | +256.885 | 21556.00 / 21645.97 | 0.9958 [0.9951, 0.9966] |
| LU_factor | 11.216 / 8.717 | +2498.560 | 4549.70 / 4725.24 | 0.9629 [0.9382, 0.9834] |
| Array2D_double_copy | 0.193 / 0.148 | +44.431 | 90.12 / 88.86 | 1.0142 [0.9086, 1.2099] |
| main | 0.940 / 0.383 | +556.209 | 230.69 / 160.56 | 1.4368 [1.3398, 1.6108] |
| cdft | 2.485 / 2.492 | -7.350 | 645.45 / 573.42 | 1.1256 [1.0501, 1.1834] |
| cftfsub | 1.388 / 1.376 | +11.550 | 317.93 / 301.93 | 1.0530 [1.0072, 1.1031] |
| bitrv2 | 0.584 / 0.580 | +3.600 | 175.86 / 163.23 | 1.0774 [1.0296, 1.1372] |
| cft1st | 2.717 / 1.046 | +1671.617 | 1484.78 / 1691.83 | 0.8776 [0.8685, 0.8913] |
| cftmdl | 12.299 / 12.377 | -78.301 | 2469.38 / 2508.18 | 0.9845 [0.9767, 0.9956] |

## Ranked leads

Ranked by actionable local cycle evidence and generality, not by raw Ir alone.
The budgets below overlap; in particular width legalization and shuffle/scatter
selection are alternative ways to affect some of the same vector operations.
No expected saving is additive without a combined experiment.

| Rank | Function/loop | Cause category / owning pass | Regalloc touched? | Value and confidence |
|---|---|---|---|---|
| 1 | Ooura `main`, complex correlation multiply, llpc `.LBB0_21` / llc `.LBB0_17` | isel/combine: shared YMM shuffle plans (`x86/isel/ymm_shuffle.py`, `_isel_vectors.py`) | No allocator algorithm change | ~70 M sampled cycles to llc parity (1.29% of Ooura); actual recoverable fraction unmeasured |
| 2 | Ooura `cdft`, inlined conjugating bit reversal (`bitrv2conj`) | layout/frontend and isel register-bank/form choice; precise split unresolved | Padding: no. GPR-form selection: pressure must be checked | ~72 M local cycle budget (1.33% of Ooura), all sampled offsets slower |
| 3 | FFT bit-reversal carried index, four unrolled inner loops | regalloc home selection / destructive update and edge reconciliation, plus resulting layout | Yes | +268.157 M direct jumps in the function; entire FFT loss only ~32.4 M cycles and position-sensitive |
| 4 | LU row-update guards and scalar/vector cursor joins | regalloc invariant/cursor residency; LSR supplies pressure but is not proven wrong | Yes | +615.187 M explicit RSP accesses in `LU_factor`; current LU is faster, so zero confirmed cycle loss to recover |
| 5 | SOR row remainder/next-row pointer | regalloc residency and invariant placement | Yes | +77.066 M RSP accesses; +256.885 M body instructions, yet cycles slightly favor llpc |
| 6 | Ooura `cftfsub` and `bitrv2` setup/carry loops | regalloc call preservation and address/index residency; some frontend sensitivity | Yes for residency | ~16.0 M and ~12.6 M sampled cycle budgets; small, not independent whole-suite regressions |
| 7 | LU Schur update, FFT inverse normalization, LU matrix copy | vector legalization / native 512-bit support | Target copy/spill integration required; no allocator policy fix established | Large instruction opportunity; no proven width-only cycle win on this CPU |
| 8 | Ooura `cft1st` gather/scatter vector loop | vector legalization, EVEX mask/scatter selection and resulting pressure | K-register integration required; pressure secondary | +1.672 G body Ir, but current function is faster; low priority for cycle optimization |

### 1. Shared YMM interleaves in Ooura's complex multiply

The hot loop computes real/imaginary vectors and interleaves them for stores.
The actual llpc output for one pair is:

```asm
# a = ymm0, b = ymm1; outputs low = ymm0, high = ymm5
vperm2f128 $51, %ymm1, %ymm0, %ymm4
vperm2f128 $17, %ymm0, %ymm0, %ymm5
vshufpd   $12, %ymm4, %ymm5, %ymm5
vperm2f128 $34, %ymm1, %ymm0, %ymm1
vperm2f128 $0,  %ymm0, %ymm0, %ymm0
vshufpd   $12, %ymm1, %ymm0, %ymm0
```

The same pair can use existing AVX2 operations, without ZMM or K registers:

```asm
# Proposed plan, not an implemented/compiler-measured fix
vunpcklpd  %ymm1, %ymm0, %ymm4
vunpckhpd  %ymm1, %ymm0, %ymm5
vperm2f128 $32, %ymm5, %ymm4, %ymm0
vperm2f128 $49, %ymm5, %ymm4, %ymm5
```

For `[r0,r1,r2,r3]` and `[i0,i1,i2,i3]`, outputs are
`[r0,i0,r1,i1]` and `[r2,i2,r3,i3]`. Single-output plans tie at three
operations; choosing plans with common low/high unpacks lets existing CSE
share two producers across both outputs. The current plan space/cost is
per output, so it does not find this joint four-operation result. This is
an isel DAG/plan-sharing opportunity, not allocator coalescing.

llc keeps eight-double vectors and uses two-input permutes:

```asm
# llc .LBB0_17; inputs already computed in zmm5/zmm0
vmovapd    %zmm5, %zmm1
vpermt2pd  %zmm0, %zmm10, %zmm5
vpermt2pd  %zmm0, %zmm9,  %zmm1
vmovupd    %zmm5, -384(%r15,%rax)
vmovupd    %zmm1, -320(%r15,%rax)
```

An AVX-512VL YMM permute plan is a second candidate, with constant-index
materialization and destructive-operand costs included. It does not require
first implementing full-width ZMM allocation. The basic AVX2 shared-unpack
plan alone could remove about 76.8 M instructions from the repeated multiply;
it does not close the entire 556.2 M body gap. Widening and deinterleave plans
account for more of it. Expect a fraction of the ~70 M-cycle parity budget,
not the 145% instruction ratio translated into a speedup. A tentative target
is a few tenths of a percent of whole Ooura, to be tested, not a verified win.

Test a `.mi` pair of low/high interleaves, including other uses of both input
vectors and undef lanes; verify shared producer CSE and no extra spills.
Docs: `doc/x86_vectors.md` “YMM registers”, `doc/vector_legalization.md`
“The design”; planner interface in `x86/isel/ymm_shuffle.py`.

### 2. `cdft`: a real local loss whose exact cause remains open

This function includes the conjugating bit-reversal body. Both backends use
scalar swaps here; missing FMA or wholesale vectorization is not the evident
mechanism. Representative actual imaginary-value movement:

| llpc `.LBB4_10` | llc conjugating swap loop |
|---|---|
| `vmovsd 8(src), %xmm2` | `movq 8(src), %rbp` |
| `vxorps %xmm0, %xmm2, %xmm2` | `xorq %r9, %rbp` |
| `vmovsd %xmm2, 8(dst)` | `movq %rbp, 8(dst)` |

Both sign masks are bit 63. llc also uses `xorb $-128, 15(base)` for some
in-place conjugations. llpc preserves the FNEG path in SIMD registers. The
function executes 7.35 M fewer body instructions but about **5.18% more encoded
bytes**, and its sampled cycle cost is 12.56% higher (range 5.01–18.34%).

The final low-rate event heatmap puts about 30.3% of llpc's empty-frontend
samples in `cdft`, versus 2.24% for llc. Op-cache-miss shares are 19.6% versus
18.3%, while the whole-program miss count is higher for llpc. Thus frontend
supply/layout is implicated; this is not proof that XORPS latency alone causes
the loss. Sampling is approximate and not a per-instruction stall attribution.

Next general experiments: (a) local padding of the hot swap-loop blocks with
identical instructions, then (b) selecting sign-bit-only load/negate/store
paths through integer bit operations where profitable. For an in-place
non-atomic/non-volatile FNEG, a high-byte XOR RMW can also be considered under
normal memory equivalence gates. Swapped values are not the same-address RMW
case. More GPR pressure can erase any form win; do not rewrite all floating
negations indiscriminately. Root routing: block layout first for the local
padding experiment; isel/bitwise load-store combine for form selection.
No allocator algorithm change is established, but register-bank changes need
pressure scrutiny. Docs: `doc/block_layout.md` “Loop alignment”,
`doc/x86_isel.md`, `doc/load_store_combining.md`.

### 3. FFT bit-reversal home choice, not permission to delete an old value

Actual paired structure:

| llpc `.LBB3_8/.LBB3_9` | llc `.LBB3_13` |
|---|---|
| entry: `jmp header` | entry falls through |
| copy: `movl %ecx, %r10d` | header: `shrl %r11d` |
| header: `shrl $1, %eax` | `movl %r9d, %r10d` |
| `movl %r10d, %ecx` | `subl %r11d, %r9d` |
| `subl %eax, %ecx` | `jge header` |
| `jge copy` | exit: `addl %r11d, %r10d` |
| exit: `addl %eax, %r10d` | |

The old index is genuinely needed on exit. llc copies it once and performs
the destructive subtract in the carried index's home; llpc computes into a
second register then copies it back on continuation. That choice creates
four repeated entry jumps (66,842,640 executions each) and extra copies.
The function has +268.157 M direct jumps but only +263.701 M body instructions
net because other choices save instructions. Raw counts hide this: llpc
executes ~401.318 M fewer padding NOPs than llc in this FFT run.

General candidate: relocate/preserve the old input while assigning the tested
update to the carried home, with correct exit availability. This must preserve
the real old/next overlap; it is not a valid rewrite to overwrite the old value
without a backup. The evidence is an allocator/edge reconciliation lead.
Whole FFT is only +0.45% cycles; sample attribution ranges across parity, so
there is no verified per-copy cycle price. Budget to llc parity is about 32 M
whole-kernel cycles, not the removed jump count divided by an assumed IPC.
Docs: `doc/regalloc_ideas.md` “Backedge-copy investigation: validation ledger”
and “Regression safety”; `doc/block_layout.md`. Pre/post allocation captures
are retained in `mir/`.

### 4. LU: row invariants and cursor homes, separate from vector width

The hot row-entry reloads are not just one-time prologue noise:

```asm
# llpc .LBB2_39, each reached 79,473,933 times
movq 8(%rsp),  %r10
movq 16(%rsp), %r12
# .LBB2_40: row load and alias/vector guards
...
# .LBB2_45 / .LBB2_48: joined scalar cursor is kept in (%rsp)
movl %r9d, %r10d
subq (%rsp), %r10
andl $7, %r10d
...
movq (%rsp), %r10
# scalar remainder
...
movq (%rsp), %r12
```

llc keeps the scalar cursor in `%r12` through its corresponding remainder:

```asm
movl %ebx, %esi
subl %r12d, %esi
movq %r12, %r13
andl $7, %esi
# .LBB2_40 uses r13 as the advancing cursor
```

`LU_factor` adds 478.766 M RSP loads and 144.613 M RSP stores while eliminating
8.192 M RSP RMWs: +615.187 M explicit stack accesses net. Early MIR has multiple
signed/zero-extended size forms and decremented/scaled bounds; allocation
immediately gives several loop invariants stack homes. This supports a
residency/join-home investigation. It does not yet prove that any particular
LSR formula is redundant or that disabling LSR would help.

Current LU cycles favor llpc. Whole-kernel PMU load dispatch is higher, but
store dispatch is lower despite more DR store instructions; split YMM versus
ZMM operations are not extra distinct data bytes. Do not call every extra
vector load/store a spill. Preserve the general residency ledger before an
allocator experiment. Docs: `doc/regalloc_ideas.md` “Mandel: invariant
residency and scalar spill carriers”, “Regression safety”, plus
`doc/strength_reduction.md` “Relation to the rest of the backend”.

### 5. SOR: next-row pointer residence around the remainder

The numerical body is the same eight-way scalar Gauss-Seidel unroll in both
backends. Its loop-carried FP dependence is real; llc does not vectorize this
same optimized IR either. llpc stores the next-row pointer while entering its
scalar remainder and reloads it to advance rows:

```asm
# llpc end of main unroll, then remainder setup
movq %r14, (%rsp)
movq %r13, %r14
...
addq (%rsp), %r10
...
movq (%rsp), %r14
```

llc retains that pointer in `%rbx`, using `leaq (%rbx,%r12,8), %r13` for the
remainder address. llpc also recomputes a remainder mask per row where llc has
an invariant in a register. There are 25,688,544 row transitions: one store
and two loads each give **77,065,632** extra RSP accesses, with +256,885,440
body instructions overall. Extra memory dispatch matches this small traffic
increase, but native cycles are 0.42% better, not a recovered loss. Candidate:
keep the row pointer/invariants resident and check pressure in the unrolled
body rather than only shrinking the epilogue. Regalloc ownership; same SOR
entry in the backedge ledger is relevant, but this is not a claim that its
already-landed tested-update rewrite is missing.

### 6. Small Ooura residency/call leads

`cftfsub`: the first `cft1st` call is preceded by three argument stores to
48/16/0(%rsp), followed by reloads. Four callee-saved homes are activated later
around the `cftmdl` call loop and restored before the final butterfly region.
llc saves callee-saved registers at entry and keeps n/a/w in `%ebp/%rbx/%r14`.
The loop's repeated calls already use registers in llpc; do **not** describe
this as arguments being spilled at every `cftmdl` call. Net +8.700 M RSP
accesses and +11.550 M body instructions accompany the ~16 M sampled cycle
budget. Likely general work: call-preservation/home lifetime choice across the
initial call and subsequent region, with shrink-wrap costs included.

`bitrv2`: llpc uses an 80-byte frame and spills index/address state around the
swap loops, while llc's main path keeps more of it in GPRs. Net +14.100 M RSP
accesses, +12.900 M register moves and +3.600 M body instructions remain after
savings in extensions/addresses. The sampled cycle budget is ~12.6 M. The
frontend heatmap also differs, so a residency change still needs local layout
controls. RBP-based loads/stores here can address matrix data; they are not
counted as proven frame spills merely because bench_diff labels the base RBP.
Docs: `doc/regalloc_ideas.md` “Call preservation” / “Regression safety” and
`doc/x86_isel.md` addressing modes. These are lower-value leads than the
shared shuffle and RNG controls.

### 7. Native 512-bit legality is a real instruction gap, not a measured win

The optimized IR already contains `<8 x double>` operations. llc keeps ZMM
width; llpc's legal vector types stop at 256 bits, splitting each wide value.
Representative LU Schur loop:

| llpc `.LBB2_27`, 32 doubles per iteration | llc `.LBB2_32`, same 32 doubles |
|---|---|
| 8 × YMM load | 4 × ZMM load |
| 8 × YMM memory-source FMA | 4 × ZMM memory-source FMA |
| 8 × YMM store | 4 × ZMM store |
| add 32, compare, branch | add 32, compare, branch |

The eight-element remainder similarly uses two YMM operations for each ZMM
operation in llc. FFT inverse normalization has eight YMM multiplies/stores
versus four ZMM multiplies/stores for 32 doubles, accounting for **67.105 M**
extra vector instructions before small setup differences. `Array2D_double_copy`
also splits wide copies (body gap 44.431 M). Public `LU_copy_matrix` is not the
hot wrapper's copy routine; do not rank its static code as executed evidence.

General work: native 512-bit type actions and selector/emitter support, with
full-width copy/spill hooks, feature gates and ABI handling. Not a one-line
legality toggle: current target copy/spill forms and legality support XMM/YMM,
not arbitrary ZMM512 values. No allocator policy defect follows from this.
Current LU and inverse-normalization sampled costs do not prove a width-only
cycle win; wider instruction counts cannot be converted to doubled throughput.
Docs: `doc/x86_vectors.md` “Wide vectors”, “YMM registers”, “Type and operation
actions”; `doc/vector_legalization.md` “The design”.

### 8. `cft1st`: scatter scalarization, width and pressure

llc `.LBB8_6` keeps eight qword lanes and uses K-masked gather/scatter:

```asm
kxnorb     %k0, %k0, %k1
vgatherqpd (%rsi,%zmm0,8), %zmm16 {%k1}
...
vscatterqpd %zmm23, (%rsi,%zmm0,8) {%k1}
```

llpc uses two AVX2 gathers, each with vector mask setup, and scalarizes each
scatter into scalar stores/extracts:

```asm
vxorps    %ymm15, %ymm15, %ymm15
vpcmpeqd  %ymm8, %ymm8, %ymm8
vgatherqpd %ymm8, 40(%rsi,%ymm3,8), %ymm15
...
vmovsd    %xmm4, 16(%rsi,%r14,8)
vmovhps   %xmm4, 16(%rsi,%r15,8)
vextracti128 $1, %ymm4, %xmm0
vmovsd    %xmm0, 16(%rsi,%rdi,8)
vmovhps   %xmm0, 16(%rsi,%rbx,8)
```

The long live set of split vectors, extracts and lane indices accompanies
500.705 M extra RSP accesses. This is distinct from the already-fixed
`cftmdl` schedule. General candidates: EVEX masked gather/scatter with real
K-register modeling, better splitting/late lane extraction, and native wide
permutations. K copies, spills and pressure integration are prerequisites;
not an isolated allocator heuristic fix. Constant-stride interleaved access
recovery could also be explored, but llc retains gathers here too.

The current function is **faster**, despite 2.6× body Ir. Replacing scalar
stores with scatter is not automatically a speedup on this machine. Do not
promote an EVEX-scatter implementation based only on closing this Ir gap.
Docs: `doc/x86_vectors.md` “Gathers”, “Masks”, “What still goes lane by lane”.

## SparseCompRow: new coverage evidence for the known frontend mechanism

The useful numerical loop is six instructions / 24 bytes, repeated
5,242,560,000 times. The eight-way main unroll is not executed for the five
nonzeros per row. Both backends use the same scalar load/index/FMA chain:

```asm
movslq       (col,index,4), tmp
vmovsd       (x,tmp,8), xmm1
vfmadd231sd  (values,index,8), xmm1, xmm0
inc          index
dec          remaining
jne          loop
```

New facts beyond the supplied background:

1. Global padding 0/16/32/48 is not four distinct llpc loop positions here.
   Preceding alignment quantizes the linked positions: llpc hot headers are
   `0x3a20,0x3a20,0x3a40,0x3a40` (mod64 = 32,32,0,0). llc headers are
   `0x3400,0x3410,0x3420,0x3430` (mod64 = 0,16,32,48).
2. llc's offset-48 slow mode persists in the three-repeat PMU batch: about
   10.526 G cycles versus 9.070–9.128 G at its other positions. The useful
   loop crosses a 64-byte boundary there. L1 traffic and branch misses do not
   explain the mode; empty frontend slots rise sharply.
3. A **function-local** padding control covers all four actual llpc positions,
   with the entire target function byte-identical and five repeats at each.
   Only loop start mod64=48 is slow; mod64=16 crosses a 32-byte boundary but
   remains fast. This points more specifically to the 64-byte fetch/op-cache
   grouping in this layout, not a generic claim that every 32-byte crossing
   is slow. It is AMD op-cache/dispatch evidence, not an Intel DSB event.

| Local prefix | Actual loop mod64 | Cycles median (G) | Op-cache misses | Empty frontend slots (G) |
|---|---:|---:|---:|---:|
| 0 | 32 | 8.92597 | 86,901 | 0.07453 |
| 16 | 48 | 11.57109 | 101,683 | 18.98125 |
| 32 | 0 | 8.92631 | 75,087 | 0.06218 |
| 48 | 16 | 8.92729 | 77,982 | 0.06392 |

The slow llpc position costs **29.63%** more than local prefix 0; other medians
agree within about 0.02%. Empty slots rise from ~0.06–0.075 G to ~18.98 G while
op-cache misses remain small; this is not a cache-capacity miss storm.
The assembly has identical arithmetic, instruction count and dependency graph.
This is a confirmed layout/frontend robustness issue, not a new spill/FMA/LSR
lead and not a baseline 29.6% regression. The current global test accidentally
avoids llpc's bad position. A general hot-loop fit/alignment policy should be
checked against actual linked positions and small-loop size, rather than
frozen function-specific padding. Aligning this 24-byte loop to 32 bytes
prevents the tested 64-byte crossing; blanket alignment of every loop has not
been justified. Owning pass: `scheduler/block_layout.py` / target alignment
policy; no regalloc change. Existing docs: `doc/block_layout.md` “Loop
alignment”. Numeric/local-prefix raw data: `sparse-local/`.

## Headroom: code demonstrated faster than both backends

### H1. Shared wide extraction of the RNG's packed signed indices

`Random_nextDouble` reads two signed i32 lane indices from one packed load and
also updates them in vector form. Current llpc versus the private control:

| llpc | Private wide-extraction control |
|---|---|
| `vmovsd 72(%rdi), %xmm0` | same |
| `vmovd %xmm0, %eax` | `vmovq %xmm0, %rcx` |
| `movslq %eax, %rax` | `movslq %ecx, %rax` |
| `movl (%rdi,%rax,4), %eax` | same |
| `vpextrd $1, %xmm0, %ecx` | `sarq $32, %rcx` |
| `movslq %ecx, %rcx` | removed |

This reuses the packed low 64 bits for both signed lane extractions. It removes
one instruction and the separate high-lane extract/sign-extend path per call,
while leaving the vector update intact. llc also uses a shared packed integer
value, but uses a different masked-vector update; the control retains llpc's
already-faster update and flag reuse. No K registers or allocator algorithm
change is needed. Owning pass: generic extract/bitcast selection or a target
rewrite into existing GPR/XMM moves, before independent lane extraction.

Correctness: 12 LLVM-only cases, six seeds and both range modes, 50,000 samples
each, hash final RNG state plus exact accumulated output bits; control,
original llpc and llc agree. Four unreachable pad bytes retain the original
117-byte function size. Every function address/size and every `.text` byte
outside `Random_nextDouble` matches the original at every global offset.
Native comparison rotates llpc/control/llc order, five repeats per offset.

| Configuration | Cycles mean of medians (G) | Raw DR Ir (G) | RNG function Ir (G) |
|---|---:|---:|---:|
| llpc | 26.137490 | 59.052668 | 45.094657 |
| private control | 24.865806 | 56.905303 | 42.947292 |
| llc | 32.628702 | 56.905291 | 42.947292 |

The control saves **1.2717 G cycles / 4.865%** versus llpc, and is **23.792%**
faster than llc. Its llpc-relative offset ratios are 0.95140, 0.95126,
0.95128, 0.95145. `bench_diff` confirms exactly **2,147,364,624** fewer RNG
instructions, matching llc's per-function count. Projection onto full SciMark2
would be about **1.86%** of current llpc cycles; that projection is not a
remeasured full-suite result. A future general rule needs negative/high-bit
lane tests and a pressure/static guard; there is no compiler implementation in
this branch. Docs: `doc/x86_vectors.md` scalar extraction/representation and
`doc/x86_isel.md`. Data and the exact patch generator: `rng-control/`,
`prepare_control.py`, `rng-check.ll`, `time_control.py`.

This is the only new code in this report measured faster than both compilers.
The shuffle, width and scatter proposals are candidates, not additional
verified headroom wins.

## PMU results and limits

Each group uses four events, three repeats per offset, on the same pinned core.
All 288 stat runs had full counter running time (100%), matching output and
no heavy competing job. Maximum observed sibling busy fraction was <0.9%.
Raw native disturbance/sibling-busy fractions were at most 0.471%.
These are AMD Zen4 aliases:

- Frontend: `cycles:u`, `op_cache_hit_miss.op_cache_hit:u`,
  `op_cache_hit_miss.op_cache_miss:u`,
  `de_no_dispatch_per_slot.no_ops_from_frontend:u`.
- Memory: `cycles:u`, `ls_dispatch.ld_dispatch:u`,
  `ls_dispatch.store_dispatch:u`, `L1-dcache-load-misses:u`.

Empty-frontend counts are dispatch **slots**, not stall cycles. LS dispatch
includes speculative activity; neither is a count of proven retired spills.
Counters from different groups are independent runs. The ratios below are
means of four offset medians; absolute per-offset values are in
`pmu/summary.json`, and every repetition/command/output check is retained.

| Kernel | Frontend-run cycles | Op-cache miss | Empty slots | Load dispatch | Store dispatch | L1D load miss | Branch misses (main run) |
|---|---:|---:|---:|---:|---:|---:|---:|
| FFT | 1.005 | 1.300 | 1.020 | 1.006 | 1.000 | 0.346 | 0.781 |
| SOR | 0.996 | 1.253 | 1.170 | 1.007 | 1.010 | 1.003 | 1.213 |
| MonteCarlo | 0.801 | 1.450 | 0.914 | 1.125 | 1.000 | 0.825 | 0.822 |
| SparseCompRow | 0.945 | 0.738 | 0.019 | 1.000 | 1.000 | 1.000 | 1.000 |
| LU | 0.985 | 0.610 | 0.960 | 1.371 | 0.935 | 1.015 | 0.997 |
| Ooura | 0.986 | 2.695 | 1.387 | 1.112 | 1.025 | 1.043 | 1.007 |

SOR's small extra memory dispatch agrees with its row-pointer spills, but does
not make it slower. LU's extra DR memory instructions include split vectors;
physical store dispatch is lower in llpc. FFT's small timing difference is not
a branch-miss regression. MonteCarlo wins despite more loads/instructions;
its loop has the same spill count as llc. The wider llpc XMM spill alone is
not evidence of a cycle loss.

Cycle `perf record` covers full SciMark2 and Ooura at every offset, with zero
lost or throttled records. `sampling/shares.json` and 112 per-function
annotations retain the evidence. Annotation percentages in a symbol-filtered
histogram are not used as global shares; estimates use the raw `perf script`
periods. The short RNG/MonteCarlo call boundary has large attribution skew;
its direct control is the trustworthy cycle comparison.

A final lower-rate Ooura frontend-event sampling pass (op-cache miss period
100,000; empty slots period 500,000) also has zero lost/throttled records.
It localizes events, not exact per-function stall cycles. An initial op-cache
period-1,000 pass throttled and substantially perturbed its own event mix;
that pass is rejected and retained under `frontend-sampling-rejected-throttle/`.
It is not used for the conclusions above.

## Coverage, failures, and routing

All 14 requested baseline configuration/program outcomes built, checked, ran,
and profiled successfully. No suite dependency was missing. Auxiliary setup
failures were corrected before any accepted control timing: duplicate local
IR stems initially produced duplicate benchmark names; the private checker
first needed PIC codegen; the first control link inherited different Nix
hardening and failed byte identity. The final control uses benchmark CLANG_ENV
and passes the address/byte audit. A PMU helper initially failed to expand `~`
in its lock path before running; it was corrected. Failed logs are retained.
No compiler lint/test run was needed for report-only work, and none competed
with measurements. `make generated` succeeded; the final repository diff is
report only.

No independently proven scheduler/fusion or LSR correctness/profitability gap
was found in these kernels. Both backends already use scalar FMAs in Sparse,
SOR and FFT butterflies, and packed FMAs in LU. The SOR recurrence prevents
naive SIMD parallelization. Ooura `cftmdl`'s old spill issue is not reproduced
as a remaining cycle loss. `cdft` is deliberately left as a routed frontend /
form-selection lead pending an isolating local-layout-versus-bank experiment.

Suggested dispatch: isel agent for shared interleaves and H1; layout agent for
Sparse robustness and `cdft` local-position controls; allocator agent for FFT
old/next homes, LU row/cursor residency, SOR next-row state and the small Ooura
call/address cases. Native ZMM/K-register work is a separate target-support
project and must be measured against the already-faster scalarized paths.

## Artifact index

- `baseline/benchmark.json`, `.html`, `.log`, `execution.json`: full command,
  all seven programs, native medians, checks, profiler metadata and code sizes.
- `metrics.json`, `analysis.log`, `function-attribution.json`: separated raw,
  mapped, non-padding counts and cycle attribution; `analyze.py` reproduces
  the main aggregates.
- `bench-diff/`: per-program dynamic class/opcode/function reports and JSON;
  source run `/root/llparse_bench_state/work/run-_o3u7p9i`.
- `artifacts/`: portable compressed original assembly/instruction CSVs, all 56
  executables, all 14 raw DynamoRIO profile trees, and five-repeat perf JSON.
  `positions.json` records linked function/hot-loop addresses by offset.
- `driver.ll`, `SciMark2-kernels.ll`, `kernels/`, `prepare_kernels.py`,
  `isolation-audit.json`: selecting drivers, frozen input and count audit.
- `mir/`: before/after allocation captures for LU, SOR, FFT and RNG.
- `pmu/`, `sampling/`, `frontend-sampling/`: raw stat CSVs, recordings,
  period/IP/symbol rows, annotations and complete checks.
- `sparse-local/`, `rng-control/`: private control assembly/executables,
  checks, raw counters, five-repeat summaries and DynamoRIO evidence.
- `SHA256SUMS`: integrity manifest (excludes itself and transient status).

No pushes, source changes, default-set benchmarks or unrelated suites.
