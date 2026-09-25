# Benchmark log

Measurements taken when a change went in, newest first. They describe the
code of that day and age quickly; the documents next to this one describe
the algorithms and carry no numbers. `opt_report.md` (not checked in) holds
the latest full comparison with llc.

`scripts/bench.py` runs these measurements: `--offsets 8` for the averaged
numbers, `-c NAME=llpc:PATH` to compare two checkouts. It flags runs during
which another hardware thread of the pinned core was busy. Unless an entry
says otherwise:

- **Benchmarks**: the 14 llvm-test-suite programs the backend compiles
  completely (`BenchmarkGame/nsieve-bits`, `recursive`; `Shootout/ackermann`,
  `fib2`, `hello`, `nestedloop`, `sieve`, `strcat`; `Shootout-C++/ackermann`,
  `fibo`, `hello`, `nestedloop`, `random`, `sumcol`), compiled to `.ll` with
  the flags of the test-suite compile database plus `-fomit-frame-pointer`,
  then by `cg_test.py` and by `llc -O2 -relocation-model=pic`. All produce
  llc's output.
- **Counters**: `perf stat -r 5` of user-space cycles, instructions and branch
  misses, pinned with `taskset` to one performance core of an i5-1340P.
- **Code position**: these programs move by up to 25% with where their code
  lands, through branch prediction and fetch. Where an entry says "averaged
  over offsets", each build was measured with 0, 4, …, 28 bytes of
  unexecuted padding in front of the code and the cycles averaged.

## 2026-09-26 `ccbd426`: rotating loop counter updates

`doc/induction.md`. Rewrites loops in fib2, fibo, recursive (`fib`) and
nsieve-bits. Static counts: 1278 instructions to 1275, 50 `jmp` to 46.

Before, fib2's loop entry cost a taken `jmp` on each of its 267M non-leaf
calls. After: taken branches 2.98G → 2.70G; executed instructions 11.6G →
12.4G (the `incq` in the preheader, and the padding of the now aligned loop,
which the preheader falls into; llc pads its loop the same way).

Cycles averaged over offsets:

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
