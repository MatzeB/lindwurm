# Benchmark log

Measurements taken when a change went in, newest first. They describe the
code of that day and age quickly; the documents next to this one describe
the algorithms and carry no numbers. `opt_report.md` (not checked in) holds
the latest full comparison with llc.

`scripts/bench.py` runs these measurements: `--offsets 4 -r 3` for the
averaged numbers, `-c NAME=llpc:PATH` to compare checkouts, and the list in
`scripts/benchmarks.toml`. It flags runs during which another hardware thread
of the pinned core was busy. Unless an entry says otherwise:

- **Benchmarks**: the llvm-test-suite programs the backend compiles
  completely, as `scripts/benchmarks.toml` lists them, compiled to `.ll` with
  `clang -O3 -DNDEBUG -w -fomit-frame-pointer` and the flags the suite adds
  for some, then by `cg_test.py` and by `llc -O2 -relocation-model=pic`. All
  produce the suite's reference output. Until 2026-09-26 these were 14
  (`BenchmarkGame/nsieve-bits`, `recursive`; `Shootout/ackermann`, `fib2`,
  `hello`, `nestedloop`, `sieve`, `strcat`; `Shootout-C++/ackermann`,
  `fibo`, `hello`, `nestedloop`, `random`, `sumcol`); since then the
  toml times larger variants of the short ones and only checks the
  shortest, and it has 29 programs. Later on 2026-09-26 the larger strcats
  and sumcol became `skipped`: they spend 67-94% of their cycles in libc
  and libstdc++, and the set times 20 entries.
- **Counters**: `perf stat` of user-space cycles, instructions and branch
  misses, pinned with `taskset` to one performance core of an i5-1340P
  (CPU 6 before 2026-09-26, CPU 3 since).
- **Code position**: these programs move by up to 25% with where their code
  lands, through branch prediction and fetch. "Averaged over positions"
  means each build was measured with 0, 16, 32 and 48 bytes of unexecuted
  padding in front of its 16-byte aligned functions, the median of three
  runs at each, and the four averaged. Now and then a single run takes
  several times the usual branch misses with the same code; the median keeps
  it out. Entries before 2026-09-26 are single-position measurements and
  may be off by as much as the change they measure.

## 2026-09-26: fib's base case without a frame or a jump

`6140516` (stores of displaced values on the edges into their loop),
`1a70aae` (shrink-wrapping) and `afa5d64` (moves hoisted out of split edge
blocks), against `f409cb0`, averaged over positions, CPU 7, cycles:

| | before | after | llc |
|---|---|---|---|
| Shootout/fib2 | 4.97G | 4.25G (0.86) | 4.08G (0.82) |
| Shootout-C++/fibo | 5.04G | 4.30G (0.85) | 4.24G (0.84) |
| BenchmarkGame/recursive | 1.59G | 1.54G (0.97) | 1.73G (1.09) |
| Shootout/heapsort | 6.24G | 6.37G (1.02) | 5.99G (0.96) |
| Shootout-C++/heapsort | 6.20G | 6.35G (1.02) | 5.96G (0.96) |
| total, 20 timed | 109G | 108G (0.99) | 107G (0.97) |

The other benchmarks are within 2%. fib's base case, more than half of all
calls, was `sub; movq; movq; cmp; jb` to a block holding `movl $1, %eax;
jmp` to `add; ret`; it is now `movl $1, %eax; cmp; jb` to the `ret`.
heapsort's layout changed with one edge block fewer, within its spread
across positions (±4%); the block of the other edge keeps a copy the
hoisted one made redundant (TODO.md).

## 2026-09-26: the three benchmarks where llc is slower

`ec7a144`, CPU 7, `perf stat` per binary of the timing run above. None of
the three is better code of ours; we execute more instructions in all.

- **Shootout-C++/ackermann** (llc 1.44 of our cycles) is front-end bound in
  llc's build, at the same branch misses: 1.79G taken branches against our
  1.07G, five per call against three, at about 0.65 taken branches per
  cycle either way. Nearly every call runs its loop over `m` once (`m ==
  1`). llc rotates the loop, so the back edge falls through and the exit is
  a taken jump, and every call jumps to the loop head and to the exit. Our
  layout keeps the taken back edge and falls through to the exit, which is
  the path this program takes. Both follow the static assumption that loops
  iterate; ours happens to fit.
- **BenchmarkGame/recursive** (1.09): its `ack` is the same code with the
  same two extra taken branches in llc's build, and accounts for most of
  the difference; `tak` and `fibFP` differ by 5-10%.
- **Shootout/methcall** (1.17) is code placement. llc's build mispredicts
  the `jl` in `nth_toggle_activate`, which toggles every third call, 98M
  times at offset 0 and at most 81K times at 16, 32 and 48; ours predicts
  it at every offset. Cycles by offset, llc against ours: 10.9G/8.0G,
  9.3G/7.9G, 8.7G/8.7G, 9.0G/7.9G. Our loop reloads the object pointer
  from the stack twice per iteration, which llc keeps in a callee-saved
  register: 16.8G instructions against 14.0G.

## 2026-09-26: heapsort, fcmp branches and edge cycles

`d815707` (branch and select on the flags of an fcmp) with `a852d36` (a
cycle of edge moves through a free register rather than memory), against
`1b75b76`, averaged over positions, CPU 7, cycles:

| | before | after | llc |
|---|---|---|---|
| Shootout/heapsort | 7.98G | 6.39G (0.80) | 6.07G (0.76) |
| Shootout-C++/heapsort | 7.79G | 6.30G (0.81) | 6.14G (0.79) |

Instructions 5.41G → 4.38G (llc 3.77G). Both compares of the inner loop
had gone through setcc, movzx and test, and the second setcc took rbx,
reloaded once per iteration; the back edge swapped i and j through the
stack. What is left: the swap itself (llc computes 2*j straight into the
register the header wants) and the load llc folds into `ucomisd`.

## 2026-09-26: 15 more benchmarks

`1b75b76`, averaged over positions, CPU 7. The set now holds all 29
SingleSource programs that compile and pass the suite's checks: huffbench,
mandel-text, pi, heapsort, lists, sieve, methcall and Shootout random run
long enough as they are, lists1, the C++ strcat and wc are timed larger,
lowercase and objinst only checked (clang folds their work away). llpc's
cycles, and llc's cycles and instructions relative to them:

| | llpc cycles | llc cycles | llc instructions |
|---|---|---|---|
| BenchmarkGame/nsieve-bits * | 1.37G | 0.84 | 0.82 |
| BenchmarkGame/recursive * | 1.60G | 1.09 | 0.81 |
| CoyoteBench/huffbench | 28.25G | 0.96 | 0.83 |
| Misc-C++/mandel-text | 3.20G | 0.95 | 0.57 |
| Misc/pi | 1.39G | 1.00 | 0.44 |
| Shootout-C++/ackermann | 1.84G | 1.44 | 0.85 |
| Shootout-C++/fibo | 5.03G | 0.85 | 1.09 |
| Shootout-C++/heapsort | 7.61G | 0.78 | 0.70 |
| Shootout-C++/lists | 6.95G | 0.98 | 0.97 |
| Shootout-C++/random | 6.00G | 0.99 | 0.90 |
| Shootout-C++/sieve | 2.87G | 0.99 | 0.86 |
| Shootout/fib2 | 5.00G | 0.82 | 1.09 |
| Shootout/heapsort | 7.60G | 0.78 | 0.70 |
| Shootout/lists | 9.99G | 1.00 | 0.85 |
| Shootout/methcall | 8.09G | 1.17 | 0.83 |
| Shootout/random | 5.20G | 0.93 | 0.75 |
| Shootout/sieve | 6.09G | 0.90 | 0.76 |
| Shootout/ackermann 12 | 1.85G | 0.95 | 0.94 |
| Shootout/strcat 30000000 * | 1.04G | 1.00 | 0.49 |
| Shootout-C++/lists1 3000000 | 1.06G | 0.99 | 0.98 |
| Shootout-C++/strcat 50000000 * | 1.19G | 1.01 | 0.92 |
| Shootout-C++/sumcol, 5000000 lines * | 1.36G | 1.01 | 1.00 |
| Shootout-C++/wc, 20000000 lines | 1.43G | 0.96 | 0.83 |
| total | 116.0G | 0.95 | |

Rows marked * ran while the other thread of the core was busy, up to 9% of
a run. Reruns of those four on CPU 7 and on CPU 3 were flagged the same way
and came within 1% of these numbers, so the disturbance comes with the
programs (bench.py feeding sumcol's input, large allocations) rather than
other work. The largest gap is heapsort, where llc runs 30% fewer
instructions; in pi and mandel-text llc needs about half the instructions
for the same cycles.

## 2026-09-26: counting down to the exit

`test/queens.ll`, N=13, averaged over positions (median of three), cycles:

| | before | counting down | llc |
|---|---|---|---|
| performance core (CPU 3) | 1.88G | 1.90G | 1.95G |
| efficiency core (CPU 15) | 2.35G | 2.21G | 2.12G |

Instructions 4.06G → 3.85G (llc 3.80G). The inner loop keeps one reload of a
callee-saved register per iteration, which the extra counter causes. Among
the llvm-test-suite benchmarks no loop has this shape.

## 2026-09-26: re-measured on a quiet machine

Averaged over positions, CPU 3, the seven long-running benchmarks. Cycles
relative to `413eb3a`, the commit before loop alignment:

| | `fabe213` loop alignment | `ccbd426` + counter rotation | llc |
|---|---|---|---|
| nsieve-bits | 1.01 | 1.00 | 0.90 |
| recursive | 0.99 | 0.99 | 1.11 |
| Shootout-C++/ackermann | 0.99 | 0.99 | 1.48 |
| fibo | 1.00 | 0.88 | 0.76 |
| random | 1.00 | 1.00 | 0.98 |
| fib2 | 0.98 | 0.88 | 0.77 |
| sieve | 1.05 | 1.05 | 0.82 |
| total (30.9G) | 1.01 | 0.97 | 0.89 |

This corrects two entries below. Loop alignment is neutral on average and
costs sieve 5% (branch misses +22%), where the single-position measurement
of `cf69a04` showed 10% less. The counter rotation gains 12% on fib2 and
fibo; the allocator change and the long nops change no cycles by
themselves. An earlier run of this comparison, padding in steps of 4 bytes
(which leaves only three distinct layouts) and with single runs, agreed but
for one run of ackermann.cpp that took 44M branch misses instead of 93K.

The timed set since then (`scripts/benchmarks.toml`) also runs
`Shootout/ackermann` with 12 (2.0G cycles), strcat with 30M appends (1.0G)
and sumcol with 5M generated lines (1.3G), and only checks hello and
nestedloop, which run for a few million cycles; clang folds nestedloop's
loops to a constant.

## 2026-09-26 `ccbd426`: rotating loop counter updates

`doc/induction.md`. Rewrites loops in fib2, fibo, recursive (`fib`) and
nsieve-bits. Static counts: 1278 instructions to 1275, 50 `jmp` to 46.

Before, fib2's loop entry cost a taken `jmp` on each of its 267M non-leaf
calls. After: taken branches 2.98G → 2.70G; executed instructions 11.6G →
12.4G (the `incq` in the preheader, and the padding of the now aligned loop,
which the preheader falls into; llc pads its loop the same way).

Cycles averaged over offsets (steps of 4 bytes, single runs; see the
re-measurement above):

| | before | after | llc |
|---|---|---|---|
| fib2 | 5.04G | 4.80G | 4.04G |
| recursive | 1.64G | 1.53G | 1.80G |

At the unpadded build's own offset fib2 measured 4.36G before and 4.55G
after, which is why single runs no longer count for these programs.

## 2026-09-26 `54f9299`: back-edge values shape loop header arguments

Alone, it only reorders a few edge copies; same instruction and stack-access
counts. It is what keeps the rotated counters of `ccbd426` in one register.

## 2026-09-26 `fabe213`: long nops for block alignment

Executed instructions drop (sieve 25.44G → 25.07G); total cycles level at
29.25G → 29.26G. fib2 4.86G → 4.36G, sieve 9.01G → 9.52G with more branch
misses: the position effect.

## 2026-09-25 `cf69a04`: loop alignment

Superseded: averaged over positions, alignment is neutral and costs sieve 5%
(2026-09-26 re-measurement). The single-position numbers of the day:

`doc/block_layout.md`, "Loop alignment". Total cycles 32.6G → 29.3G (llc
27.4G). sieve 9.98G → 9.01G (branch misses 128M → 89M), recursive 1.80G →
1.50G, fibo 5.57G → 4.45G, fib2 5.63G → 4.86G with more branch misses (32M →
46M). Before, sieve's time had moved by 20% with three bytes in front of its
loops, and fib2 by as much when shifted by one to thirty bytes.

(These runs used `.p2align 4, 0x90`, executing single-byte nops where a
fall-through enters an aligned block; `fabe213` fixed that.)

## 2026-09-25 `edcdfbe`, `5e154ef`: edge splitting before placement, normal scheduler

`doc/placement.md`, `doc/scheduling.md`. `test/queens.ll`, 13 queens:

| | innermost loop instructions | loads | efficiency core | performance core |
|---|---|---|---|---|
| before | 16 | 3 | 893 ms | 552 ms |
| edge splitting before placement | 14 | 2 | 870 ms | 503 ms |
| normal scheduler | 12 | 1 | 849 ms | 491 ms |
| llc -O2 | 12 | 1 | 795 ms | 542 ms |

A prototype of the scheduler without the edge splitting ran in 811 ms on the
efficiency core, with the same code but an `lea` in front of the loop's exit
branch instead of an `inc` behind it, and more instructions: the difference
was in branch misses, so layout rather than code.

On the 14 benchmarks: instructions 1311 → 1323 (edge splitting) → 1291
(scheduler); stack accesses 295 → 293 → 267.

## 2026-09-21 `e31f914`: register allocation lookahead and spill placement

`doc/regalloc.md`. Frequency-weighted instruction costs (the allocator's
cost model, not execution times), against `828d35f` on the same inputs and
pre-allocation pipeline:

| Input | Before | After |
| --- | ---: | ---: |
| spill | 850 | 690 |
| spill_branch | 1145 | 679 |
| q2 | 745.949 | 745.199 |
| euclid | 74 | 64 |
| lea | 17 | 16.5 |
| ack | 83.25 | 83.25 |
| fib | 94.5 | 88.5 |

The two spill programs return 210 and N-queens prints 92 solutions. Lookahead
alone gave 850 and 1179 on the spill cases; slot sharing produces the large
gains. Allocation time rose from roughly 1–4 ms to 1–15 ms per input
(occasionally around 17 ms). Peak Python allocations around the allocator
(`tracemalloc`) rose from 163 to 385 KiB for `spill_branch` and from 178 to
393 KiB for `q2`; timings exclude tracing.

## 2026-09-21 `4d56337`: placement and block layout, as documented

Placement with removal of unused rematerializable definitions: 1418 → 1380
instructions over the 14 benchmarks. libfirm's block layout: `jmp` 61 → 41,
jump-only blocks 14 → 0.
