# Benchmark log

Measurements and comparisons made when a change went in, with the alternatives that were
measured and left out. They describe the code of that day; the revisions named are the ones
measured. Open work is in [TODO.md](../TODO.md), the method of the comparison with llc in
[pass_costs.md](pass_costs.md).

## Wrong magic numbers for dividends known below the divisor

Until Python 7dc6450fb and 9e344d825, an unsigned division or remainder by a
constant could get a wrong magic number where selection knows that the dividend
stays below the divisor, or fail an assertion where it knows the dividend is 0.
Python has had this since 6c25c8663. 300 generated programs of narrow integers
(half of them for haswell tuned for znver4, the rest for znver4 and x86-64)
give the results of llc 23.1.5 with the fix; before it, 35 computed wrong
results and 36 failed the assertion. None of the 14,476 corpus files changes
with the fix, for haswell tuned for znver4, by default, static or for znver4.

## Tested bits that AND, OR or XOR read

Compared the port of Python 7730cf3e2 with 27ac2b4b2. A tested bit whose only
reader is an i1 `and`, `or` or `xor` is one `shrx` with BMI2 instead of `bt`
and `setb`, and an `and` with one operand of 0 or 1 counts as 0 or 1.

| mode | files | functions | instructions | shorter | longer |
|---|---:|---:|---:|---:|---:|
| haswell, tuned for znver4 | 497 | 1,334 | -2,603 | 1,298 | 20 |
| default | 497 | 1,334 | -2,622 | 1,296 | 20 |
| static | 497 | 1,334 | -2,652 | 1,300 | 16 |
| znver4 | 497 | 1,334 | -2,603 | 1,298 | 20 |

At the first settings that is -0.15% of the 1,765,013 instructions of the
changed functions. Counting each function with equal sizes once, 396 are
shorter by 875 instructions and 8 longer by 22. 589 of the instructions saved
in distinct functions are in loops.

The allocation checker accepted all changed files, and the 593 distinct
function changes are equal to Python's. 36 generated programs give the results
of llc 23.1.5. Eight dist compilations took -0.014% user instructions. No
cycles were measured.

## Tested bits, repeated integers and embedded broadcasts

Compared the ports of Python fab296943 and 90197b677 (bit n of x by
`trunc (x >> n)` with `bt`, and its sign extension with `sbb`), 22c9740a5 with
fcfecd8f6 (an integer read into every lane straight from memory) and 0d08a36fd
(embedded broadcasts, AVX-512 only) together with f7932afb5. At
`-march=haswell -mtune=znver4`, 606 functions in 400 of 14,476 files change,
from 731,106 to 730,103 instructions (-1,003, -0.14%): 322 are shorter and 53
longer. Counting each function with equal sizes once, 101 are shorter by 394
instructions and 16 longer by 54.

| mode | files | functions | instructions | shorter | longer |
|---|---:|---:|---:|---:|---:|
| haswell, tuned for znver4 | 400 | 606 | -1,003 | 322 | 53 |
| default | 750 | 1,267 | -471 | 270 | 57 |
| static | 750 | 1,267 | -453 | 268 | 53 |
| znver4 | 765 | 1,335 | -448 | 275 | 60 |

The longer functions inspected combine a tested bit with others by `and` or
`or`: a shift and the `and` are one instruction less there than `bt`, `setb`
and the `and`.

The allocation checker accepted all changed files, and the 808 distinct
function changes are equal to Python's. Eight dist compilations took +0.018%
user instructions. No cycles were measured.

The first version of this set, with 22c9740a5 alone, refused valid code in
Python and Rust: a vector shift by a splat of a loaded integer reads the scalar
behind the splat, which the broadcast had put in a vector register (20 files at
the work settings). Generated programs had missed it because they never shifted
by a splat. 60 programs that read such splats in many more ways, and 48 with
splats in packed arithmetic and tested bits, now equal Python and give the
results of llc 23.1.5, except for the sign or payload of some NaNs, as before
the change.

## Copied returns for tail calls and short shared tails

Compared the ports of Python caa0eabff (returns copied for tail calls past
joins, lifetime ends and unread results) and b49e54f49 (blocks outside loops
share equal tails from two instructions) together with 0b9e105fd. At
`-march=haswell -mtune=znver4`, 36,767 functions in 6,387 of 14,476 files
change, from 13,281,624 to 13,154,498 instructions (-127,126, -0.96%): 33,978
are shorter and 886 longer. Counting each function with equal sizes once,
9,337 are shorter by 38,694 instructions and 250 longer by 1,405.

| mode | files | functions | instructions | shorter | longer |
|---|---:|---:|---:|---:|---:|
| haswell, tuned for znver4 | 6,387 | 36,767 | -127,126 | 33,978 | 886 |
| default | 6,389 | 36,826 | -126,965 | 34,026 | 882 |
| static | 6,330 | 36,769 | -125,993 | 33,973 | 878 |
| znver4 | 6,386 | 36,771 | -126,881 | 33,972 | 882 |

The largest relative growth is in `check` of one program, from 234 to 287
instructions. Its one call of `printf` is now a tail call, and the early return
duplication copies a block that ends in one into its 18 predecessors. llc 23.1.5
keeps one call there and is shorter. This stays as it is: each copy saves an
executed jump, a cap on the number of copies measured worse in Python
(`python/doc/tail_duplication.md`), and such functions are rare.

The allocation checker accepted all changed files. The functions change in
13,703 distinct ways (name and sizes before and after); each was compared with
Python once and is equal. No cycles were measured for the Rust port; those of
the short tails in Python are in its benchmark log.

Generated programs gave the results of llc: 80 with tail calls behind nested
joins, lifetime ends and unread results for the first change alone (181,494 to
182,130 instructions, +0.35%), and 160 with many equal tails for the second
(643,980 to 633,412, -1.6%, none longer).

Eight dist compilations took +0.114% user instructions (between 0.000% and
+0.196%). Three of the nine earlier inputs (ceval, reader and sqlite3) are
replaced by other files of the same programs and the fourth, ecaaa, is left
out, so the totals do not continue the earlier ones.

## Join arguments kept in memory

Compared the port of Python ba0f991ed (59f2cbb33) with de09f683c. At
`-march=haswell -mtune=znver4`, 2,431 functions in 1,012 of 14,476 files
change (471 distinct), from 3,156,676 to 3,148,856 instructions (-7,820,
-0.25%): 1,404 are shorter and 167 longer.

| mode | files | functions | instructions | shorter | longer |
|---|---:|---:|---:|---:|---:|
| haswell, tuned for znver4 | 1,012 | 2,431 | -7,820 | 1,404 | 167 |
| default | 1,003 | 2,415 | -7,623 | 1,404 | 163 |
| static | 961 | 2,366 | -7,425 | 1,358 | 155 |
| znver4 | 1,001 | 2,411 | -7,641 | 1,401 | 166 |

In one copy of each of 568 functions, compiled in the default mode, the code
inside loops shrinks by 1,955 instructions. The allocation checker accepted
all changed files, and the 7,095 comparisons of changed functions with Python
are equal. No cycles were measured for the Rust port; those of the same change
in Python are in its benchmark log.

All 80 generated programs with joins, loops, switches and calls gave the
results of llc 23.1.5, in 542,733 instructions against 543,196 before. The
nine dist compilations used 272,619,699,974 user instructions against
272,563,145,934 before (+0.021%).

## Register cycles at returns

Compared the port of Python 484e894df (71d13de0a) with 6d8d142bd. In each of
the Haswell, default, static and znver4 modes 6 of 14,476 files change, all
copies of `png_do_read_transformations`, by +2 instructions each: a cycle of
two general registers in front of a loop is now three copies through a free
register instead of `xchgq`. The target there is an ordinary block argument;
the scratch register comes from the class of the source, which is wider than
that of the target. The 18 comparisons with Python are equal. No return in
these files changes.

Of 8,000 generated functions that return permuted arguments, all gave the
results of llc 23.1.5, in 78,401 instructions against 78,918 before. The
nine dist compilations used 272,578,784,482 user instructions against
272,567,261,919 before (+0.004%).

## Extensions of truncations that lost nothing

Compared the port of Python 168420845 (`ext.trunc.known`) with cbf065e24.
At `-march=haswell -mtune=znver4`, 318 functions in 165 of 14,476 files
change (59 distinct names), from 334,609 to 335,261 instructions: 212 are
longer and 56 shorter. Default: 322 functions, +685; static: +676; znver4:
+738. In one copy of each function, the innermost loops grow by 66 of 148
instructions, 46 of them in `init_emit_once`, and 59 of 64 functions keep
their size there. In the two functions read, `HUF_cardinality` and
`gray_rgb_convert`, the setup of vectorized loops grows: `(n >> 6) << 8`
is no longer computed from the mask `n & -64`, which the loop's exit test
computes separately. No cycles were measured. The 835 comparisons of
changed functions with Python are equal.

Of 8,000 generated functions with extensions of truncations, all gave the
results of llc 23.1.5, in 84,617 instructions against 107,373 before. The
nine dist compilations used 272,601,659,503 user instructions against
272,571,435,389 before (+0.011%).

Python 536ac36a7 took the rule out of the shared simplification again. With
that pin the release compiler is byte-identical to cbf065e24, and none of the
14,476 files differs from it in the Haswell, default, static and znver4 modes.

## Volatile vector pieces

Compared the port of Python e20440c31 with fa85191ed. None of the 14,476
files changes in the Haswell, default, static and znver4 modes; none had been
refused for a volatile vector. Of 10,000 generated functions with vectors at
the edge of an accessible page (haswell with znver4 tuning, znver4,
sandybridge, x86-64), the old compiler refused 2,470 and the new one none.
The 100 programs printed the results of llc 23.1.5, and the 33 compared with
Python are equal. That comparison also showed that Rust folded a lane
extract into atomic stores, which Python does not. The nine dist
compilations used 272,566,442,671 user instructions against 272,573,044,505
before (−0.002%).

## Repeated copies

Compared the port of Python 9ea12b2cb with c8010141c. Late combining drops a
copy whose register still holds the copied value.

| Mode | Files changed | Functions | Shorter | Longer | Instructions saved |
| --- | ---: | ---: | ---: | ---: | ---: |
| Haswell, tuned for znver4 | 1,135 | 2,807 | 2,779 | 17 | 4,958 |
| default | 1,143 | 2,818 | 2,789 | 18 | 4,965 |
| static | 1,159 | 2,836 | 2,811 | 10 | 5,029 |
| znver4 | 1,140 | 2,813 | 2,784 | 18 | 4,962 |

The Haswell files hold 583 distinct functions. All 8,033 comparisons with
Python in the Haswell, default and znver4 modes are equal, and the
allocation checker accepted every changed file. 300 generated programs with
i128 and funnel shifts by variable counts across branches all changed and
printed the results of llc 23.1.5. The nine dist compilations used
272,601,063,553 user instructions against 272,311,782,684 before (+0.11%):
every copy now looks back for an earlier one.

## Cycle recipes in front of an edge's loads

Compared the port of Python 02999f628 (0c8f1da6e) with ec7abd5c5. Only the
order of the instructions on an edge changes, so that more edges share
their tails. No function gets longer.

| Mode | Files changed | Functions | Shorter | Instructions saved |
| --- | ---: | ---: | ---: | ---: |
| Haswell, tuned for znver4 | 319 | 416 | 20 | 126 |
| default | 308 | 406 | 20 | 126 |
| static | 303 | 406 | 25 | 141 |
| znver4 | 309 | 406 | 20 | 126 |

The largest is `override_options`, 920 to 896 instructions. All 1,219
comparisons of the changed functions with Python in the Haswell, default
and znver4 modes are equal, and the allocation checker accepted every
changed file. The nine dist compilations used 272,263,783,257 user
instructions against 272,263,453,496 before (+0.0001%).

## Byte tilings of masked loads

Compared the port of Python bbbdf8034 with bf520a7d1. The widened masked
loads of 420074ca1 had kept `xxh64` from reading its stripes with plain loads
on AVX-512 targets: it takes 191 instructions again after 305 (llc 23.1.5:
265 for znver4). It is the only function that changes, in 17 of 14,476 files
of the default, static and znver4 modes; Haswell tuned for znver4 does not
change. The 34 files of the default and znver4 modes matched Python. All 200
generated programs of 40 functions each, with holes, swapped bytes, wrong
shifts and stores between the loads, printed the results of llc; 60 of them
were compared with Python and are equal. The nine dist compilations used
272,248,004,189 user instructions against 272,243,336,426 before (+0.002%).

## Sibling FP selects

Compared the port of Python 20a15e33b with 70d2674ab. A diamond takes the
block's other FP selects on its condition along as merge arguments. In each
of the four modes (Haswell tuned for znver4, default, static, znver4) 12 of
14,476 files change, one function each and three distinct: `dgefa`,
`_Py_dg_dtoa` and a constructor of `moments`. Each mode saves 55 instructions;
eight files get shorter and none longer. The changed functions of the
Haswell, default and znver4 modes matched Python, and the allocation checker
accepted them. All 1,200 programs of the generator for profiled selects
changed and printed the results of llc 23.1.5; 100 of them were compared with
Python and are equal. The nine dist compilations kept their output, at
272,255,644,831 user instructions against 272,257,492,073 before.

## Loads selected twice

Compared the port of Python 49085d7b0 with 294657234. An instruction could
fold a load that another reader of the same comparison selected again.
Only the second one stayed in the state order, so the folded one could
pass a later store to the same address. Of 1,200 generated programs with
aliasing stores (40 functions each), 11 printed other results than those of
llc 23.1.5 before, and none after.

In 14,476 corpus files, 542 selected an ordered load twice in the Haswell
mode with znver4 tuning, 1,499 times in all.

| Mode | Files changed | Functions | Instructions added |
| --- | ---: | ---: | ---: |
| Haswell, tuned for znver4 | 74 | 117 | 95 |
| default | 69 | 105 | 65 |
| static | 69 | 105 | 71 |

Four distinct functions had read a second time after a store or call:
`global_alloc`, `record_value_for_reg`, `record_dead_and_set_regs_1` and
`isDate`. Reading the code showed other memory in between, so no corpus
file is known to have been wrong. Every changed function in the Haswell
and default modes matched Python. The debug build agreed with the release
build on the 522 files that select a load twice in the default mode. The
nine dist compilations used 272,299,934,039 user instructions against
272,263,002,664 before (+0.01%).

## Odd masked loads and stores

Compared the port of Python 420074ca1 with 96b74a171 on 14,476 files.
Haswell with znver4 tuning does not change. The files whose own target
has AVX-512 change with their attributes kept, as do files retargeted to
znver4:

| Mode | Files changed | Functions | Instructions saved |
| --- | ---: | ---: | ---: |
| default | 151 | 210 | 523 |
| static | 151 | 210 | 499 |
| znver4 | 173 | 236 | 638 |

Every changed function in the default and znver4 modes matched Python,
and the allocation checker accepted every changed file. `xxh64` grows
from 191 to 305 instructions: its tail takes masked loads instead of
scalar ones (llc 23.1.5: 265). The generated comparison had 7,200
functions with odd widths and constant, sparse, compared, passed and
integer masks on five targets, all equal to Python. The nine dist
compilations used 272,262,692,961 user instructions against
272,293,481,280 before (−0.01%).

## Recipes on edge move cycles

Compared the port of Python 83ec867cc with ea2c58273 on 14,476 files:

| Mode | Files changed | Functions | Instructions before | after |
| --- | ---: | ---: | ---: | ---: |
| haswell, znver4 tuning | 943 | 1,598 | 1,725,943 | 1,724,217 |
| default | 920 | 1,575 | 1,501,012 | 1,499,300 |
| static | 896 | 1,556 | 1,603,624 | 1,602,648 |

In the first mode 948 functions are shorter and 182 longer. One option
parser grows from 896 to 920 instructions: its constants now follow the
moves, and equal tails that began with the moves no longer merge. The
allocation checker accepted every changed file. The nine dist
compilations used 272,255,027,556 user instructions against
272,243,402,549 before (+0.004%).

## Call room with partly kept registers

Compared the port of Python 3f196a556, bc054f7c8, badbb3154 and
2d047df16 with 4717e13b4. The work, default and static sweeps matched on
all 14,476 files each, including diagnostics and exit status. The nine
dist compilations used 272,237,133,374 user instructions against
272,379,845,474 before (−0.05%).

`call_room_recipes` is off on x86. With the switch on in both compilers
as a trial, 63 of 646 corpus files changed. Retargeted to Haswell tuned for znver4,
all 63 matched Python with the allocation checker enabled.

## Upper halves of 32-bit results on x86

Compared 1c541bd3a with 613f979fa. The work, default and static sweeps
matched on all 14,476 files each, including diagnostics and exit status.
The nine dist compilations used 272,403,560,072 user instructions against
272,409,861,079 before (−0.0023%).

At both Haswell tuned for znver4 and baseline x86-64, 17 producers, eight
64-bit readers and four input cases gave 544 results per target. The
caller passed dirty upper bits. Before the fixes 69 of 512 results per
target differed from llc 23.1.5 (32 full-register asm writes, 16 tied
outputs and 21 compare exchanges). The other 32 cases per target were in
an asm goto module that failed during allocation. With both fixes all
544 matched on each target. Assembly with the allocation checker enabled
matched Python 1d0f7d1f5 for the two generated modules and four C inputs
at both targets. Both new x86 MIR tests at that Python revision passed.

An empty tied asm can leave the input untouched. A successful cmpxchg can
leave EAX untouched too. An asm goto result only exists on outgoing edges,
so its readers must stay after the terminator. For baseline cttz and ctlz
with a defined result on zero, selection ties the scan to a clean fallback
(32 for BSF, 63 before XOR with 31 for BSR). The execution test exercises
both with zero and a dirty upper half.

## Object offset bounds on x86

At 3a833f75c, enabling the AArch64 inbounds GEP proof on Haswell tuned for
znver4 changed 3 of 22,049 functions (1,500 files, seed 8801). All three
folded updates of the field at offset 424 across global stores, saving six
instructions in total. Stack accesses, copies and executable section sizes
were unchanged. Both files matched Python with the proof enabled and passed
`--check-regalloc`. We stopped at the sample and left collection off on x86.

The trial set `keep_object_offsets` in `lower_geps` during x86 strength
reduction and called `record_object_offsets` before returning early for
functions without loop preparation or with narrow index arithmetic.

## Dead spill stores before reload folding

From d3c9233cb to 809ad8112, all 14,476 files ran in each mode.
Every changed file passed `--check-regalloc` with identical assembly.
All 1,638 changed function instances matched Python with the same
function filters. The 12 work-mode refusals stayed unchanged.

| Mode | Files changed | Functions | Stores removed in MIR¹ | Instructions | Register copies | Stack reads | Stack writes | Function bytes |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Haswell tuned for znver4 | 449 | 557 | 1,040 | −1,039 | +50 | 0 | −882 | −4,900 |
| Default | 442 | 542 | 1,009 | −1,021 | +47 | 0 | −858 | −4,765 |
| Static | 443 | 539 | 1,023 | −1,051 | +33 | 0 | −876 | −5,213 |

¹ Removal counts cover changed files. The remaining columns give final
assembly deltas, including later folding and layout. Reads and writes
count explicit stack references via RSP and the frame pointer. Function
sizes come from assembled symbol ranges.

On all changed files the shared walk in 809ad8112 produced the output
of 356305aac, cutting the nine-file dist instruction increase from
0.263% to 0.072% relative to the same baseline. It reuses transfer
classification, borrows symbolic addresses, ignores erased stores and
omits slots whose stores all have a following read in the same block
before any overwrite. The largest individual increase was 0.096%.

A deleted store can leave a short edge block whose copies are moved
before a branch. In `recog_16`, deleting two stores adds four copies.
In plain `df_analyse_1`, seven stores disappear but the measured input
never reaches them. Copies that formerly ran only on those edges now
execute 15,320 additional times. These are dynamic counts for
train.integrate with `-fssa-ccp`, which calls the function 13 times.

| Build | Instructions | Copies | Stack reads | Stack writes |
|---|---:|---:|---:|---:|
| Before 827fcc289 | 238,085,764 | 2,548,608 | 430,514 | 109,213 |
| 326332869 | 237,916,580 | 2,291,775 | 485,708 | 210,518 |
| 809ad8112 | 237,931,900 | 2,307,095 | 485,708 | 210,518 |

The profiled version (e5bfec43) executes 104,176 writes in all three
builds. On train.integrate without the extra flag, `sched_analyze_insn`
(8c64ac89) executes 57,663, 57,663 and 31,068 stack writes respectively.

Generated C++ with calls, exceptions, returns-twice, asm goto and
noreturn paths matched llc 23 before and after on 240,000 runs.
The pass removed 707 stores. Counters at 307 individually identified
old sites confirmed that each executed. Inspecting six callee-saved
registers in 6,199 frames found no unwind errors. Omitting reads
by keeping traps made the allocation checker reject the trap test.
The debug example with a removed store matched Python. Neither
compiler emitted a location for a local spill slot.

## Optional AArch64 tables and shared float helpers

From 341f55c31 to 6d3b570e6, the default build kept assembly,
diagnostics and exit status identical across all 14,476 files in each
of the three modes. Nine-file dist user instructions went from
272,207,328,458 to 272,196,985,255 (−0.0038%). Changes ranged from
−0.0145% on the reader to +0.0079% on 29fc463b. The dist executable
went from 26,113,688 to 26,113,616 bytes.

The offline control included the same two Python pins and float
changes on 341f55c31. Each clean release build of cg_test used
three jobs without network access or Nix on PATH. With just the
x86 dump and python/aarch64 removed, the control and the default
build took 273 and 284 seconds. Their .text sections were identical.
The executable grew from 33,573,344 to 33,575,472 bytes with no
growth in allocated sections. With both dumps and the aarch64
feature, the build took 289 seconds. Other checks ran concurrently,
so these times give only the scale of the builds. All three produced
the same assembly on the nine inputs and refused AArch64 input.

The compiled tables matched 260 registers, 163 units, 12 classes,
356 features, 84 CPUs and 916 instructions. The checker detected
changes to a W0 unit, the early clobber of LDRBBpre and the aes
feature implication. Changing either target's instruction list
regenerated only that target's tables.

## Shared fused multiply-add formation

Moving `R_FORM_FMA` into the contraction module (87946e206 to
d6a56f64d) kept assembly, diagnostics and exit status identical
for all 14,476 inputs in each of the three modes. The nine-file
dist count went from 272,157,411,920 to 272,172,908,600 user
instructions (+0.0057%). The largest increase was 0.012% on 29fc463b.

## Shared constant pool and target hooks

From 326332869 to 78b0e2757 the shared pool took over floating and
vector entries, including 64-bit vectors. x86 still materializes
positive floating zero directly, folds vector loads and uses the
shared sign-bit path for masks. Python 5cc6e095a includes the bank
shortcut already in ff9fcf7b2.

All 14,476 comparisons in each of the three modes kept identical
assembly, diagnostics and exit status. On the nine inputs the dist
build used 272,193,701,733 user instructions against 272,192,361,900
(+0.00049%). Individual changes ranged from −0.0111% on 29fc463b to
+0.0068% on sqlite3.

## Register preferences on loop back edges

3fa998e79 takes eeb147b56 ahead of the pin. A pending back edge
no longer biases a block argument toward a register when the two
values overlap. Rust asks for lookahead only on the first pending
carried edge that needs the test.

Against 527970067 each mode changed 669 functions in 393 files.
These are static changes in the functions and in their hot loop
blocks, counting a block once if its own frequency and the loop
header frequency both reach one visit per function entry. Copies
are register moves. Explicit stack accesses include RSP and frame
pointer references, counting read-modify-write both ways and excluding
address calculations, prefetch and padding. Bytes use assembled ranges.

| Target | Scope | Instructions | Copies | Reads | Writes | Bytes |
|---|---|---:|---:|---:|---:|---:|
| Haswell tuned for znver4 | Functions | -3,305 | -1,735 | -418 | -300 | -12,223 |
| Haswell tuned for znver4 | Hot loops | -753 | -742 | -73 | -28 | -2,977 |
| default | Functions | -3,305 | -1,735 | -418 | -300 | -11,914 |
| default | Hot loops | -753 | -742 | -73 | -28 | -2,767 |
| static | Functions | -3,361 | -1,757 | -421 | -303 | -11,254 |
| static | Hot loops | -747 | -748 | -73 | -28 | -1,630 |

Executable sections including inter-function padding shrank by
12,100, 12,212 and 10,820 bytes respectively. In the ten largest
work-mode increases in loop stack accesses or copies, four variants
of `_PyArena_Free` save and restore r12 on cold paths and spill rdi
(five more reads, two more writes, seven fewer copies). Four variants
of `schedule_insns` need a copy on a split edge. Two variants of
`peephole2_optimize` need one extra copy across loops around
`add_insn_after`. With static relocation, four `schedule_block` variants
trade two copies for a store and reload. Neither `df_analyse_1` nor
`sched_analyze_insn` changed in any mode.

All 1,179 changed file and mode pairs passed `--check-regalloc`
with identical assembly. The Python reference included the same
ahead-of-pin changes. All 239 distinct before/after function pairs
in work mode and 150 sampled pairs in each other mode matched it.
Whole files matched on 200 small work inputs and 50 each in default
and static modes. A separate saved-register audit passed on 24
functions. The nine-file dist count went from 272,172,828,425 to
272,166,027,835 user instructions (−0.0025%). The largest increase
was 0.0058% on sqlite3.

## Simplifier and hot-entry alignment

Between ab55374fe and b41c62567, the only differences across the
14,476-file sweeps were preferred alignments. For every file below,
`--rewrite-statistics` and MIR immediately before `x86_align_hot_entry`
were identical. Only `prefalign` changed in that pass. Omitting the
non-emitting `g.arbitrary_state` from the size estimate moved the entry
across the eight- or sixteen-instruction threshold. All 24 changed
outputs matched Python as whole files. No instruction changed, so
there was no corpus IR transformation to check with Alive2.

| Function | Corpus file prefixes | Modes | Alignment in bytes |
|---|---|---|---:|
| `synth_mult` | 7faf2612, 997d18c3, aaee492f, d4c7f639 | Haswell tuned for Zen 4, default, static | 64 → 32 |
| `get_attr_memory` | 1d42d61f, 69709780, 92fd1e81, d4f7eed6 | static | 64 → 32 |
| `gen_rtx_CONST_INT` | 48cf219c, 938b6681, c3329949, c38e1324 | static | 64 → 32 |
| `PyLong_FromDouble` | a409e129, da9c8842, ecc276ab, ff248c41 | static | 16 → 64 |

The dist build used 272,147,484,748 → 272,158,116,282 user instructions
on nine files (+0.004%). The largest increase was 0.028% on SQLite.

On the 247 CombineSpec simplify files, the Python harness went from
2,069 to 2,099 passes and 427 to 397 failures, with 59 missing, nine
known and one skipped in both. Rust printed the same simplified MIR
as Python for every file. The 30 new passes were seven equality
substitutions, seven reads through insert chains, 15 insert/extract
round trips and a pointer select. Each result matched the expected
body before the harness canonicalized it. None returned poison or
undef. Alive2 a68009c proved all 30 source-to-expected refinements
and rejected all 30 replacements by poison. This includes the five
round trips that start with a partially defined aggregate.

## Making room for values live across loop calls

35a224666 took Python 827fcc289 ahead of the pin. ff9fcf7b2 skips
demand in a register bank when no register survives the calls in the
loop. A scratch build computed both lists of evictions at each entry
in the Haswell sweep. All 17,811 victims agreed in order across 93,216
entries with demand. The shortcut removed 93,216 bank visits. No
candidate cost was negative zero. There was no need for a second
shortcut based on pressure.

Compared with 464b0386b, the table counts instructions, register
copies, explicit stack reads and writes, and assembled bytes in
changed functions. The hot rows count just their loop blocks with
both block and header frequency at least one visit per function
entry. Each block counts once. These are static estimates, including
RSP references and RBP references in functions that set a frame
pointer, excluding address calculations, prefetch and padding NOPs.
A read-modify-write counts both ways. Bytes include instruction
relaxation and padding within the measured ranges.

| Mode | Scope | Functions | Instructions Δ | Copies Δ | Reads Δ | Writes Δ | Bytes Δ |
|---|---|---:|---:|---:|---:|---:|---:|
| Haswell / Zen 4 | Functions | 8003 | -7,629 | +4,234 | -9,600 | -1,624 | -60,680 |
| Haswell / Zen 4 | Hot loops | 7558 | -4,161 | +1,286 | -2,629 | -2,100 | -25,627 |
| default | Functions | 8014 | -7,576 | +4,231 | -9,553 | -1,582 | -60,165 |
| default | Hot loops | 7569 | -4,151 | +1,302 | -2,619 | -2,103 | -26,802 |
| static | Functions | 8279 | -7,531 | +4,317 | -9,888 | -1,614 | -60,296 |
| static | Hot loops | 7834 | -4,164 | +1,254 | -2,693 | -2,156 | -28,870 |

All 14,476 inputs in each mode matched the direct port after the bank
shortcut, including errors. Python with the four earlier fixes and
827fcc289 matched all 3,117 distinct pairs of old and new function bodies
on Haswell tuned for Zen 4 (1,418 grouped runs), and 150 random pairs
each in default and static modes. The filtered and full Rust bodies
agreed on 50 files. Whole-file comparisons also matched on 200 changed
Haswell inputs under 300 kB and 50 changed files in each other mode.
An independent check of disassembled code and unwind information passed
on 24 changed functions.

The extra copies often replace memory traffic. For example,
`atari_atari_attack_callback` (e36400e4) gained 29 loop copies but
lost 17 reads and 13 writes. Other functions lost on both measures.
In `estimate_probability` (ce35f735) most extra moves came in one
loop, while an inner loop gained three loads and a store. Several
repeated paths in `df_analyse_1` (e5bfec43) switched from moves to
spills. Its hot blocks lost 22 copies but gained 19 stores.

The computed-goto dispatch test with seven calls stayed identical.
On the large CPython frame evaluator (bb2fdd6d) the two extra copies
came from three cold loops without indirect branches. The dispatch
loop itself stayed unchanged.

The nine-file dist run took 272,072,982,045 user instructions before,
272,448,771,957 with the direct port (+0.138%) and 272,120,137,997
after the bank shortcut (+0.017%). The extra work was mostly the
demand walk. The largest remaining increase was 0.103% on 29fc463b.
On generated inputs with 400 live values and 100 nested loops, doubling
the calls doubled the added instructions. Doubling the number of live
values as well increases the work per block. Peak RSS is in KiB.

| Calls | Values | Depth | Before (M instructions) | After (M) | RSS before | RSS after |
|---:|---:|---:|---:|---:|---:|---:|
| 2,000 | 400 | 5 | 826 | 852 | 61,860 | 64,148 |
| 4,000 | 800 | 5 | 2,053 | 2,146 | 134,636 | 136,616 |
| 2,000 | 400 | 100 | 1,183 | 1,620 | 76,504 | 82,544 |
| 4,000 | 400 | 100 | 1,868 | 2,743 | 112,680 | 118,728 |

## Inline assembly, reader checks and integer reversals

At 5d840069c the seven changes through Python 5cd97d090 left output
and exit status unchanged from c56751852 across 14,476 inputs in each
of three modes (Haswell tuned for Zen 4, default and static relocation).
The nine-file dist comparison used 272,050,844,996 user instructions
before and 272,053,460,620 after (+0.001%). The largest increase was
0.050% on ceval. This includes the extra walk of function attributes
for `allocsize`. There was no measurable case for indexing those groups.

The XMM16–31 and YMM16–31 tests used each register as an input, output
and tied operand with AVX-512F, with and without AVX-512VL. Assembler
checks covered the unmodified spelling and the `x`, `t` and `g` modifiers.
All 192 functions matched Python and ran with both compilers. The x87
classification test and the integer and vector high-register programs
also matched and ran.

Both readers agreed with LLVM 23 on 15 alias, intrinsic and attribute
examples (11 accepted, four rejected). An alias of a weak alias was
refused, but the offset through a GEP stayed relative to the weak
symbol (`b = a+4`). A 48-bit byte swap passed the readers but failed
selection on both sides before the next change.

Rust e924aa348 takes 87521cd93 ahead of the pin. All three
sweeps again matched the previous binary, including diagnostics and exit
status.
The six-byte memcpy pattern and the i48, i80 and i96 inputs matched
Python with Haswell tuned for Zen 4 and with the default target. For each
target, 544 generated functions matched
Python byte for byte and passed 139,808 comparisons with a plain C loop.
They cover bit reversal at every width from 1 through 128 and byte swaps
at every multiple of 16 through 128, including constants, shifted results,
truncation and zero extension. A second generator compared 368 results
per target with llc 23. Six differed on loads of i1 and i3 from random
i64 stores with a comparison of the entire storage. Storing through the
input type and comparing through the result type gave 368 matches per
target with the same compiled functions.

## Marked tail calls from functions with stack objects

Rust b2c77bae5 takes ef3551209 ahead of the pin. A call marked `tail`
can jump even if its caller has a frame. The pass still declines if an
argument visibly derives from an alloca or the search exceeds 64 values.
Rust 05776642e takes fd03ca7e8, looking past `llvm.lifetime.end` between
the call and return. The test at 2b85078ee keeps the call on a path with
an abnormal edge from a `returns_twice` call.

Each sweep compares 14,476 files with the preceding compiler, starting
at 30a070831. Instructions are assembly instructions and text bytes are
executable sections assembled by LLVM 23. Positive deltas mean growth.

| Target | Change | Files | Functions | New jumps | Instructions | Text bytes |
|---|---|---:|---:|---:|---:|---:|
| Haswell, Zen 4 tuning | Marked calls | 884 | 1574 | 4033 | +3613 | +13614 |
| Haswell, Zen 4 tuning | Lifetime end | 67 | 91 | 110 | +35 | -8 |
| Haswell, Zen 4 tuning | Both | 929 | 1665 | 4143 | +3648 | +13606 |
| Default | Marked calls | 884 | 1574 | 4033 | +3544 | +12744 |
| Default | Lifetime end | 67 | 91 | 110 | +35 | +248 |
| Default | Both | 929 | 1665 | 4143 | +3579 | +12992 |
| Static | Marked calls | 884 | 1574 | 4037 | +3606 | +13968 |
| Static | Lifetime end | 67 | 91 | 110 | +35 | +56 |
| Static | Both | 929 | 1665 | 4147 | +3641 | +14024 |

The final work-mode sweep changed 929 files and 1,665 functions. Of 4,143
new jumps, 3,946 had fixed frames and 197 had dynamic frames. Every new
target matched a marked IR call. Removing those markers throughout the
changed functions restored the old counts per jump target. For indirect
calls the comparison grouped indirect targets together. A control-flow
walk of assembled code checked the return-address position, saved
registers, argument registers across pops and unwind rows at jump exits.
The same checks passed with default and static relocation. Four copies of
`put_condition_code` emitted five jumps to `fputs` each under static
relocation, four each otherwise.

In each mode the changed bodies mentioned `byval` in 89 functions, `sret`
in 72, landing pads in 22, `i128` in 14 and setjmp or returns-twice in
seven. None of the new jumps passed those special arguments, took an
unwind edge or targeted setjmp. No changed body mentioned `x86_fp80`.

For these comparisons the Python reference was 24977ae9d with ef3551209,
08fdee8d8 and fd03ca7e8 applied to tail-call selection and the x86 tests.
On 50 work-mode files the Rust function filter reproduced all 295 changed
bodies including CFI. With verification off for filtered comparisons,
Python matched all 892 distinct before-and-after body pairs across 517
modules. With normal verification the whole-file comparisons matched on
200 changed work-mode inputs under 300,000 bytes and 50 changed inputs
each with default and static relocation (seeds 87401 through 87403).
The stack-frame run test passed at both targets with and without
`sspstrong`, including realignment. A guard check between the call and
return kept the call in the protected lifetime-end case.

CPython 3.14.10 built from Clang 23 IR at `-O2 -march=haswell -mtune=znver4`
ran 46,132 tests before and after the changes (seed 87940). The same six
test files failed on both builds. A third build with Clang's own backend
reproduced all 11 failures and five errors on those files.

* `test.test_multiprocessing_fork.test_misc`,
  `test.test_multiprocessing_forkserver.test_misc` and
  `test.test_multiprocessing_spawn.test_misc` each failed
  `test_forkserver_requires_writeable_tempdir` for modes 4, 5 and 2 in
  worker processes with and without the CPU override. All three passed when run sequentially.
* `test_cmd_line` and `test_os` failed their CPU count checks with
  `PYTHON_CPU_COUNT=2`. Both passed without that override.
* `test_zipfile` reported five errors on timestamps before 1980.
  Moving those timestamps to 2000 in the scratch copies cleared all five.

## Tail calls with a stack protector

The 14,476 corpus files had no functions with stack protector attributes.
Output and exit status stayed identical across the shared tail-call changes
(9160172d1), the guard slot change (fe48ac173) and the speculation hook
(627ac466e), each compared with its predecessor in this series for Haswell
tuned for Zen 4, default and static. Retargeting retained the same 12 refusals.

Clang 23 compiled 12 C sources from the LLVM test suite at `-O2 -g` for
Haswell tuned for Zen 4 with both `-fstack-protector-strong` and
`-fstack-protector-all`. All 24 complete assemblies (82 definitions) with
`--check-regalloc` matched Python ec41c8e9c. Only `trace` in
`richards_benchmark` changed under `-fstack-protector-all`, from 21 to 20
instructions with a jump to `putchar`. In an executable test the protected
caller checked the saved guard before jumping. Changing the reference
guard between prologue and check caused SIGABRT before the callee ran.
The intact guard returned the expected result.

## Shared assembly syntax and debug directives

The shared TLS, placement, inline assembly, DWARF and symbol changes
through `ea8b12de5` preserved the release output of `ff4496a18` over
14,476 files in each of three modes. The inline assembly comparison
matched all 25,000 constraint and template cases before and after the
move, including refusals, both dialects and both scoring modes.

No local corpus input had a debug compile unit. The assembly comparison
covered 12 x86 debug inputs (11 full, one line tables only) and one
plain control in `test/debuginfo`. Eight MIR inputs there checked DWARF
dumps. For more coverage, Clang 23 compiled six C and seven C++ sources
from its tests and the LLVM test suite for Haswell tuned for znver4
with `-O2 -g`, again with `-fPIC`, and one with `-gsplit-dwarf`.
All 27 assemblies matched the unmodified Python pin and the previous
Rust compiler. Eight inputs had TLS globals, ten had COMDAT functions
and six had landing pads. A further 48 generated C and C++ cases at
O0 and O2 covered DWARF 4 and 5, full debug, line tables and split
DWARF. They matched both the previous compiler and Python with the
frame changes, and all 48 assembled objects passed `llvm-dwarfdump --verify`.

## Unwritten callee saves

Compared with `f1cc0da65`, `e99554964` drops saves when the body never
writes the register. The follow-up `c56aaef38` walks the affected blocks
in function order. The Python reference was `92947e59c` with the lazy
loop-entry fix from `08dec0a12` and the shared and x86 changes from
`83a1c183f` and `f96fe2dc9`.

| Target | Changed files | Changed functions | Instructions | Executable bytes |
|---|---:|---:|---:|---:|
| Haswell tuned for znver4 | 18 | 18 | −98 | −124 |
| Original CPU, default | 18 | 18 | −98 | −124 |
| Original CPU, static | 29 | 29 | −131 | −184 |

In each of the first two modes, four copies of `eval` lose four pushes
each, four of `gtp_worm_data` and seven of `SeqfileFormat` lose two each.
Three other copies of `gtp_worm_data` lose an RBP store and reload.
The six setjmp callers retain their saves. Static also removes the R14
save in all four copies of `eval`, one save in seven copies of
`constraint_accepts_reg_p` and one in four copies of `play_ascii`.

All 65 changed file and mode pairs matched Python byte for byte and
passed `--check-regalloc` with unchanged assembly. Frame layout runs
after that check. An independent walk of the assembled functions found
no explicit or implicit write to a removed register or its subregisters.
None contained inline assembly. The walk checked stack alignment at calls,
balanced exits and the CFA and save locations against decoded `.eh_frame`
rows, including paths through jump tables and block addresses.

Compiler user instructions in dist builds on the nine inputs, Haswell
tuned for znver4 with static relocation, measured with perf.

| Input | Before | After | Change |
|---|---:|---:|---:|
| 1a09b112 | 5,802,008,297 | 5,803,094,111 | +0.0187% |
| 1bd95cf0 | 1,602,979,635 | 1,603,407,814 | +0.0267% |
| 29fc463b | 55,545,235,103 | 55,576,402,657 | +0.0561% |
| 9f660cf2 | 2,608,250,820 | 2,608,712,527 | +0.0177% |
| c3c4c4e3 | 52,518,825,318 | 52,520,357,579 | +0.0029% |
| ceval | 19,771,530,072 | 19,771,894,204 | +0.0018% |
| ecaaa | 56,791,531 | 56,793,586 | +0.0036% |
| reader | 94,840,887,397 | 94,882,882,778 | +0.0443% |
| sqlite3 | 39,172,587,973 | 39,189,353,890 | +0.0428% |
| Total | 271,919,096,146 | 272,012,899,146 | +0.0345% |

## Runtime of the join and carried-register changes

We compared release `5faef79c4` with `f1cc0da65` on CPU 7 in a quiet
window, 16 alternating pairs per workload. All outputs matched the
references. The target was Haswell tuned for znver4, with PGO and
ThinLTO except for plain xz. The cycle columns are separate medians
in millions of user cycles. The percentages are quartiles of the
within-pair change, where negative means fewer cycles.

| Workload | Old M cycles | New M cycles | Q1 | Median | Q3 |
|---|---:|---:|---:|---:|---:|
| zlib inflate | 12,662.336 | 12,636.669 | -0.3346% | -0.2119% | +0.0394% |
| xz decode, plain | 4,992.184 | 4,996.769 | -0.0507% | +0.1109% | +0.1935% |
| bzip2 decode | 12,227.484 | 12,230.044 | -0.1215% | +0.0439% | +0.1704% |
| GCC train.integrate | 937.703 | 938.832 | -0.0716% | +0.1284% | +0.3350% |
| OpenSSL SHA256 control | 1,113.859 | 1,113.996 | -0.0127% | +0.0116% | +0.0276% |

Every interquartile range included zero. Even the 7,002,196 fewer
executed register moves in xz gave no clear cycle change. We kept
both allocator changes.

## Join ties and carried registers

At joins `173214e13` leaves a tied register for an argument that arrives
in it. Loop entries keep their lazy order. The whole-file Python reference
was `04a9fb237` with `regalloc/entry.py` from `08dec0a12`. At `bdb806504`
a carried register gets first choice among registers vacated by dying
operands. Its reference was `92947e59c` with `08dec0a12` applied directly.
This isolates the two changes from the intervening target refactorings.

Each row compares against the preceding compiler, starting at the output
of `5faef79c4`. The sweep binaries used the same allocator code on the
earlier base, whose output hashes matched that revision throughout.
Instruction, stack access and register copy counts cover changed functions.
Text is the total executable section size in bytes over all successful
inputs, assembled with llvm-mc. Default and static keep the original CPU.

| Change | Target | Files | Functions | Instructions before / after | RSP | RBP | Copies | Text | Text change |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Join | Haswell / znver4 | 457 | 831 | 557,246 / 556,837 (-409) | 76,874 / 76,660 (-214) | 9,762 / 9,741 (-21) | 57,107 / 56,394 (-713) | 152,930,211 | +1,583 |
| Reuse | Haswell / znver4 | 105 | 126 | 272,645 / 272,421 (-224) | 28,057 / 28,057 (+0) | 993 / 993 (+0) | 27,849 / 27,648 (-201) | 152,929,185 | -1,026 |
| Join | default | 479 | 811 | 522,808 / 522,382 (-426) | 68,603 / 68,390 (-213) | 5,244 / 5,223 (-21) | 56,955 / 56,222 (-733) | 140,844,453 | +1,244 |
| Reuse | default | 105 | 126 | 259,652 / 259,431 (-221) | 26,786 / 26,786 (+0) | 1,026 / 1,026 (+0) | 27,542 / 27,341 (-201) | 140,843,043 | -1,410 |
| Join | static | 466 | 809 | 524,911 / 524,673 (-238) | 68,455 / 68,230 (-225) | 5,367 / 5,354 (-13) | 58,135 / 57,401 (-734) | 139,003,101 | +2,370 |
| Reuse | static | 89 | 110 | 214,803 / 214,573 (-230) | 21,744 / 21,744 (+0) | 1,000 / 1,000 (+0) | 20,511 / 20,296 (-215) | 139,002,273 | -828 |

All changed files matched Python byte for byte and produced the same
assembly with register allocation checking enabled. The 11 definitions
of `eval`, seven of `gtp_worm_data` and seven of `SeqfileFormat` stayed
unchanged. On Haswell tuned for znver4 the largest instruction increases
were 36 in `ggc_mark_trees` at the join change and 11 in `inflate` at the
reuse change. Fixing the loop entry order up front would have changed
1,041 functions in 602 files instead of 831 in 457.

The three dist builds on the nine inputs with static relocation used
271,968,221,148, 271,961,927,070 and 271,959,578,618 user instructions
respectively.

## Shared backend modules

Moving code out of x86 through `fc7910b68` preserved assembly, diagnostics
and exit status across 14,476 inputs in each of three modes (Haswell tuned
for znver4, original target, original target with static relocation).
On the nine inputs with static relocation the dist build used 272,036,985,419
user instructions against 272,052,885,161 at `c05463bdb`, down 0.006%.

## Alias queries through block arguments and selects

At `d83d599cb` against `a9b32b5a3` the same five inputs changed on Haswell
tuned for znver4, the original target and the original target with static
relocation. Only `HUF_decompress4X1_usingDTable_internal` changed.
In all 15 comparisons Python traced disjoint 4- and 8-byte reads of a
local `BIT_DStream_t` and one-byte writes through the output pointer.
The loop argument and its increments are based on the first pointer
parameter. A caller cannot pass the address of a new alloca in the callee.
Escape checks still need the original pointer to see all of its uses.

On Haswell, `7fd45e31`, `4b384a3a` and `652ebc3c` each lost seven
instructions, `b09dc108` and `2c395e15` three each. The dist compiler
used 272,052,885,161 user instructions on the nine inputs with static
relocation, up 0.050% from 271,916,107,355.

## Live ties, branch conditions and edge recipes

Starting from `594a8320e`, each step compared all 14,476 files with the
preceding step. Work means Haswell tuned for znver4. Default and static
keep the original target attributes. The same 12 work inputs required
features missing on Haswell. No exit status or diagnostic changed.
Every changed file matched whole-file Python at that step and produced
identical assembly with the Rust release compiler's `--check-regalloc`.

| Python | Rust | Change |
|---|---|---|
| `3506ba6f4` | `92e17be44` | Preserve a live tied input only for readers in the loop |
| `efccf4126` | `4054f8d31` | Remove dead conditions after merging branch destinations |
| `ee2c6d410` | `850d5fe18` | Let an edge-only recipe arrive after a loop clobber |

Instruction and operand counts cover the functions whose assembly changed.
The two memory columns count changes in explicit addresses based on the
stack or frame register, excluding LEA, NOP and prefetch. RBP can also
hold a data pointer. Text includes padding across all executable sections
assembled by LLVM 23.1.5, starting from the bare-return totals below.

| Python | Mode | Files | Functions | Instructions before | After | Δ instructions | Δ RSP | Δ RBP | Text bytes after | Δ bytes |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `3506ba6f4` | work | 270 | 346 | 363,758 | 362,659 | -1,099 | +128 | +67 | 152,933,475 | -3,627 |
| `3506ba6f4` | default | 270 | 346 | 349,146 | 348,039 | -1,107 | +128 | +67 | 140,845,672 | -3,648 |
| `3506ba6f4` | static | 270 | 346 | 345,453 | 344,458 | -995 | +115 | +75 | 139,002,826 | -3,584 |
| `efccf4126` | work | 44 | 44 | 136,030 | 134,934 | -1,096 | +0 | +0 | 152,929,651 | -3,824 |
| `efccf4126` | default | 34 | 34 | 33,427 | 33,146 | -281 | +0 | +0 | 140,844,568 | -1,104 |
| `efccf4126` | static | 38 | 38 | 57,747 | 57,458 | -289 | +0 | +0 | 139,001,770 | -1,056 |
| `ee2c6d410` | work | 48 | 49 | 42,611 | 42,240 | -371 | -152 | +41 | 152,928,756 | -895 |
| `ee2c6d410` | default | 48 | 49 | 42,537 | 42,166 | -371 | -152 | +41 | 140,843,321 | -1,247 |
| `ee2c6d410` | static | 48 | 49 | 41,904 | 41,518 | -386 | -171 | +41 | 139,000,827 | -943 |

Across these three changes, 1,070 file and mode pairs changed at a step.
Against `594a8320e`, the final compiler changed 352 work, 345 default and
349 static files. Text shrank by 8,346, 5,999 and 5,583 bytes respectively.

The wide overflow and saturating shift pins through `7f92182ae` left all
three sweeps unchanged, as did the code model and intrinsic refusals
through `4baa2b075`. The integer sweep at both points compiled 1,425 of
1,607 functions, refused 182 fixed-point cases and matched llc on
all 19,818 calls.

The Python team's cycle measurements of generated code were +0.11% [+0.03, +0.20] for iobuf-ref at `3506ba6f4` and 0.00% for
evalloop at `ee2c6d410`.

### Largest instruction increases

The count includes repeated functions in different inputs. The list
shows up to ten distinct names by largest increase per name.

| Python | Mode | Increased | Functions and additional instructions |
|---|---|---:|---|
| `3506ba6f4` | work | 64 | `refers_to_regno_for_reload_p` +9, `BN_mod_lshift1_quick` +6, `refers_to_regno_p` +5, `hash_expr_1` +5, `df_uses_record` +4, `canon_hash` +3, `CRYPTO_ccm128_aad` +3, `push_sleb128` +2, `compute_transp` +2, `find_used_regs.llvm.11355269411663242844` +2 |
| `3506ba6f4` | default | 64 | `refers_to_regno_for_reload_p` +9, `BN_mod_lshift1_quick` +6, `refers_to_regno_p` +5, `hash_expr_1` +5, `df_uses_record` +4, `canon_hash` +3, `CRYPTO_ccm128_aad` +3, `push_sleb128` +3, `add_action_record` +3, `collect_one_action_chain` +3 |
| `3506ba6f4` | static | 69 | `hash_expr_1` +10, `BN_mod_lshift1_quick` +6, `refers_to_regno_p` +5, `df_uses_record` +4, `canon_hash` +3, `refers_to_regno_for_reload_p` +3, `CRYPTO_ccm128_aad` +3, `push_sleb128` +3, `add_action_record` +3, `collect_one_action_chain` +3 |
| `efccf4126` | work | 0 | none |
| `efccf4126` | default | 0 | none |
| `efccf4126` | static | 0 | none |
| `ee2c6d410` | work | 16 | `ov_raw_seek` +8, `lzmaDecode` +6, `tok_get_normal_mode` +5, `CRYPTO_ccm128_aad` +2, `mime_parse_hdr` +2, `exprAnalyze` +2 |
| `ee2c6d410` | default | 16 | `ov_raw_seek` +8, `lzmaDecode` +6, `tok_get_normal_mode` +5, `CRYPTO_ccm128_aad` +2, `mime_parse_hdr` +2, `exprAnalyze` +2 |
| `ee2c6d410` | static | 15 | `ov_raw_seek` +8, `tok_get_normal_mode` +5, `CRYPTO_ccm128_aad` +2, `mime_parse_hdr` +2, `exprAnalyze` +2 |

### Compiler cost

User instructions for the dist compiler on the nine inputs with Haswell
tuned for znver4 and static relocation.

| Input | `594a8320e` | `4baa2b075` | Change |
|---|---:|---:|---:|
| 1a09b112 | 5,791,531,520 | 5,802,180,244 | +0.184% |
| 1bd95cf0 | 1,600,285,521 | 1,600,882,100 | +0.037% |
| 29fc463b | 55,530,037,436 | 55,581,410,512 | +0.093% |
| 9f660cf2 | 2,606,131,149 | 2,608,187,110 | +0.079% |
| c3c4c4e3 | 52,485,336,256 | 52,516,341,852 | +0.059% |
| ceval | 19,752,539,479 | 19,751,062,255 | -0.007% |
| ecaaa | 56,675,971 | 56,792,595 | +0.206% |
| reader | 94,798,736,447 | 94,834,412,676 | +0.038% |
| sqlite3 | 39,147,617,624 | 39,164,838,011 | +0.044% |
| Total | 271,768,891,403 | 271,916,107,355 | +0.054% |

## Copying bare returns after layout

At `4c95775e3` a size or cold function can replace a jump to a lone
`retq` after layout. Against `dc5d2eed1`, no function grew and no speed
function changed. At `3811f6c6f` preserving zero entry counts through
MIR text left corpus assembly unchanged in all modes.

Total text in bytes across successful builds of the 14,476 files.
The Haswell run tuned for znver4 excludes the same 12 ISA refusals throughout.
The two deltas compare the final column of sizes with the original compiler
and with the scheduler change immediately before the return copies.

| Mode | Original 926becc38 | Size policies 38d94b8d1 | Scheduler dc5d2eed1 | Final 3811f6c6f | vs original | vs scheduler |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Haswell tuned for znver4 | 153,303,789 | 152,948,194 | 152,954,765 | 152,937,102 | −366,687 | −17,663 |
| Default | 141,220,280 | 140,868,533 | 140,867,341 | 140,849,320 | −370,960 | −18,021 |
| Static | 139,371,163 | 139,024,764 | 139,024,021 | 139,006,410 | −364,753 | −17,611 |

Tracking just the 5,172 Haswell functions that grew under the size policies,
each row compares with their original 2,562,060 bytes. The scheduler changed
20 of their sizes, adding 32 bytes net. Copying returns saved 14,519 bytes
in this group, leaving a net increase of 45,269 bytes.

| Revision | Total bytes | Larger | Bytes gained in size | Equal | Smaller | Bytes saved |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 38d94b8d1 | 2,621,816 | 5,172 | 59,756 | 0 | 0 | 0 |
| dc5d2eed1 | 2,621,848 | 5,164 | 59,788 | 8 | 0 | 0 |
| 3811f6c6f | 2,607,329 | 3,347 | 46,366 | 1,406 | 419 | 1,097 |

All four copies of `_PyUnicode_ToNumeric` fell from 8,448 to 7,887 bytes,
68 below their original size. The ten largest remaining increases include
a tie across the cutoff. Each of `d4f7eed6`, `92fd1e81`, `69709780` and
`1d42d61f` contains all three functions below. They share epilogues with
CFI and stack adjustments, so none qualifies for a bare return copy.

- Four copies of `pent_uv_unit_ready_cost` grew from 8,581 to 9,122 bytes
  (+541 each). Each has 101 more immediate moves to EAX and six more jumps.
  The epilogue pops RCX before returning.
- Eight copies of `pent_np_unit_conflict_cost` and `pent_np_unit_blockage`
  tie at 9,815 to 10,260 bytes (+445 each). Each has a net 91 more immediate
  moves to EAX and 23 more jumps. The epilogue adds 24 to RSP before returning.

Both revisions matched Python on 528 generated functions and 48 added
switches, including CFI. Only 34 switches changed. Against llc 23.1.5,
18,432 calls and 480 unwinds agreed per revision. For entry counts −1, 0
and 120 the final compiler matched Python before and after reparsing at
LLVM-to-MIR conversion and selection. On the nine Haswell inputs tuned
for znver4 the release compiler retired 283,969,215,423 user instructions
against 283,723,223,789 at `dc5d2eed1` (+0.087%, one count each on CPU 7).
All nine outputs were unchanged.

## Scheduling readers of shared inputs

Compared with `38d94b8d1`, the release compiler at `b4cea0cd3` delays a reader
of a shared input among equally demanding operands. All 5,619 changed
file and mode pairs matched Python, including CFI, with and without the
Rust allocation check. The 200 unchanged Haswell files selected for large
blocks also matched. Of 400 generated LLVM functions and 300 MIR blocks,
67 and 150 changed, respectively. Python's breadth-first walks reached
the 32-position limit in 262 and 120 cases. All 700 matched Python.
All 102,400 calls to the LLVM cases agreed with llc 23.1.5 on return
values and stores.

### Corpus

The Haswell run tuned for znver4 compiled 14,464 files, with the same 12
ISA refusals. Default and static each compiled 14,476. Text sums the
executable ELF sections assembled by llvm-mc 23.1.5, including alignment.
Instructions count emitted instructions in function bodies. Stack accesses
count explicit RSP/ESP-based memory operands except LEA, NOP and prefetch,
as a proxy for spills and reloads. They include stack arguments. RBP may
hold an ordinary pointer, so its references are excluded.

| Mode | Files changed | Functions changed | Text bytes | Instructions | Stack accesses |
| --- | ---: | ---: | ---: | ---: | ---: |
| Haswell | 1,970 | 3,981 | 152,948,194 → 152,954,765 | 32,338,699 → 32,339,066 | 3,539,896 → 3,540,475 |
| Default | 1,826 | 3,520 | 140,868,533 → 140,867,341 | 30,358,569 → 30,358,219 | 3,262,866 → 3,262,984 |
| Static | 1,823 | 3,589 | 139,024,764 → 139,024,021 | 30,080,654 → 30,080,292 | 3,244,185 → 3,244,198 |

Cold or size includes `optsize`, `minsize`, plain `cold` and functions
marked cold by their profile. Deltas count instructions and stack accesses.

| Mode | Policy | Changed functions | Δ instructions | Δ stack |
| --- | --- | ---: | ---: | ---: |
| Haswell | speed | 3,092 | +56 | +412 |
| Haswell | cold or size | 889 | +311 | +167 |
| Default | speed | 2,742 | −377 | +50 |
| Default | cold or size | 778 | +27 | +68 |
| Static | speed | 2,762 | −402 | 0 |
| Static | cold or size | 827 | +40 | +13 |

The ten largest decreases and increases in stack accesses in each mode
follow, grouping copies of a function and breaking ties by name and input
hash. Multipliers count files and the deltas are per file.

| Mode | Fewer | More |
| --- | --- | --- |
| Haswell | 4 × `blake2b_compress` −37, `blake2s_compress` −33 and −20, 4 × `P7ParsingViterbi` −13 | `s2101` +64 and +38, `s2275` +32, 5 × `do_compute_influence` +24, 2 × `influence_get_moyo_segmentation` +21 |
| Default | 4 × `blake2b_compress` −37, `blake2s_compress` −33, 4 × `P7ParsingViterbi` −13, `_PyCfg_OptimizeCodeUnit` −13 | 3 × `lzma_lzma_optimum_normal` +13, `jpeg_idct_15x15` and `jpeg12_idct_15x15` +12, `reload_as_needed` +10, 4 × `ix86_expand_builtin` +10 |
| Static | 4 × `blake2b_compress` −37, `blake2s_compress` −33, 4 × `P7ParsingViterbi` −13, `_PyTokenizer_Get` −8 | `jpeg_idct_15x15` and `jpeg12_idct_15x15` +12, `BZ2_decompress` +11, 6 × `ix86_expand_builtin` +10, `derive_secret` +9 |

Each `blake2b_compress` fell from 1,828 to 1,741 instructions and from
499 to 462 stack accesses. On Haswell there were 89 fewer LEAs, 89 more
adds and 87 fewer moves.

The three largest Haswell increases were TSVC loops made for znver5.
Haswell splits their 512-bit vectors. The two `s2101` copies added 32
and 19 store/load pairs and `s2275` added 16. With the original CPU
their stack counts were unchanged and file instruction counts fell by
two, zero and one, respectively. Likewise, all five `do_compute_influence`
bodies stayed identical on their original CPUs. The znver4 case had
2,208 instructions and 184 stack accesses. Two znver5 cases had 2,216
and 184 each, the other two 2,099 and 178 each.

### Compiler cost

User instructions over the nine static Haswell inputs tuned for znver4
went from 283,638,389,973 to 283,726,088,983 (+0.031%). A scratch build
computing the rule but keeping the old order reproduced all nine old
outputs at +0.033%. The initial implementation with hashed dependencies
cost +0.270%. The port uses block positions, inline short lists and
reused walk buffers, and skips inputs with only one reader.

The largest increase was the loop-unrolling input `c3c4c4e3` (+0.80%,
+0.79% with the old order). In a user-instruction profile the self share
of `schedule_dependencies` rose from 0.13% to 0.35%. About 15% of its
new self samples were in the sibling walk and 23% in the walk of the
remaining inputs. These inlined loops explain part of the increase.
The profile does not isolate their out-of-line costs.

## Callee saves and shared returns for size

Compared with `926becc38`, the release compiler at `3f3d115d9` used
283,630,278,976 user instructions against 283,818,282,308 on the nine
static Haswell builds tuned for znver4 (−0.066%, one count each on CPU 7).

Of 528 generated functions, half with entry counts, 291 changed their
push sequences and 297 changed assembly. All 528 matched Python including
CFI. A caller checked RBX, RBP and R12–R15 around 32 calls to each function.
All 16,896 calls matched llc 23.1.5. A further run threw through 480
generated frames, including 48 with landing pads, with the same catches
and cleanup counts as llc. Limits of 0 and 7 for both return-copy passes
matched Python in 20 comparisons across LLVM input, MIR input and reparse.
Removing the call-exchange-bytes experiment changed none of the 528 outputs.

Release builds at `3f3d115d9` and `926becc38` differed only in functions
with `optsize`, `minsize`, the plain `cold` attribute or a profile marking
the whole function cold. In the changed files, all 29,190 functions
outside those groups in each mode kept identical assembly. Diagnostics
and exit status stayed the same.

| Mode | Changed files | Changed functions | Eligible functions checked in unchanged files |
| --- | ---: | ---: | ---: |
| Haswell tuned for znver4 | 3,692 | 30,101 | 3,497 |
| Default | 3,692 | 30,120 | 3,497 |
| Static | 3,696 | 30,128 | 3,493 |

All 11,080 changed file and mode pairs matched Python byte for byte
and passed the release [value-flow check](regalloc_check.md) with
identical assembly. For unchanged files, Python compiled every eligible
function with repeated `--function` options. All 10,487 function bodies
matched the full Rust output, including CFI.

### Text size

The totals sum executable ELF sections assembled with llvm-mc 23.1.5,
including alignment, over all successful builds of the 14,476 inputs.
Growth counts below use function symbol sizes and count a function once
per input file.

| Mode | Bytes before | After | Change | Grew | Shrank | Changed at same size |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Haswell tuned for znver4 | 153,303,789 | 152,948,194 | −0.232% | 5,172 | 22,605 | 2,324 |
| Default | 141,220,280 | 140,868,533 | −0.249% | 5,178 | 22,616 | 2,326 |
| Static | 139,371,163 | 139,024,764 | −0.249% | 5,166 | 22,680 | 2,282 |

In the Haswell build, growing functions went from 2,562,060 to 2,621,816
bytes (+59,756), shrinking ones from 11,529,116 to 11,114,349 (−414,767).
Of the 5,172 that grew, 2,875 now branch directly to a bare return (2,711)
or one instruction of at most four bytes and a return (501). These counts
overlap and exclude pops, leave and stack-pointer adjustments. In 2,724
functions the number of unconditional jumps to such returns increased and
the number of returns decreased.

### Largest increases

The ten largest increases on Haswell are four copies of
`pent_uv_unit_ready_cost` (+541 bytes), four of `_PyUnicode_ToNumeric`
(+493) and two of the tied `pent_np` functions (+445). Default and static
each have four copies of `pent_uv_unit_ready_cost` (+541 in three, +492 in
one) and six of the tied `pent_np` functions. All are cold by profile.
In comparisons at each pin, only the second pin (`d662034d7`, shared
returns) grew the functions below. The table groups copies by name,
omitting LLVM suffixes and showing the largest increase for each name.
Instruction counts in the last column refer to Haswell unless noted.

| Function | Haswell / znver4 | Default | Static | Main source of growth |
| --- | ---: | ---: | ---: | --- |
| `pent_uv_unit_ready_cost` | +541 | +541 | +541 | 101 more immediate moves into EAX cost 505 bytes |
| `_PyUnicode_ToNumeric` | +493 | +363 | +367 | 144 one-byte returns replaced by 705 bytes of jumps |
| `pent_np_unit_blockage` | +445 | +445 | +445 | 92 more moves and 23 more jumps |
| `pent_np_unit_conflict_cost` | +445 | +445 | +445 | Same as blockage |
| `dwarf_attr_name` | +364 | +364 | +352 | 93 single-byte returns replaced by 453 bytes of jumps, one longer conditional branch |
| `ycc_rgb_convert` | +333 | +333 | +296 | Different allocation with 85 more moves, including 37 more stack moves |
| `pent_u_unit_ready_cost` | +291 | +291 | +291 | 52 more moves cost 260 bytes |
| `pent_np_unit_ready_cost` | +289 | +289 | +289 | 50 more moves and 13 more jumps |
| `pent_np_unit_blockage_range` | +283 | +283 | +283 | 56 more moves cost 280 bytes |
| `k6_alu_unit_ready_cost` | +246 | — | — | 44 more moves cost 220 bytes |
| `athlon_fp_unit_ready_cost` | — | +246 | +249 | 44 more moves cost 220 bytes in both builds |

A dash means outside that mode’s ten largest distinct names.

## Byte columns from a single vector

Release builds at `d0bc72629` and `6210adf40` differed in the same four
OpenSSL files in all three modes. Counts cover `AES_encrypt`, `AES_decrypt`
and three copies of `sha512_block_data_order`. Diagnostics and exit status
stayed the same.

| Mode | Changed files | Changed functions | Instructions before | After | PSHUFBs before | After |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Haswell tuned for znver4 | 4 | 5 | 5,018 | 4,905 | 44 | 17 |
| Default | 4 | 5 | 4,882 | 4,769 | 44 | 17 |
| Static | 4 | 5 | 4,791 | 4,678 | 44 | 17 |

All 12 changed outputs matched Python byte for byte and passed the release
[value-flow check](regalloc_check.md) with identical assembly.
For Haswell tuned for znver4, 200 unchanged files containing vector ORs
also matched Python, including 144 with 128-bit ORs on 16-, 32- or 64-bit lanes.

At `d0bc72629`, the nine static Haswell builds tuned for znver4 took
283,789,348,594 user instructions against 283,502,019,895 at `6210adf40`
(+0.101%, one count each on CPU 7). Their assembly stayed identical.

Across 480 generated functions with 16-, 32- and 64-bit lanes, assembly
and MIR after vector legalization matched Python with `--check-rewrites`.
317 functions selected a single PSHUFB, including 316 that had not done
so before. Of 30 trees near the shared trace budget, 17 selected it.
All 480 functions matched llc 23.1.5 on 128 inputs each, comparing the
defined result bytes and the separate store of a shared value.

In OpenSSL, `AES_encrypt` and `AES_decrypt` each went from four byte
shuffles to one. In each of three copies of `sha512_block_data_order`,
one PSHUFB with mask `07 06 05 04 03 02 01 00 0f 0e 0d 0c 0b 0a 09 08`
replaced eight shuffles plus shifts and ORs that reversed the bytes in two
64-bit words. This saved 29 instructions per copy. Together the five
functions lost 113 instructions in each of the three corpus sweeps.

## Values carried through memory in cmov conversion

Release builds at `0f0b2a760` and `dbe821641` differed only in `P7Viterbi`
in the same seven hmmer modules in each mode. Instruction counts cover those
functions. Diagnostics and exit status stayed the same.

| Mode | Changed files | Changed functions | Instructions before | After | CMOVs before | After |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Haswell tuned for znver4 | 7 | 7 | 2,798 | 2,832 | 121 | 100 |
| Default | 7 | 7 | 2,695 | 2,729 | 121 | 100 |
| Static | 7 | 7 | 2,695 | 2,729 | 121 | 100 |

All 21 changes matched Python byte for byte and passed the release
[value-flow check](regalloc_check.md) with identical assembly.
For Haswell tuned for znver4, all 7 unchanged corpus files where the cmov
pass paired a load with a previous iteration’s store also matched Python,
as did 9 unchanged files with pairs from a separate scan of 14,601 additional
benchmark inputs. The nine additional files with pairs that changed also
matched Python and passed the value-flow check. Only `P7Viterbi` changed.

Compared with `dbe821641`, the nine static Haswell builds tuned for znver4
at `0f0b2a760` took 283,495,665,086 user instructions against 283,100,720,713
(+0.140%, one count each on CPU 7). Their assembly stayed identical.

A scratch counter found memory pairs in 121 of 408 generated loops, and
only those 121 changed conversion. Of the 216 MIR cases, 22 each stepping
by LEA, ADD and SUB had a pair. The other 55 pairs came from 192 LLVM IR
loops. Another 144 MIR loops kept both CMOVs, including 132 with pairs.
All 552 assembly results matched Python.

## Carry propagation and bit field extraction

At `509cbc5f6`, the nine static Haswell builds tuned for znver4 took
283,114,956,745 user instructions against 283,241,197,980 at `e40cdf2b8`
(−0.045%, one count each on CPU 7). Only SQLite changed assembly, with one
new BEXTR in `sqlite3VdbeExec`. This function matched Python.

For Haswell tuned for znver4, four copies of `ossl_x25519` kept all 667
`adcq` instructions and lost 333 `setb` and `btl` pairs each. Another five
kept 276 and lost 45 pairs each. All 73 changed functions in the carry
comparison got shorter. BEXTR shortened 77 functions, lengthened 18 and
changed 15 without changing their instruction count.

A generated test used 32-bit and 64-bit add-with-carry and subtract-with-borrow
with input products 63 to 256 multiplies deep. Of 32 functions, 24 used
`bt` before `74b70b4b7` and none after. The base and both pins matched
llc 23.1.5 on all 131,072 results. The final assembly matched Python.

Each row compares a release build with its parent. Carry compares `74b70b4b7` with
`e40cdf2b8`, and BEXTR compares `509cbc5f6` with `74b70b4b7`. Diagnostics and exit
status stayed the same. Instruction counts cover the changed functions.

| Mode | Change | Changed files | Changed functions | Instructions before | After |
| --- | --- | ---: | ---: | ---: | ---: |
| Haswell tuned for znver4 | Carry | 36 | 73 | 54,540 | 46,222 |
| Haswell tuned for znver4 | BEXTR | 87 | 110 | 253,999 | 253,875 |
| Default | Carry | 36 | 73 | 54,220 | 45,911 |
| Default | BEXTR | 64 | 81 | 185,454 | 185,354 |
| Static | Carry | 36 | 73 | 54,220 | 45,911 |
| Static | BEXTR | 64 | 81 | 181,575 | 181,500 |

Every changed file matched Python byte for byte and passed the release
[value-flow check](regalloc_check.md) with identical assembly. The two
changes affected disjoint files within each mode. Another 200 unchanged
Haswell files tuned for znver4 matched Python, selected for carry arithmetic
or shifts and masks in functions with back edges.

## Inline assembly memory operands

Release builds at `c382a9f36` and `987964add` emitted identical static assembly
for the nine Haswell inputs tuned for znver4. One count of user instructions
on CPU 7 went from 283,181,549,598 to 283,230,736,559 (+0.017% in total,
−0.082% to +0.126% per input).

For 984 generated inputs in each of four configurations (Haswell tuned for
znver4, default, znver4 and static relocation), 3,567 assembly outputs matched
Python byte for byte and 369 refusals had matching messages. Of the refusals,
104 had an extra Rust panic wrapper. After selection, allocation, frame layout
and prologue insertion, the only dump differences were three naked functions
in each configuration. The lifetime marker counts agreed at every stage.

With seed 78, all 300 inline assembly cases from `regalloc_fuzz.py` passed
`--check-regalloc` and matched llc 23.1.5 at execution. The Haswell runs tuned
for znver4 folded 57 loads in 52 cases and 158 reloads in 143 cases.

The table compares `987964add` with `c382a9f36`. Diagnostics and exit status stayed the same.
Instruction counts cover the functions whose instructions changed.

| Mode | Changed files | Changed functions | Instructions before | After |
| --- | ---: | ---: | ---: | ---: |
| Haswell tuned for znver4 | 15 | 30 | 8,066 | 7,992 |
| Default | 15 | 30 | 8,079 | 8,005 |
| Static | 15 | 30 | 7,957 | 7,883 |

Every changed file matched Python byte for byte and passed the release
[value-flow check](regalloc_check.md) with identical assembly.
For Haswell tuned for znver4, only the first pin (`a846b426a`, inline assembly
addressing modes) changed output. The load and reload folds left it unchanged.

## Indirect calls through spill slots

The first reload refactoring (`672cc21a7`) matched `2b3ba7280` on every file in default mode.
The table compares `4eabc816d` with `2b3ba7280`. Diagnostics and exit status stayed the same.
Instruction counts cover the changed functions. Each extra stack-relative indirect call
replaces a register call. All 614 changed Haswell functions had the cold profile property.

| Mode | Changed files | Changed functions | Reloads folded | Instructions before | After | Exact with Python |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Haswell tuned for znver4 | 346 | 614 | 1,291 | 68,582 | 67,279 | 346 |
| Default | 594 | 1,122 | 2,605 | 284,451 | 281,834 | 309 |
| Static | 597 | 1,124 | 2,601 | 300,907 | 298,292 | 314 |

All changed files passed the Rust release [value-flow check](regalloc_check.md)
with assembly identical to the unchecked run. We compared all Haswell changes with Python.
For default and static we shuffled the sorted changed filenames with Python’s `random.Random`
(seeds 77002 and 77003), took 300 each and added the 20 files with the most folded calls
in each mode, excluding duplicates. Every comparison matched byte for byte.

## Operation properties

Five rotating rounds on CPU 7 compared dist builds against the compiler at
`e06fc059e`. Both sides emitted static assembly for Haswell tuned for znver4.
Each slot had its own executable, including the second copy of the base.
Numbers are changes in median user cycles in percent. Eight excludes the
reader. The ten holdouts include both large functions and modules with
many smaller functions. Each panel has its own base and control.

| Trial | Nine | Eight | Holdouts | Reader |
| --- | ---: | ---: | ---: | ---: |
| Property panel, same binary | −0.05 | −0.12 | −0.26 | +0.02 |
| I, inline properties in 104-byte operation slots | −1.03 | −0.85 | −1.01 | −1.37 |
| V, 56-byte operations and separate 48-byte rows | −2.16 | −0.72 | −0.82 | −4.31 |
| W, separate rows padded to 64 bytes | −1.71 | −0.70 | −0.64 | −3.12 |
| Pool panel, same binary | −0.04 | +0.03 | +0.01 | −0.01 |
| V again | −2.05 | −0.54 | −0.47 | −4.10 |
| S1, V with shared field storage | −2.56 | −0.70 | −0.62 | −5.12 |
| S2, V with shared constraint storage | −1.90 | −0.89 | −0.76 | −3.19 |
| S3, V with both pools | −2.09 | −0.75 | −0.67 | −3.89 |

The earlier box experiment used the same compiler before the documentation
commit. Aligning each property box to 64 bytes cost 0.99% on the nine,
0.15% on the eight and 0.12% on the holdouts. The inline version saved
0.96%, 0.79% and 0.83% respectively. Each layout in both experiments
preserved assembly, stderr and status on 25 standard inputs, 300 random
corpus files and the ten holdouts.

V kept the operation row small and cut the reader's requested peak from
820.21 to 813.40 MB. W removed cache-line straddling but increased that
peak to 821.79 MB. I was competitive outside the reader but gave up
most of V's reader gain. We kept V alone.

S1 saved another 0.17 and 0.15 percentage points over V on the eight
and the holdouts. V itself moved by 0.18 and 0.35 points between panels.
Most of S1's gain came from the reader. It trailed V on short launches
and needed unsafe code to manage page ownership in the prototype.
S2 and S3 raised the reader's requested peak to 825.11 and 825.45 MB.
Reusing released ranges would matter particularly for constraints.

The pools left holes after growth, replacement and erasure. Of issued
slots on pages still held at allocation and emission, the following
percentages were unused. Fully freed pages and unissued tails are excluded.
The combined build had the same shares as the separate pools.

| Inputs | Fields at allocation | Fields at emission | Constraints at allocation | Constraints at emission |
| --- | ---: | ---: | ---: | ---: |
| Nine | 24.70 | 37.67 | 56.39 | 73.43 |
| Eight | 35.97 | 41.48 | 62.72 | 77.50 |
| Holdouts | 37.95 | 44.99 | 61.38 | 78.43 |
| Reader | 1.41 | 30.72 | 42.01 | 61.57 |

### Final V against e06fc059e

At `be0f3aac7` the dialect supplies the property type. Five rounds used
the same method with separate copies of the base for the A/A control.
The short inputs used eight launches each per round. All changes are
percentages relative to the base. Load waits use D6:A2 and L2 misses
use the difference between demand fills and local L2 fills.

| Inputs | Cycles | A/A cycles | Load waits | L2 misses |
| --- | ---: | ---: | ---: | ---: |
| Nine | −2.211 | −0.200 | −4.294 | −5.799 |
| Eight | −0.997 | −0.174 | −1.366 | −5.267 |
| Holdouts | −0.876 | −0.270 | −1.052 | −4.614 |
| Reader | −3.985 | −0.237 | −6.431 | −6.243 |
| 15 small | −0.563 | −0.671 | −0.511 | −0.093 |
| Minimal | +0.728 | −0.120 | +0.465 | +1.092 |

Taking each file's median of eight launches first gave −0.624% on the
small files and +0.267% on minimal. Allocations across the nine fell
from 353.19 to 350.32 million. The reader's requested peak fell from
820.21 to 813.40 MB and median resident peak from 869.30 to 852.98 MiB.

Two holdouts exceeded 1% growth in an initial test without large pages.
The repeats below give minimum, median and maximum resident KiB in 16
alternating pairs per setting, with three pairs for the last setting.

| Input | Setting | Base | V | Median change |
| --- | --- | ---: | ---: | ---: |
| 07c99052 | Built in | 144992 / 149562 / 153552 | 149432 / 151554 / 153732 | +1.33% |
| 07c99052 | No large pages | 126108 / 132534 / 135052 | 126124 / 134630 / 135504 | +1.58% |
| 07c99052 | No large pages or decay | 163364 / 163424 / 163824 | 159184 / 159444 / 159844 | −2.44% |
| d4f7eed6 | Built in | 77960 / 78600 / 78780 | 78328 / 78580 / 78996 | −0.03% |
| d4f7eed6 | No large pages | 65296 / 65752 / 66112 | 65816 / 66440 / 66888 | +1.05% |
| d4f7eed6 | No large pages or decay | 65388 / 65816 / 65988 | 65480 / 66084 / 66328 | +0.41% |

We accepted 07c99052 because requested peak fell 0.11% and resident peak
fell with pages and decay off. The built-in allocator reached the upper
band (at least 150000 KiB) in 4 of 16 base runs and 12 of 16 V runs.
The maxima were only 180 KiB apart. The frequency changed, unlike the
earlier builder trial where the parent never reached ceval's upper band.
For d4f7eed6 the requested peak rose 0.28% and both the built-in and
decay-off controls stayed within 1%. No allocator settings changed in code.

On 1bd95cf0 the requested increase from 6.552 to 6.798 MB is real.
At the allocation peak both vectors had grown to 16,384 slots for 8,328
issued IDs and 5,801 live operations. The extra 32 bytes per reserved
slot less 48 bytes per eliminated live box account for 245,840 of
246,200 extra bytes. Neither vector was resizing at the peak. Resident
usage was essentially unchanged (−0.07% built in, +0.20% without large pages).

All three code commits matched the base on the 335 inputs. The final
release matched assembly, stderr and exit status on 14,476 corpus files
in each of three modes. Haswell tuned for znver4 retained 12 refusals.
Default and static compiled all files. The 300-file sample also matched
with `--check-regalloc` enabled.

## MIR storage at allocator entry

At `4a2fcf949`, five alternating dist rounds on one core compared static
assembly for Haswell tuned for znver4. Copying live operations, operands
and values in program order before allocation saved 1.95% of user cycles
on nine inputs. Keeping the old ID order instead cost 0.48%. Moving that
monotone copy to the end of selection cost 0.66%, with no downstream gain
even excluding the copy. In the earlier round, freeing generic payloads
alone cost 0.17% and cut the reader's requested peak from 820 to 789 MB.
Both allocator-entry copies reached 718 MB. Program order brought the
reader's resident peak from 866 to 788 MiB.

Copying only functions with at least 4,096 operations saved 2.18% on the
nine, 4.74% on the reader and 0.46% without it. Only 473 of 14,476 corpus
files reached that size. Ten large holdouts saved 0.11% overall, 0.29%
on the six that crossed the threshold. All variants matched the reference
assembly on the fixed and sampled inputs. We left the copy out because
renumbering live IDs mid-pipeline puts ordering decisions at risk for a
gain concentrated in one input. Revisit if large functions prove common.

## Instruction selection after the allocator changes

The dist builds use Haswell tuned for znver4, static relocation and assembly
output. Each row gives the change in user instructions from its parent on
the nine inputs, 15 small files and a minimal function. The selection column
uses the 22 timers in [pass costs](pass_costs.md). The other columns cover
the whole process with timers off. All 25 assemblies matched at every step.

| Change | Selection, nine | Whole, nine | Small | Minimal |
| --- | ---: | ---: | ---: | ---: |
| Compare State directly | −2.992% | −0.991% | −0.390% | −0.017% |
| Scalar splats and in-range integers | −1.297% | −0.394% | −0.132% | −0.002% |
| Stream vector members | −0.995% | −0.325% | −0.099% | −0.002% |
| Match VEX opcodes in table order | −0.947% | −0.290% | −0.217% | +0.006% |
| `abbf5b9b1` to `433d3ae1a` | −6.101% | −1.986% | −0.836% | −0.015% |

The nine went from 88.879 to 83.456 billion selection instructions
and from 278.463 to 272.934 billion overall. Applying each stage's
fractional saving to the sixth comparison gives about 341 ms on the nine,
68 ms from VEX alone. No quiet cycle run was made.

Median peak RSS over three alternating pairs changed by +0.90% on the
reader, −0.81% on 29fc463b, −0.21% on ceval, +0.17% on 1a09b112,
−0.77% on ecaaa and 0.00% on c3c4c4e3. The larger changes on sqlite3
(+1.35%) and 1bd95cf0 (+4.96%) became −0.44% and −0.79% without large
pages. On 9f660cf2, +6.17% became +1.50% without large pages and +0.75%
with page decay disabled as well. Requested heap peaked at 8,275,337
bytes on both builds for that file.

### Trials left out

* Borrowing machine operand names in inline lists saved 0.19% of whole
  instructions on the nine, about 34 ms at the sixth comparison's stage
  rates. With this change before the VEX lookup, 16 alternating ceval runs
  had a resident peak of 288,820 / 288,864 / 301,228 KiB (min / median / max),
  with 7 in the high group. `abbf5b9b1` had 291,476 / 291,722 / 291,976 KiB
  and none in that group. With decay off, the peak went from 314,016 KiB
  immediately before the builder change to 326,364 just after it.
  The requested peak on ceval stayed at 225.009 MB. Without the
  builder change neither binary hit the high group in 16 fresh pairs
  (medians 290,736 and 291,100 KiB). With decay off both used 314,236 KiB.
* Dense selector maps saved an estimated 20 ms on the nine but raised the
  peak on two small modules by over 6% with large pages and on one by
  1.55% without them. A broad iterator conversion of `data_inputs` saved
  only 15 ms across many callers. We kept the focused component walk.
* Appending opcode chains in place saved about 6 ms. Full sharing of rewrite
  registries would have to separate mutable per-function captures and
  policy from the rules for an estimated 25–50 ms of the 108 ms spent
  building registries. Sharing direct callee attributes could save 15–30 ms
  of 64 ms, but would add a cache and still require per-site merging.
  Neither justified the extra state.

## Register allocation value-flow checking

At `c1617437b` the release compiler ran once without and once with
`--check-regalloc` on each input, writing full assembly. Times are single
runs on a shared machine. The nine inputs use Haswell tuned for znver4
and static relocation. The last rows show the slowest checked compile
and the highest checked peak RSS in each sweep.

| Input | Off (wall s) | On (wall s) | Off (MiB) | On (MiB) |
| --- | ---: | ---: | ---: | ---: |
| reader | 10.496 | 12.112 | 867.1 | 924.7 |
| 29fc463b | 4.856 | 6.293 | 255.6 | 265.3 |
| sqlite3 | 3.580 | 4.459 | 167.4 | 169.5 |
| c3c4c4e3 | 3.515 | 3.591 | 82.0 | 82.4 |
| ceval | 1.578 | 1.843 | 289.8 | 294.7 |
| 1a09b112 | 0.717 | 0.761 | 50.1 | 49.5 |
| 9f660cf2 | 0.230 | 0.247 | 44.6 | 44.6 |
| 1bd95cf0 | 0.119 | 0.126 | 43.0 | 43.2 |
| ecaaa | 0.011 | 0.013 | 34.3 | 34.5 |
| Haswell tuned for znver4 time `bb2fdd6d` | 10.402 | 12.766 | 763.9 | 745.9 |
| Haswell tuned for znver4 RSS `8156ea20` | 9.994 | 12.165 | 773.2 | 753.0 |
| Default time `8156ea20` | 6.205 | 8.066 | 490.9 | 531.0 |
| Default RSS `32429dc3` | 3.233 | 4.481 | 221.5 | 628.1 |
| Static time `f34a7e3f` | 5.869 | 8.007 | 455.5 | 479.9 |
| Static RSS `9f678945` | 3.120 | 4.379 | 222.7 | 642.2 |

Summed CPU seconds (user and system), including the 12 unchanged
feature refusals on the retargeted corpus, give the cost across files.

| Set | Off | On | Change |
| --- | ---: | ---: | ---: |
| Nine | 25.04 | 29.37 | +17.3% |
| Haswell tuned for znver4 | 1,147.50 | 1,347.83 | +17.5% |
| Default | 1,079.85 | 1,237.27 | +14.6% |
| Static | 1,070.21 | 1,227.21 | +14.7% |

### Evidence that the check reports errors

The release compiler matched `7604b19f8` with the option off and on in all 43,428
comparisons, including diagnostics and exit status. The 1,259 files that Python's
checker passed for `ae3efabfc` match as well.
The binary ran the checker twice for each of 451 functions in 12 sampled files.
On 373 single mutations across 92 functions, Rust and Python agreed on every
diagnostic and trace. Both reported 359 mutations. The other 14 swapped
commutable operands (13) or two copies of the same zero (1). Both also
reported the same wrong comparison operand in a separate 8,407-block function.

All 154 `.mi` and 292 `.t` files using `--check-regalloc` had their compiler inputs
checked. For the four `--serial-state` cases, Rust started at allocation on
Python's serial MIR and matched Python's assembly. Python also supplied the
captured MIR for the inline assembly round trip.

## Loop-entry register choices

At `ab3192bc7` a resident stops reserving its incoming register as soon
as the allocator has placed it. At `ae3efabfc` a live-in with a filled
slot declines a register clobbered before its next read. A rematerializable
value without a filled slot may keep such a register if it arrives in it.

Across the nine Haswell inputs tuned for znver4, the dist compiler retired
278,381,453,620 user instructions against 278,470,688,704 at `0890eb4bb`
(−0.032%). We ran each compiler once per input with static relocation,
assembly output and pass timers off. The changes ranged from −0.060%
on sqlite3 to −0.006% on 1a09b112. These are counts for the compiler
itself. Generated assembly changed on five of the nine inputs.

The two allocator pins changed the following numbers of assemblies. Each pin column compares with its parent.
The net column compares with `0890eb4bb`. Every net change includes instruction changes.

| Mode | `ab3192bc7` | `ae3efabfc` | Net | Net with `!prof` | Random sample | Sample with `!prof` | Extra with `!prof` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Haswell tuned for znver4 | 2,710 | 3,171 | 3,070 | 2,232 | 1,000 | 732 | 0 |
| Default | 2,701 | 3,179 | 3,073 | 2,230 | 100 | 66 | 34 |
| Static | 2,548 | 3,077 | 2,962 | 2,156 | 100 | 75 | 25 |

For each mode we shuffled the sorted list of net changes with Python's `random.Random`
(seeds 70001, 70002 and 70003 in table order), took the sample and added files with
`!prof` in shuffle order to cover at least 100 such files. Every sampled and extra
file passed Python's `--check-regalloc` value-flow check and matched the Rust release
assembly byte for byte. None reached the 300-second Python timeout. On three sample
files per mode Python's assembly also matched with the checker off.

## Register allocation and long use lists

The reader, 29fc463b, sqlite3, ceval and c3c4c4e3 accounted for 97% of
allocator time across nine inputs in the sixth comparison with llc.
On those five inputs at `1305eb3b7` we identified the phase for 99.5% of
instruction samples in `x86_allocate_registers`. The prelude and analyses took 43.8%, including
16.2% in flow summaries and 9.7% in call reload analysis. The block walk
took 31.4%, including 7.4% for seeding the block and 17.7% for
`allocate_block`. Reconciliation took 9.4%, boundary simplification 7.7%,
and the rest went to cleanup, deferred spills and late folds. Stack SSA,
edge moves, stack coloring and full verification are timed separately.

The 4096-field reader shares its protocol pointer across field paths.
One entry argument had 36,871 uses. Replacing 36,868 of them took
503 million comparisons, often finding the use near the front after a
long reverse scan. In the writer, hits were usually near the end. The reverse
scan took only 115,000 comparisons for 49,159 replacements. Testing eight IDs at a
time keeps the reverse search and the order of surviving uses. Deferring
the edits would have to account for reads of the list between replacements,
including 12,273 such queries in the writer.

Three independent experiments stayed out. Avoiding three state clones
saved 0.30% of allocator instructions across nine inputs but cost ceval
0.84%. Short inline operand, result and constraint buffers saved 0.17%,
and lazy register candidate order saved 0.05%.

### Search and register ownership

Dist user instructions, Haswell tuned for znver4, static relocation,
jemalloc transparent huge pages enabled. The first two rows give the
change from each commit's parent. Allocator counts bracket `x86_allocate_registers`,
and total counts cover a separate run with timers off. For each of the
15 small inputs and the minimal function the count is the median of five
runs. The nine larger inputs ran once each.

| Change | Nine, allocator | Nine, total | Small, allocator | Small, total | Minimal, allocator | Minimal, total |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Chunked search | −3.678% | −1.013% | +0.011% | +0.00055% | +0.015% | −0.003% |
| Dense unit owners and direct bit iteration | −2.896% | −0.727% | −5.011% | −0.745% | −4.331% | −0.264% |
| Both against `1305eb3b7` | −6.468% | −1.732% | −5.000% | −0.744% | −4.317% | −0.267% |

The unit array has 318 entries and lives only during allocation of the
current block. The saved entry and exit states do not contain it.

Replacing the origin hash map with a dense value-ID table saved a further
0.572% in allocation and 0.152% overall on the nine, but raised peak RSS
on some inputs. In three alternating pairs, median peak RSS in KiB rose
from 38,084 to 40,172 on 9f660cf2 (+5.48%), 154,960 to 157,104 on sqlite3
(+1.38%) and 37,788 to 38,196 on 1bd95cf0 (+1.08%). The reader went from
895,540 to 874,624 (−2.34%). The hash map stays.

In a further trial with the dense origin table, initializing the block
state in the caller instead of returning it from `seed_state` saved 0.063%
of allocator instructions and 0.0006% overall on the nine. We kept the
existing return value.

Cycles were measured later on the quiet machine, in five alternating pairs
of `1305eb3b7` and the code of `f8149ee97` on CPU 7 with the pass timers on.
Each entry is the ratio of the medians. All assembly matched.

| Input | Allocator cycles | All timed passes |
| --- | ---: | ---: |
| reader | −6.73% | −2.30% |
| 29fc463b | −3.14% | −0.89% |
| sqlite3 | −3.17% | −0.77% |
| ceval | −1.44% | −0.37% |
| c3c4c4e3 | −2.25% | −0.60% |
| Nine | −4.69% | −1.37% |

Over the five pairs, summed over the nine inputs, the allocator saved 4.48% to 4.87% and all passes 1.27% to
1.45%. The allocator waited for loads in 46.5% of its cycles on the five
larger inputs at `1305eb3b7` (reader 59.3%, ceval 45.1%, the others 23% to
36%) and in 47.5% after the change, which removed work but few of the waits.

## Generic MIR phase verification

At `5dbdee42b` the driver checks cumulative legalization guarantees before
selection in release builds. Dist user instructions on CPU 7 with Haswell
tuned for znver4, static relocation and transparent huge pages enabled
were measured in alternating runs. The check column compares against the
same revision with only the extra preselection walk disabled. The last
column compares against `0414fbaa9`.

| Inputs | Baseline | Walk disabled | Walk enabled | Check | Whole pin |
| --- | ---: | ---: | ---: | ---: | ---: |
| Nine | 283,298,555,077 | 282,920,906,504 | 283,345,485,759 | +0.1501% | +0.0166% |
| 15 small | 326,159,299 | 326,055,030 | 326,317,577 | +0.0805% | +0.0485% |
| Minimal | 5,213,541 | 5,213,954 | 5,214,599 | +0.0124% | +0.0203% |

Totals sum per-input medians over four rounds for the nine and 64 for the
small files and minimal function. The largest cost of the check was
+0.2049% on the reader. All assembly matched. In two rounds on the quiet
machine the check cost +0.07% of cycles on the nine, while two runs of the
identical binary differed by 0.18%: its cost in time is below what the
measurement resolves.

## X86 vector rewrite registries

At `987678b5b` the two registries around wide bitcast lowering run to
a fixpoint. Across the nine comparison inputs the dist build executed
283,290,903,404 user instructions, down 0.0704% from 283,490,392,039
at `554ef0727` (the same code as `56e0bfcd2`). Both builds used the
default transparent huge pages setting on CPU 7 with Haswell tuned
for znver4 and static relocation. All nine assembly files matched.

## Allocator tables with transparent huge pages

At `ff7dc4279` the boundary cleanup numbers its parameters once. A scratch
comparison against the old maps found the same ordered replacements on
the nine comparison inputs and 350 corpus runs. At `554ef0727` the first
flow suffix supplies the entry summary and exit summaries use dense rows.

Over five alternating dist rounds on CPU 7 with transparent huge pages
enabled, boundary cleanup reduced the sum of whole-run cycles by 1.84%
and the flow change saved a further 1.23% (median paired changes).
Together they saved 5.30% on the reader, 2.22% on `29fc463b`, 0.94% on
ceval, 0.60% on `c3c4c4e3` and 1.19% on SQLite, 3.10% in total.
All five inputs were compiled for Haswell tuned for znver4 with static
relocation. All 75 assemblies matched the baseline.

## Memory with transparent huge pages

`31b51c03d` against `_RJEM_MALLOC_CONF=thp:default,metadata_thp:disabled`, the same
dist binary at `554ef0727`, CPU 7, medians of three alternating pairs (five runs for the
peaks of the four smallest). This machine's kernel setting is `madvise`. All assemblies matched.
Cycles are user cycles only; the wall time also has the page faults saved in the kernel.

| Input | Peak RSS, MiB | Change | User cycles | Wall time |
|---|---:|---:|---:|---:|
| reader | 827.8 -> 882.5 | +6.6% | -6.2% | -8.8% |
| ceval | 254.1 -> 292.0 | +14.9% | -2.6% | -5.3% |
| `29fc463b` | 229.8 -> 251.3 | +9.4% | -2.4% | -3.6% |
| SQLite | 135.4 -> 155.4 | +14.8% | -1.2% | -1.8% |
| `c3c4c4e3` | 61.8 -> 75.2 | +21.7% | -0.4% | -0.6% |
| `1a09b112` | 37.7 -> 44.1 | +17.0% | -0.5% | -0.7% |
| `9f660cf2` | 32.8 -> 42.6 | +29.9% | -0.6% | -0.9% |
| `1bd95cf0` | 30.3 -> 40.2 | +32.7% | -0.6% | -1.1% |
| `ecaaa` | 23.6 -> 32.0 | +35.6% | -5.7% | -8.6% |
| one small function | 20.8 -> 30.0 | +44.2% | -13.0% | -9.8% |

The default stays on since the time saved is worth the memory. Modules of several GB have
not been measured. README.md gives the setting that turns it off.

## Parsing and assembly

Five alternating dist pairs per input, Haswell tuned for znver4, static
relocation. Sums of nine file medians against `7cc8d1192` gave parsing
1181.5 to 1118.3 ms and emission 786.0 to 572.1 ms.
Total user instructions changed by -1.903% and cycles by -1.225%.

- **3 and 7. Templates and operands.** `9546fdd94` reuses buffers for
  ordered substitutions and integers, and borrows register spellings.
- **4. Scanner.** `a9a6a7b27` scans ASCII runs and records the word
  boundary while recognizing labels. Tokens, positions and errors matched
  on 1,580 inputs and 52,140 mutations and truncations.
- **8. High-byte registers.** `cbf04add7` keeps up to four registers inline.
- **2. Branch targets.** `9829b1708` reads the outgoing edges on demand.
  With all four changes the bytes emitted per operation matched the baseline
  for 2,025,363 operations in each of the AT&T and Intel syntax runs.

The next five-pair comparison against `0e1e8b792` used the same nine inputs.
Parsing took 1,049.5 ms against 1,118.3 ms. User instructions fell 0.79% and
cycles 0.44%. On 1,189 additional parser cases the output, first diagnostic,
location and exit status matched (1,105 refusals and 84 successes). Counts
below are from the [original timer comparison](pass_costs.md).

- **1. Attribute group users.** For 201 definitions the parser visited
  22,365,215 instruction slots to check 18,959 calls. `88c8a8a37` indexes
  users in global, function and call slot order. Native edits keep the full
  scan. `cf54f04a6` also handles extensions before the first reference.
- **6. Instruction forms.** `cf54f04a6` reuses the checked form for one
  instruction during initial operand assignment and verification (originally
  4,112,045 queries). The first check stays at its original operand.
- **9. Primitive types.** `ed9b60cc9` accepts the type table's 17 fixed
  handles directly. All others keep their structure and ownership checks.
- **10. Swift error values.** `ca83768b3` tracks `swifterror` conservatively
  alongside `inalloca`. Calls and stores keep the full check even in its
  absence because the walk can report other errors there.
- **5. Unwind rows.** `e3484892d` indexes reachable blocks in reverse
  postorder and fills one effect buffer after frame convergence. Saved
  locations in each row use a fixed array. Across the three corpus modes
  the two implementations agreed on 39,418,452 block entry states,
  98,033,895 rows (including unchanged ones) and 6,484,810 directives.
  Against `8633ce7f5`, five alternating dist pairs per input reduced total
  emission on the nine inputs from 571.9 to 511.2 ms, user instructions by
  0.37% and cycles by 0.75%. Requested heap peaks stayed at 838.075 MB on
  the reader and 261.845 MB on ceval.

## LLVM reader construction

At `342b4220b`, five alternating dist pairs per input against `9efba8f40`
(Haswell tuned for znver4, static) reduced the sum of the nine file medians
for parsing and shrinking from 1,232.7 to 1,055.7 ms. Whole-run instructions
fell 0.38%, cycles rose 0.64% on the shared machine.

- `3131b4562` gives consecutive local numbers a dense table. Gaps and
  byte names still use the map. `2cad5e57a` classifies forward references by
  instruction position. Both position tests agreed with the old sets on
  3,362,705 operands, including 390,229 forward references.
- `70278e17a` reuses a validated view of the input when available.
  Token spans and diagnostics matched on 2,689 originals and 88,737 variants.
- `b0818e4eb` reads flag attributes directly after lookahead. The
  attribute results and cursor positions agreed at 869,515 reads.
- `342b4220b` stores canonical 32-bit numeric operand slots directly and
  lists direct callees for inference. The ordered linking trace, use lists
  before and after explicit permutations and after upgrades, inferred
  signatures, printed modules and errors agreed on 6,423 inputs.

In 11 further pairs on CPU 7 with its sibling nearly idle, median paired
whole-run cycles fell 0.20% on ceval, 0.53% on 29fc463b and 0.59% on the
reader. On the reader, parsing saved 87.3 ms and later passes took 20.3 ms
more. The scheduling penalty fell from 41.8 to 2.8 million cycles when both
parsers ran in one binary with the same backend, consistent with code layout.

The reader's requested heap peak during parsing fell from 228.8 to 193.0 MB.
Both versions retained 86,520,456 bytes after shrinking and peaked at
838,076,233 bytes during register allocation in the counted build. Full-run
peak RSS rose by 14.7 MiB in the pinned pairs. With jemalloc decay disabled,
the difference fell to 0.52 MiB over five pairs, but absolute peaks
rose from roughly 934 and 949 MiB to 1,173 MiB each.
The jemalloc build now requests transparent huge pages for data and metadata.
The dirty and muzzy page decay settings remain at their defaults.

Two measured alternatives were left out.

- **6. Early linking.** Requiring a whole function of simple fixed-type
  local operands, allowing returns and delaying block uses, left just 1 of
  1,645,385 operands on the nine inputs and 14 of 1,300,696 on the 350
  corpus runs. Even the initial eligible runs covered only 7 and 86 operands.
- **7. Verification by construction.** Fixed simple forms covered 613,081
  operands on the nine. Omitting the final operand checks on all 631,648
  simple-form operands in a scratch build saved 7.8 ms inside verification
  before accounting for tracking and invalidating proofs. Keep the full check.

## Passes

On ceval with Haswell tuned for znver4 and static relocation, batching LSR checks
(`a61f68366`) reduced dist instructions by 14.06%. Median peak RSS in 11 more
alternating pairs rose from 333,300 to 344,288 KiB (+3.30%). The requested heap
peak was 261.845 MB in register allocation with either path in a single metered
build. The LSR peak stayed at 13.690 MB and allocations fell from 3,334,648 to
2,303,083. With jemalloc decay disabled for diagnosis, RSS fell from 386,136 to
379,104 KiB over four pairs. The evidence points to less time for decay before
the peak. Decay settings are unchanged. The reader had identical requested
peaks (844.367 MB) and allocation counts (157,957,022) on both paths.
With the sibling-demand filter (`52e97c860`), reader RSS rose 1.21% while
requested peaks stayed at 424.431 MB in placement and 844.367 MB overall.

The ranks below refer to the nine-input pass comparison after the pressure scheduler
change (`pass_costs.md` describes the mapping). The counts refer to that build.

- **1. LSR verification.** Check the function at entry and exit of each nonempty
  PHI-edge preparation call. Debug builds and explicit verification check each edit.
  Failed batches roll back and replay the checked edits in order.
- **2. Placement CSE.** Use structural keys, comparing properties on a hash hit.
  An oracle compared the old and new equivalence classes on 1,288,507 keys across
  350 corpus runs and the nine inputs, including 4,867 operations with select hints.
- **3. Allocation scans.** On the reader, `save_block` climbed 134,234,112
  loop parent links and `later_call_reloads` inspected 335,646,769 tuples for
  32,801 matches. Indexing outermost loops and reloads by block and value
  (`b7c35481d`) cut reader dist instructions by 2.49%, cycles by 2.29% and
  peak RSS by 0.51%. Requested peak heap fell from 844.367 to 838.075 MB on
  the reader and stayed at 261.845 MB on ceval. Old and new queries agreed
  on the nine inputs and 350 corpus runs, including 65,976 bit-identical
  local sums. The two nonlocal experiments also matched on 50 inputs each
  (10,714 and 8,928 sums).
- **4. Placement pairs.** Of the reader's 8,394,768 pair attempts the
  sibling-demand filter skipped 8,386,064. The ordered trace of 62,050 accepted
  merges, including survivors and reoffers, matched on all nine inputs and
  350 corpus runs. Reader dist instructions fell 9.24% and cycles 6.97%.
- **5. Pointer provenance.** On ceval, 12,296 `check_inalloca_users` walks
  in strength reduction checked 6,951,378 instructions. A module flag records
  even proposed `inalloca` markers (`3637f2ccb`). Debug builds check skipped
  walks. Ceval dist instructions fell 9.73% and cycles 9.29%.
- **6. Boundary simplification.** On the reader 676,310 of 848,422 incoming
  maps had one key, 131,304 feed maps were empty and 430,293 had one key.
  Storing single entries inline (`d3d90b0e6`) preserved counts, last-use order
  and deferred replacements across all nine inputs and 350 corpus runs, with
  4,116 feed promotions during the reader worklist. Requested peaks stayed at
  838.075 MB on the reader and 261.845 MB on ceval. In 11 alternating dist
  pairs, reader median cycles fell from 65.887 to 64.681 billion (1.83%,
  faster in 9 pairs), peak RSS fell 5.86% and SQLite median cycles fell 0.39%.
  Separate profiles with `simplify_boundary_parameters` kept out of line
  estimated 6.10 to 4.80 billion cycles there on the reader and 490 to 404
  million on SQLite (means of two runs per build).
- **7. Pressure analysis.** Checking `through` for duplicates took 247 of
  3,538 allocator samples on ceval. The liveness sets and scheduler bitsets
  already supply unique values (`9ee1df94a`). Debug builds check that premise.
  Ceval dist instructions fell 8.30% and cycles 5.61%.
- **8. Beam copies.** Left out. Two redundant copies accounted for 253 of 3,447
  search samples on `c3c4c4e3`, at most 21 ms.
- **Pressure scheduling.** `58ed3234e` shares liveness, skips blocks with
  one legal order and builds adjacency problems only for separated pairs. Search
  evaluates the baseline once and updates ready sets only for surviving states,
  preserving reverse trial order, exact ties and budgets. Dist user instructions
  fell 8.18% across the seven inputs and 5.00% across the 15 small inputs with
  Haswell tuned for znver4 and static relocation (sums of paired-run medians).

## Checks and measurements at earlier pins

At `7a3af7f30`, the
old and new allocator lookahead agreed at every block entry, exit and suffix position
on seeds 7186–7188, 7189 static and seven Haswell inputs tuned for znver4 after
converting block positions to distances from the query. At `ca884c9d9`, seeds 7174–7176 and 7177 static also
matched with `LLPARSE_VERIFY_EACH=1`. All 1000 files of seed 7048 matched at `caf1b9e9`.

At `8ad592d45`, forcing `LLPARSE_VERIFY_EACH=1` on all 14,476 retargeted files also gave identical results.

With the first register code deciding the class, all 500 debug asm cases
(seed 7269) matched llc 23 without refusals. For `Qm` with RAX, RBX, RCX and RDX
clobbered, llc can fall back to memory while Python and Rust refuse the input.

With the Q and R constraints, all 1,000 debug asm cases (seed 7264) matched
llc 23 without refusals. The checker passed with all four combinations of
llc and Rust compiling the functions and their caller.

After removing private edge blocks, the allocator fuzzer matched llc 23 on
all 8,000 debug cases (seed 7256) and 1,000 dist cases (seed 7257) with Haswell
tuned for znver4. Neither side refused a case. Across the nine inputs with
static relocation, dist instructions fell by 2.43% in register allocation
and 0.62% overall relative to `ca0d23646`. The 15 small files used 0.24%
fewer instructions overall and the minimal function used 0.22% more.

At `431c6733c`, the allocator fuzzer (seed 7255, Haswell tuned for znver4)
matched llc 23 on all 4,000 debug cases and 1,000 dist cases
(1,000 and 250 per generator respectively). Neither side
refused a case. Checking the register returned by removal in release cost
0.006% in dist instructions across the nine inputs compared with checking
only in debug builds. The loop-header and live-out assertions run in debug.

Across nine Haswell inputs tuned for znver4 with static relocation, the four
selection changes through `ba29fb03e` reduced dist instructions in selection
by 3.48% and overall by 1.23% relative to `adb7561d3`. The lookahead change
at `e72aef107` reduced allocation instructions by a further 1.18% (ceval
3.33%, sqlite3 1.02%, reader 0.98%). Together they saved 1.52% overall
and 0.99% on the 15 small inputs. On the nine inputs and 350 samples from seeds 7246–7249,
the definition-order comparison matched all 40,480 walks, including order
within each block. The printed `regalloc.flow` matched before and after
the lookahead change. Moving and copying cursor hints cost about 0.05%
of total instructions, so the cursor API is unchanged.

The allocator changes through `f2b023c48` reduced dist user instructions by 2.72% over nine
Haswell inputs tuned for znver4 with static relocation, relative to `dd08fe145`. Allocation alone
used 7.95% fewer instructions (ceval 14.55%, sqlite3 8.00%, reader 4.35%). On those nine inputs
and the 350 corpus samples from seeds 7242–7245, a scratch build compared the pressure peaks and their
locations, ordered live-ins and live-outs, loop calls and clobbers, and spill-slot costs
against the old computations. All matched, including the bits of all 6,166 cost queries.

On the 4096-field reader with Haswell tuned for znver4 and static relocation, six
interleaved dist runs per version gave median peak RSS of 1,051 MiB at `5a94a563b`,
1,047 MiB after unwind and 1,010 MiB after lookahead. The two changes reduced
user instructions by 1.14% and a further 0.79% respectively. Lookahead alone
reduced instructions by 13.23% on ceval and 2.62% on sqlite3 (five pairs each).

The analysis manager and verification changes reduced dist user instructions by 0.48% on
the minimal function, 1.51% across the 15 small inputs and 1.68% on the 4096-field reader
with Haswell tuned for znver4. Release builds still run full verification after allocation.
At `f43f55f81`, keeping or discarding local SSA names gave identical results in all three modes. Compared with `866b0bc6c`, only the 25 files with block
addresses changed in each run. Only the `.LBA` labels changed, and all 75 assemblies match Python.

For sum trees, all 89 CPU entries in `FLOAT_PORTS` matched Python. All 22,320 generated
functions matched Python across Haswell tuned for znver4, default x86-64, znver4,
Skylake and Haswell. Assembly changed from `59b6d361f` for 8,630 of them, all with
`reassoc`. A separate loop that exceeded the recurrence walk limit before a second
chain also matched. Against llc 23, all 3,082,240 strict lane comparisons matched
bit for bit. Of 9,246,720 comparisons in total, 2,148,499 differed with reassociation
allowed. Both results stayed within the contraction tests' rounding bound.

For floating-point min/max, 21,120 generated functions matched Python across Haswell
tuned for znver4, default x86-64 and znver4. Of 34,897,920 output lanes compared
with llc 23, 30,951,998 matched bit for bit. Differences included 1,149,612 NaN
representations, 13,408 zero signs under LLVM issue 174730, 48,632 zero signs with
`nsz`, and 2,661,382 inputs excluded by `nnan` or `ninf`. In the other 72,888 lanes,
llc gave a numeric operand the wrong sign when the other operand was a NaN in
`minimumnum` or `maximumnum`. Rust and Python gave the number with its original sign.

The contraction pin changed the same 202 files in each run compared with `711423822`.
All 606 changed outputs matched Python exactly.

For the floating-point contraction and reduction pin, 5,184 generated functions matched
Python across Haswell tuned for znver4, default x86-64 and znver4. Against llc 23,
all 172,800 strict executions matched bit for bit. Of 331,776 executions in total,
31,170 differed with contraction or reassociation allowed. Both results were within
the rounding bound based on the operation count and absolute terms of a long double reference.

For the vector pins compared with `d904365c2`, assembly changed for 132 files on Haswell tuned for znver4 and
134 files each with default and static relocation. All 400 changed outputs match Python exactly.

The three loop pins changed no assembly in the generated reader either. Release results
from `3259d409f` to `4410b1d52` on the Haswell thrift reader, with the SHA-256 prefix of each output:

| Fields | Instructions (billions) | User seconds | Peak RSS (KiB) | SHA-256 |
| ---: | ---: | ---: | ---: | --- |
| 1,024 | 53.07 → 41.77 | 4.36 → 3.75 | 460,112 → 450,140 | `e3482709` |
| 2,048 | 154.95 → 102.67 | 12.96 → 9.15 | 1,068,372 → 850,404 | `b4f45de1` |
| 4,096 | 517.15 → 281.79 | 45.18 → 25.93 | 3,074,848 → 2,032,880 | `8d85bb77` |

At 4,096 fields the live heap peaks at 2,278 MB in LLVM-to-MIR conversion. Loop scopes in
branch probability estimation account for 1,609 MB in cached sets and vectors.

The shared branch probability index replaces those sets and vectors. With the switch,
boundary parameter, tail duplication and edge read changes, the dist build measured
the following on the same reader from `ab0554b20` to `dac47346e`. All three hashes stayed the same.

| Fields | Instructions (billions) | User seconds | Peak RSS (KiB) |
| ---: | ---: | ---: | ---: |
| 1,024 | 40.19 → 36.24 | 3.45 → 3.29 | 436,232 → 451,056 |
| 2,048 | 99.77 → 83.99 | 8.22 → 8.32 | 815,340 → 840,768 |
| 4,096 | 277.51 → 214.05 | 23.39 → 21.62 | 2,020,676 → 1,623,980 |

Stopping at the removed use and removing merged blocks in batches (`8987b9740` to
`9ba99ad2b`) preserved the reader assembly. Median dist instructions over five runs
fell from 84.01 to 75.32 billion at 2,048 fields and from 214.05 to 179.23 billion
at 4,096. The cycle counts varied widely under shared load. For 50 corpus files,
instructions fell 0.146% on Haswell tuned for znver4 and 0.126% with the original targets.

On the Haswell reader, LLVM 23.1.0 llc at `-O3` and both dist builds ran on CPU 7
with its SMT sibling idle (0% median activity, 0.139% maximum). Each size had one warmup per compiler followed by five
runs in alternating order, all writing assembly to /dev/null. Each cell gives the
median and the minimum–maximum range. Cycles are user cycles.

| Fields | Compiler | User s | Wall s | Cycles (billions) | Peak RSS (KiB) | Page faults |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 2,048 | llc 23 | 2.15 (2.15–2.17) | 2.21 (2.21–2.22) | 12.12 (12.07–12.12) | 270,524 (270,468–272,824) | 76,819 (76,813–76,823) |
| 2,048 | `8987b9740` | 7.02 (6.99–7.06) | 7.41 (7.40–7.46) | 39.76 (39.67–40.03) | 844,884 (837,648–852,456) | 542,011 (523,019–556,151) |
| 2,048 | `9ba99ad2b` | 6.82 (6.76–6.82) | 7.20 (7.17–7.21) | 38.56 (38.44–38.60) | 846,672 (837,400–852,472) | 535,033 (534,439–549,002) |
| 4,096 | llc 23 | 7.04 (6.97–7.06) | 7.18 (7.11–7.19) | 39.64 (39.27–39.68) | 468,032 (465,676–468,236) | 180,815 (174,542–181,162) |
| 4,096 | `8987b9740` | 17.81 (17.77–17.99) | 18.71 (18.70–18.88) | 100.92 (100.74–101.81) | 1,647,712 (1,643,376–1,652,964) | 1,237,420 (1,194,983–1,263,810) |
| 4,096 | `9ba99ad2b` | 16.96 (16.89–17.03) | 17.86 (17.81–17.92) | 96.22 (95.90–96.52) | 1,642,032 (1,623,756–1,658,104) | 1,211,780 (1,180,257–1,255,483) |

At `6c01664e7`, the generated math cases gave 8,576 exact assemblies and 2,064 shared
refusals across Haswell tuned for znver4, x86-64, znver4 and static Haswell. LLVM 23
crashed compiling 74 cases. The other 8,502 ran against llc. Differences included
NaN representations, signed zeros and vector frexp exponents. For the affected
frexp shapes all 3,536 Rust lane results matched libm.

After late expansion of x86_fp80 lanes, all 576 vector min/max functions matched
Python. In 124,704 comparisons with llc, only NaN representations and zero signs
under `nsz` differed. Both compilers still reject all 48 vector x86_fp80
`llvm.is.fpclass` cases in the matrix.

For the vector pins, all 5,120 generated shuffles and 10,240 address-vector comparisons matched
Python on Haswell tuned for znver4, x86-64, Haswell and znver4. All 798 shuffles run against
LLVM 23 agreed on the defined lanes. Two more bfloat shuffles crashed llc during compilation.

At `d904365c2`, with pseudo probes, all 1,882 assembly comparisons against Python were exact across Haswell
tuned for znver4, default and static, each with and without function sections. The sample used
300 C and C++ inputs plus 13 or 14 ThinLTO modules per configuration. All 1,881 MIR comparisons
at transfer, selection and layout had identical probe fields and descriptor payloads.
After the one-byte name fix, all 1,882 strict descriptor comparisons with LLVM 23 pass.

Sharing opcode masks, initializing names on demand and generating the SIMD rewrite lists
reduced the instructions for a minimal function from 22.60 M to 5.72 M in release and
from 19.29 M to 5.23 M in dist. An empty module still takes 2.18 M and 1.95 M respectively.
With Haswell tuned for znver4, dist instructions fell 36.0% over 15 small files and 0.20%
over the full 50-file sample.
