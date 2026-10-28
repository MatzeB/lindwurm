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
  for some, then by `cg_test.py` and by `llc -O2 -relocation-model=pic`
  (`-O3` since 2026-10-28, the entry of that day). clang and llc were
  LLVM 21.1.8 from the dev shell's PATH until 2026-10-28; from 2026-10-29
  they come from bench.py's `--toolchain`, by default the flake's LLVM
  23.1.0, and an entry names it (doc/bench.md, "Toolchain"). All
  produce the suite's reference output. Until 2026-09-26 these were 14
  (`BenchmarkGame/nsieve-bits`, `recursive`; `Shootout/ackermann`, `fib2`,
  `hello`, `nestedloop`, `sieve`, `strcat`; `Shootout-C++/ackermann`,
  `fibo`, `hello`, `nestedloop`, `random`, `sumcol`); since then the
  toml times larger variants of the short ones and only checks the
  shortest, and it has 29 programs. Later on 2026-09-26 the larger strcats
  and sumcol became `skipped`: they spend 67-94% of their cycles in libc
  and libstdc++, and the set times 20 entries. Later still it grew to 68
  programs, 42 of them timed (the entry "37 more benchmarks" below).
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


## 2026-10-28: 64-bit immediates kept for tied loop reads where the loop has room

The XXH64 task: zstd/ref executed 660.6M `movabs` against llc's 151.0M.
`ZSTD_XXH64_update` and `ZSTD_XXH64` rebuilt PRIME64_2 in front of each
folded `imulq (mem),%reg`, since a tied read never made a constant worth
keeping in a register (`_reads_in_place()`) and `MOV64ri` is no cheaper
to rebuild than to copy by instruction count. llc keeps both primes in
registers. The instruction counts are the same either way; the
difference is ten bytes against three per lane. Branch
`claude_3_movabs_xxh` on main `4a4c4fd2`:

- `8f9cda6f` commutes a tied operand that lives on with a rebuilt constant
  (the constant becomes the overwritten operand);
- `fec42b99` counts a tied read of a value whose copy is cheaper
  (`copy_cheaper`, x86: `MOV64ri`) as a read in place ("fix" below);
- `b226b76d` no commuting with an ARBITRARY operand for its rebuild:
  fix failed 403.gcc with an assertion in `rematerialize()`, where a
  landing pad's unwinder value came to be the overwritten operand;
- `9a889407` only where the loop's peak demand leaves the bank a register;
- `ec171560` does not count values that live through the outermost loop
  unread (callee-saved registers, later code's constants) in that peak;
- `b5046172` caches a value's loop rebuild costs innermost loop first
  again ("room3", the change). ec171560 had filled them outermost first,
  and `_assign_results()` takes the first as the innermost loop:
  Ptrdist/bc +6.2M (the dispatch loop of `execute` rebuilt a GOT address
  with a `lea` per iteration), MallocBench/cfrac +1.2M, gs +74k.

Rebased onto main `4053957b` as `d2a8d020` to `19b1f367`. DynamoRIO
counts only, `--toolchain llvm23`, `--code-bytes --include-padding
--profile`, each configuration from a pinned worktree
(`~/bench_state_claude3_leads/wt/mx_*`), measured before the rebase.

```sh
B=".venv/bin/python scripts/bench.py --state ~/bench_state_claude3_leads --toolchain llvm23 \
  -e '' --profile --code-bytes --include-padding --summary-top 0 -j 12"
# zstd and sqlite3: work/run-oalbr9y5 (base, fix, llc), work/run-_vk7m6rs (room3)
$B -c base=llpc:$BASE -c fix=llpc:$FIX -c llc --external-flake zstd=$HOME/dev/zstd_bench \
  zstd/test zstd/train zstd/ref zstd/decompress MultiSource/Applications/sqlite3
# SPEC train: work/run-pjrqs6tc (fix), work/run-ps7ie_20 (room3)
$B -c base=llpc:$BASE -c room3=llpc:$ROOM3 --external-flake spec=bench_suites/spec2006redist train
# LLVM set: work/run-qo_rex3i (fix), work/run-fgv3zxvr (room3)
$B -c base=llpc:$BASE -c room3=llpc:$ROOM3 --code-size all
.venv/bin/python scripts/bench_diff.py dynamic $ST/work/run-_vk7m6rs zstd_ref \
  --a base --b room3 --top 12 --opcodes 10
```

| Workload | executed instructions base | fix | room3 | llc |
|---|---:|---:|---:|---:|
| sqlite3 | 14,303,540,891 | 0.99954 | 0.99954 | 1.00081 |
| zstd/test | 5,765,913,869 | 0.99980 | 0.99988 | 0.99956 |
| zstd/train | 17,462,938,293 | 0.99877 | 0.99945 | 0.99668 |
| zstd/ref | 50,142,823,889 | 0.99838 | 0.99900 | 1.00687 |
| zstd/decompress | 52,482,198,069 | 0.99980 | 1.00000 | 1.03811 |
| SPEC train (403.gcc integrate, 445.gobmk, 456.hmmer, 462.libquantum) | 551,877,237,202 | 0.99994 | 0.99994 | |
| LLVM set (287 workloads) | 2,278,304,377,561 | 0.99998 | 0.99997 | |

| Workload | executed bytes base | fix | room3 | llc |
|---|---:|---:|---:|---:|
| sqlite3 | 55,346,292,724 | 1.00025 | 1.00025 | 0.96546 |
| zstd/test | 23,542,528,860 | 0.99824 | 0.99842 | 0.95687 |
| zstd/train | 72,699,753,444 | 0.99092 | 0.99168 | 0.95470 |
| zstd/ref | 212,482,862,457 | 0.98655 | 0.98638 | 0.98266 |
| zstd/decompress | 239,678,659,994 | 0.97901 | 0.97828 | 1.03633 |

**`movabs` executed in zstd/ref**, by function:

| Function | base | fix | room3 | llc |
|---|---:|---:|---:|---:|
| ZSTD_XXH64_update | 193.1M | 0 | 0 | 0 |
| ZSTD_XXH64 | 122.2M | 0 | 0 | 0 |
| ZSTD_compressBlock_doubleFast_extDict_generic | 157.6M | 169.0M | 169.0M | 37.7M |
| ZSTD_RowFindBestMatch_noDict_5_4 | 58.4M | 28.0M | 28.0M | 49.4M |
| ZSTD_compressBlock_fast_extDict_generic | 56.8M | 63.2M | 56.8M | 44.1M |
| ZSTD_compressBlock_fast | 37.7M | 37.7M | 37.7M | below 5M |
| ZSTD_compressBlock_doubleFast | 34.1M | 37.9M | 37.9M | 18.8M |
| total | 660.6M | 336.5M | 330.1M | 151.0M |

- zstd/ref, room3 against base: 14 functions differ, none by more than
  +19k instructions. doubleFast_extDict_generic −35.1M (−48.6M moves),
  doubleFast −15.0M; the XXH64 functions trade their `movabs` for `mov`s
  (+13.9k instructions), −2.9G executed bytes over the workload.
- sqlite3 −6.6M, the same with fix and room3.
- SPEC, room3: every gobmk workload falls (arend −16.8M, nicklas4 −6.7M,
  buzco −4.0M, arion −2.6M), 403.gcc −58k, hmmer −15k, libquantum
  unchanged. fix had libquantum +1.3M.
- LLVM set, room3: 40 workloads change, −57.7M. Misc/perlin −42.7M
  (`main`'s `vmovaps` copies), nbench −9.7M (DoLUIteration
  −8.8M), sqlite3 −6.6M, Stanford/FloatMM −1.2M, Olden/power −1.0M.
  Increases: ludcmp +3.49M and lu +1.51M, alignment padding (their real
  instructions fall by 6k and 4k); pcompress2 +99.9k (`do_ari`, padding
  and 35k `xchg`); bullet +48k (`btConeTwistConstraint::calcAngleInfo2`
  +136k false-dependency `vxorps` on the new registers,
  `processCollision` −88k `vmovaps`); lencod +31k; mpeg2decode +6.6k
  (`Reference_IDCT`, `vxorps`); mybison +763 (reloads in `traverse`).
  The same three workloads fail for base and the change (methcall setup,
  clamscan's `i256`, consumer-typeset's fpcmp).
- fix without the room check: SIBsim4 +1.59M. `link_msps` kept
  0xffffffff00000003 in r14 and spilled the outer loop's running maximum
  (r9 against 4(%rsp) per iteration). The room check restores base's
  code there (room3 −19).
- The gap left to llc is mostly `doubleFast_extDict_generic`: its back
  edge rebuilds three hash multipliers into r13, r12 and r15, with about
  ten stack reloads, 32.28M times; the loop has no room by the
  pre-allocation count, as base had it. llc keeps them across the loop.

## 2026-10-28: task-4 GCC backend patterns, local budgets

Branch `codex11_gcc`, starting at main **4053957b**, studies default native
znver4 output from **GCC 15.3.0**, **clang/llc 23.1.0**, Python **3.14.7**
and **DynamoRIO 11.3.0-1**. GCC comes from the root flake's `bench-gcc`;
LLVM comes from default `--toolchain llvm23`, llc at `-O3`. llvm-test-suite
is **4eee8855ad0dcf5683cb11822314401ea7ea1617**. No perf timing (`-e ''`),
no x86-64-v3 variant, no allocator experiment enabled. These are instructions
and code bytes, not cycle improvements. Design/classification and ranked
leads are in `doc/gcc_comparison.md` and TODO.md.

The optional `bench_diff.py --normalize-functions` change **66922188**
groups trailing `.constprop.N/.isra.N/.part.N/.cold[.N]` chains and sums
all parent/clone/cold statistics. Raw matching stays the default. Static
normalization precedes duplicate-local qualification by unit. Offline tests
cover suffix boundaries, histogram/count/byte conservation, unit identity,
CLI/JSON output and cached dynamic adapters. It does not change compilation.

**Reports**, all below `/tmp`, with artifacts under
`/tmp/codex11-sqlite3-state/work/`:

- `codex11-gcc-initial.json`, **run-wu_otsdb**: sqlite3, huffbench, queens,
  Dhrystone and spectral-norm; **15/15** checks pass. Compiler is 4053957b.
- `codex11-gcc-spec.json`, **run-3b4mo6qn**: redistributable SPEC hmmer
  `test.bombesin` and libquantum `test.33_5`; **6/6** checks pass.
- `codex11-gcc-small-extra.json`, **run-718ppyju**: Shootout hash/heapsort
  and Misc fbench; **9/9** checks pass.

The latter two snapshots have the same compiler code as 4053957b; only the
reporting tool changed. Each uses `-c llpc -c llc -c gcc -e '' --code-bytes
--profile-summary --summary-top 0`; SPEC adds `--external-flake
spec=bench_suites/spec2006redist`. Exact counts, versions and commands are in
the JSON. The comparison tool reuses cached instruction rows without running
programs again. Normalized tables are `codex11-gcc-{functions,spec-functions,
extra-functions}.json` with matching `.log` files. For example:

```bash
.venv/bin/python scripts/bench_diff.py dynamic \
  /tmp/codex11-sqlite3-state/work/run-wu_otsdb \
  --a llpc --b gcc --llc llc --normalize-functions \
  --json /tmp/codex11-gcc-functions.json
```

**Whole-program context**, billions of instructions in the program's own
object functions, excluding alignment padding (`code_size.executed`, rounded
here; exact values in the reports). These totals are screening data, not
backend gain estimates:

| Program | llpc | llc | GCC |
|---|---:|---:|---:|
| sqlite3 | 14.470 | 14.250 | 14.120 |
| huffbench | 75.159 | 70.761 | 69.401 |
| queens | 4.312 | 4.182 | 4.479 |
| Dhrystone | 1.040 | 1.040 | 2.600 |
| spectral-norm | 1.221 | 1.414 | 0.471 |
| hash | 2.468 | 2.345 | 2.263 |
| fbench | 0.967 | 0.916 | 1.355 |
| heapsort | 3.404 | 3.581 | 3.777 |
| hmmer bombesin | 13.515 | 13.279 | 24.264 |
| libquantum 33_5 | 0.189 | 0.057 | 0.177 |

**Function evidence**, padding-free normalized `code_size` rows. Each cell
is executed instructions / static bytes:

| Function | llpc | llc | GCC |
|---|---:|---:|---:|
| huffbench `compdecomp` | 74,980,570,770 / 3,238 | 70,593,053,610 / 3,054 | 69,131,240,610 / 5,502 |
| sqlite3 `patternCompare` | 3,013,930,798 / 2,909 | 2,758,196,803 / 2,547 | 2,915,484,478 / 3,330 |
| sqlite3 `likeFunc` | 170,917,000 / 698 | 163,264,000 / 575 | 155,611,000 / 661 |
| hmmer `sre_random` | 913,265,465 / 636 | 834,535,759 / 599 | 818,789,848 / 489 |

Do not confuse these with `instruction_summary` counts, which include
executed padding and runtime/PLT code in the executable. In particular,
GCC `patternCompare` has **19,255,548** executed padding instructions;
its summary count is **2,934,740,026**, while its object count above excludes
them. Normalized huffbench combines `compdecomp` with `.constprop.0`;
GCC's larger static parent includes an unused original function.

**Local projected edits to the llpc stream**, using instruction-row counts
and encoded lengths. Static figures describe the edit at its observed sites;
weighted figures use those sites' actual executions. These are upper bounds
before allocation, branch relaxation and cost tradeoffs, not measured changes.

| Pattern | Static edit | Projected instructions removed | Projected executed bytes removed | Cross-check |
|---|---|---:|---:|---|
| Huffbench decoder's second CMP | Remove 1 CMP, 3 bytes | 1,500,000,000 | 4,500,000,000 | llc reuses flags; GCC repeats equality too |
| Huffbench decoder's shared doubling | 3 arithmetic ops become 2 scaled LEAs; save 1 instruction / 1 byte at these registers | 1,500,000,000 | 1,500,000,000 | GCC and llc both use scaled LEAs |
| `patternCompare` character copies | Remove 2 three-byte MOVs | 230,450,530 | 691,351,590 | GCC and llc load directly to eax |
| hash shared signed byte loads | At 2 sites, replace MOVZX + register MOVSX with memory MOVSX; save 1 instruction / 3 bytes each | 43,270,421 | 129,811,263 | GCC only; llc keeps the separate extension |
| `sre_random` multiply constant in RAX | Remove 2 three-byte input copies; constant still materialized | 31,491,832 | 94,475,496 | GCC only; llc copies the variable to RAX |
| `sre_random` cold r15 demand | Remove hot push/pop, 2 instructions / 4 bytes | 31,491,832 | 62,983,664 | GCC and llc need neither on the steady path |
| `sqlite3MemCompare` flags + folded source | Remove duplicate CMP and one load; SETCC/MOVZX replaces XOR/CMP/SETCC | 18,967,373 | 49,229,401 | GCC and llc share flags/fold memory; dependent edits |
| `likeFunc` branch-only conjunction | 6 guard instructions / 18 bytes become 4 / 10 on the observed all-true path | 5,102,000 | 20,408,000 | GCC only; llc also materializes booleans |
| `likeFunc` warm VZEROUPPER | Move 1 three-byte cleanup to 2 cold sites: static +1 instruction / +3 bytes | 2,551,000 | 7,653,000 | GCC only; llc also cleans the shared return |

Huffbench's repeated CMP is at **0x20f0**; its predecessor search compare
at **0x20eb** sets the flags consumed by the `jb` at **0x20ee**. The same
CMP immediately follows the untaken branch, then `jne`. The doubling at
**0x20bd** and LEAs at **0x20c7/0x20cb** execute **1.5 billion** times each.
Their load/TEST positions must stay unchanged. These two local findings do
not depend on adopting GCC's precheck or loop rotation.

Hash's two separate register sign extensions execute **19,881,525** and
**23,388,896** times. `sre_random` has **15,745,916** calls in every build;
initialization executes once. Its LLVM initialization is unrolled and GCC's
is not: that difference is excluded, as are the two steady-path entry
copies from the projection above. `patternCompare` has **10,724,400** calls
and the same **361,399,469** non-stack loads and **8,173,400** direct calls
in all three builds; each targeted character copy executes **115,225,265**
times. GCC's separate continuation boolean also executes SETNE **115,225,265**
times; this is a counterexample to treating all GCC choices as improvements.

`sqlite3MemCompare` has **11,294,676** llpc/llc entries versus **6,026,506**
GCC entries: the whole-function GCC saving is predominantly different call
boundaries and is excluded. Its load-folding budget uses **11,294,655**
llpc integer-path executions; flag reuse uses **7,672,718** fallthroughs.
The two projections depend on retaining the first flags rather than adding
a new memory read. The warm `likeFunc` guard/return executes **2,551,000**
times. GCC's retained optimized-tree dump
`data/ee69088ba53e2de831056625b216c6cd7156d77d03f4cf62d8f21b5e15d35a22.gcc_s_files/output.c.270t.optimized`
under the state contains `_5 = _22 != 0B; _6 = _16 != 0B; _7 = _5 & _6;`
then one conditional branch: backend expansion creates its native pair of
TEST/branch guards. Constant-propagated argument removal is not credited.

A switch counterexample: `getToken`'s biased-index/range-check/relative-table
arithmetic takes **7 instructions / 30 bytes** in llpc versus **8 / 30** in
both GCC and llc at their chosen registers. All sites execute **1,410,048**
times. GCC adds a byte-index MOVZX and llc an index copy; llpc uses LEA for
the bias. This comparison excludes surrounding register preservation,
including llpc's five-byte RBX spill between the guard and table access.
There is no new switch-lowering gain to credit to GCC here.

**Implemented LEA copy rule.** The pure-base rewrite **78d2b1de** initially
left the sampled programs unchanged: their stack addresses carry explicit
frame-ordering inputs. **003914a7** preserves those dependencies on MOV64rr,
including identity copies that still need ordering, and handles an appended
base operand. State-producing anchors and other address forms remain intact.
Compiler code in the final **bb28f67f** snapshot is 003914a7. Report
`/tmp/codex11-gcc-final-profile.json`, **run-gj5cf7hi**, compares it with
clean main 4053957b in `/tmp/codex11-gcc-base`, llc and GCC; **8/8** checks
pass. Immutable snapshots isolate the builds from later documentation edits.
The same `--code-bytes` padding-free object scope gives:

| Program / metric | Main 4053957b | LEA rule | Change |
|---|---:|---:|---:|
| hash static bytes | 1,098 | 1,092 | -6 |
| hash executed instructions | 2,468,380,566 | 2,468,380,566 | 0 |
| hash executed bytes | 8,647,452,710 | 8,438,938,569 | -208,514,141 (-2.41%) |
| sqlite3 static bytes | 606,394 | 606,304 | -90 |
| sqlite3 executed instructions | 14,470,401,942 | 14,470,401,942 | 0 |
| sqlite3 executed bytes | 55,758,069,417 | 55,754,090,577 | -3,978,840 (-0.0071%) |

Hash rematerializes the same zero-offset stack address in the strcmp search
loops: the LEA-to-MOV encoding removes its SIB byte while retaining every
operation, memory access, register assignment and flag dependency. It does
not adopt GCC's loop shape or keep the buffer in a different register. The
smaller sqlite3 change is likewise an encoding reduction, not fewer
instructions or demonstrated faster execution.

The final code passes lint (ruff, identity rules and ty) and the full suite:
**8,716 passed, 393 skipped**, **126.93 s** with eight workers. The new MIR
file checks live flags, identity copies, frame-ordering dependencies and
excluded forms. All changed assembly captures were regenerated, with only
the intended LEA-to-MOV lines changing; dynamic-stack CFI remains intact.

**zstd fallback and checks.** The referenced `~/dev/zstd_bench` checkout
and its old profiles are absent here. The fallback uses unchanged upstream
**zstd 1.5.7** `tests/roundTripCrash.c`, with all **27** common/compress/
decompress/driver units compiled by each configuration. This is a file
compression/decompression workload, not the earlier Silesia streaming suite.
The driver checks decoded length and every byte against the original input;
its compression level is the first 128 bytes' XXH32 modulo 19. The input files
and compilation database are in `/tmp/codex11-zstd-suite`:

- `text.input`: the existing llvm-test-suite sqlite3.c, **2,862,216 bytes**,
  SHA256 `b2c6403ff922d660be7193a616832b64568b04ac678d2c707437a6c559441ad8`.
- `binary.input`: `bytes(range(256)) * 4096`, **1,048,576 bytes**,
  SHA256 `fbbab289f7f94b25736c58be46a994c441fd02552cc6022352e3d86d2fab7c83`.

Source is the root flake nixpkgs' zstd.src,
`/nix/store/w0fyq7vdpja3yawg943an3zr644cqx1v-source`. Common flags are
`-DZSTD_DISABLE_ASM -DZSTD_LEGACY_SUPPORT=0 -DDEBUGLEVEL=0`, includes for
`lib`, `lib/common`, `lib/compress`, `lib/decompress`, `lib/dictBuilder`,
`programs` and `tests`, and the normal suite `-O3 -march=native` flags.
The compilation database lists `lib/{common,compress,decompress}/*.c` and
`tests/roundTripCrash.c` in one executable target; no native zstd archive or
new C driver is substituted. Each `.test` runs `roundtrip %S/NAME.input`
and uses `VERIFY-EXIT-STATUS` because the driver performs its own byte check.

Report `/tmp/codex11-gcc-zstd.json`, **run-vya_piwr**, has **8/8** checks
passing, base 4053957b, final compiler 003914a7, llc and GCC. It uses
`--external zstd=/tmp/codex11-zstd-suite -e '' --code-bytes --profile-summary
--summary-top 0 -j 8 -c base=llpc:/tmp/codex11-gcc-base -c llpc -c llc -c gcc`.
`--allow-dirty` admitted documentation edits only: the final compiler source
hash is the same as in run-gj5cf7hi. Compiler snapshots stay immutable.
Normalized analysis is `/tmp/codex11-gcc-zstd-functions.{json,log}`.

Earlier streaming-driver attempts failed at unsupported i256 driver arithmetic
and unsupported no-builtin attributes. Their partial reports are retained as
`codex11-gcc-zstd-{unsupported-driver,attributes}.{json,log}`; no failed build
is counted as a measurement, and the successful file driver uses neither
those attributes nor a transformed LLVM IR workaround.

| Padding-free own code | Main 4053957b | Final LEA rule | llc | GCC |
|---|---:|---:|---:|---:|
| Static bytes, either executable | 841,425 | 839,922 | 637,344 | 969,553 |
| Text executed instructions | 133,624,248 | 133,602,246 | 134,528,813 | 134,202,805 |
| Text executed bytes | 564,214,448 | 564,054,635 | 568,576,730 | 572,323,351 |
| Binary executed instructions | 15,249,471 | 15,249,471 | 14,597,589 | 14,105,949 |
| Binary executed bytes | 51,849,168 | 51,848,817 | 49,094,086 | 52,694,975 |

The LEA rule removes **168 static instructions / 1,503 bytes** here, including
pure same-register address copies. The text path executes **22,002** fewer
instructions and **159,813** fewer bytes; the binary path has the same
instruction count and **351** fewer bytes. These are actual changes, separate
from the projected patterns above.

**GCC-specific zstd lead: retain integer constants in XMM.** In the text
input, `ZSTD_compressBlock_doubleFast` has **25** entries in all builds and
no calls. Its own-code executed instructions / bytes / static bytes are
**49,810,666 / 214,235,673 / 22,311** in main,
**47,824,511 / 197,618,222 / 16,616** in llc, and
**48,981,931 / 210,255,507 / 32,645** in GCC. Its whole-function differences
are not assigned to any single pattern. The current rule's figures are
**49,788,664 / 214,076,133 / 22,183**.

GCC moves prime `0xcf1bbcdcb7a56463` into xmm5 once per entry and recovers it
with five-byte VMOVQ reads in the probe loop; it similarly holds the second
prime in xmm6. Main's ten-byte MOVABS sites at **0x3204a / 0x32148** execute
**240,584 / 338,483** times. At just those two sites, substituting a five-byte
bank read has a gross **2,895,335 executed-byte** budget and no instruction
saving. Conservatively charging a new MOVABS+VMOVQ setup per entry costs
**50 instructions / 375 executed bytes**, leaving **2,894,960** projected bytes
before pressure, latency and other liveness costs; static size would grow by
**2 instructions / 5 bytes** for that particular two-site plan. GCC's corresponding reads
at **0x346f0 / 0x347d7** execute **240,609 / 338,483** times; the difference
in counts is not silently substituted for main's frequencies. llc also
rematerializes the observed prime rather than using the vector bank.
This remains a default-off allocator experiment lead, not implemented code.

`ZSTD_buildSequencesStatistics` and `ZSTD_splitBlock` have different calls
and memory operations after inlining, despite matching entry counts; their
large GCC reductions are excluded. `ZSTD_decompressSequences_default` needs
manual source matching to LLVM's unsuffixed name, which the normalizer does
not guess. `ZSTD_XXH64`/`_update` retain their familiar destructive-memory-IMUL
constant-rebuild pattern, but execute **zero** instructions in these inputs;
there is no new weighted XXH64 budget from this fallback.

## 2026-10-28: GCC 15.3.0 next to llpc and llc, instruction counts

The first run of bench.py's `-c gcc` (doc/bench.md, "GCC"): GCC 15.3.0 of
the flake's `bench-gcc` compiles the sources with the flags the IR is made
with (`-O3 -march=native`, no hardening), against llpc of main `4a4c4fd2`
(the compiler of `81033927`) and llc 23.1.0 `-O3` on clang 23.1.0's IR.
DynamoRIO counts and `--code-bytes`, no padding; zstd_bench `e71fb9c`. No
timing: claude_3's compiles kept the load at 14. Run `run-myr8tvuz` in
`~/llparse_bench_state_claude2_round_20261025`, reports in its
`reports/gcc1028/`. Every configuration passes every output check. Built
and checked with gcc alone (`--no-run --code-size all`, `run-sf2kg1nd`),
288 of the 290 workloads of the default sets pass: `Shootout/methcall`
fails in clang 23 for every configuration, an incompatible pointer type
now being an error, and MiBench `consumer-typeset` prints wrong output.
Lout keeps strings of any length in a trailing `FULL_CHAR ostring[4]`,
and gcc -O3 bounds loops over it by that size; `-O2` or
`gcc@-fno-aggressive-loop-optimizations` passes. The 21 default
workloads of `bench_suites/spec2006redist` (train and test) all pass
(`run-qdii20np`).

Executed instructions (DynamoRIO, libraries included), ratio to llpc:

| Program | llpc | llc | gcc |
|---|---:|---:|---:|
| sqlite3 | 15.0G | 1.00 | 1.00 |
| zstd/test | 5.77G | 1.00 | 1.08 |
| zstd/train | 17.5G | 1.00 | 1.05 |
| zstd/ref | 50.4G | 1.01 | 1.02 |
| zstd/decompress | 53.3G | 1.04 | 0.96 |
| Shootout/fib2 | 9.69G | 1.37 | 0.89 |
| Shootout/sieve | 17.8G | 1.00 | 1.24 |
| BenchmarkGame/nsieve-bits | 2.65G | 1.00 | 1.12 |
| total | 172G | 1.03 | 1.02 |

The programs' own code, without padding, ratio to llpc:

| Program | static bytes llc | gcc | executed bytes llc | gcc |
|---|---:|---:|---:|---:|
| sqlite3 (590,798 / 55.2G) | 0.841 | 0.871 | 0.964 | 1.000 |
| zstd, one executable (735,805) | 0.818 | 1.158 | | |
| zstd/test (23.5G) | | | 0.956 | 1.114 |
| zstd/train (72.6G) | | | 0.953 | 1.033 |
| zstd/ref (212G) | | | 0.981 | 0.998 |
| zstd/decompress (239G) | | | 1.036 | 0.921 |

- **sqlite3.** The three run the same number of instructions within 0.2%.
  gcc's code is 13% smaller than llpc's, like llc's, yet it executes as
  many bytes as llpc, 3.7% more than llc: its `sqlite3VdbeExec` executes
  1.8% more bytes than llpc's and 6.6% more than llc's. Inlining differs
  more than code generation: `sqlite3BtreeMoveto` runs 48M bytes in gcc
  against 1.9G in llpc, since gcc inlined most of it into its callers.
- **zstd.** gcc's executable is 16% larger than llpc's and 42% larger than
  llc's (`ZSTD_compressBlock_doubleFast_extDict_generic` 12,292 bytes
  against 4,978), and it executes the most instructions on the
  compression workloads (`ZSTD_compressBlock_opt2` executes 15-16% more
  bytes than llpc and llc, `ZSTD_encodeSequences` 22% more than llpc). It is ahead on
  decompression, 3.7% fewer instructions than llpc and 7.2% fewer than
  llc.
- **Small programs.** gcc inlines `fib` into itself, 722 bytes against
  llpc's 53, and runs 11% fewer instructions than llpc. sieve and
  nsieve-bits run 24% and 12% more instructions in gcc than in the LLVM
  builds, from 59% and 29% of llpc's bytes; gcc does not unroll loops at
  `-O3`.
- **Comparing functions.** gcc names the clones it makes after the
  original, `.constprop.N`, `.isra.N` and `.part.N` (89 in zstd), and the
  cold parts it splits off `.cold` (5 in zstd, 33 in sqlite3), where LLVM
  keeps the original name or inlines. A function present in the LLVM
  builds can therefore show as missing in gcc's (`ZSTD_decompressSequences`
  runs as `ZSTD_decompressSequences_default.constprop.0`). Only the
  totals compare directly.


## 2026-10-28: task-3 x87 regions after rebasing on main

Measured **0da2352a** (`codex11_x87_2`), rebased onto project main
**4a4c4fd2**, against the same commit with `--no-fp80-stack-regions`
(`balanced`) and llc. Default **clang 23.1.0 / llc 23.1.0**, `-march=native`
(znver4), Python **3.14.7**, DynamoRIO **11.3.0-1**, perf **7.2.7**;
llvm-test-suite **4eee8855ad0dcf5683cb11822314401ea7ea1617**. The harness
uses llc `-O3 -relocation-model=pic`. No LLVM 21 or x86-64-v3 variant was used.
Perf timing was disabled with `-e ''`; these are instruction counts and
code bytes, with no claim about cycle improvements.

Final report: `/tmp/codex11-x87-2-rebased-profile.json`, artifacts
`/tmp/codex11-sqlite3-state/work/run-wjvqvykd`. Command, after the wrapper's
suite/state arguments:

```bash
/tmp/codex11-bench -e '' --code-bytes --profile-summary --summary-top 12 \
  -j 2 -c regions=llpc -c balanced=llpc@--no-fp80-stack-regions -c llc \
  --json /tmp/codex11-x87-2-rebased-profile.json \
  MultiSource/Applications/sqlite3 \
  MultiSource/Benchmarks/MiBench/automotive-basicmath \
  /tmp/codex11-ld-input/longdouble.ll /tmp/codex11-ld-regions/regions.ll
```

All **12** build/output checks passed. Both compiler configurations used an
immutable clean source snapshot, including main's regenerated register tables.
Every `code_size` row exactly reproduces the earlier pre-rebase **fda50d58**
report `/tmp/codex11-x87-2-regions-profile.json` (`run-r_4brrhi`).

The following tables use **only `code_size`**: the program's own object
functions, excluding alignment padding and linked runtime/PLT code. Executed
counts are matched to that code. They are not the broader, padding-inclusive
`instruction_summary` totals.

| Program/function, executed instructions | Balanced | Regions | llc |
|---|---:|---:|---:|
| sqlite3, whole program | 14,470,427,777 | 14,470,401,942 | 14,250,323,333 |
| sqlite3 `vxprintf` | 6,383,407 | 6,357,572 | 5,096,257 |
| basicmath, whole program | 40,463,380 | 40,408,292 | 35,679,872 |
| basicmath `SolveCubic` | 8,537,207 | 8,482,119 | 4,950,609 |
| suite long-double regression | 17 | 17 | 14 |
| repeated long-double checker | 255,007 | 204,607 | 97,012 |
| checker `region_loop` | 101,600 | 81,500 | 30,900 |
| checker `region_edge` | 130,800 | 101,200 | 50,900 |

| Program/function, static code bytes | Balanced | Regions | llc |
|---|---:|---:|---:|
| sqlite3, whole program | 606,484 | 606,394 | 501,408 |
| sqlite3 `vxprintf` | 9,438 | 9,385 | 7,202 |
| basicmath, whole program | 3,972 | 3,957 | 3,543 |
| basicmath `SolveCubic` | 1,152 | 1,137 | 799 |
| suite long-double regression | 68 | 68 | 41 |
| repeated long-double checker | 901 | 853 | 585 |

Region expansion removes **0.40%** of `vxprintf`'s executed instructions,
**0.65%** of `SolveCubic`'s, and **19.76%** of the repeated checker's versus
balanced expansion. The whole-program sqlite3 reduction is only **25,835**
instructions; basicmath saves **55,088**. Balanced suite counts and bytes
match the original **c40f6c7a** baseline exactly, isolating these changes.

As separate evidence of scratch traffic, the broader `instruction_summary`
scope records RSP loads/stores of **981,706 / 1,100,771** balanced versus
**946,840 / 1,065,905** regions in `vxprintf`; **2,351,903 / 2,343,086**
versus **2,186,639 / 2,177,822** in `SolveCubic`; and **74,600 / 74,300**
versus **43,800 / 43,500** across the repeated checker. These memory counts
are not added to the instruction totals above. Keeping XMM mirrors and only
one resident value still leaves substantial scratch traffic and a large gap
to llc, especially in `SolveCubic` and the loop checker.

The small suite input is the existing
`SingleSource/Regression/C/2008-01-07-LongDouble.c`, compiled to local LLVM IR
with clang 23.1.0, `-O3 -march=native -S -emit-llvm`, stack protection and
asynchronous unwind tables disabled. All three executables print
`1.000000 1.000000` and exit zero, matching the suite reference. It checks
the variadic ABI, with arithmetic already constant-folded. The second input
links the new LLVM IR region module and its runtime checker with `llvm-link`;
it checks repeated extended increments beyond **2^63**, shared expressions,
joins, partial edge exits and empty x87 stacks, with **100** repetitions.
An earlier ABI-only report's local input failed during runtime-data setup;
that failed row is not a measurement and is superseded by these checks.

## 2026-10-28: bounded x87 regions and indivisible call-result drains (task 3)

The next task-3 code change retains **one** mirrored extended value across
shared expressions and compatible block arguments. Every predecessor must
provide the chosen value; edges leaving the region pop it. Nearest-use
retention, reverse binary operations, direct last-use consumption and expanded
frequency-weighted costs choose the plan. XMM copies remain, and all allocator
experiments remain default-off. Calls and their native ST0/ST1 drains now form
one pseudo, preventing independent arithmetic or calls from interleaving with
an undrained result. Other return computations finish before ST0/ST1 fills.

New LLVM IR runtime checks cover shared DAGs, phi loops, joins, partial edge
exits, empty stacks at calls and repeated execution beyond **2^63**. Assembly
captures include edge trampolines and their source CFI rows. Existing memory,
conversion, expression and mixed LLVM/llpc ABI checks remain the oracle.
The rebased implementation **0da2352a**, on main **4a4c4fd2**, passes lint
and the full suite: **8,694 passed, 393 skipped**, **126.37 s** with eight
workers. No literal output changed after regenerating main's register tables.
The final instruction-count measurements are recorded in the preceding entry.

## 2026-10-28: external fp80 ABI and libm boundaries (task 3)

Scalar fp80 arguments now use **16-byte aligned, 16-byte stack slots** with
**10-byte** accesses. Return bridges populate/drain ST0/ST1, including third
and fourth float/double aggregate members, pairs of extended members,
unused results and normal invoke returns. Large aggregate results use
the existing hidden memory result. fp80 `va_arg` consumes the aligned
overflow area without advancing GP/XMM cursors. The internal x87 stack is
empty at actual calls; fixed ST values exist only at the result boundary.
No allocator policy or experiment default changed.

The LLVM IR runtime checker links llpc and LLVM 23.1.0 callers/callees in
both directions. It checks **2^63+1**, values beyond binary64's exponent
range, negative zero and NaN payloads, mixed integer/fp80 stack slots,
ST0/ST1 pair returns, aggregate memory returns, variadic retrieval, normal
and shared-normal invokes, two-result invokes and an actual C++ exception.
An `fxsave` tag-byte check verifies an empty stack at callbacks and after
consuming or discarding results. All reference combinations pass.

libm intrinsic lowering now accepts f80 for the scalar functions already
supported for float/double; `frem` calls `fmodl`, and `fma.f80` calls `fmal`.
The runtime checker distinguishes single-rounding FMA from separate extended
multiply/add using **(2^32+1)^2 − (2^64+2^33) = 1**, and checks fmodl/sinl.

An oracle caveat was discovered rather than hidden: LLVM **23.1.0** lowers
its generic `va_arg x86_fp80` through the XMM save area, while its callers
correctly put the values on the overflow stack. The initial LLVM-callee
reference failed only this check. `fp80_va_arg_oracle.ll` supplies an explicit
SysV overflow-area reference definition, overriding the weak test definition
only for the LLVM-callee link. llpc's generic va_arg implementation is tested
unchanged against **both** callers. No compiler behavior follows the faulty
reference lowering.

After updating obsolete rejection expectations, the full suite passed
**8,687 tests, 390 skipped**, in **125.64 s** with 8 workers. Lint/type checks
pass. The unsupported-opcode diagnostic test now uses a genuinely unknown
MIR opcode instead of fp80 frem, which is implemented. The new functional
coverage is in LLVM IR runtime modules and a MIR assembly capture.


## 2026-10-28: exact-width fp80 memory and pure intrinsics (task 3)

Explicit fp80 memory is supported with stateful balanced pseudos: user
accesses touch **10 bytes**, private scratch transfers **16 bytes**.
The LLVM runtime checker passes against llpc and llc 23.1.0 for normal and
volatile copies, unaligned accesses, signed zero, subnormal/large values,
quiet and signaling NaN payloads, and an access ending immediately before a
protected page. It also verifies that adjacent padding is not overwritten
and that adding one beyond binary64's precision is retained.

Added fabs/copysign through representation masks and sqrt through fsqrt.
Checks include NaN sign/payload preservation, sqrt of **2^12000** yielding
**2^6000**, and sqrt of negative zero. The MIR assembly capture and the
runtime wrapper pass with re-parsing and allocation verification. Atomic
fp80 operations and the external ABI remain separate work.

The completed main-c40f6c7a baseline report has matched-image instruction
totals **14,470,427,777** for sqlite3 and **40,463,380** for basicmath,
versus llc **14,250,323,333 / 35,679,872**. This baseline includes the
orchestrator's intervening main changes; old task-2 totals are not reused as
its before data. Tool versions and run path are in the following entry.


## 2026-10-28: task-3 x87 baseline and expanded costs

Branch `codex11_x87_2` starts at project main **c40f6c7a**, fetched before
branch creation. It includes the rebased task-2 fixes and the corrected
narrow-definition allocation expectation. Task-3 uses default clang/llc
**23.1.0**, native znver4, Python **3.14.7**, DynamoRIO **11.3.0-1** and perf
**7.2.7**. The baseline report is retained in
`/tmp/codex11-x87-2-baseline.json`, work `run-9h7q0hjz`, with sqlite3 and
basicmath using `-e '' --code-bytes --profile-summary`, base llpc versus llc.
Compiler source snapshots are immutable before the following edits.

The first task-3 change prices expanded x87 templates instead of charging
one instruction per pseudo. It counts private scratch reads/writes,
control-word accesses and stack-register duplicates. Labels are free;
conditional templates conservatively include both paths. The existing
expression-chain fixture has emitted cost **20**, SSE3 signed conversion
**11**, and its SSE2 control-word fallback **22** under default unit weights.
The literal CLI test captures these reports. These are static heuristic
units, not benchmark cycles. No allocator policy/default changed.


## 2026-10-28: LLVM 23 timing baseline, zstd and sqlite3 on main 81033927

The first timing round with bench.py's default toolchain, `--toolchain
llvm23`: the IR from clang 23.1.0 (`-O3 -march=native`), llc 23.1.0 at
`-O3`, no clang configuration. It starts a new series: every earlier timing
entry, the rounds of 10-25, 10-27 and 10-28 among them, compiled LLVM
21.1.8 IR and ran llc at `-O2`, so llpc's numbers there are of different
IR and llc's of a different compiler; compare ratios only within a series.
llparse main `81033927` (narrow whole-register values, constants below
their common dominator, block placement, odd vector lanes, x87) from a
pinned worktree; zstd_bench `e71fb9c`. Otherwise the setup of the 10-28
round below: perf of user-space events, `-r 3`, the median at each of four
code positions and their mean (`--offsets 4 --all-offsets`), pinned to
P-core CPU 2 (sibling CPU 3), `-j 1`, every sample fresh
(`--remeasure-perf`); each batch started at load below 2 and saw
0.98-1.12, nothing else timing, at most 1.7% of any sample with the SMT
sibling busy. DynamoRIO first, under `nice` on CPUs 4-15. State
`~/llparse_bench_state_claude2_round_20261025`, reports in
`reports/t1028l23/` (scripts, outputs, JSON, `round.html`, the
attribution below); runs `run-_vto6xxx` (DynamoRIO, `--code-bytes`),
`run-dbcjv4en` (the same with `--include-padding`), `run-j7qthin2`
(sqlite3 perf), `run-w2okql8g`, `run-_35ufi7n`, `run-4gg4fp7c` (front-end
groups), `run-1pflm00w` (zstd perf), `run-bnwodil5` (everything from the
cache, page).

```sh
C="-c llpc=llpc:$WORKTREE -c llc"
nice -n 19 taskset -c 4-15 .venv/bin/python scripts/bench.py --state $ST $Z \
  $C -e '' --profile-summary --summary-top 0 -j 12 --code-bytes $W
# the same with --include-padding; then, each at load < 2:
T="-r 3 --offsets 4 --all-offsets --cpu 2"
.venv/bin/python scripts/bench.py --state $ST $C $T -j 1 --remeasure-perf \
  MultiSource/Applications/sqlite3
# front end: -e cycles,frontend_retired.l1i_miss,icache_data.stalls;
# -e cycles,frontend_retired.dsb_miss,br_misp_retired.all_branches;
# -e slots,topdown-fe-bound,topdown-bad-spec,topdown-be-bound,topdown-retiring
.venv/bin/python scripts/bench.py --state $ST $Z $C $T -j 1 --remeasure-perf \
  zstd/decompress zstd/ref zstd/test zstd/train
.venv/bin/python scripts/bench.py --state $ST $Z $C $T -j 4 --profile \
  --profile-summary --summary-top 10 --code-bytes --html round.html $W
.venv/bin/python scripts/bench_diff.py dynamic $ST/work/run-_vto6xxx zstd \
  --a llc --b llpc --top 25 --opcodes 4      # and sqlite3
```

Ratios are llc / llpc, above 1 where llpc does better; `llc 10-28` is the
ratio of the LLVM 21 round below, for orientation only. `spread` is the
range of the four positions' medians relative to their mean (llc's in
brackets).

| Workload | llpc cycles | llc | llc 10-28 | llpc instructions | llc | branch misses | spread |
|---|---:|---:|---:|---:|---:|---:|---:|
| zstd/decompress | 16.688G | 1.0262 | 1.0277 | 53.344G | 1.0375 | 0.9965 | 0.3% (0.4%) |
| zstd/ref | 18.005G | 1.0080 | 1.0113 | 50.354G | 1.0068 | 0.9991 | 0.8% (0.7%) |
| zstd/test | 2.069G | 1.0087 | 1.0227 | 5.772G | 0.9997 | 0.9964 | 1.7% (0.2%) |
| zstd/train | 6.174G | 1.0014 | 1.0089 | 17.496G | 0.9965 | 0.9976 | 1.3% (0.6%) |
| zstd, 4 workloads | 42.936G | 1.0141 | 1.0179 | 126.966G | 1.0180 | 0.9978 | |
| Applications/sqlite3 | 4.343G | 0.9651 | 0.9802 | 14.973G | 1.0006 | 1.0208 | 5.4% (5.3%) |

llpc stays ahead on every zstd workload, by less than against llc 21 at
`-O2`: 1.4% over the four. sqlite3 is 3.5% slower than llc while both
execute the same instructions (llpc 0.06% fewer). Its spread is real
layout sensitivity, not noise: the three runs at each position agree
within 0.5%, and the positions move the two compilers in opposite
directions:

| sqlite3 cycles, median | pad 0 | pad 16 | pad 32 | pad 48 |
|---|---:|---:|---:|---:|
| llpc | 4.347G | 4.234G | 4.325G | 4.468G |
| llc | 4.308G | 4.227G | 4.147G | 4.086G |
| llc / llpc | 0.991 | 0.998 | 0.959 | 0.914 |

**Code size**, `--code-bytes`, ratios llc / llpc (below 1 where llpc is
larger). The zstd workloads share one executable.

| | llpc | llc | llc, padding |
|---|---:|---:|---:|
| sqlite3 static instructions | 144,276 | 0.876 | 0.854 |
| sqlite3 static bytes | 590,798 | 0.841 | 0.843 |
| sqlite3 executed instructions | 14.285G | 1.000 | 1.001 |
| sqlite3 executed bytes | 55.238G | 0.964 | 0.965 |
| zstd static instructions | 171,035 | 0.862 | 0.849 |
| zstd static bytes | 735,805 | 0.818 | 0.822 |
| zstd/decompress executed bytes | 239.490G | 1.036 | 1.036 |
| zstd/ref executed bytes | 212.174G | 0.981 | 0.983 |
| zstd/test executed bytes | 23.504G | 0.956 | 0.957 |
| zstd/train executed bytes | 72.585G | 0.953 | 0.955 |
| zstd executed instructions, 4 workloads | 125.678G | 1.018 | 1.018 |

**sqlite3 front end**, means with the range of the positions' medians;
the topdown rows are shares of the slots:

| Counter | llpc | llc | llc / llpc |
|---|---:|---:|---:|
| cycles | 4.34G (4.24-4.46) | 4.19G (4.09-4.30) | 0.966 |
| `frontend_retired.l1i_miss` | 65.4M (64.6-66.3) | 49.3M (47.7-51.1) | 0.755 |
| `icache_data.stalls` | 83.7M (81.9-87.2) | 61.0M (59.0-63.6) | 0.729 |
| `frontend_retired.dsb_miss` | 249M (240-255) | 206M (198-212) | 0.828 |
| `br_misp_retired.all_branches` | 16.7M | 17.1M | 1.022 |
| front-end bound | 36.6% | 34.5% | |
| bad speculation | 8.7% | 8.9% | |
| back-end bound | 3.8% | 3.4% | |
| retiring | 51.1% | 53.7% | |

llpc takes 0.89G more slots than llc; the front-end bound slots account
for 0.84G of them, back-end bound for 0.13G, bad speculation 0.03G, and
llpc retires 0.21G fewer. The executed code, measured as before (lengths
from the next address, padding included):

| Executed code, sqlite3 | llpc | llc |
|---|---:|---:|
| 64-byte lines holding executed instructions | 3316 | 2942 |
| lines covering 99% of executions | 1198 | 1080 |
| distinct executed instructions | 32,609 | 30,939 |
| their bytes | 133,200 | 119,571 |
| mean length, weighted by executions | 3.87 | 3.74 |

**Where sqlite3's bytes go.** With the same instruction count llpc
executes 2.01G more bytes (+3.8%), by class of instruction:

| Class | llpc count | llpc bytes | llc count | llc bytes | bytes, llpc - llc |
|---|---:|---:|---:|---:|---:|
| push, pop | 384M | 0.57G | 1114M | 1.73G | -1.17G |
| `(%rsp)` access, disp8 or none | 1152M | 5.38G | 790M | 3.87G | +1.51G |
| `(%rsp)` access, disp32 | 395M | 3.27G | 313M | 2.59G | +0.68G |
| register move | 1212M | 3.50G | 1067M | 3.07G | +0.43G |
| everything else | 11162M | 42.63G | 11022M | 42.08G | +0.55G |

llc pushes callee-saved registers where llpc spills around calls: llpc
executes 310M fewer stack accesses in all, but each `(%rsp)` access takes
4.7 or 8.3 bytes against a push's 1.5, for 1.02G more bytes of stack
traffic. In instructions:

| Function | llc | llpc | llpc - llc | stack | moves |
|---|---:|---:|---:|---:|---:|
| `patternCompare` | 2758M | 3014M | +256M (+9.3%) | -62M | +400M |
| `sqlite3VdbeExec` | 4098M | 4234M | +135M (+3.3%) | +26M | +27M |
| `sqlite3ValueText` | 284M | 307M | +23M (+8.1%) | +31M | |
| `sqlite3BtreeMoveto` | 490M | 512M | +22M (+4.5%) | +12M | +8M |
| `sqlite3BtreeInitPage` | 214M | 231M | +17M (+7.8%) | +23M | -2M |
| `sqlite3MemCompare` | 430M | 264M | -166M (-38.6%) | | -11M |
| `sqlite3BtreeParseCellPtr` | 801M | 761M | -40M (-5.0%) | +86M | -65M |
| `sqlite3VdbeMemGrow` | 87M | 49M | -38M (-43.5%) | +3M | -7M |

Stack counts `(%rsp)` accesses; push and pop make up the rest of each
function's difference, as for `sqlite3MemCompare`, where llc pushes and
pops 147M times more. `patternCompare` was 3.8% below llc with the LLVM
21 IR and is now 9.3% above. Its hottest loop, 115M iterations, takes 15
instructions against llc's 13: the loop-carried pointer is copied
(`mov %r14,%rdx`, then `lea 0x1(%rdx),%r14` where llc has `inc %rsi`),
and the character, loaded into r8 and passed in eax, takes two `mov
%r8d,%eax` per round. These are copies that the allocator did not
coalesce, not spills.

**zstd.** llpc executes 2.28G fewer instructions than llc over the four
workloads (-1.8%) and 1.43G fewer stack accesses. Its losses:

| Function | llc | llpc | llpc - llc | stack |
|---|---:|---:|---:|---:|
| `ZSTD_compressBlock_lazy2_row`, ref | 1256M | 1624M | +368M (+29.3%) | +318M |
| `ZSTD_compressBlock_lazy2_row`, train | 659M | 852M | +193M (+29.4%) | +168M |
| `ZSTD_btGetAllMatches_noDict_3`, ref | 5457M | 5601M | +144M (+2.6%) | +110M |
| `ZSTD_btGetAllMatches_noDict_3`, train | 3097M | 3192M | +94M (+3.0%) | +72M |
| `ZSTD_btGetAllMatches_noDict_3`, test | 2000M | 2066M | +66M (+3.3%) | +50M |
| `ZSTD_compressBlock_fast_extDict_generic`, decompress and ref each | 2489M | 2533M | +44M (+1.8%) | -36M |

`lazy2_row` was +22% with the LLVM 21 IR; `btGetAllMatches_noDict_3`
was 2.5% below llc and is now above it, by its stack stores. The wins
are the decoders: `ZSTD_decompressSequences` -1.26G in decompress (-4.0%)
and -381M in ref, `HUF_decompress4X2_usingDTable_internal` -617M (-9.1%),
both through fewer stack accesses. In bytes, ref, test and train execute
2-5% more than llc although their instruction counts are within 0.7%:
llpc's instructions besides moves, pushes and stack accesses are about 0.2
bytes longer (in ref 4.16 bytes against 3.93). The largest single source
is `ZSTD_XXH64_update` and `ZSTD_XXH64`, whose loop multiplies each lane by
a 64-bit prime: llpc folds the input load into `imul`, which overwrites
the register holding the prime, so a 10-byte `movabs` rebuilds it before
each of the four multiplies, where llc keeps the prime in a register and
loads the input separately; in ref llpc executes 662M `movabs` against
llc's 151M, 5.1G bytes. That was so with the LLVM 21 IR too. Beyond it,
llpc executes 2.35G more instructions naming r8 to r15 in ref (27.89G
against 25.54G).

**What remains largest.**

- sqlite3, the one workload behind: the front end. Nearly all of its
  extra slots are front-end bound; it has 33% more L1i misses and 21% more
  DSB misses than llc for the same instructions, from 12.7% more executed
  code lines and 3.8% more executed bytes, and position moves it by 5%.
  The bytes come from stack traffic in place of llc's pushes (+1.02G, the
  call-preservation choice of the allocator), uncoalesced copies (+0.43G,
  `patternCompare` the largest) and longer instructions.
- zstd: allocator spills in the matchers (`lazy2_row`, `btGetAllMatches`)
  in instructions, and encoding in bytes: the XXH64 `movabs`
  rematerialization and more extended registers, while the decoders' gain
  in stack traffic keeps llpc ahead in cycles.

## 2026-10-28: base registers and REX prefixes, no change

The analysis behind doc/regalloc_ideas.md, idea 8 (branch
`claude_2_base_regs`): does a tie among free registers put address bases in
r13, rbp or r12, and values in r8 to r15, where a register without the
extra byte was free? No allocator change came of it; the branch only makes
the register table generator keep TableGen's member order for `and` and
`sub` classes, which changes no emitted code.

**Executed penalty bytes**, counted from the DynamoRIO annotated
disassembly of the `narrow` configuration of the previous entry (runs
`alfdtwfo`, `d23lrfic`, `yrtovmw0`, 2,995G executed instructions, about
13T bytes): an `0x0(%r13...)` or `0x0(%rbp...)` operand counts its disp8
byte, an `(%r12)` operand without index its SIB byte, and an instruction
counts its REX prefix when only r8 to r15 need it (no 64-bit operand size,
no uniform byte register; push, pop and VEX left out).

| Penalty | Executed bytes | Largest |
|---|---:|---|
| disp8 of r13 | 22.59G | floyd-warshall `main` 17.56G, salsa20 0.67G, nussinov 0.65G |
| disp8 of rbp | 3.72G | Ptrdist ks `FindMaxGpAndSwap` 0.53G |
| SIB of r12 | 2.57G | Shootout hash `main` 0.40G |
| REX for r8-r15 only | 561G | floyd-warshall `main` 220G, hmmer `P7Viterbi` 53G |

**Ties.** `cg_test.py` over the 1965 benchmark modules with the allocator's
choice points instrumented (`_take_register()`, `_free_beside_arguments()`,
`_argument_register()`, `_loop_entry_register()`), recording for each value
the registers ranked equal to its choice, against the penalized addresses
and their static block weights. A penalty-free register was in the tie for
about 4% of the weighted r13 bases, 2.5% of rbp and 0.2% of r12; for 14% of
the weighted uses of values in r8 to r15 a low register tied, nearly always
rbx or rbp. Each function's executed penalty bytes times its tied share
gives what a perfect tie-break could reach: 0.24G of the r13 bytes (1.05%),
0.08G of rbp (2.1%), 0.014G of r12 (0.55%) and at most 22.9G REX bytes
(4.1%), an upper bound since another extended operand often needs the
prefix anyway. floyd-warshall's r13 is the inner loop header's argument,
decided at the loop entry with r13 the only free register; 8 of the 13
values holding the others are not read in the inner loop.

**rbx in front of r8.** GR64's members reordered to rax, rcx, rdx, rsi, rdi,
rbx, r8 and on, against main `6cfb2523`, both from pinned worktrees, static
only (`--no-run --code-bytes`, bench.py totals without alignment padding);
libquantum and methcall fail to build in both.

| Suite | Bytes main | Bytes rbx first | `(%rsp)` accesses |
|---|---:|---:|---:|
| zstd (run `09wf3t3i`) | 735,681 | 735,479 | +35 |
| SPEC gcc, gobmk, hmmer (run `u_nd6ryr`) | 4,241,777 | 4,240,944 | +63 |
| LLVM, 290 workloads (run `vey8dur2`) | 17,837,691 | 17,832,959 | +33 |

Code size moves by 0.03% or less, and stack accesses rise in all three; the
LLVM suite has 18 programs with more, 10 with fewer. Not pursued further.

## 2026-10-28: 462.libquantum from the LLVM 23 IR

Branch `claude_3_libquantum_i2`, `c1a9657d` on main `6cfb2523`: vector
legalization scalarizes integer lanes of odd widths with AVX2 too, and
accesses packed ones in memory through an integer. With 23.1.0, clang
turns `quantum_gate2`'s test of two flags into `bitcast <4 x i1> to
<2 x i2>`, and every configuration of llpc failed to compile
462.libquantum. DynamoRIO counts, `--toolchain llvm23`, pinned worktrees;
work/run-benqpcl9.

```sh
.venv/bin/python scripts/bench.py --state ~/bench_state_claude3_leads --toolchain llvm23 \
  --external-flake spec=bench_suites/spec2006redist -c base=llpc:$BASE \
  -c fix=llpc:$FIX -c llc -e '' --code-bytes --include-padding --summary-top 0 -j 12 libquantum
```

| Workload | base | fix | llc | fix/llc |
|---|---:|---:|---:|---:|
| test.33_5, executed instructions | build fails | 159,356,126 | 174,941,463 | 0.911 |
| train.143_25, executed instructions | build fails | 6,116,931,271 | 6,740,670,634 | 0.907 |
| train.143_25, executed bytes | | 23,950,509,853 | 31,093,406,239 | 0.770 |
| static instructions | | 11,926 | 10,774 | 1.107 |

- Both pass the suite's check on test and train. ref.1397_8 exceeds
  bench.py's 120-second run limit under DynamoRIO with llc as well; run
  natively, the outputs of both match the reference.
- Against llc on train: `quantum_cnot` −714.3M (−48.5%), the rest within a
  few percent: `quantum_swaptheleads` +41.3M, `quantum_toffoli` +23.6M,
  `quantum_objcode_put` +20.7M. `quantum_gate2` is not among the hot
  functions.

## 2026-10-28: constants copied below the common dominator of their uses

The zeroing-xor task (claude_2's sqlite3 dig, the entry "narrow `test`,
16-bit compares in 32 bits, byte booleans" below): branch
`claude_3_xor_zeroing`, measured as `22b59324` and `e22e7597` on main
`a95dc153`, rebased as `a1c73180` and `e669bf59`.
Placement gives a constant one copy per dominator subtree below the common
dominator of its uses where no path runs two copies (doc/placement.md,
"Constants"); `22b59324` also split where the estimated frequencies of the
copies were lower ("split" below), `e22e7597` only on exclusive paths
("excl", the change). DynamoRIO counts only, `--code-bytes
--include-padding`, `--toolchain llvm23` (clang and llc 23.1.0), every
configuration from a pinned worktree.

```sh
B=".venv/bin/python scripts/bench.py --state ~/bench_state_claude3_leads --toolchain llvm23"
C="-c base=llpc:$BASE -c split=llpc:$SPLIT -c excl=llpc:$EXCL -e '' --code-bytes --include-padding --summary-top 0 -j 12"
# sqlite3 and zstd: work/run-3irvdme2
$B $C --external-flake zstd=$HOME/dev/zstd_bench zstd/test zstd/train \
  zstd/ref zstd/decompress MultiSource/Applications/sqlite3
# SPEC train: work/run-rapwbnqa
$B $C --external-flake spec=bench_suites/spec2006redist train
# LLVM SingleSource set, base and excl only: work/run-1hk3dp4n
$B -c base=llpc:$BASE -c excl=llpc:$EXCL -e '' --code-bytes --include-padding --summary-top 0 -j 12
```

| Program | executed instructions base | split | excl |
|---|---:|---:|---:|
| sqlite3 | 14,344,616,821 | 0.995 | 0.997 |
| zstd/test | 5,804,176,807 | 0.994 | 0.994 |
| zstd/train | 17,512,175,523 | 1.000 | 0.997 |
| zstd/ref | 50,211,307,713 | 1.003 | 0.999 |
| zstd/decompress | 52,290,713,616 | 1.016 | 1.004 |
| SPEC train (403.gcc integrate, 445.gobmk, 456.hmmer) | 546,065,417,198 | 0.99947 | 0.99938 |
| LLVM SingleSource (125 workloads) | 1,067,842,432,763 | | 0.99987 |

- excl against base: sqlite3 −40.6M, zstd +62.6M, SPEC −336.8M,
  SingleSource −142.3M (7 workloads better and 3 worse by more than 1000:
  Misc-C++-EH/spirit −94.2M, richards_benchmark −38.9M, Shootout/lists
  −6.0M, ReedSolomon −3.9M; oourafft +1.8M). 462.libquantum does not
  build from the 23.1.0 IR in any configuration (an `i2` vector element).
- sqlite3, excl: executed `xor` −24.9M (330.9M to 306.0M), `mov` −22.1M.
  sqlite3MemCompare −11.3M (its −1 leaves the hot path),
  sqlite3VdbeCursorMoveto −9.5M (−20%, the zero of the fast `return 0`
  no longer shares the entry with a cold call's argument), sqlite3ValueText
  −7.7M and sqlite3_malloc −3.1M (an early exit's zero),
  likeFunc −7.7M; sqlite3VdbeExec +6.0M, allocation. Static `xorl` 6,305
  to 6,399: a copy per path.
- zstd/decompress, excl: ZSTD_decompressSequences +216.1M, one `mov` per
  iteration of its hot loop (216,120,950): the back edge's parallel copy
  becomes a cycle of three registers, as `rbp` and `r12` swap roles. The
  two constants split in that function are outside the loop and not used
  in it, so this is the allocator's assignment, not placement.
  ZSTD_compressBlock_fast −20.1M.
- Executed bytes, excl: SingleSource +12.8G (1.003), all of it
  seidel-2d (+16.0G, 1.058): the inner loop's index went from `rdi` to
  `r9`, and every one of its twelve memory accesses takes a three-byte
  VEX prefix, with the same instructions. The others fall (stepanov
  abstraction −0.90G, Shootout/lists −0.51G, adi −0.50G).

### Rejected: splitting by estimated frequencies (split)

Splitting also where the copies' estimated frequencies add up to less than
the common dominator's (a cold path may then run two copies) gains a little
more on sqlite3 (sqlite3BtreeDataSize's zero leaves its entry, where a cold
restore path loops back to the fast test), but in
ZSTD_decompressSequences it splits a zero in four, and the hot loop's
allocation takes more reloads and moves: +869.8M (+2.9%) in that function,
+219M `(%rsp)` loads, `sub` becoming `neg; add`. zstd/decompress 1.016,
zstd/ref 1.003; the sum over sqlite3 and zstd 1.006.

### The other leads, evaluated

- **sqlite3Parser's zero block arguments** (341 switch-case edges, three
  `xorl` and a `jmp` each into the reduce's join): llc's cases set their
  zeros too, but BranchFolding merges the identical tails, so 25 cases jump
  to one `xor; xor; jmp` block. That saves static bytes and costs a jump where
  a case falls into a shared tail it would not otherwise reach; llpc
  executes fewer xors in sqlite3Parser than llc (the entry below). Not
  implemented, as asked.
- **setcc and cmov zeros**: sqlite3MemCompare's `xor; cmp; setg` repeats
  the comparison of the branch in front of it, since EFLAGS does not cross
  a block boundary; llc keeps the flags and writes `setg; movzbl`. That
  needs flags live across blocks, not a zeroing change. pageDestructor's
  `xor; cmp; lea; cmov` is four instructions against llc's five.

## 2026-10-28: whole-register values read narrow move narrow

`x86 regalloc: move whole-register values read only narrow as narrow
values` (branch `claude_2_narrow_defs`, `458d11c4`, measured before the
rebase onto main `a95dc153` as `ef8c617d`, which generates the same code as
the commit did then) against main `ccb8007a`, each from a pinned worktree.
DynamoRIO executed instructions and bytes of the benchmark's own image
(`-e '' --profile-summary --code-bytes`), `-march=native`, no timing;
the totals below are bench.py's, without alignment padding. Every
workload passes its check. State
`~/llparse_bench_state_claude2_round_20261025`; runs zstd
`work/run-alfdtwfo`, SPEC `work/run-d23lrfic`, LLVM `work/run-yrtovmw0`.
SPEC: the 11 train workloads of gcc, gobmk, hmmer and libquantum. LLVM:
`--code-size all`, 290 workloads.

```sh
C="-c base=llpc:$BASE -c narrow=llpc:$NARROW"
O="--state $STATE -e '' --profile-summary --summary-top 0 -j 12 --code-bytes"
.venv/bin/python scripts/bench.py $O $C \
  --external-flake zstd=$HOME/dev/zstd_bench zstd/decompress zstd/ref \
  zstd/test zstd/train
.venv/bin/python scripts/bench.py $O $C \
  --external-flake spec=bench_suites/spec2006redist train
.venv/bin/python scripts/bench.py $O $C --code-size all
```

The allocator decides as before. Of 2,342 modules compiled with both
checkouts (the `.ll` files of `test/`, zstd's, those of the four SPEC
programs and the LLVM suite's 1,643), all pass `--check-regalloc` and the
MIR verifier, and 2,337 differ only in the width of moves, frame offsets
and sizes and CFI; the others in a negation fold that now applies (upack),
labels after a removed identity move (nbench1), shifted rbp offsets (one
gcc file) and the new test functions. Register copies `movl` 68,914 →
88,823, 4-byte spills 25,148 → 46,055, 4-byte reloads 35,664 → 59,510,
`xchgl` 33 → 54, identity moves 1,522 → 1,138.

| Set | executed instructions | change | executed bytes | change |
|---|---:|---:|---:|---:|
| zstd, 4 workloads | 126,124,626,863 | −13,498,568 | 552,853,078,292 | −1,987,310,178 (−0.36%) |
| SPEC 2006 train, 11 workloads | 551,953,736,934 | −5,664,688 | 2,215,298,873,363 | −6,105,929,142 (−0.28%) |
| LLVM, 290 workloads | 2,303,700,818,831 | −17,668,227 | 10,461,811,373,963 | −12,039,105,535 (−0.12%) |
| `Applications/sqlite3` | 14,086,170,980 | −157,527 | 54,897,333,781 | −282,418,421 (−0.51%) |

Static bytes: zstd 735,604 → 733,096, sqlite3 594,127 → 591,539, gcc
3,091,311 → 3,084,400, gobmk 843,524 → 839,064, hmmer 324,013 → 323,219,
libquantum 44,623 → 44,457; the LLVM workloads together 18,625,549 →
18,582,915.

Per function, counted without nops: in zstd 6 functions lose more than
1,000 instructions and none gains, the most
`ZSTD_compressBlock_fast_extDict_generic`
(−6.4M in `ref` and in `decompress`), where a reload that is now 32 bits
leaves an identity `movl` that late combining removes. In SPEC 67 lose,
none gains; gobmk's `do_find_defense` loses the most (−1.9M in `arend`).
In LLVM 33 lose, SPASS `term_VariableSymbols` the most (−13.5M), and one
gains: gs `gs_matrix_multiply` (+1,791), with the same code in both
builds; it branches on uninitialized stack memory (the entry "narrow
copies, spills and reloads"). By bytes, functions whose instructions are
the same grow where frame layout moved a hot slot: density orders the
slots, a 4-byte slot with half the accesses of an 8-byte one ties with it,
and the 8-byte one moved from `(%rsp)` to `0x8(%rsp)` or `0x10(%rsp)` (lua
`luaD_precall` +642M, gobmk `do_trymove` +140M in `arend`) or past
`0x7f(%rsp)` (zstd `ZSTD_compressBlock_lazy2_row` +26M in `ref`).

A follow-up put the most accessed object at offset 0 where the
displacement bytes estimated from block frequencies said that saves bytes
(`a0a0e768`, measured as `d07aa681` on `ccb8007a`, runs zstd
`work/run-8cin30g3`, SPEC `work/run-8n0uyebt`, LLVM `work/run-r_jm3396`,
against `ef8c617d`). It changes no executed
instruction count beyond siod's conservative stack scan, and executed
bytes by zstd +140,625,437, SPEC −177,416,772, LLVM −17,431,982,726, of
which huffbench `compdecomp` −17,262,192,990 and `luaD_precall`
−892,903,328. gobmk's `find_connection_moves` (+400M in `arend`) and
`hashtable_partially_clear` (+140M) lose more than `do_trymove` gains:
the frequencies rank a large local above the spill slots, which move
beyond 8-bit reach. It was reverted (`cfbda572`; TODO.md).

## 2026-10-28: block placement against llc, the hottest pending chain next

Where llpc's sqlite3 and zstd code sits in the cache against llc -O3, and the
change of `bfa325cc` (branch `claude_3_block_placement`, on main
`ccb8007a`): when a chain ends, block layout continues with the hottest
pending chain rather than the first one found. DynamoRIO counts only,
`--code-bytes --include-padding`, so static and executed bytes include
alignment padding; IR as in the entry below, llc 21.1.8. State
`~/bench_state_claude3_leads`, every configuration from a pinned worktree.

```sh
B=".venv/bin/python $WORKTREE/scripts/bench.py --state ~/bench_state_claude3_leads"
Z="--external-flake zstd=$HOME/dev/zstd_bench zstd/test zstd/train zstd/ref zstd/decompress"
# llpc ccb8007a against llc: work/run-8h1_yh9f
$B -c llpc -c llc -e '' --code-bytes --include-padding --summary-top 0 -j 12 \
  $Z MultiSource/Applications/sqlite3
# base ccb8007a against an experiment: exp1 work/run-hpa645fz, the change
# (b8169663, the code of bfa325cc) work/run-hhyisu1f
$B -c base=llpc:$BASE -c exp=llpc:$EXP -e '' --code-bytes --include-padding \
  --summary-top 0 -j 12 $Z MultiSource/Applications/sqlite3
# SPEC train: work/run-4xd7vgir; zstd again: work/run-a7h3g8w5
$B --external-flake spec=bench_suites/spec2006redist -c base=llpc:$BASE \
  -c fix=llpc:$FIX -e '' --code-bytes --include-padding --summary-top 0 -j 12 train
```

Executed 64-byte lines and the rest come from the instruction rows of the
DynamoRIO profile: a line counts as executed when an executed instruction
overlaps it; "ideal" is the executed bytes packed without gaps.

### llpc against llc

| Program | executed instructions llpc | llc | llc/llpc | executed bytes llpc | llc | llc/llpc |
|---|---:|---:|---:|---:|---:|---:|
| sqlite3 | 14,103,661,291 | 14,461,035,173 | 1.025 | 55,031,078,303 | 53,565,540,159 | 0.973 |
| zstd/test | | | 1.023 | | | 0.978 |
| zstd/train | | | 1.009 | | | 0.967 |
| zstd/ref | | | 1.014 | | | 0.990 |
| zstd/decompress | 52,578,508,180 | 54,140,543,128 | 1.030 | 241,616,448,131 | 249,830,055,366 | 1.034 |

Static bytes with padding: sqlite3 608,901 llpc, 511,573 llc (0.840);
zstd 759,510 and 623,902.

| | executed lines | ideal | cold bytes in executed lines | executed padding |
|---|---:|---:|---:|---:|
| sqlite3 llpc | 3,408 | 2,249 | 73,218 | 17,490,311 instructions, 133.7M bytes |
| sqlite3 llc | 3,069 | 2,028 | 64,412 | 37,174,930 instructions, 232.5M bytes |
| zstd/decompress llpc | 2,094 | 1,662 | | 53.1M instructions |
| zstd/decompress llc | 1,786 | 1,487 | | 77.4M instructions |

- 99% of sqlite3's executed bytes lie in 1,211 lines for llpc (773 packed),
  1,080 for llc (696 packed): both pack about equally badly, and the larger
  footprint follows from the larger code, 3.95 against 3.70 bytes per
  executed instruction.
- sqlite3, bench_diff: llpc executes 471.98M direct jumps against llc's
  426.69M, 864.9M taken conditional branches against 993.7M, 1.337G taken
  branches in all against 1.420G. Its (%rsp) accesses are 1.084G against
  1.486G, its pushes and pops far fewer.
- sqlite3VdbeExec has +61.8M direct jumps. Its opcode dispatch is reached
  by a jump 30.5M times with both compilers. The header loop of OP_Column
  (15.4M iterations) takes three branches per iteration with llpc, one
  with llc, which keeps the IR order of the arms of an unbiased branch.
- zstd: both compilers execute the same 40,959,080 padding nops in
  ZSTD_decompressSequences, in front of a copy loop of about 1.35
  iterations per entry; executed padding is lower with llpc throughout.

### Rejected: ties favor the taken edge (exp1)

Breaking frequency ties toward the branch's taken target (IR true) in the
diamond rule and the order of edges:

| Program | executed instructions | exp1/base | executed bytes | exp1/base |
|---|---:|---:|---:|---:|
| sqlite3 | 14,106,259,333 | 1.000 | 55,966,869,732 | 1.017 |
| zstd/test | 5,836,507,681 | 1.008 | 23,966,319,705 | 1.007 |
| zstd/train | 17,647,869,872 | 1.005 | 73,624,819,406 | 1.000 |
| zstd/ref | 50,510,906,057 | 1.004 | 215,733,382,457 | 1.005 |
| zstd/decompress | 52,602,474,555 | 1.000 | 242,944,127,175 | 1.005 |
| total | 140,704,017,498 | 1.002 | 612,235,518,475 | 1.006 |

zstd/test and zstd/ref run 183M more direct jumps; sqlite3 executes as many
instructions in longer branch encodings.

### The hottest pending chain next

| Program | static bytes base | fix | ratio | executed instructions base | fix | ratio | executed bytes base | fix | ratio |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| sqlite3 | 608,901 | 606,753 | 0.996 | 14,103,661,291 | 14,103,745,952 | 1.000 | 55,031,078,303 | 54,925,695,987 | 0.998 |
| zstd/test | 759,510 | 757,748 | 0.998 | 5,788,580,734 | 5,788,668,070 | 1.000 | 23,802,100,629 | 23,596,067,779 | 0.991 |
| zstd/train | | | | 17,567,532,121 | 17,567,651,715 | 1.000 | 73,598,276,983 | 73,187,014,950 | 0.994 |
| zstd/ref | | | | 50,332,831,047 | 50,334,308,256 | 1.000 | 214,724,408,966 | 213,941,122,480 | 0.996 |
| zstd/decompress | | | | 52,578,508,180 | 52,579,473,307 | 1.000 | 241,616,448,131 | 240,997,754,459 | 0.997 |
| SPEC train (11) | 10,561,901 | 10,546,408 | 0.999 | 553,276,226,226 | 553,348,588,766 | 1.000 | 2,222,599,935,080 | 2,221,534,177,562 | 1.000 |

- SPEC by program: 403.gcc executed bytes 1.005 at equal instructions,
  445.gobmk arend 0.999, 456.hmmer 1.000 (+40M instructions, +0.02%),
  462.libquantum 1.000. The llvm-test-suite run was cut short; sqlite3
  stands for it.
- sqlite3: executed lines 3,408 → 3,364, the lines holding 99% of the
  executed bytes 1,211 → 1,186; direct jumps −3.6M; executed padding 17.5M
  → 21.2M instructions but 133.7M → 107.9M bytes; sqlite3VdbeExec 243 →
  234 executed lines.

## 2026-10-28: sqlite3/zstd call-preservation investigation

Investigation only, using the compiler at **92baff88**. No allocator behavior,
experiment set or default changed. The new observer
`analysis/codex11_x87/call_preservation.py` wraps `_try_preserve()` only in
its diagnostic process, snapshots candidates/costs/occupants and delegates to
the original implementation. Normal and observed assembly for all 4 requested
sqlite3 functions compare byte-for-byte equal; both use `--check-regalloc`.
The ordinary trace is `/tmp/codex11-sqlite3-allocation.trace`, input MIR
`/tmp/codex11-sqlite3-before-ra.mi`, probe results
`/tmp/codex11-sqlite3-observed.txt`. Reproduce with the original default-native
sqlite3 IR hash recorded below:

```sh
.venv/bin/python -m analysis.codex11_x87.call_preservation \
  --check-regalloc -d regalloc.regalloc \
  --function sqlite3VdbeRecordCompare --function sqlite3BtreeDataSize \
  --function sqlite3BtreeParseCellPtr --function sqlite3ValueText \
  sqlite3.ll -o sqlite3-selected.s
```

The cost column below is the allocator's static copy weight versus its
spill/restore estimate, **not** dynamic instructions or cycles. Every listed
failed preservation had **zero free surviving candidates**; its cost test
would permit a copy if a register existed.

| Function / call | At-risk values and cost evidence | Occupants / actual outcome |
|---|---|---|
| ValueText / MemGrow, bb3 | `%1` Mem pointer: 0.15625 vs 0.625; `%2` encoding: 0.15625 vs 0.9375 | All 6 callee-save registers hold caller entry values. Both arguments spill. Later memset restores/re-spills the pointer; llc uses RBX/EBP. |
| DataSize / BtreeMoveto, bb3 | `%1` cursor: 0.09375 vs 0.375; `%2` output: 0.09375 vs 1.4453125 | All 6 hold entry values. llpc frame offsets 0/8 carry the pointers; llc uses RBX/R14. |
| DataSize / ParseCellPtr, bb10 | cursor: 0.1605835 vs 1.1776123; output: 0.1605835 vs 1.5789795 | Same occupied entry registers; both pointers reload after the call. |
| ParseCellPtr / GetVarint, bb13 | `%1` page and `%3` CellInfo: each 0.625 vs 3.25 | RBX/R14 hold payload/header fields, the other saved registers entry values. Page and CellInfo spill; llc chooses R14/RBX for the pointers and saves additional registers for fields. |
| RecordCompare / SerialGet, bb52 | `%5` record pointer: 5.34637 vs 10.86246; first returned length `%211`: 5.34637 vs 21.05133 | RBX/RBP are record offsets, R12 field limit, R13/R14 varint positions, R15 materialized size-table address. These are useful residents, not unused entry values. KeyInfo and record pointers spill in **both** compilers; llc assigns saved registers to offsets and return lengths. |

The last row limits the original pointer hypothesis: replacing entry values
can address the first three functions, but RecordCompare requires a different
choice among real live values. It is not evidence for preserving every pointer.
`_try_preserve()` considers only free candidates; `_avoid_units()` expresses
a preference and cannot relocate fixed incoming arguments or evict an entry
value on its own. Copy profitability is not the failing test in these cases.

The old `~/dev/zstd_bench` corpus is absent here, so the static investigation
uses upstream **zstd v1.5.7**, commit
**f8745da6ff1ad1e7bab384bd1f9d742439278e99**. It is **not a substitute for a
multi-workload performance ledger**. Reproduction:

```sh
git clone --depth 1 --branch v1.5.7 https://github.com/facebook/zstd.git /tmp/codex11-zstd
# Run in /tmp/codex11-zstd/build/single_file_libs:
bash create_single_file_library.sh
# Then from the llparse checkout:
env NIX_ENFORCE_NO_NATIVE=0 NIX_HARDENING_ENABLE='' clang -O3 -march=native \
  -DNDEBUG -DZSTD_DISABLE_ASM -fno-stack-protector \
  -fno-asynchronous-unwind-tables -S -emit-llvm \
  /tmp/codex11-zstd/build/single_file_libs/zstd.c -o /tmp/codex11-zstd.ll
.venv/bin/python -m analysis.codex11_x87.call_preservation \
  --check-regalloc --function ZSTD_compressCCtx \
  --function ZSTD_createCCtx_advanced --function ZSTD_decompressSequences \
  --function ZSTD_compressBlock_fast_extDict_generic \
  /tmp/codex11-zstd.ll -o /tmp/zstd-selected.s
llc -O3 -relocation-model=pic /tmp/codex11-zstd.ll -o /tmp/zstd-llc.s
```

The final native IR SHA-256 is
`37ddec285638056594b0a4953116c7fc44ffcfee6b2a40936df18844209fc552`.
clang/llc are **23.1.0**, Python **3.14.7**. The initial standalone clang
invocation warned that Nix ignored `-march=native`; it was rerun with
`NIX_ENFORCE_NO_NATIVE=0` before collecting these final observations.
The definition disables upstream handwritten assembly, permitting the backend
comparison; no new C test or runtime checker was added.

- **ZSTD_compressCCtx:** at GetCParams, all 6 incoming data arguments fail
  preservation with no free survivor (RBP is a reserved frame register;
  the other 5 hold caller entry values). Context `%1` has copy/spill costs
  1/4; destination `%2`, 1/3. llpc saves context at −8(RBP), destination at
  −80(RBP), and source size at −16(RBP), reloading for later reset/end calls.
  llc holds context R13, destination R12 and source size RBX; it still spills
  destination capacity and source pointer. This is a direct entry-register
  opening seed, independent of the decoder's pressure problem.
- **ZSTD_createCCtx_advanced:** newly allocated context `%25` fails across
  memset (0.3125 vs 1.25), with all allocatable survivors holding entry
  values; llpc stores it at −16(RBP), llc retains it in R14. Later the default
  allocator **successfully** preserves it in RBX across ClearAllDicts once
  RBX is free. This is a timing/opportunity issue, not absent preservation.
- **ZSTD_decompressSequences:** at a memmove the allocator successfully
  preserves `%205`, `%48`, `%208` into R14/R15/R13, then `%206` fails with
  copy/spill costs 0.55509/7.03997 because every allocatable survivor is now
  occupied. llc likewise copies useful values into RBX/R13 and spills other
  residents. RBP being unoccupied in the SSA register map does not make it
  available: the frame reserves it.
- **ZSTD_compressBlock_fast_extDict_generic:** at Count2Segments in bb45,
  useful RBX/R12–R15 residents leave no free register; multiple values spill,
  including those with existing valid slots. At bb90, R12's `%20` already
  has a stack copy. llc keeps the input pointer in R13 but reloads the
  context and bounds too. These cases are controls against exchanging one
  expensive resident for another based only on pointer identity.

Concrete region-bounded entry-value exchange, consecutive-call residency and
diagnostic proposals are in `doc/regalloc_ideas.md` and TODO item 3. Existing
removed-experiment failures remain mandatory controls. Any prototype must be
default-off, checked with `--check-regalloc`, and evaluated on sqlite3, all
zstd inputs, SPEC and the full LLVM suite before proposing a default change.
There are no allocator speedup claims or local experimental wins here.


## 2026-10-28: final x87 and digit-loop profile (codex11_x87)

Compiler snapshot **92baff88** contains the four separate fixes: conversion
selection (**5909dcb2**), bounded expression fusion (**459af0e3**), pairing
across ordinary memory (**bf53ea25**) and unsigned divide width (**92baff88**).
Baseline is **c103c999**. The final default-toolchain run is
`/tmp/codex11-x87-final-profile.json`, work `run-x_04lllk`; all sqlite3 and
basicmath reference checks passed for base, final and llc. The IR hashes are
unchanged from the baseline entry. Command (using the Tcl-PATH wrapper below):

```sh
/tmp/codex11-bench -e '' --code-bytes --profile-summary --summary-top 12 -j 2 \
  -c base=llpc:/tmp/codex11-x87-base -c final=llpc -c llc \
  --json /tmp/codex11-x87-final-profile.json \
  MultiSource/Applications/sqlite3 \
  MultiSource/Benchmarks/MiBench/automotive-basicmath
```

Tool versions: clang **23.1.0**, llc **23.1.0** (harness `-O3
-relocation-model=pic`), generated LLVM tables **23.1.0**, Python **3.14.7**,
perf **7.2.7**, DynamoRIO **11.3.0-1**. Target is the default native
Genoa/znver4. No LLVM 21 or x86-64-v3 variant was measured. DynamoRIO executes
with inherited launch affinity; these are instruction counts, not perf
samples or cycle-speedup estimates. The earlier VM attribution limits remain.

Whole-function instructions include padding; program totals below exclude it:

| Function | base | final | change | llc |
|---|---:|---:|---:|---:|
| vxprintf | 7,560,788 | 6,441,055 | −14.81% | 5,134,132 |
| SolveCubic | 14,797,419 | 8,537,207 | −42.31% | 4,950,609 |

| Matched program instructions | base | final | llc |
|---|---:|---:|---:|
| sqlite3 | 14,519,635,716 | 14,518,516,059 | 14,250,323,333 |
| automotive-basicmath | 46,723,592 | 40,463,380 | 35,679,872 |

The sqlite3 total barely moves because formatting is a small part of this
workload. Basicmath improves **13.40%** in matched program instructions.
Static bytes: sqlite3 **612,824 → 611,248**, basicmath **4,498 → 3,971**.

`vxprintf` now executes **5,726 DIV32**, **0 DIV64**, versus the baseline's
**11,452 DIV64** and llc's **5,726 DIV32 / 0 DIV64**. The wide fallback is
present and covered by the LLVM runtime checker, but this input never takes
it. Pairing preserves one quotient/remainder result through the intervening
memory operations. The width guard adds branches and moves: compared with
the expression-only snapshot, the final function has **42,842 more
instructions**, **5,726 more conditional branches**, **5,726 more direct
jumps**, and **5,222 more RSP stores**. Whole sqlite3 rises **42,918**
instructions. This is an explicit instruction-count trade for fewer, narrower
divides, not an instruction-count win from the division changes themselves.
No cycle improvement is claimed without a dedicated quiet-machine comparison.

All **155,010 fnstcw**, **155,010 fldcw** and **77,505 orw** conversion
executions disappear. There remain **77,505 fisttpl**, matching llc.
`vxprintf` fldt executions fall **599,327 → 444,317**, fstpt
**282,882 → 127,872**; its RSP loads/stores fall
**1,446,736/1,565,801 → 981,706/1,105,993**. llc still has much less x87
scratch traffic: the bounded selector does not retain shared/loop-carried
extended values across block boundaries. That is remaining design work,
not a claim that the backend now has a full x87 register-stack allocator.


## 2026-10-28: completed x87 coverage sweep

`analysis/codex11_x87/sweep.ll` now has **48 functions**: the original 46
plus float-width bridging and division. llc 23.1.0 compiles all at both
**-O0 and -O3**, with PIC. llpc has no optimization-level switch; the same
pipeline is compared against both. The original baseline supports **24/46**;
final **92baff88 supports 40/46**, plus both new functions (**42/48**).
The original-function outcomes are retained in
`/tmp/codex11-x87-sweep/{baseline,final}.json`, individual assembly in that
directory, and llc's two whole-corpus outputs in `llc-O0.s` / `llc-O3.s`.

| Case | Baseline llpc | Final llpc | llc -O0 / -O3 |
|---|---|---|---|
| signed i16/i32/i64 and unsigned i16/i32/i64, both directions | only signed i32/i64 | all, SSE3 fisttp and SSE2 fallback | all; fisttp with SSE3, control-word fallback otherwise |
| float/double bridges, add/sub/mul/div | balanced per-op scratch sequences | bounded stack expressions, XMM boundaries | stack arithmetic at both levels; optimized forms fold more memory operands |
| 14 nonconstant fcmp predicates | fucomip plus local boolean materialization | same semantics, can consume fused expressions | fucomi/fucomip plus ordered/unordered condition handling |
| fneg/select | XMM sign-bit xor and mask select | same fallback, fneg can fuse | x87 sign operation / conditional moves where selected |
| explicit fp80 load/store | rejected | rejected | fldt/fstpt of 10 significant bytes |
| fp80 arguments/return | rejected | rejected | stack arguments / ST0 return |
| sinl call, llvm.fabs.f80 | rejected | rejected | supported |

The chain has **39 static instructions** in baseline llpc, **14** after
fusion, and **11** in llc at either level (directives and labels excluded).
llpc's remaining stack adjustment and input/boundary moves explain the
small-corpus gap. NaN/negative-zero/precision/range behavior and stack balance
are checked by the runtime modules; integer conversions also repeat all
ambient rounding modes and preserve them. Undefined float-to-integer cases
are not assigned expected integer results.

For actual optimized suite IR, llc -O0 and -O3 were also compiled and
inspected: vxprintf is **3,779 / 1,813 static instructions** respectively,
with **18 fisttpl** sites and **no fnstcw** at either level; SolveCubic is
**184 / 172** instructions and has **5 fstpt** sites at both levels. O0
spills extended values to memory but does not shuttle every intermediate
through XMM; O3 retains more of the x87 stack and folds memory operands.
These are backend O levels on the same clang -O3 IR, not a frontend -O0
comparison. `Misc/ldbl` is absent from this suite checkout. Only sqlite3 and
basicmath have optimized fp80 IR among the source-selected sqlite3,
basicmath, spirit and lame programs; spirit/lame are controls as noted below.

The separate llc 23.1.0 **-O0** harness check/profile also passed both real
programs on the **same IR hashes**, report `/tmp/codex11-x87-O0-check.json`,
work `run-88gwcuo6`. A temporary Python launcher changed only the imported
harness's `LLC_OPTIONS` tuple to `('-O0', '-relocation-model=pic')`; the
repository default stays -O3 and cache keys include that tuple. Tcl was put
on PATH as in `/tmp/codex11-bench`. Total process DynamoRIO instructions
including libraries were **34,415,313,405** for sqlite3 and **1,651,855,815**
for basicmath; these are not the matched-image totals used in the final table.
The first sandbox attempt could not access Nix's fetcher cache and omitted
Tcl from PATH; it produced no valid measurement and was rerun successfully.

Final verification after the diagnostic and documentation: lint passes;
`bash scripts/test.sh -n8 --require-prysk` passes **8,635 tests, 372 skipped**
in **121.91 s**. The required LLVM runtime checkers and MIR captures run in
that suite. The work includes no allocator default change.


## 2026-10-28: bounded unsigned division width (codex11_x87)

The digit-loop dividend is a full i64 loop value; it is **not statically
known to fit i32**. Its divisor is a zero-extended byte. llc 23 emits an
upper-half test and DIV32/DIV64 alternatives, not unconditional narrowing.
The selector now uses unsigned bounds for both operands: two bounded operands
select DIV32 directly; a bounded divisor with an unbounded dividend selects
a guarded DIV32/DIV64 pseudo. Arbitrary wide divisors retain DIV64.

`divrem_width_asm.mi` checks static narrowing, the guard and wide-divisor
fallback. The LLVM runtime checker compares quotient and remainder at the
2^32 boundary, near 2^64, with large divisors and in a digit loop. Both llpc
and llc `-O3` pass. The full suite after both division fixes passed **8,635
tests, 372 skipped**, in **121.21 s** with 8 workers and the required prysk
guard. Lint and type checks pass. Toolchain remains clang/llc **23.1.0**,
Python **3.14.7**, perf **7.2.7**, DynamoRIO **11.3.0-1**, native target.

The expression-only snapshot **459af0e3** completed separately in
`/tmp/codex11-x87-expression-profile.json`, work `run-fupxz41o`; all reference
outputs passed. Same IR hashes and baseline as the conversion entry below.
Counts here include function padding:

| Function | c103c999 | conversion fix | expression fix | llc |
|---|---:|---:|---:|---:|
| vxprintf | 7,560,788 | 7,173,263 | 6,398,213 | 5,134,132 |
| SolveCubic | 14,797,419 | 14,797,419 | 8,537,207 | 4,950,609 |

Expression fusion removes a further **775,050 instructions** from vxprintf
and **6,260,212 (42.31%)** from SolveCubic. Against the original baseline,
vxprintf improves **15.38%**. SolveCubic RSP loads/stores fall from
5,065,910/5,057,093 to 2,351,903/2,343,086. Whole basicmath matched-image
instructions excluding padding fall **46,723,592 → 40,463,380 (13.40%)**;
sqlite3 falls **14,519,635,716 → 14,518,473,141**. These are instruction
counts, not a claim about end-to-end cycle improvements.


## 2026-10-28: quotient/remainder sharing across ordinary memory

The sqlite3 integer digit loop has an ordinary table load and output-byte
store between its urem and udiv of identical SSA operands. Pairing previously
stopped at the load. The selector now follows a proven serial state chain
through ordinary memory, retains the first divide and forwards the eliminated
second member's own incoming state. Calls, atomics and volatile accesses
still block pairing. This changes no allocation heuristics.

`divrem_memory_asm.mi` shows one divide for each compatible pair and separate
divides after a changed divisor. The runtime LLVM checker verifies quotient,
remainder and the intervening stored value under ordinary and serial-state
selection, and against llc 23.1.0. Existing explicit-state captures also pass,
including the reversed-state case that must remain separate. Measurements
will include this fix in the final default-toolchain snapshot.


## 2026-10-28: bounded x87 expression fusion (codex11_x87)

The second fix covers local expression trees with one balanced x87 program.
Inputs and boundary results retain the existing XMM representation, while
covered arithmetic and exact extensions keep intermediates on the x87 stack.
Call/effect intervals, shared arithmetic and block arguments remain boundaries;
programs are limited to 24 covered operations, 8 inputs and stack depth 8.
The emitted chain test uses popping arithmetic and duplicates live stack
inputs instead of reloading them. The MIR operand model includes all variadic
register inputs and survives selection re-parsing and allocation verification.

The runtime LLVM IR checker compares llpc with llc 23.1.0 `-O3`, testing
extended precision beyond binary64, extended exponent range, negative zero,
NaNs, a clobbering call, branches, shared values and deep expressions, repeated
100 times to expose stack leaks. Lint passed; the full suite passed **8,624
tests, 368 skipped**, in **120.57 s** with 8 workers. The earlier automatic
worker invocation collected nothing; this explicit-worker run includes the
required prysk guard and the new MIR assembly capture.

The separate conversion-only measurement of **5909dcb2** completed in
`/tmp/codex11-x87-fisttp-profile.json`, work `run-t6l1ysxp`. It uses the same
clang/llc **23.1.0**, native target, Python **3.14.7**, perf **7.2.7** and
DynamoRIO **11.3.0-1** as the baseline below. Both compiler variants and llc
passed both reference outputs. These are deterministic executed instructions
including function padding, not sampled cycles:

| Function | baseline c103c999 | conversion fix | llc |
|---|---:|---:|---:|
| vxprintf | 7,560,788 | 7,173,263 | 5,134,132 |
| SolveCubic | 14,797,419 | 14,797,419 | 4,950,609 |

`vxprintf` loses **387,525 instructions (5.13%)**: all **155,010 fnstcw**,
**155,010 fldcw** and **77,505 orw** executions disappear; **77,505 fisttpl**
replace the old fistpl conversions. Its RSP loads and stores each fall by
155,010. Basicmath has no affected integer conversion and is unchanged.
Expression-fusion measurements follow after the compiler snapshot is committed.


## 2026-10-28: x87 integer conversion selection (codex11_x87)

The first fix selects `fisttp` for signed conversion when SSE3 is enabled,
retains the control-word fallback for older targets, and supplies narrow
signed/unsigned conversions plus full unsigned i64 conversion in both
directions. Unsigned fp80-to-i64 subtracts 2^63 conditionally before signed
conversion and restores the integer high bit; unsigned i64-to-fp80 corrects
a signed conversion by exactly 2^64 for negative input bits. These thresholds
are exactly representable in extended precision. The fptoui input range is
tested through 2^64−2048 via double inputs and through 2^64−1 by an internal
unsigned roundtrip; signed i64 endpoints roundtrip without binary64 loss.

`fp80_conversions.mi` checks selection with and without SSE3;
`cg.fp80_conversions.t` runs the LLVM IR checker against llpc and llc `-O3
-relocation-model=pic`. The checker repeats all 4 rounding modes 32 times,
checks truncation independently of the mode and verifies that the mode is
preserved. NaN/out-of-range float-to-integer results are poison and are not
given expected integer values. Direct and oracle runtime checks passed.
Lint passed; the full suite passed **8,618 tests, 364 skipped**, in **46.11 s**.

Fresh baseline DynamoRIO data is retained in
`/tmp/codex11-x87-baseline-profile.json`, work `run-p_ket3zb`, from the
unchanged compiler at `f449fccd`. IR digests with default clang 23.1.0/native:

| Program | IR SHA-256 | fp80 in optimized IR |
|---|---|---|
| sqlite3 | `1643e85ee5efb9cb762e583417a59d4e057be2db7301600351024e26fbc78b99` | yes |
| automotive-basicmath | `e0405d30b8a487ed12407b6f1bcc93846689ca2f17f2a6086b1d386e0b7f1fef` | yes, cubic.c |
| spirit | `c0cba41e7ee496150b769466483cf94d5bb57be6658578e51c968f01e7cd7036` | no |
| consumer-lame | `2e2136071dc4e24cd51497c375f525b4cb8519c76cde02441047a77c129e435e` | no |

Source spelling alone over-selects long-double benchmarks: spirit and lame
have no optimized fp80 IR here and become controls, not x87 improvement
claims. The immutable IR set is `data/376abd92b9d7ce61dbc7868acd4476ff5f13796cbaa0f4fbf7f70752cf2281ce.ll_files`
under the existing state. Baseline whole-function counts including padding:

| Function | llpc executed instructions | llc executed instructions |
|---|---:|---:|
| sqlite3 vxprintf | 7,560,788 | 5,134,132 |
| basicmath SolveCubic | 14,797,419 | 4,950,609 |

The pinned baseline checkout `/tmp/codex11-x87-base` is at `c103c999` with
identical generated tables; it supports explicit base/fix comparisons while
this branch continues. Per-fix measurements will name the measured commit.


## 2026-10-28: x87 sweep baseline (codex11_x87)

Branch `codex11_x87` starts at `c103c999` (the local project main, fetched
before changes). The orchestrator's toolchain amendment was explicitly
withdrawn: these experiments use only the default clang/llc **23.1.0** on
PATH, `--march native` (Genoa/znver4). There are no LLVM 21 or x86-64-v3
datasets. Python is **3.14.7**, perf **7.2.7**, the generated tables use LLVM
**23.1.0**, and DynamoRIO is the pinned **11.3.0-1**. The VM/sampling caveats
of the sqlite3 entries below still apply. Numeric measurements go in this
log; the selector design and remaining work go in `doc/x86_isel.md` / TODO.

`analysis/codex11_x87/sweep.ll` is a small reproducible coverage corpus.
Both `llc -O0` and `llc -O3` accept it; their assembly, plus the individual
baseline llpc functions and rejection diagnostics, are retained in
`/tmp/codex11-x87-sweep/`. llpc has no equivalent optimization-level switch;
its ordinary pipeline is compared with both llc levels. The corpus has
46 functions, of which 24 compile at the baseline. Supported: signed
i32/i64 conversions, fp80 arithmetic chains, all 14 nonconstant fcmp
predicates, and fneg/select. Rejected: signed i16 conversions, every
unsigned integer conversion, explicit fp80 loads/stores, fp80 arguments
and returns, an external long-double libm call, and `llvm.fabs.f80`.
The errors agree with the boundaries documented by the current selector.

The source of `Misc/ldbl` named in the task is absent from this pinned
llvm-test-suite (`4eee8855ad0dcf5683cb11822314401ea7ea1617`). Source and IR
discovery therefore use the programs actually present: sqlite3,
MiBench automotive-basicmath, Misc-C++-EH/spirit and consumer-lame.
The existing sqlite3 baseline instruction profile is
`/tmp/codex11-sqlite3-instructions.json`, work `run-nzyvh4uu`, with unchanged
compiler code at this branch base. A fresh checked baseline build for the
long-double candidates is retained in `work/run-j1i0tkf7` under
`/tmp/codex11-sqlite3-state`; its report is
`/tmp/codex11-x87-baseline.json`. Profiling is requested in a separate run
because `--no-run` suppresses profiling even with `--profile`.


## 2026-10-28: sqlite3 on Genoa — assembly hypotheses (codex11 step 4)

These are the top 5 candidates from the **hardware-cycle** table in step 3,
in that order; the two sampler disagreements remain explicit. No compiler
change or microbenchmark substitution was made. Disassembly came from
`objdump -d --no-show-raw-insn --disassemble=FUNCTION` on the actual batch A
executables. Saved copies are in `/tmp/codex11-sqlite3-assembly/`, with
`llpc-FUNCTION.asm` / `llc-FUNCTION.asm` names; dynamic counts below come
from the linked instruction CSVs of `run-nzyvh4uu`. Addresses are ELF
addresses in the zero-padding executable, not ASLR runtime addresses.

1. **`sqlite3VdbeRecordCompare`: register allocation and longer encodings are
   the strongest candidates.** It executes 30.31M fewer instructions but
   466.88M more encoded bytes (2.704G versus 2.237G), with a 2,332-byte body
   versus 1,691. The llpc frame reserves `0xf8` bytes versus llc's `0xa8`;
   llpc pushes 2 registers at entry and explicitly spills additional saved
   values deeper in the function, while llc pushes 6. The loop around
   `0x2ad60` reloads multiple counters/pointers from stack slots, then
   `0x2ad9e..0x2adb2` reloads 6 incoming values before processing the next
   serial type. llc keeps more loop state in registers, although it too
   spills. llpc executes 90.82M explicit RSP loads and 138.22M stores,
   versus 69.87M/92.02M; including push/pop, stack-memory instructions
   increase by about 26.6M despite the lower overall instruction count.
   These are stack accesses, not all proven allocator spills. Entry positions
   are line offset 48 versus 16; the recorded loss changes with offsets
   (15.00M–41.76M for the 8 frequency-sampled offset means), but remains
   positive in hardware, fixed-period and clock views. The global I-cache
   and decoder excess is consistent with this larger body/operand encoding;
   the data dependencies and stack traffic provide an additional backend
   explanation. No per-function I-cache counter was measured, so the
   front-end contribution is not isolated.

2. **`sqlite3BtreeParseCellPtr`: stack-dependent value flow and layout are
   plausible, but the regression is unconfirmed.** It executes 40.31M fewer
   instructions while executing 433.81M more bytes, 2.856G versus 2.422G;
   body sizes 839 versus 642 bytes. llpc trades llc's larger push/pop prologue
   for 42.78M explicit RSP loads and 42.78M stores. This does *not* increase
   total stack-memory instructions once push/pop are included: it moves them
   into the payload/header paths. For example `0x1a8ab` stores the parsed
   value and `0x1a8b8` immediately reloads it into another register; each
   executes 7,364,959 times. llc keeps the value in EBP across that path and
   the `sqlite3GetVarint` call. llpc's common short decode path falls into
   the common header code; llc's joins lie farther into its unrolled decode
   chain. Entry offsets are 0 versus 48 and frequency-sampled losses range
   5.96M–56.81M across offset means. That supports sensitivity to layout,
   encoding and dependent stack accesses as hypotheses. However CPU-clock
   estimates a **18.04M-cycle win**, against hardware's **26.94M loss**
   (fixed period +18.47M): do not optimize this function based on the
   hardware rank alone.

3. **`sqlite3ValueText`: extra call-preservation work is real, but the
   sampled cycle loss is not validated.** llpc's 346-byte body versus llc's
   283 executes +30.66M instructions and +176.33M encoded bytes. llpc keeps
   the arguments in 2 stack slots across calls; llc uses RBX/EBP. There are
   15.34M explicit RSP loads and 15.34M stores versus none in llc; llc instead
   has extra push/pop saves. The pointer store at `0x7c49` executes
   7,663,420 times. Both entries have line offset 16, so function-entry
   alignment alone cannot explain a difference, although the internal branch
   targets differ. llpc uses extra explicit zeroing and repeated argument
   loads/encoding masks. Those differences justify investigating the value
   placement, but the hardware-derived 3.57M cycles for llc is implausible
   for its 284.01M instructions. CPU-clock changes the apparent +21.23M
   hardware loss to a 2.49M win. This is principally an attribution warning,
   not evidence for a confirmed large performance bug here.

4. **`vxprintf`: x87 legalization/selection is a concrete latency hypothesis,
   with consistent sampling evidence.** Hardware/fixed-period/clock losses
   are +17.27M/+17.52M/+17.79M cycles. The llpc body is 10,514 versus 7,202
   bytes, executes 7.56M versus 5.13M instructions, and executes 1.447M
   explicit RSP loads plus 1.566M stores versus 0.292M/0.431M. Extended
   precision values repeatedly travel through XMM, stack temporaries and
   x87 (`movups; fldt; ...; fstpt; movups`) instead of remaining on the x87
   register stack. llpc executes 599,327 `fldt` and 282,882 `fstpt`.
   In decimal digit conversion, e.g. `0x585b..0x5875`, it saves the x87
   control word twice, sets truncation, loads it, runs `fistpl`, then restores
   it. Across the function this means 155,010 `fnstcw`, 155,010 `fldcw`,
   77,505 `fistpl`. llc uses 77,505 `fisttpl` and 77,505 `fisubl`, keeping
   the arithmetic on the x87 stack and avoiding the control-word changes.
   This is a stronger concrete explanation than entry alignment (48 versus
   0) or the global front-end counters alone. The integer-format loop also
   emits 2 64-bit divides per digit in llpc (11,452 executed divisions),
   while llc executes 1 32-bit divide (5,726); that is a smaller additional
   latency source. The claim is about emitted sequences and consistent
   attribution, not a measured division/x87 latency breakdown.

5. **`sqlite3BtreeDataSize`: preserving pointers in memory places reloads
   on the return path.** It executes 25.19M fewer instructions, but 25.04M
   more bytes (695.36M versus 670.32M) and has a 257-byte versus 234-byte
   body. On the common parse-cell path `0x294d7..0x294f4`, llpc stores 2
   pointers, calls `sqlite3BtreeParseCellPtr`, then reloads both to get the
   result and write the destination. Each of those 4 memory operations runs
   6,246,912 times. llc carries those pointers in RBX/R14. llpc therefore
   executes 12.49M explicit RSP loads and 12.49M stores; llc has none, with
   more push/pop instead. Total stack-memory instruction count including
   push/pop is lower in llpc, so this hypothesis is about where the loads
   sit on the dependency path, not simply more memory operations. Its
   entry is line offset 16 versus 48. All sampling methods give a loss
   (+15.19M/+18.41M/+15.35M), and all frequency-sampled offset means have
   the same sign, though they range 0.67M–45.58M. Pointer reload latency
   and local layout are credible contributors; current data cannot split
   their costs.

The large dispatcher remains relevant beyond the hardware top 5:
`sqlite3VdbeExec` is 25,892 versus 20,379 bytes and executes +303.24M
instructions, +1.814G encoded bytes. The hardware sampler assigns it only
+13.50M cycles while CPU-clock assigns +129.65M. That disagreement is
another reason not to infer that only the small top-ranked functions cause
the whole-program gap. Conversely `patternCompare` executes +255.73M
instructions yet wins in all sampling methods; instruction count alone is
not a reliable latency model on this workload.

The guest exposes only `cpu`, `software`, `msr`, breakpoint and probe/
tracepoint PMUs: no `ibs_op`/`ibs_fetch`. `perf stat -e cycles:upp -- true`
fails with “No supported events found” / precise request unsupported.
Thus a precise AMD IBS cross-check is unavailable here. Upstream
[perf IBS documentation](https://linux.googlesource.com/linux/kernel/git/torvalds/linux/+/e34a79b96ab9d49ed8b605fee11099cf3efbb428/tools/perf/Documentation/perf-amd-ibs.txt)
describes its precise-IP sampling; [Intel's PEBS discussion](https://www.intel.com/content/www/us/en/developer/articles/technical/timed-process-event-based-sampling-tpebs.html)
describes reduced skid. Those are useful capabilities to verify on a future
host, rather than assuming the CPU brand or virtualized PMU guarantees them.
This investigation continues on the present AMD guest.


## 2026-10-28: sqlite3 on Genoa — function attribution (codex11 step 3)

The checked, timed binaries of step 2 were profiled without changing the
compiler. `scripts/sqlite3_cycles.py` runs the suite's exact
`-init sqlite3rc :memory: < commands` input in its private runtime snapshot,
pins the program to CPU 4, isolates the controller from sibling 5, and
alternates llpc/llc order between repetitions. All 8 offsets, 3 recordings
per configuration/offset, at 9,999 Hz for `cycles:u`. This collected
303,222 llpc and 298,717 llc samples. Raw perf data, symbolized samples,
stderr and uptime before every recording are in
`/tmp/codex11-sqlite3-cycles/`; `summary.json` retains individual results.
No lost-sample/throttling/error messages were reported. Initial uptime load
13.21/4.78/2.36 was residual from the just-finished full test run; host
process inspection confirmed no remaining test/build compute jobs, and
there were none concurrent with recording. The load decayed during the run.

For each recording, each function's **self** sample-period sum is divided
by the sum for *all* samples (libraries/unknown symbols included), then
multiplied by that exact executable's native perf-stat median from batch A.
The table averages these estimates over repetitions and offsets. This
keeps the native whole-program cycle totals, removes profiler overhead
from their scale, and does not redistribute library costs into callers.
It is statistical attribution, with hardware skid/interrupt delivery and
phase effects; it is not an exact cycle counter around each function.

DynamoRIO profiling and code bytes are in
`/tmp/codex11-sqlite3-instructions.json`, work `run-nzyvh4uu`. Baseline
executables are byte-for-byte identical to batch A: llpc SHA-256
`5121934c1353bac633c539de19443e6cc70a4aaf21fb970d6973da34a9c944f8`, llc
`57e08af7a31369c7465f525651f7b7aa084ec9c099fba8f01447603a1d912f92`.
Function instructions below include executed alignment nops. Main-image
totals are 14,554,968,006 llpc and 14,300,528,954 llc; excluding padding,
14,519,635,716 and 14,250,323,333, respectively. Encoded executed bytes
excluding padding are 56,399,761,378 and 52,947,275,998. Shared-library
instructions are outside these function totals. DynamoRIO's REP convention
differs from the hardware instruction event; do not subtract its all-image
Ir from perf as if they had the same counting convention. DuckDB was not
needed: its wheel could not load `libstdc++.so.6` in this shell, so the
existing JSON/instruction-CSV path supplied the exact function counts.

```sh
/tmp/codex11-bench -e '' --code-bytes --profile-summary --summary-top 30 \
  -j 1 -c llpc -c llc --json /tmp/codex11-sqlite3-instructions.json \
  MultiSource/Applications/sqlite3
# Use the same PATH (the Tcl bin directory prepended) as /tmp/codex11-bench.
.venv/bin/python scripts/sqlite3_cycles.py \
  /tmp/codex11-sqlite3-state/work/run-w4m1d99n \
  --out /tmp/codex11-sqlite3-cycles --cpu 4 --frequency 9999 \
  --offsets 0 16 32 48 64 80 96 112 --repeat 3
.venv/bin/python scripts/sqlite3_cycle_report.py \
  /tmp/codex11-sqlite3-cycles /tmp/codex11-sqlite3-instructions.json \
  --crosscheck /tmp/codex11-sqlite3-clock --top 15 --wins 8
```

Two independent sweeps check the attribution, again 8 offsets and 3
repetitions each: `--event cpu-clock --frequency 9999` to
`/tmp/codex11-sqlite3-clock` (278,983/273,273 samples), and
`--period 499979` for cycles to `/tmp/codex11-sqlite3-period`
(214,892/211,882 samples). Loads before those batches were
0.58/2.58/1.97 and 0.71/2.17/1.87 respectively, without concurrent compute.
CPU-clock shares scaled by native cycles assume a common average cycle
rate within a run; they are a cross-check, not another hardware-cycle event.
The fixed-period sampler largely confirms the frequency sampler, but
CPU-clock changes several short-function rankings. In particular llc's
sampled `sqlite3ValueText` is only 3.57M cycles for 284.01M instructions,
which is not a plausible direct measurement of its work. This demonstrates
attribution bias; neither sample count nor repeating the same hardware
sampler removes it. The function-level differences below are candidates,
not a precise accounting of the cycle gap.

Selected functions sorted by **llpc minus llc** hardware-sampled cycles;
the final rows are the largest wins. `Mcycles` and `Minsts` are millions.
The cross-check column is the CPU-clock-derived cycle delta. Entry positions
are ELF symbol addresses modulo 64 in the zero-padding binary; all listed
entries are aligned to 16 bytes, but their cache-line positions differ.

| Function | llpc Mcycles | llc Mcycles | delta Mcycles | clock delta Mcycles | llpc Minsts | llc Minsts | start mod64 llpc/llc |
|---|---:|---:|---:|---:|---:|---:|---:|
| sqlite3VdbeRecordCompare | 155.13 | 126.97 | +28.16 | +8.10 | 567.04 | 597.35 | 48/16 |
| sqlite3BtreeParseCellPtr | 200.23 | 173.29 | +26.94 | -18.04 | 760.76 | 801.07 | 0/48 |
| sqlite3ValueText | 24.80 | 3.57 | +21.23 | -2.49 | 314.68 | 284.01 | 16/16 |
| vxprintf | 21.61 | 4.34 | +17.27 | +17.79 | 7.56 | 5.13 | 48/0 |
| sqlite3BtreeDataSize | 85.35 | 70.16 | +15.19 | +15.35 | 194.30 | 219.49 | 16/48 |
| sqlite3VdbeExec | 1179.25 | 1165.75 | +13.50 | +129.65 | 4392.62 | 4089.38 | 16/32 |
| sqlite3VdbeChangeEncoding | 13.37 | 4.89 | +8.48 | +8.67 | 63.92 | 74.15 | 16/48 |
| applyNumericAffinity | 9.73 | 2.23 | +7.51 | +6.75 | 51.48 | 51.48 | 0/16 |
| sqlite3BtreeInitPage | 70.52 | 63.03 | +7.49 | -0.74 | 230.80 | 213.38 | 0/48 |
| sqlite3VdbeDelete | 14.40 | 7.93 | +6.48 | +6.90 | 24.27 | 24.34 | 48/16 |
| sqlite3BtreeInsert | 16.19 | 9.98 | +6.21 | +1.41 | 48.29 | 43.77 | 16/32 |
| likeFunc | 31.79 | 25.66 | +6.13 | +4.61 | 178.57 | 163.26 | 16/48 |
| insertCell | 44.75 | 39.72 | +5.03 | +2.29 | 69.98 | 65.07 | 32/16 |
| sqlite3WhereBegin | 29.75 | 25.06 | +4.70 | +5.72 | 66.40 | 62.42 | 32/48 |
| moveToChild | 28.18 | 23.62 | +4.55 | +3.12 | 103.61 | 107.06 | 0/16 |
| sqlite3BtreeMoveto | 210.65 | 216.44 | -5.79 | +9.35 | 513.47 | 488.98 | 32/32 |
| freeP4 | 6.16 | 15.34 | -9.18 | -7.92 | 15.84 | 34.03 | 16/48 |
| balance_nonroot | 96.42 | 112.56 | -16.14 | -10.23 | 291.86 | 299.86 | 16/48 |
| sqlite3VdbeSerialGet | 106.16 | 123.24 | -17.07 | -11.65 | 316.82 | 316.82 | 16/48 |
| sqlite3VdbeMemCopy | 219.25 | 236.68 | -17.43 | +5.19 | 137.09 | 142.53 | 16/0 |
| sqlite3MemCompare | 39.80 | 63.80 | -24.00 | -36.44 | 275.12 | 429.63 | 0/0 |
| sqlite3VdbeMemDynamicify | 24.10 | 58.22 | -34.12 | -45.92 | 112.67 | 112.75 | 0/0 |
| patternCompare | 580.07 | 622.35 | -42.28 | -73.93 | 3013.93 | 2758.20 | 48/16 |

`sqlite3VdbeRecordCompare` and `sqlite3BtreeDataSize` lose despite fewer
instructions in all sampling views. `sqlite3VdbeChangeEncoding` is another
such case. `sqlite3BtreeParseCellPtr` only loses in the hardware views;
CPU-clock reverses it, so it is not a confirmed regression. Conversely,
`patternCompare` wins despite more instructions in every view. The clear
fewer-instruction wins include `sqlite3MemCompare`, `freeP4`, and
`balance_nonroot`. `sqlite3VdbeMemDynamicify` and `sqlite3VdbeSerialGet`
win with almost unchanged instruction counts. `sqlite3VdbeMemCopy` and
`sqlite3BtreeMoveto` change sign with the sampler; avoid using their hardware
rankings alone. Hardware sampling assigns 4.147889G/4.119913G cycles to
the matched main-image functions, leaving 286.70M/262.43M in libraries or
unmatched symbols. The code-generated full sorted table is
`/tmp/codex11-sqlite3-functions.md`; regenerate it with `--top 0`.

The fixed-period deltas for the hardware top 5, in the table's order, are
**+24.20M, +18.47M, +21.99M, +17.52M, +18.41M** cycles. All 8 offset-mean
deltas are positive for these 5 in the frequency sweep, yet the software
cross-check still changes 2 signs: offset averaging alone is not sufficient
to validate short-function attribution in this guest.

Both helpers passed `ruff` and `ty`; the full lint/test scripts were also
run after adding them. No compiler pass or emission behavior was changed.


## 2026-10-28: sqlite3 on Genoa — whole-program timing (codex11 step 2)

Same compiler/IR/setup as the next entry. Two fresh perf batches, pinned to
CPU 4, sibling 5, controller excluded from both; 8 offsets (0 through 112
bytes, step 16), median of 5 independent runs per offset, then the mean of
those medians. Every correctness check passed again. No sibling activity
was detected in either batch. Host process inspection showed setup/tests
finished. `uptime` before batch A: load 1.89/3.85/1.93 (decaying from tests,
no active compute job); before B: 0.43/2.47/1.71. No compilation/profiling or
test jobs ran concurrently with fresh measurements. A runs llpc then llc,
B reverses the order. State and retained work:

- A: `/tmp/codex11-sqlite3-perf.json`, `work/run-w4m1d99n`.
- B: `/tmp/codex11-sqlite3-dispatch.json`, `work/run-_zd0gyoa`.
- Each executable's `.perf.json` link retains all 5 raw samples and the
  sibling-activity estimate. The JSON reports retain per-event min/max of
  the offset medians; these are ranges, not confidence intervals.

```sh
uptime
/tmp/codex11-bench --cpu 4 --offsets 8 --all-offsets -r 5 -j 1 \
  --remeasure-perf -c llpc -c llc \
  -e cycles,instructions,branch-misses,ic_tag_hit_miss.instruction_cache_miss,op_cache_hit_miss.op_cache_hit,op_cache_hit_miss.op_cache_miss \
  --json /tmp/codex11-sqlite3-perf.json MultiSource/Applications/sqlite3
uptime
/tmp/codex11-bench --cpu 4 --offsets 8 --all-offsets -r 5 -j 1 \
  --remeasure-perf -c llc -c llpc \
  -e cycles,instructions,de_src_op_disp.decoder,de_src_op_disp.op_cache,de_no_dispatch_per_slot.no_ops_from_frontend,ic_tag_hit_miss.instruction_cache_hit \
  --json /tmp/codex11-sqlite3-dispatch.json MultiSource/Applications/sqlite3
```

All events are user-space (`:u` added by bench.py). Counts below are means
of offset medians. The last column consistently means **llpc / llc**:

| Batch/event | llpc | llc | llpc/llc |
|---|---:|---:|---:|
| A cycles | 4.434587G | 4.382339G | 1.01192 |
| A instructions | 15.187689G | 14.929349G | 1.01730 |
| A branch misses | 17.763789M | 19.352504M | 0.91791 |
| A instruction-cache misses | 163.974191M | 141.691303M | 1.15726 |
| A op-cache hits | 2.979727G | 2.991316G | 0.99613 |
| A op-cache misses | 0 | 0 | unavailable |
| B cycles | 4.438145G | 4.391256G | 1.01068 |
| B instructions | 15.187689G | 14.929349G | 1.01730 |
| B decoder-dispatched ops | 1.408386G | 1.312532G | 1.07303 |
| B op-cache-dispatched ops | 13.959452G | 13.856522G | 1.00743 |
| B empty dispatch slots due to front end | 8.438706G | 8.016624G | 1.05265 |
| B instruction-cache hits | 0 | 0 | unavailable |

The requested **llc / llpc cycle ratio** is **0.98822** in A and
**0.98944** in B: llpc takes about **1.1–1.2% more cycles**. Across offsets,
llpc ranges 4.347815–4.511264G cycles in A and 4.344382–4.537710G in B;
llc ranges 4.302273–4.520310G and 4.306366–4.479779G respectively.
Paired llc/llpc ratios have sample standard deviation 0.03001 (A),
0.02647 (B); a single offset can reverse the conclusion:

| Padding bytes | A llc/llpc cycles | B llc/llpc cycles |
|---:|---:|---:|
| 0 | 0.98255 | 0.99095 |
| 16 | 1.03967 | 1.03117 |
| 32 | 0.97944 | 0.98188 |
| 48 | 0.95367 | 0.94902 |
| 64 | 0.97737 | 0.98879 |
| 80 | 1.02877 | 1.02156 |
| 96 | 0.98247 | 0.98550 |
| 112 | 0.96452 | 0.96886 |

`perf list --details` maps op-cache hits/misses to event `0x28f`, masks
`3`/`4`, decoder/op-cache dispatch to `0xaa`, masks `1`/`2`, and front-end
empty slots to `0x1a0`, mask `1`. Advertised op-cache misses and I-cache
hits read zero throughout both programs: do not interpret this as a perfect
op-cache hit rate or compute either cache's miss rate. It is a guest/event
coverage limitation of this experiment. There is no advertised
`ic_fetch_stall` event here. Decoder dispatch and empty front-end slots
provide the independent nonzero measurements. Dividing the latter by
`6 * cycles` (the event's dispatch-slot convention) gives **31.69% llpc,
30.43% llc**; this is a slot fraction, not a count of front-end-stalled cycles.

The direction agrees with the laptop's front-end suspicion: larger llpc
code, more I-cache misses, and more decoder work. Its I-cache excess is
15.7% here against the laptop's 29%; front-end empty-slot excess is 1.26
percentage points against the laptop's FE-bound difference of 2.8 points
(different PMUs/metrics). The cycle penalty is smaller than its roughly
2%. **The instruction paradox does not reproduce:** this native LLVM 23 IR
executes 1.73% *more* instructions in llpc, rather than the laptop's 2.7%
fewer. Different IR/LLVM/target CPU and VM counters prevent attributing the
change solely to Zen 4. These counters support front-end pressure as a
contributor; they do not prove it explains the entire cycle difference.


## 2026-10-28: sqlite3 on Genoa — setup and correctness (codex11)

Investigation branch `codex11_sqlite3`, compiler base `ccb8007a`; no compiler
changes. Host `vultr-1` presents AMD EPYC-Genoa, family 25 model 17 stepping 0,
32 vCPUs, 2 threads/core, under Microsoft/QEMU virtualization. The guest
topology is 2 sockets of 8 cores; this is a VM measurement, not a dedicated
bare-metal Genoa. Kernel `6.1.0-53-amd64`, perf `7.2.7`. Nix-provided clang,
llc and linker driver are `23.1.0`, llc detects `znver4`; Python `3.14.7`.
The laptop entries above/below use different LLVM versions and native CPU IR,
so this is a fresh comparison, not a controlled CPU-only substitution.

The preinstalled, clean llvm-test-suite is
`/root/.local/share/gdev/workspaces/llparse/llvm-test-suite`, commit
`4eee8855ad0dcf5683cb11822314401ea7ea1617`. There was no
`~/dev/llparse_bench_results` on this machine. `make generated` used the
environment's LLVM 23 TableGen dump. `uv sync --group bench` installed the
locked development dependencies and DuckDB. Tcl `8.6.16` was obtained with
`nix shell nixpkgs#tcl` for sqlite3's generated input. State is
`/tmp/codex11-sqlite3-state`; do not remove it before collecting raw artifacts.
The convenience wrapper `/tmp/codex11-bench` sets the Tcl bin directory on
PATH and supplies this suite/state to `.venv/bin/python scripts/bench.py`.
Its Tcl path is `/nix/store/vj95j5874ahl4ba6ydkmwhgj9wpa26x6-tcl-8.6.16/bin`.

```sh
/tmp/codex11-bench --no-run --code-bytes -j 16 -c llpc -c llc \
  --json /tmp/codex11-sqlite3-setup.json MultiSource/Applications/sqlite3
```

Both configurations passed the suite's reference check (including its floating
point tolerance) before any timing. IR SHA-256 is
`1643e85ee5efb9cb762e583417a59d4e057be2db7301600351024e26fbc78b99`;
clang uses `-O3 -march=native`, llc uses `-O3 -relocation-model=pic`.
Setup work directory: `work/run-rvk1_j94`. Static sizes exclude alignment nops:

| Configuration | Instructions | Bytes |
|---|---:|---:|
| llpc | 147,704 | 612,824 |
| llc | 126,689 | 501,408 |

Hardware PMU access requires running outside the agent filesystem sandbox;
the guest itself exposes working cycles/instructions/branch-miss counters.
`perf list` also advertises `ic_tag_hit_miss.instruction_cache_miss`,
`op_cache_hit_miss.op_cache_hit`, `op_cache_hit_miss.op_cache_miss`,
`de_src_op_disp.decoder`, `de_src_op_disp.op_cache` and
`de_no_dispatch_per_slot.no_ops_from_frontend`. A short probe successfully
opened the first 6 counters together. The pinned DynamoRIO flake built to
`/nix/store/9fg7sai1gk655rwr6vsxprpgrzp1fgbi-llparse-dynamorio-11.3.0-1`.

Validation before timing: `bash scripts/lint.sh` passed;
`bash scripts/test.sh`: 8,612 passed, 361 skipped, in 53.39 seconds.
Setup, profiler building and tests were allowed to finish before timed work.


## 2026-10-28: llc -O2 against -O3, static code size

The llc configuration compiles with `-O3` from `9d2798be` on (branch
`claude_3_no_clang`), `-O2` before; the clang configuration is gone. The
static code size of both levels, from the same IR (sqlite3 `e6d2e6de`,
zstd `9445920f`; `clang -O3 -march=native`, i5-1340P), llc 21.1.8,
zstd_bench `e71fb9c`: `--code-bytes --no-run`, so nothing ran, without
alignment padding. `-O2` from a pinned worktree of main `efb74cee`, `-O3`
from one of `9d2798be`. State `~/bench_state_claude3_leads`, runs
`work/run-_tkfd3uf` (`-O2`) and `work/run-1l8q7c8f` (`-O3`).

```sh
.venv/bin/python $WORKTREE/scripts/bench.py --state ~/bench_state_claude3_leads \
  --no-run --code-bytes --summary-top 0 -j 6 -c llc \
  --external-flake zstd=$HOME/dev/zstd_bench zstd/test zstd/train zstd/ref \
  zstd/decompress MultiSource/Applications/sqlite3
```

The four zstd workloads are one program and have the same numbers.

| Program | bytes -O2 | bytes -O3 | ratio | instructions -O2 | instructions -O3 | ratio |
|---|---:|---:|---:|---:|---:|---:|
| sqlite3 | 488,898 | 497,325 | 1.017 | 124,682 | 126,668 | 1.016 |
| zstd (test, train, ref, decompress) | 593,744 | 600,351 | 1.011 | 145,226 | 146,540 | 1.009 |

`-O3` changes 185 of sqlite3's 643 functions and 130 of zstd's 508; 178
and 127 of them grow. The largest additions are in sqlite3's `dump_callback`
(+868 bytes), `sqlite3VdbeMakeReady` (+656) and `lookupName` (+458), and in
zstd's `ZSTD_compressBlock_lazy2_dictMatchState`,
`ZSTD_compressBlock_lazy2_dedicatedDictSearch` and
`ZSTD_compressBlock_btlazy2_dictMatchState` (+312 each). No function
shrinks by more than 16 bytes.


## 2026-10-27: zstd and sqlite3 timing and code size on main 40606478

The round of "zstd and sqlite3 timing on main a6c98b2c" (below) repeated on
main `40606478`, which adds 32-bit copies, spills and reloads of narrow
values (`8ec20ee8`), the narrow `test`, 32-bit compares of 16-bit values and
byte booleans (`c04b5498` to `d30be776`) and `--code-bytes` with
`--include-padding`. llparse from a pinned worktree of `40606478`;
zstd_bench `e71fb9c`; llc and clang 21.1.8 from the same IR (`clang -O3
-march=native`, i5-1340P). perf of user-space events, `-r 3`, the median
at each of four code positions and their mean (`--offsets 4
--all-offsets`), pinned to P-core CPU 2 (sibling CPU 3), `-j 1`, every
sample fresh (`--remeasure-perf`). Load 0.91-1.07 over the sqlite3 and
front-end batches and 1.01-1.07 over the zstd batch, nothing else timing;
at most 1.7% of any sample saw the SMT sibling busy. DynamoRIO runs came
first, under `nice` on CPUs 4-15. State
`~/llparse_bench_state_claude2_round_20261025`, reports in
`reports/t1028/` (commands as in the earlier entry, outputs, JSON,
`round.html`); runs `run-9zry21jq` (DynamoRIO, `--code-bytes`),
`run-xobpz1rw` (the same with `--include-padding`),
`run-bums1i7x` (sqlite3 perf), `run-1jt1l6g3`, `run-fk7_69t4`,
`run-zmndzory` (front-end groups), `run-sewa98sl` (zstd perf),
`run-oju4v9dy` (everything from the cache with `--code-bytes`, page).

```sh
C="-c llpc=llpc:$WORKTREE -c llc -c clang"
nice -n 19 taskset -c 4-15 .venv/bin/python scripts/bench.py --state $ST $Z \
  $C -e '' --profile-summary --summary-top 0 -j 12 --code-bytes $W
# the same with --include-padding
.venv/bin/python scripts/bench.py --state $ST $C -r 3 --offsets 4 \
  --all-offsets --cpu 2 -j 1 --remeasure-perf MultiSource/Applications/sqlite3
# front end: three groups with -e EVENTS, then zstd as sqlite3
.venv/bin/python scripts/bench.py --state $ST $Z $C -r 3 --offsets 4 \
  --all-offsets --cpu 2 -j 4 --profile --profile-summary --summary-top 10 \
  --code-bytes --json $ST/reports/t1028/round.json \
  --html $ST/reports/t1028/round.html $W
```

Ratios are llc / llpc and clang / llpc, above 1 where llpc does better;
the 10-27 columns are the llc ratios of the earlier entry. `spread` is the
range of llpc's cycles over the four positions relative to their mean.

| Workload | llpc cycles | llc | clang | llc 10-27 | llpc instructions | llc | clang | spread |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| zstd/decompress | 16.811G | 1.0277 | 1.0280 | 1.0309 | 53.443G | 1.0297 | 1.0320 | 0.3% |
| zstd/ref | 18.060G | 1.0113 | 1.0112 | 1.0110 | 50.542G | 1.0156 | 1.0155 | 0.5% |
| zstd/test | 2.060G | 1.0227 | 1.0285 | 1.0207 | 5.794G | 1.0248 | 1.0276 | 0.0% |
| zstd/train | 6.176G | 1.0089 | 1.0078 | 1.0078 | 17.597G | 1.0100 | 1.0071 | 0.6% |
| zstd, 4 workloads | 43.106G | 1.0179 | 1.0181 | 1.0188 | 127.375G | 1.0212 | 1.0218 | |
| Applications/sqlite3 | 4.338G | 0.9802 | 0.9593 | 0.9731 | 14.772G | 1.0274 | 1.0073 | 1.0% |

llc's and clang's cycles are within 0.1% of the earlier round's on every
workload. llpc's sqlite3 cycles fell by 0.66% (4.367G to 4.338G), its
instructions by 0.42%: it is now 2.0% slower than llc and 4.2% slower
than clang. zstd as a whole is unchanged (+0.08%); decompress is 0.34%
slower, where `ZSTD_decompressSequences` executes 41.0M more `nopl` and
otherwise the same instructions (alignment padding that moved), ref,
test and train are 0.03-0.20% faster. Branch misses: zstd within 0.7% of
llc's, sqlite3 1.0223.

**Code size**, `--code-bytes`, ratios llc / llpc and clang / llpc (below
1 where llpc is larger). Static: the instructions and bytes of the
benchmark's own objects; executed: as DynamoRIO counted them, the bytes
as often as their instruction ran. The zstd workloads share one
executable.

| | llpc | llc | clang | llc, padding | clang, padding |
|---|---:|---:|---:|---:|---:|
| sqlite3 static instructions | 144,291 | 0.864 | 0.885 | 0.842 | 0.862 |
| sqlite3 static bytes | 594,127 | 0.823 | 0.846 | 0.826 | 0.849 |
| sqlite3 executed instructions | 14.086G | 1.027 | 1.006 | 1.029 | 1.008 |
| sqlite3 executed bytes | 54.897G | 0.974 | 0.964 | 0.976 | 0.966 |
| zstd static instructions | 169,522 | 0.857 | 0.878 | 0.845 | 0.865 |
| zstd static bytes | 735,604 | 0.807 | 0.835 | 0.813 | 0.840 |
| zstd/decompress executed bytes | 241.272G | 1.033 | 1.037 | 1.035 | 1.038 |
| zstd/ref executed bytes | 214.385G | 0.987 | 0.994 | 0.989 | 0.996 |
| zstd/test executed bytes | 23.751G | 0.972 | 1.006 | 0.974 | 1.007 |
| zstd/train executed bytes | 73.445G | 0.963 | 0.971 | 0.966 | 0.974 |
| zstd executed instructions, 4 workloads | 126.125G | 1.020 | 1.021 | 1.021 | 1.022 |
| zstd executed bytes, 4 workloads | 552.853G | 1.003 | 1.010 | 1.005 | 1.012 |

With padding llpc has 150,831 static instructions and 608,901 bytes in
sqlite3 (6,540 instructions and 14,774 bytes of padding, llc 2,372 and
14,211), and 176,539 and 759,510 in zstd. llpc executes fewer
instructions than llc on all five workloads and more bytes on all but
decompress: its executed instructions are longer (3.91 bytes on average
in sqlite3, weighted by executions, against llc's 3.70). Padding changes
none of the ratios by more than 0.003 in executed bytes; it adds more
static instructions to llpc's code, whose loops are aligned more often,
than to llc's.

**sqlite3 front end**, the three groups of the earlier entry, means with
the range of the positions' medians:

| Counter | llpc | llc | clang | llpc 10-27 | llc 10-27 |
|---|---:|---:|---:|---:|---:|
| cycles | 4.33G (4.29-4.35) | 4.25G (4.21-4.27) | 4.16G | 4.37G (4.29-4.43) | 4.25G (4.21-4.28) |
| `frontend_retired.l1i_miss` | 65.5M (63.4-66.5) | 50.8M (48.3-52.2) | 48.9M | 65.9M (64.8-68.0) | 50.8M (48.4-52.3) |
| `icache_data.stalls` | 78.4M (75.8-81.0) | 56.6M (53.3-60.0) | 53.3M | 70.6M (68.7-72.2) | 56.4M (53.1-59.7) |
| `frontend_retired.dsb_miss` | 252M (241-260) | 212M (202-220) | 201M | 251M (240-264) | 212M (201-220) |
| `br_misp_retired.all_branches` | 16.9M | 17.3M | 16.9M | 16.9M | 17.3M |
| front-end bound | 37.2% | 34.4% | 33.8% | 38.0% | 34.4% |
| bad speculation | 8.4% | 8.9% | 9.1% | 8.4% | 9.1% |
| back-end bound | 4.0% | 2.9% | 3.6% | 4.0% | 2.9% |
| retiring | 50.5% | 53.6% | 53.5% | 50.2% | 53.7% |

The front-end gap has not closed. llpc still takes 1.29 times llc's L1i
misses (1.30 on 10-27) and 1.19 times its DSB misses (1.18); the
front-end bound slots fell by 0.8 points, to 2.8 points above llc's. The
instruction cache stalls are back at 78M, the range of 2026-10-25
(78.1-82.1M), after the 70.6M of 10-27, which the other counters had not
echoed then either. The executed code, measured as in the earlier entry
(lengths from the next address, padding included):

| Executed code | llpc 10-27 | llpc | llc | clang |
|---|---:|---:|---:|---:|
| 64-byte lines holding executed instructions | 3371 | 3330 | 2930 | 2949 |
| lines covering 99% of executions | 1224 | 1212 | 1064 | 1083 |
| distinct executed instructions | 32,697 | 32,546 | 30,927 | 31,071 |
| their bytes | 134,771 | 133,466 | 118,841 | 119,731 |
| mean length, weighted by executions | 3.97 | 3.91 | 3.70 | 3.74 |

1.0% fewer executed bytes and 1.2% fewer lines, against an excess of
12.3% bytes and 13.7% lines over llc. The static code is 144,291
instructions (144,902 on 10-27) with 23,968 `(%rsp)` accesses (23,969).
`sqlite3VdbeExec` executes +64.5M (+1.6%) over llc, from +96M on 10-27;
`sqlite3MemCompare` (-143M) and `patternCompare` (-110M) still execute
fewer than llc's, `sqlite3BtreeInitPage` (+26M), `sqlite3BtreeMoveto`
(+24M) and `sqlite3ValueText` (+23M) more, as before.


## 2026-10-27: code size and executed bytes, an example of --code-bytes

The first run of `bench.py --code-bytes` (branch `claude_3_code_bytes`,
`a7c2f4af`; its compiler code is main `6b57efad`'s), llpc against llc and
clang 21.1.8 from the same IR (`-march=native`, i5-1340P), zstd_bench
`e71fb9c`. Executed counts are DynamoRIO's, no timing. Everything is
without alignment padding: static numbers count the program's own objects,
executed ones each instruction of its functions as often as it ran, and
its encoded length as often. State `~/bench_state_claude3_leads`, run
`work/run-dx4y__kw`.

```sh
.venv/bin/python scripts/bench.py --state ~/bench_state_claude3_leads -e '' \
  --core any --code-bytes --summary-top 8 -j 6 -c llpc -c llc -c clang \
  --external-flake zstd=$HOME/dev/zstd_bench zstd/test zstd/train zstd/ref \
  zstd/decompress MultiSource/Applications/sqlite3
```

Ratios are llc / llpc and clang / llpc.

| Program | static bytes llpc | llc | clang | static instructions llpc | llc | clang |
|---|---:|---:|---:|---:|---:|---:|
| sqlite3 | 596,770 | 0.819 | 0.843 | 144,902 | 0.860 | 0.881 |
| zstd | 737,067 | 0.806 | 0.833 | 169,679 | 0.856 | 0.877 |

| Workload | executed bytes llpc | llc | clang | executed instructions llpc | llc | clang |
|---|---:|---:|---:|---:|---:|---:|
| sqlite3 | 55,917,835,118 | 0.957 | 0.946 | 14,146,889,673 | 1.023 | 1.002 |
| zstd/test | 23,754,265,952 | 0.972 | 1.006 | 5,781,028,938 | 1.024 | 1.027 |
| zstd/train | 73,488,539,112 | 0.962 | 0.971 | 17,559,058,815 | 1.008 | 1.005 |
| zstd/ref | 214,459,793,647 | 0.986 | 0.993 | 50,302,395,773 | 1.014 | 1.014 |
| zstd/decompress | 241,281,302,245 | 1.033 | 1.037 | 52,526,528,330 | 1.030 | 1.032 |

llpc runs fewer instructions than both everywhere, but they are longer:
3.95 bytes per executed instruction in sqlite3, against 3.70 (llc) and 3.73
(clang); its static code takes 22-24% more bytes than llc's and 16-17% more
instructions. Only zstd/decompress executes fewer bytes with llpc, by its
6.4% fewer bytes in `ZSTD_decompressSequences` (145.6G against 155.5G),
which also executes fewer instructions. In sqlite3 llpc executes more
bytes in `sqlite3VdbeExec` (19.11G against 18.01G for llc),
`sqlite3VdbeRecordCompare` (2.80G against 2.27G) and
`sqlite3BtreeParseCellPtr` (2.86G against 2.42G), fewer in
`patternCompare` (9.74G against 10.39G). In zstd `ZSTD_XXH64_update` runs
30% more bytes with llpc (20.50G against 15.81G in decompress), and
`ZSTD_compressBlock_lazy2_row` 41% more (7.26G against 5.14G in ref).


## 2026-10-27: narrow copies, spills and reloads

`x86 regalloc: copy and spill narrow values with 32-bit moves` (branch
`claude_3_narrow_spills`, `8ec20ee8`) against main `0fdd55dc`, each from a
pinned worktree. DynamoRIO executed instructions of the benchmark's own
image (`-e '' --profile-summary`), `-march=native`, no timing. Every
workload passes its check. State `~/bench_state_claude3_leads`; runs zstd
`work/run-oiq7x_83`, SPEC `work/run-kfcomloy`, LLVM `work/run-xroe5vdv`.
SPEC: gcc `train.integrate`, gobmk `train.arb` and `nicklas4`, hmmer
`train.leng100`, libquantum `train.143_25`. LLVM: 45 programs, the larger
applications of the suite with `Applications/sqlite3`.

```sh
C="-c base=llpc:$BASE -c narrow=llpc:$NARROW -c llc"
O="--state ~/bench_state_claude3_leads -e '' --core any --profiler dynamorio"
O="$O --profile-summary --summary-top 0 -j 6"
.venv/bin/python scripts/bench.py $O $C \
  --external-flake zstd=$HOME/dev/zstd_bench zstd/test zstd/train zstd/ref \
  zstd/decompress
.venv/bin/python scripts/bench.py $O $C \
  --external-flake spec=bench_suites/spec2006redist train.integrate \
  train.nicklas4 train.arb train.leng100 train.143_25
.venv/bin/python scripts/bench.py $O $C --code-size all PROGRAMS...
```

The allocator decides as before. Compiled with both checkouts, 1,717
modules (the `.ll` files of `test/`, zstd's, those of the four SPEC
programs and the LLVM suite's 1,049) differ only in the width of moves,
frame offsets and sizes, CFI, and one `movl %eax, %eax` after
`xorl %eax, %eax` that late combining now removes (ClamAV `strstrip`). Register copies `movl` 3,668 → 53,126, reloads
5,293 → 22,177, spills 3,118 → 13,741, 22 `xchgl`.

| Set | base | narrow | change | of it alignment nops | llc |
|---|---:|---:|---:|---:|---:|
| zstd, 4 workloads | 126,252,143,823 | 126,315,234,927 | +63,091,104 | +63,091,104 | 128,964,977,234 |
| SPEC 2006 train, 5 workloads | 300,326,922,800 | 300,353,489,513 | +26,566,713 | +26,566,713 | 303,932,950,725 |
| LLVM, 45 programs | 538,047,908,280 | 538,061,213,715 | +13,305,435 | +13,302,019 | 540,215,635,903 |
| `Applications/sqlite3` | 14,184,807,608 | 14,184,101,801 | −705,807 | −705,807 | 14,528,595,704 |

All of the change except 3,416 instructions is padding: shorter code moves
the `.p2align` in front of loop headers, and the nops that fall through
into them come and go (zstd `ZSTD_decompressSequences` +41M, lua
`luaV_execute` +11M, bc `bc_multiply` −822k). objdump writes the two-byte
nop as `xchg %ax,%ax`, which is why the summary's `xchg` column grows. The
rest depends on the frame or the environment, not on the code: siod's
`gc_mark_and_sweep` (+1,065) scans the stack conservatively; gs
(`image_render_mono`, `gs_matrix_multiply`, `image_init`, +2,340) branches
on uninitialized stack memory in both builds, where memcheck reports the
same sites and the output is the same; bison's `getargs` (+12) walks
`argv[0]`, the longer path of the `narrow` configuration; dbms's
`updateMetricsData` (−1) reads the clock.

`.text` of the linked executables:

| Program | base | narrow | change | llc |
|---|---:|---:|---:|---:|
| zstd | 767,927 | 761,479 | −0.84% | 617,684 |
| 403.gcc | 3,201,286 | 3,194,838 | −0.20% | 2,527,813 |
| 445.gobmk | 884,652 | 878,540 | −0.69% | 758,956 |
| 456.hmmer | 340,869 | 340,164 | −0.21% | 288,321 |
| 462.libquantum | 48,658 | 48,498 | −0.33% | 44,130 |
| LLVM, 45 programs | 9,716,315 | 9,683,639 | −0.34% | 8,093,891 |
| `Applications/sqlite3` | 614,303 | 611,631 | −0.43% | 503,375 |

No program grows; 7 of the 45 are unchanged, JM `lencod` loses the most
(−6,496 bytes).



## 2026-10-27: narrow `test`, 16-bit compares in 32 bits, byte booleans

Branch `claude_2_narrow_test` from main `0fdd55dc`, selection and combine
only. DynamoRIO counts of the benchmark's own image (`-e ''
--profile-summary`), `-march=native`, no timing, under `nice` on CPUs 4-15.
Executed bytes weigh each executed instruction with its length, taken as
the address difference to the next one in the annotated disassembly;
"static" is the sum of those lengths over the instructions that ran at
least once. Configurations: **base** `0fdd55dc`; **test** narrow `test`
of a constant mask (`ffd78627`); **cmp** test plus 16-bit compares with a
wide immediate in 32 bits (`025f72d8`); **bool** cmp plus `and`/`or` of
byte booleans on bytes (`27c8dc0f`); **fix** bool plus a loop-invariant
byte `and`/`or` kept in front of the loop and its flags recomputed with
`testb` (`9d039aeb`); **loop** fix plus the flags of byte logic reused
across blocks unless that enters a loop (`67443fd4`); **final** loop plus
the extension fix below (`fc597c5a`). State
`~/llparse_bench_state_claude2_round_20261025`, reports in `reports/nt/`;
runs base/test/cmp/bool zstd `work/run-_gj5yfiw`, SPEC `work/run-rhx7vt4l`,
LLVM `work/run-3ibjc3z_`; base/bool/fix `work/run-8o3nkstj`,
`work/run-klvyhfb9`, `work/run-xftwt786`; base/bool/loop
`work/run-1ymskglq`, `work/run-2i27_neb`, `work/run-wjs1czur`;
base/bool/loop/final `work/run-_61d6pk6`, `work/run-jmes07uw`,
`work/run-oyb2ova_`. The llc counts of sqlite3 are from `work/run-ff1wmgdj`.

```sh
ST=~/llparse_bench_state_claude2_round_20261025
C="-c base=llpc:$TM/base -c bool=llpc:$TM/c3 -c loop=llpc:$TM/c5 ..."
B="nice -n 19 taskset -c 4-15 .venv/bin/python scripts/bench.py --state $ST"
$B --external-flake zstd=$HOME/dev/zstd_bench $C -e '' --profile-summary \
  --summary-top 0 -j 12 zstd/decompress zstd/ref zstd/test zstd/train
$B --external-flake spec=bench_suites/spec2006redist $C -e '' \
  --profile-summary --summary-top 0 -j 12 train
$B --code-size all $C -e '' --profile-summary --summary-top 0 -j 12
```

Every commit before `fc597c5a` failed to compile SPEC gcc (predict.c and
dwarf2out.c, "does not dominate the use" after instruction selection):
the narrow `test` of a zero extension folded the extension's load into a
`test` in another block. The SPEC rows of the commits are therefore the
ten workloads without gcc; gcc is measured for final alone.

Executed instructions, and their change against base:

| Set | base | test | cmp | bool | fix | loop |
|---|---:|---:|---:|---:|---:|---:|
| zstd, 4 workloads | 126,252,143,823 | −6,181,044 | −6,181,044 | −50,441,984 | −50,478,635 | −50,533,671 (−0.040%) |
| SPEC train, 10 workloads | 551,054,413,742 | −99,712,607 | −99,712,607 | −599,412,822 | −790,108,022 | −790,459,456 (−0.143%) |
| LLVM, 290 workloads | 2,316,269,202,836 | −98,788,812 | −88,040,350 | −579,116,342 | −368,016,329 | −528,283,565 (−0.023%) |

Without executed nops, the alignment padding in front of loop blocks,
which moves whenever code before it changes length:

| Set | test | cmp | bool | fix | loop |
|---|---:|---:|---:|---:|---:|
| zstd | +1,704,029 | +1,704,029 | −42,559,833 | −42,596,484 | −42,651,520 |
| SPEC, 10 workloads | −90,744,893 | −90,744,893 | −590,747,317 | −781,442,207 | −781,793,641 |
| LLVM | −207,283,949 | −196,551,297 | −697,832,713 | −481,925,574 | −642,259,242 |

Executed bytes, and executed static bytes:

| Set | base | test | cmp | bool | fix | loop |
|---|---:|---:|---:|---:|---:|---:|
| zstd | 557,403,598,303 | −125,890,878 | −125,890,878 | −209,124,256 | −209,486,336 | −209,596,408 (−0.038%) |
| SPEC, 10 workloads | 2,218,572,851,820 | −1,170,648,968 | −1,170,637,713 | −1,655,835,434 | −3,033,188,021 | −3,034,242,296 (−0.137%) |
| LLVM | 10,546,532,400,640 | −4,718,507,331 | −4,654,607,380 | −6,604,402,533 | +10,011,298,211 | +9,730,549,710 (+0.092%) |
| zstd static | 512,706 | −547 | −547 | −938 | −1,412 | −1,420 |
| SPEC static | 3,315,585 | −8,460 | −8,451 | −12,757 | −13,526 | −13,694 |
| LLVM static | 5,790,630 | −7,915 | −7,313 | −15,584 | −16,070 | −17,079 |

Final executes as loop on zstd, on the ten SPEC workloads and on all 290
LLVM workloads, instruction for instruction. SPEC gcc `train.integrate`,
final against base: 2,961,585,485 → 2,945,034,742 instructions
(−16,550,743, −0.559%), −16,336,402 without nops, executed bytes
−66,238,443 (−0.606%), static −5,637; spread over the compiler
(`compute_use_by_pseudos` −1.81M, `cse_insn` −1.35M, `delete_reg_equiv`
−1.18M). All eleven SPEC workloads, final against base: −807,010,199
(−0.146%) of 554,015,999,227 executed instructions, −798,130,043 without
nops, −3,100,480,739 bytes (−0.139%).

**test.** The largest gains are aha −72.3M (−0.669%), sqlite3 −52.8M
(−0.372%, −936M bytes), lambda −44.4M, gobmk `arend` −55.3M; gobmk
`blunder` +3.05M (+0.097%) is the one loser of note. Most of the byte
gain is the shorter encoding: `testb $2, %dil` is four bytes where
`testl $2, %edi` is six. The 108.5M more executed nops on LLVM are layout:
CrystalMk `Crystal_Cholesky` executes 106M more instructions, all nops,
because `testq` becoming `testb` shortened the code in front of a hot
loop, whose alignment padding then took two executed nops per entry. The
code of the loop itself is unchanged.

**cmp.** No instruction is saved: a 16-bit compare with an immediate
that needs 16 bits becomes `movzwl` and `cmpl $imm32`, one instruction
more, to avoid the length-changing prefix of `cmpw $imm16`, which stalls
the legacy decoders of Intel cores and which DynamoRIO cannot see. llc
emits the same `movzwl; cmpl` (lua `luaD_call`, where we emitted `cmpw
$199`). Its cost: lua `lapi` +9.08M, sqlite3 +0.74M, g721 encode +0.46M,
telecomm-gsm +0.40M; SPEC +11k bytes, no instructions.

**bool.** CoMD −339M (−5.13%), hexxagon −36.6M, Olden power −26.3M,
mason −26.2M, bc −20.8M, gobmk −0.13% to −0.21%. Its commit message
claims "most of the zeroing xors beyond llc's"; it removes few of them
(below). Losers: HYPRE_pcg +22.2M without nops: in
`hypre_CyclicReduction` a loop-invariant `andb` of two booleans was
recomputed in the loop as `mov` and `andb`, which fix moves in front of
the loop. syrk +5.6M, a different register shuffle around a runtime alias
check.

**fix** against bool: SPEC −190.7M (gobmk), HYPRE_pcg −28.2M, but LLVM
+215.9M: IRSmk +115.6M, because the chain of alias checks that
`split_x86_conditions` makes in `rmatmult3` took a `testb` per link once
flags were reused only within the defining block. **loop** reuses them
across blocks unless the reader is in a loop the definition is not in;
`rmatmult3` is again bool's code.

Loop against bool on LLVM: 25 workloads better and 12 worse by more than
1000 instructions, +55.6M without nops in all, +16.3G bytes. Better:
HYPRE_pcg −21.4M, bullet `BenchmarkDemo` −8.0M, cholesky −4.0M (−1.17G
bytes). Worse, all Polybench, where the byte test itself never costs an
instruction (`testb` of the hoisted boolean replaces `mov; andb` or `mov;
orb`) and the allocation and layout around it change:

| Workload | without nops | bytes | difference |
|---|---:|---:|---|
| floyd-warshall | +31,362,797 | +17,812,479,984 | a counter copied into another register around the inner loop and back; `%r13` as the base of the hot inner loop's addresses |
| heat-3d | +27,201,001 | −129,496,976 | a loop counter spilled and reloaded in each middle iteration |
| lu `init_array` | +16,000,002 | +63,996,006 | a `jmp` to the latch and a zeroing `xor` per middle iteration |
| ludcmp `init_array` | +16,000,002 | +63,996,012 | the same |

floyd-warshall's bytes are one zero displacement per access: `(%r13,%r15,4)`
needs a displacement byte, as every address based on `r13` or `rbp` does,
and the inner loop has two such accesses in each of two loops of 4.39G
iterations. An allocator that prefers other bases for addresses in hot
loops would remove it.

**Zeroing xors**, the third item of the task. Static count in sqlite3: llc
4,108, base 6,198, bool 5,906. `sqlite3Parser` holds +824 of the excess:
constant-zero block arguments on 341 switch-case edges, three `xorl` and a
`jmp` each, an edge-copy and allocation matter. Executed, DynamoRIO:

| Build | distinct executed xors | executions |
|---|---:|---:|
| base | 1,239 | 285.08M |
| bool | 1,176 | 279.89M |
| llc | 872 | 229.96M |

The excess over llc by function: `sqlite3VdbeCursorMoveto` +9.47M,
`sqlite3ValueText` +7.67M, `sqlite3MemCompare` +7.67M,
`sqlite3BtreeDataSize` +6.30M, `sqlite3VdbeRecordCompare` +4.91M,
`sqlite3BtreeInitPage` +3.71M, `pageDestructor` +3.34M, `sqlite3_malloc`
+3.15M; `sqlite3VdbeExec` executes 11.7M fewer than llc's, `sqlite3Parser`
1.08M fewer. Causes, none of them selection:

- Placement CSE merges a `MOV32ri 0` of a cold call's argument with that
  of a `return 0` into the entry block, so the zero runs on the hot path,
  and allocation then rematerializes another for the return
  (`sqlite3VdbeCursorMoveto`, `sqlite3BtreeDataSize`).
- A zero return value is set up before an early-exit branch
  (`sqlite3ValueText`, `sqlite3_malloc`).
- `xor; cmp; setg` and cmov zero idioms (`sqlite3MemCompare`,
  `pageDestructor`).

Not done: testing AH and the other high bytes (LLVM removed that), and the
imm16 forms of `or` and `mov` on memory, which execute rarely or as llc's.


## 2026-10-27: zstd and sqlite3 timing on main a6c98b2c

A timing round of the four zstd workloads and the LLVM test suite's
`Applications/sqlite3`, llpc against llc and clang, no compiler changes.
llparse `a6c98b2c` from a pinned worktree; zstd_bench `e71fb9c`; llc and
clang 21.1.8 from the same IR (`clang -O3 -march=native`, i5-1340P, AVX2,
no AVX-512). perf of user-space events, `-r 3`, the median at each of four
code positions and their mean (`--offsets 4 --all-offsets`), pinned to
P-core CPU 2 (sibling CPU 3), `-j 1`, every sample fresh
(`--remeasure-perf`). The machine had no other timing: load 1.55 at the
start of the zstd batch, which had just finished building, 0.67-1.07 for
the sqlite3 batches; at most 1.7% of any sample saw the SMT sibling busy.
DynamoRIO executed instructions came first, under `nice` on CPUs 4-15.
State `~/llparse_bench_state_claude2_round_20261025`, reports in
`reports/t1027/` (commands, outputs, JSON, `round.html`); runs
`run-hbgwn6ms` (DynamoRIO), `run-sf4dl4ry` (zstd perf), `run-gnf_rfpi`
(sqlite3 perf), `run-ff1wmgdj` (everything from the cache, page and diffs).

```sh
ST=~/llparse_bench_state_claude2_round_20261025
Z="--external-flake zstd=$HOME/dev/zstd_bench"
W="zstd/decompress zstd/ref zstd/test zstd/train"
W="$W MultiSource/Applications/sqlite3"
C="-c llpc=llpc:$WORKTREE -c llc -c clang"
nice -n 19 taskset -c 4-15 .venv/bin/python scripts/bench.py --state $ST $Z \
  $C -e '' --profile-summary --summary-top 0 -j 12 $W
# zstd, then sqlite3, each started at load < 2
.venv/bin/python scripts/bench.py --state $ST $Z $C -r 3 --offsets 4 \
  --all-offsets --cpu 2 -j 1 --remeasure-perf zstd/...
# front-end counters, three groups, the same binaries and positions
.venv/bin/python scripts/bench.py --state $ST $C -r 3 --offsets 4 \
  --all-offsets --cpu 2 -j 1 -e EVENTS MultiSource/Applications/sqlite3
.venv/bin/python scripts/bench.py --state $ST $Z $C -r 3 --offsets 4 \
  --all-offsets --cpu 2 -j 4 --profile --profile-summary --summary-top 10 \
  --json $ST/reports/t1027/round.json --html $ST/reports/t1027/round.html $W
.venv/bin/python scripts/bench_diff.py dynamic $ST/work/run-ff1wmgdj zstd \
  --a llc --b llpc --top 25 --opcodes 4
```

Ratios are llc / llpc and clang / llpc, so above 1 means llpc does better;
`spread` is the range of llpc's cycles over the four positions, relative to
their mean (llc's in brackets).

| Workload | llpc cycles | llc | clang | llpc instructions | llc | clang | spread |
|---|---:|---:|---:|---:|---:|---:|---:|
| zstd/decompress | 16.753G | 1.0309 | 1.0313 | 53.399G | 1.0306 | 1.0329 | 0.4% (0.4%) |
| zstd/ref | 18.065G | 1.0110 | 1.0102 | 50.557G | 1.0153 | 1.0151 | 0.4% (0.7%) |
| zstd/test | 2.063G | 1.0207 | 1.0271 | 5.790G | 1.0250 | 1.0284 | 0.1% (0.3%) |
| zstd/train | 6.189G | 1.0078 | 1.0053 | 17.611G | 1.0094 | 1.0060 | 0.3% (0.6%) |
| zstd, 4 workloads | 43.070G | 1.0188 | 1.0185 | 127.357G | 1.0213 | 1.0219 | |
| Applications/sqlite3 | 4.367G | 0.9731 | 0.9531 | 14.834G | 1.0235 | 1.0035 | 3.1% (1.4%) |

Branch misses are within 1.1% of llc's on zstd (decompress 1.0111) and
1.0244 on sqlite3. llpc is now faster than both on every zstd workload,
and 2.8% slower than llc and 4.9% slower than clang on sqlite3. The round
of 2026-10-25 had sqlite3 at 0.9638 (4.410G against 4.250G); llpc's
cycles fell by 1.0% since, llc's are the same.

DynamoRIO, executed instructions of the executable (whole process within
0.9G of these):

| Workload | llpc | llc | clang |
|---|---:|---:|---:|
| zstd/decompress | 52.541G | 1.0310 | 1.0334 |
| zstd/ref | 50.345G | 1.0154 | 1.0152 |
| zstd/test | 5.786G | 1.0250 | 1.0280 |
| zstd/train | 17.580G | 1.0093 | 1.0061 |
| zstd, 4 workloads | 126.252G | 1.0215 | 1.0221 |
| Applications/sqlite3 | 14.185G | 1.0242 | 1.0032 |

On 2026-10-22 ("zstd: gap narrowed in some workloads, not closed") llpc
executed 133.49G on zstd against llc's 128.97G; now 126.25G.

**zstd per function**, DynamoRIO, llpc - llc summed over the four
workloads; `(%rsp)` counts loads, stores and read-modify-writes:

| Function | llc | llpc | llpc - llc | `(%rsp)` |
|---|---:|---:|---:|---:|
| `ZSTD_compressBlock_lazy2_row` | 2.060G | 2.523G | +463M (+22.5%) | +449M |
| `ZSTD_compressBlock_doubleFast` | 1.827G | 1.906G | +79M (+4.3%) | -64M |
| `ZSTD_insertBt1` | 371M | 394M | +23M (+6.1%) | -14M |
| `HUF_compress1X_usingCTable_internal` | 1.347G | 1.366G | +19M (+1.4%) | +1M |
| `HUF_buildCTable_wksp` | 215M | 227M | +12M (+5.5%) | 0 |
| `FSE_decompress_wksp_bmi2` | 132M | 142M | +10M (+7.8%) | +8M |
| `FSE_readNCount_bmi2` | 203M | 213M | +10M (+4.8%) | +5M |
| `HUF_readStats_wksp` | 108M | 116M | +8M (+7.3%) | +1M |
| `ZSTD_decompressSequences` | 42.476G | 41.394G | -1.082G (-2.5%) | -1.450G |
| `ZSTD_compressBlock_opt2` | 14.406G | 13.867G | -539M (-3.7%) | +539M |
| `HUF_decompress4X2_usingDTable_internal` | 7.623G | 7.106G | -517M (-6.8%) | -619M |
| `ZSTD_btGetAllMatches_noDict_3` | 11.303G | 11.061G | -243M (-2.1%) | -59M |
| `HUF_decompress4X1_usingDTable_internal` | 4.115G | 3.889G | -226M (-5.5%) | +26M |
| `ZSTD_encodeSequences` | 4.578G | 4.429G | -149M (-3.3%) | 0 |
| `ZSTD_compressBlock_fast` | 2.611G | 2.473G | -138M (-5.3%) | -75M |

`ZSTD_compressBlock_lazy2_row` (451M of it in `ref` and `train`) is the
one large excess, almost all of it stack accesses: +449M, of 463M. Over
all four workloads llpc has 1.29G fewer `(%rsp)` loads and 0.42G fewer stores,
0.30G fewer pushes and pops, 1.55G fewer moves, 0.39G more direct jumps
and 0.58G more `lea`.

**sqlite3 front end.** Whether the frame density order, tail duplication
after layout and unsigned switches (entry "sqlite3 leads" of 2026-10-25)
closed the front-end gap: the counters of that entry, in three groups of
the same events (`cycles,frontend_retired.l1i_miss,icache_data.stalls`;
`cycles,frontend_retired.dsb_miss,br_misp_retired.all_branches`;
`slots,topdown-fe-bound,topdown-bad-spec,topdown-be-bound,topdown-retiring`),
now with bench.py at the four positions, means with the range of the
positions' medians. The columns of 2026-10-25 are that entry's ranges.

| Counter | llpc | llc | clang | llpc 10-25 | llc 10-25 |
|---|---:|---:|---:|---:|---:|
| cycles | 4.37G (4.29-4.43) | 4.25G (4.21-4.28) | 4.15G | 4.38-4.49G | 4.23-4.28G |
| `frontend_retired.l1i_miss` | 65.9M (64.8-68.0) | 50.8M (48.4-52.3) | 48.9M | 65.2-69.4M | 48.2-52.5M |
| `icache_data.stalls` | 70.6M (68.7-72.2) | 56.4M (53.1-59.7) | 53.1M | 78.1-82.1M | 55.8-61.8M |
| `frontend_retired.dsb_miss` | 251M (240-264) | 212M (201-220) | 201M | 252-268M | 203-225M |
| `br_misp_retired.all_branches` | 16.9M | 17.3M | 16.9M | 16.7-17.1M | 17.0-17.6M |
| front-end bound | 38.0% | 34.4% | 33.9% | 37.3-39.2% | 33.3-35.3% |
| bad speculation | 8.4% | 9.1% | 9.1% | 7.8-8.3% | 8.2-9.4% |
| back-end bound | 4.0% | 2.9% | 3.5% | 3.9-4.3% | 3.1-3.5% |
| retiring | 50.2% | 53.7% | 53.4% | | |

The gap is still there: llpc takes 30% more L1i misses than llc (1.30;
1.34 between the middles of the ranges then), 18% more DSB misses and 3.6
points more front-end bound slots. Only the instruction cache stalls fell,
by about 12%, which the other counters do not echo. The executed code
shrank a little, measured from the DynamoRIO rows of both rounds in the
same way (instruction lengths from the next address, padding included):

| Executed code | llpc 10-25 | llpc | llc | clang |
|---|---:|---:|---:|---:|
| 64-byte lines holding executed instructions | 3448 | 3371 | 2930 | 2949 |
| lines covering 99% of executions | 1245 | 1224 | 1064 | 1083 |
| distinct executed instructions | 32,727 | 32,697 | 30,927 | 31,071 |
| their bytes | 137,737 | 134,771 | 118,841 | 119,731 |
| mean length, weighted by executions | 4.02 | 3.97 | 3.70 | 3.74 |

So 2.2% fewer executed bytes, against a 13.4% excess over llc that
remains, and L1i misses that did not move. `sqlite3VdbeExec` executes
+96M (+2.3%) over llc, from +173M (+4.2%) on 2026-10-25;
`sqlite3MemCompare` (-143M) and `patternCompare` (-110M) still execute
fewer, `sqlite3BtreeInitPage` (+26M), `sqlite3BtreeMoveto` (+24M) and
`sqlite3ValueText` (+23M) more. The static code is 144,902 instructions
against llc's 124,682, with 23,969 `(%rsp)` accesses against 11,274.

## 2026-10-27: loop-carried copies in the pressure scheduler

TODO.md "Checksum constant residency versus destructive memory folding",
on branch `claude_2_checksum_constants`. DynamoRIO executed instructions of
the benchmark's own image (`-e '' --profile-summary`), `-march=native`, no
timing. Configurations, from main `a93dbbba`: **base** main; **excl**
values that only pass through a block no longer count as its pressure;
**carry** excl plus the count of carried copies (`ce9e1802`, measured
before the rebase as `685e37e7`); **fix** carry plus rotated loop headers,
carried copies ahead of macro fusion and no fusion clustering that adds
one (`041671dc`, measured as `9296323c`). State
`~/llparse_bench_state_claude2_round_20261025`, reports in `reports/cc/`;
runs: base/excl/carry zstd `work/run-ufqame82`, SPEC train
`work/run-vv3jcz0_`, LLVM `work/run-9hom49t5`; base/fix zstd
`work/run-l7mwy1kk`, SPEC `work/run-_6ngn37w`, LLVM `work/run-7drge_m0`;
after the rebase, main `214e2e9c` against `041671dc` on zstd
`work/run-ti41psxw`. SPEC: gcc `train.integrate`, gobmk `train.arend`,
`arb`, `arion`, `atari_atari`, `blunder`, `buzco`, `nicklas2` and
`nicklas4`, hmmer `train.leng100`, libquantum `train.143_25`. LLVM: the
290 benchmarking workloads of `--code-size all`.

| Set | base | excl | carry | fix |
|---|---:|---:|---:|---:|
| zstd, 4 workloads | 127,870,411,621 | −883,159,589 | −1,091,997,359 | −1,058,943,297 (−0.828%) |
| SPEC 2006 train, 11 workloads | 553,896,957,865 | +121,196,826 | +121,196,817 | +120,960,624 (+0.022%) |
| LLVM, 290 workloads | 2,317,154,643,116 | −577,523,341 | −625,139,493 | −859,434,211 (−0.037%) |

zstd, fix against base: decompress −839,036,825 (−1.56%), ref −241,961,277
(−0.48%), train −7,304,163, test +29,358,968 (+0.51%). Rebased, against
main `214e2e9c`: −1,073,057,140 (−0.843%) of 127,325,200,963, the same
functions moving by the same amounts.

| Function (ref unless noted) | base | fix | llc |
|---|---:|---:|---:|
| ZSTD_XXH64 | 946,775,193 | 824,613,448 | |
| ZSTD_decompressSequences (decompress) | 31,623,459,540 | 30,930,811,780 | |
| ZSTD_btGetAllMatches_noDict_3 | 5,600,546,079 | 5,709,936,095 | 5,856,139,285 |
| HUF_compress1X_usingCTable_internal | 727,576,244 | 747,237,152 | |
| ZSTD_compressBlock_fast (decompress) | 1,104,619,232 | 1,104,619,168 | |

The llc count of `ZSTD_btGetAllMatches_noDict_3` is from
`~/llparse_bench_state_codex3_regalloc` `work/run-yyvfjoy6`, the same
workload.

`ZSTD_XXH64`'s loop takes 27 instructions per iteration, as llc's, where
it took 31: four back-edge copies are gone. With the input load folded
into the multiply, kept or not, each lane takes two instructions
(`movabs; imul (mem)`, llc's `mov (mem); imul reg`, or a copy of a
register-resident constant and `imul (mem)`); selecting without the fold
keeps 31 and needs `r15` as well. The pressure scheduler had grouped the
four rotations ahead of the four multiplies because the block appeared to
be seven GPRs over capacity (peak 22): five hoisted multipliers, a LEA,
`rsi` and the callee-saved entry values pass through it unread. Excluding
them alone keeps 31 (excl leaves XXH64 as it is), the carried count alone
too; together, 27. `ZSTD_decompressSequences` −2.2% (−857,923,170
moves, +210,892,710 stack stores) comes from the exclusion.

Losers: `ZSTD_btGetAllMatches_noDict_3` +2.0% (excl): one block before its
tree walk reorders, the loop blocks keep their order, and the allocation
then takes 1.4 more moves per iteration and a jump; it still beats llc.
gobmk's `get_next_move_from_list` +2.4% in `arend` (excl), the same way.
`HUF_compress1X_usingCTable_internal` +2.7% (fix): every order of its
65-instruction loop block counts three carried copies, so the count no
longer separates them, and the chosen order computes the twice-advanced
output pointer before the store that reads its intermediate value (two
moves). lua's `str_gsub` +4.2% (+32.9M stack stores, from excl).
`Misc/mandel-2` was +156,838,955 (+6.67%) in excl and carry: without the
phantom pressure the fusion clustering put the `lea` of the next
iteration count in front of the `cmp` of the old one, at a copy per
iteration; fix restores base's loop. LLVM, fix against base: 64 better,
37 worse; mafft `pairlocalalign` −524,203,828, paq8p −162,942,237, TSVC
CrossingThresholds −37,632,000 twice, lua +33,744,436, cfrac +7,309,330,
nbench +7,269,715.


## 2026-10-26: switch dispatch without one-value masks, negations folded into subtractions

Two zstd items of TODO.md, on branch `claude_3_zstd_dispatch` from main
`a93dbbba`: the dispatch half of "Lazy matcher call-region residency and
dispatch", and the Huffman "variable-shift masks" leftover. DynamoRIO
executed instructions of the benchmark's own image (`-e '' --profile-summary
--core any`), `-march=native`, no timing. Configurations: **base** main;
**disp** bit tests only where a destination takes two comparisons, and no
comparison for the last cluster of a chain with an unreachable default
(`2d3c70c8`); **fold** late combining turns an addition of a negation into
a subtraction (`f820c0c8`, on top of the reverted selection rule
`3de03451`). State `~/bench_state_claude3_leads`; runs: zstd
`work/run-ji_06m8l`, SPEC train `run-jx_l4szr`, LLVM set `run-vgoa086w`;
the rejected selection rule `run-p7p4tdwg`. SPEC: gcc `train.integrate`,
gobmk `train.nicklas4` and `train.arb`, hmmer `train.leng100`, libquantum
`train.143_25`. The LLVM set takes the programs whose IR has the most
switches or negated i64 offsets: CLAMR, kimwitu++, consumer-typeset,
ClamAV, JM lencod and ldecod, sqlite3, siod, gs, lua, mafft, both jpegs,
Bullet, make_dparser, SPASS, agrep, mybison, espresso, both ALACs, bc,
dbms, lame, oggenc, paq8p, mpeg2decode, spiff, hbd, hexxagon, SIBsim4,
gnugo, nbench, susan, both gsms, richards, evalloop, huffbench, BitBench
uudecode, five11 and drop3, 8b10b, lambda and Obsequi.

| Set | base | disp − base | fold − disp | fold − base |
|---|---:|---:|---:|---:|
| zstd, 4 workloads | 127,870,411,621 | −39,054,534 | −506,156,124 | −0.4264% |
| SPEC 2006 train, 5 workloads | 300,304,886,999 | −335,058 | −28,091 | −0.0001% |
| LLVM set, 45 workloads | 538,734,811,816 | −23,789,994 | −2,215,016 | −0.0048% |

zstd, fold against base: decompress −390,456,765 (−0.73%), ref
−119,399,613 (−0.24%), train −32,412,986 (−0.18%), test −2,941,294
(−0.05%). No function executes more instructions in either step.

| Function (decompress unless noted) | base | fold | llc |
|---|---:|---:|---:|
| ZSTD_decompressSequences | 31,623,459,540 | 31,407,412,670 | 31,506,133,840 |
| HUF_decompress4X2_usingDTable_internal | 6,232,343,880 | 6,144,899,820 | 6,592,442,460 |
| HUF_decompress4X1_usingDTable_internal | 3,108,567,480 | 3,029,079,040 | 3,205,405,120 |
| ZSTD_compressBlock_lazy2_row (ref) | 1,650,727,953 | 1,625,933,946 | 1,318,739,430 |

`ZSTD_compressBlock_lazy2_row` loses 24.8M in ref and 13.1M in train from
the dispatch: `cmp $4; je; cmp $5; je` on the search method in place of
`mov $1; bt; jb; mov $2; bt; jb`. The rest of its gap to llc is the
call-region residency left in TODO.md. The counterexamples
`ZSTD_btGetAllMatches_noDict_3` and `ZSTD_compressBlock_fast` execute the
same instructions in all three configurations. Static zstd instructions:
169,885 → 169,773 → 169,603 (llc 145,230).

The Huffman decoders no longer have count masks on their shifts (the
2026-10-23 shift-mask work removed them; shifts match llc's in number).
Their remaining difference of that kind was the bit-stream reload
`ptr -= bitsConsumed >> 3`, `neg; add` where llc subtracts:
`HUF_decompress4X1_usingDTable_internal` had 43 NEGs to llc's 9, now 11.
Selecting `ptr_add p, (sub 0, x)` as SUB64rr first (`3de03451`,
`run-p7p4tdwg`) saved 228M in `HUF_decompress4X2` and 79M in
`HUF_decompress4X1`, but cost +439M in `ZSTD_decompressSequences` (+216M
stack loads, +216M stack stores, +437M moves, −216M LEAs: the tied SUB made
the allocator copy the pointer and spill around it in the hot loop) and
+50M in `ZSTD_btGetAllMatches_noDict_3` in ref; zstd +347,518,719 against
disp. The late fold keeps every assignment and gains in all four.

SPEC and the LLVM set: no workload executes more instructions in either
step. In the LLVM set disp is better on 6 workloads and fold on 12; the
dispatch change is lua's `reallymarkobject` (218,865,663 → 195,077,345,
llc 194,885,813), the fold mostly Obsequi's `does_next_player_win`
(−1,721,726). SPEC: gobmk's `whose_moyo_restricted` −335,058 from the
dispatch, gcc −28,091 from the fold.

## 2026-10-26: qword vector abs and known-bits qword products

TODO.md L13 and L12, on branch `claude_3_qword_abs` from main `9ff709b5`.
DynamoRIO executed instructions of the benchmark's own image (`-e ''
--profile-summary`), `-march=native` (Raptor Lake, AVX2), no timing.
Configurations: **base** main; **abs** `2e19ff9b`, qword `llvm.abs`
expanded to `(x ^ s) - s` and selected as `vpsubq`/`vblendvpd`; **mul**
`62047020`, PMULDQ/PMULUDQ decided by sign bits and known zero high
dwords. Runs `work/run-b53s3sp1` (zstd) and `work/run-a83mrmux` (LLVM) in
`~/bench_state_claude3_leads`. The LLVM set is 58 programs: the 36 TSVC
ones, MiBench and mediabench gsm and jpeg, JM lencod and ldecod, SMG2000,
SIBsim4, CrystalMk, beamformer, nine Polybench kernels, and sqlite3, lua
and oggenc as controls; those with qword `abs` or qword vector multiplies
in their IR were chosen.

| Set | base | abs | mul | llc |
|---|---:|---:|---:|---:|
| zstd train | 17,684,747,641 | −510,813 | −1,468,838 | 17,743,287,305 |
| zstd decompress | 54,459,445,872 | −3,968,601 | −4,929,929 | 54,170,730,863 |
| LLVM, 58 programs | 833,735,464,403 | 0 | −7,708,988 | 827,349,587,485 |

No workload executes more instructions in either step. What moved, base →
mul (llc):

| Function | base | mul | llc |
|---|---:|---:|---:|
| zstd decompress `ZSTD_splitBlock` | 5,761,145 | 1,792,544 | 1,638,065 |
| zstd train `ZSTD_splitBlock` | 58,059,866 | 57,549,053 | 57,520,596 |
| zstd decompress `HUF_compress_internal` | 2,099,782 | 1,138,454 | 1,130,777 |
| zstd train `HUF_optimalTableLog` | 898,708 | 518,174 | 489,302 |
| zstd train `HUF_compress_internal` | 750,424 | 420,544 | 418,564 |
| zstd train `HUF_estimateCompressedSize` | 457,082 | 209,471 | 203,737 |
| MiBench gsm `Gsm_RPE_Encoding` | 35,587,526 | 28,799,586 | 24,656,173 |
| mediabench gsm `Gsm_RPE_Encoding` | 4,522,954 | 3,656,370 | 3,131,592 |
| cjpeg `jpeg_fdct_islow` | 639,952 | 585,488 | 673,141 |

Static instructions (main image): zstd 170,346 → 170,061 (abs) → 169,912
(mul), llc 145,230; on the LLVM set only gsm (−50 each), jpeg (−149 each)
and sqlite3 (−8) change, all in **mul**. In ZSTD_splitBlock the 48
`neg`/`cmovs` of the scalarized `llvm.abs.v4i64` became 12 `vblendvpd`.
What is left of `Gsm_RPE_Encoding`'s gap includes one product of a
broadcast scalar that keeps the long sequence (TODO.md L12).


## 2026-10-26: high-byte registers

TODO.md "Huffman and histogram high-byte extraction", on branch
`claude_2_high_byte` from main `9ff709b5`: AH, BH, CH and DH read for a
zero extension or byte store of a shift right by 8, with the NOREX classes
LLVM uses (doc/x86_isel.md, "High-byte registers"). DynamoRIO executed
instructions of the benchmark's own image (`-e '' --profile-summary`), no
timing. Configurations: **base** `9ff709b5`; **all** every value read as a
high byte narrowed to `x.gr64_abcd` for its whole life (`2faf4270`,
measured as `f18bd496`, the same Python code); **half** values narrowed only
within their block and while overlapping narrowed values of the same class
leave half its registers free (`5f3b9030`); **live** narrowed while the
values live at once, in the class or one within it, leave a register for
it (`116207c3`). Rebased onto `c67685dc` they are `9ac903c5`, `c0a2dff6`,
`dca2bbd5` and `81b783c8`. The branch is **live**. Runs, in
`~/llparse_bench_state_claude2_round_20261025`: all, zstd `run-yk6nbvii`,
SPEC train `run-yh7ruq85`, LLVM set `run-llt4m02g`; half, `run-lif7iwxk`,
`run-vcrri1w0`, `run-3ug7ul0i`; live, `run-z9_lu32g`, `run-6tf8w_pl`,
`run-9budsdx4`.

| Set | base | all | half | live | live − base |
|---|---:|---:|---:|---:|---:|
| zstd, 4 workloads | 128,909,339,614 | −1,025,137,505 | −771,845,089 | −1,025,137,505 | −0.7952% |
| SPEC 2006 train, 11 workloads | 553,897,194,082 | 0 | 0 | 0 | 0 |
| LLVM default, 290 workloads | 2,317,178,622,977 | −7,499,630 | −17,160,034 | −13,100,654 | −0.0006% |

Deltas against base. All four zstd workloads get better: decompress
−686,664,249 (−1.26%), ref −271,092,953 (−0.53%), train −58,288,214
(−0.33%), test −9,092,089 (−0.16%). In decompress
`HUF_decompress4X1_usingDTable_internal` executes 16.9% fewer instructions
(3,741,454,420 → 3,108,567,480, with 2.1% more stack accesses) and
`HIST_count_parallel_wksp` 15.5% fewer (347,531,707 → 293,756,515).

LLVM set, live against base: 9 workloads better, 1 worse, 280 the same.

| Workload | all − base | half − base | live − base |
|---|---:|---:|---:|
| sqlite3 | −6,915,692 (−0.05%) | −5,730,441 | −5,730,441 (−0.04%) |
| MiBench/security-rijndael | +3,450,348 (+1.97%) | −8,118,885 (−4.64%) | −4,059,505 (−2.32%) |
| MiBench/automotive-bitcount | −2,250,000 (−0.48%) | −2,250,000 | −2,250,000 (−0.48%) |
| MallocBench/espresso | −1,403,180 (−0.09%) | −679,622 | −679,622 (−0.05%) |
| ClamAV/clamscan | −414,520 (−0.14%) | −414,520 | −414,520 (−0.14%) |
| Trimaran/netbench-url | +33,597 | +33,597 | +33,597 (+0.00%) |

With every value narrowed, rijndael's `decrypt` holds the four AES state
words in RAX to RDX and spills around them (+31.5M stack accesses). half
removes that but copies the fourth output pointer and two table entries
of the Huffman loop in front of their stores. Two more limits were
measured on rijndael and zstd against all (`run-mr5f0aal` and
`run-kg8s_ba_`, `run-zccxpf6h` and `run-4gq3bxrw`), counting a narrowed
`x.gr64_abcd` value against `x.gr64_norex` too:

| Limit | rijndael − all | zstd − all |
|---|---:|---:|
| overlapping values, all registers | −7,306,884 (−4.10%) | +126,730,862 (+0.0991%) |
| overlapping values, one register spare | −11,772,202 (−6.60%) | +152,195,400 (+0.1190%) |
| values live at once, all registers (live) | −7,509,853 (−4.21%) | 0 |
| values live at once, one register spare | −8,727,667 (−4.89%) | +152,195,400 (+0.1190%) |

netbench-url's +33,597 is `find_lcs` (+0.2%), a little more stack traffic
and alignment padding.


## 2026-10-26: pressure scheduler, tied inputs and values across calls

The two scheduler leads of the 2026-10-25 round (TODO.md, claude_2 items 1
and 2), on branch `claude_2_pressure_ties` from main `4a35fdec`, whose
compiler is that of the round's `bf0a608a`. DynamoRIO executed instructions
of the benchmark's own image (`-e '' --profile-summary`), no timing.
Configurations: **base** main; **tied** a copy charged for a tied input
that survives its instruction; **calls** each value×call crossing counted
and work moved in front of calls where the complete schedule ranks better;
**once** each value saved around calls counted once and a move kept only
where spills, copies or saved values fall. Measured as `cfb49b09`,
`af42e103` and `80ded84d` on `4a35fdec`; rebased onto `0de5da01` they are
`58a34533`, `010d97e6` and `250f3c55`. The branch is **once**. Runs: LLVM
set `work/run-t45b3uqi` (base, tied), `run-zj2phgg0` (calls),
`run-q17sv_6_` (once); zstd `run-sbfrbp8s`; SPEC train `run-tr67vyc4`, in
`~/llparse_bench_state_claude2_round_20261025`.

| Set | base | tied | calls | once | once − base |
|---|---:|---:|---:|---:|---:|
| LLVM default, 290 workloads | 2,316,827,993,053 | +50,680,687 | +42,913,222 | −11,949,725 | −0.0005% |
| zstd, 4 workloads | 128,920,547,637 | −9,834,130 | | −7,074,448 | −0.0055% |
| SPEC 2006 train, 11 workloads | 553,942,852,906 | −26,568,972 | | −28,888,032 | −0.0052% |

Deltas against base. LLVM set, once against base: 65 workloads better, 29
worse, 196 the same.

| Workload | tied − base | once − tied |
|---|---:|---:|
| VersaBench/8b10b | −1,164,080,001 (−5.88%) | 0 |
| Misc/flops-7 | −156,249,999 (−6.38%) | 0 |
| nbench | −53,230,442 (−1.06%) | −8,435 |
| CoyoteBench/almabench | 0 | −35,794,500 (−0.73%) |
| PAQ8p/paq8p | −29,889,081 (−0.03%) | 0 |
| Misc/fbench | 0 | −22,000,000 (−1.97%) |
| TSVC/ControlFlow-dbl | −18,600,000 (−0.18%) | 0 |
| Prolangs-C++/life | 0 | −12,881,298 (−0.49%) |
| lua | +1,418,668,530 (+1.45%) | −4 |
| Shootout-C++/hash2 | +50,430,442 (+0.94%) | 0 |
| Ptrdist/bc | +24,376,676 (+2.07%) | −134,640 |
| Fhourstones-3.1 | +20,390,907 (+0.51%) | 0 |
| FreeBench/fourinarow | +9,002,556 (+0.44%) | 0 |
| Misc/whetstone | 0 | +6,400,000 (+1.24%) |
| CoyoteBench/fftbench | +6,291,507 (+0.44%) | 0 |
| Olden/tsp | 0 | +4,194,300 (+0.34%) |
| zstd/decompress | +53,186,646 (+0.10%) | −831 |

- flops-7 `main` executes 156.25M fewer `vmovaps` (one copy fewer in each
  of the three unrolled FMA chains); life `grass::next` 12.88M fewer
  pushes and as many fewer pops (one callee-saved register fewer per call).
- lua: all in `luaV_execute`. `mov %rax,%rdx` falls by 389M, the copy the
  lead removes, but the dispatch join's argument moved from RBX to R14, and
  the handlers that bring it in RBX now copy it: `mov %r14,%rbx` +911M,
  `mov %rbx,%r14` +835M. An allocation knock-on; hash2, bc and fhourstones
  gain moves and `lea` the same way.
- With **calls**, almabench `planetpv` executes 23.4M more instructions
  (vector spills and reloads) and whetstone `main` 6.4M more. In whetstone
  `t*sin*cos` moved in front of two `cos` calls and crosses them instead of
  `cos`; one value crosses either way, and the move was kept for lower
  peaks alone. **once** gives almabench back more than it lost, and
  restoring the old acceptance with the new count loses it again.
  whetstone's product is now placed there by the search itself; its reload
  cannot fold into the dividend of `vdivsd`.
- Olden/tsp `build_tree`: **calls** computed `n/2` before the first call,
  **once** lets `n` cross it (one value either way; the per-block count
  cannot see that `n/2` lives on), one callee-saved register fewer but
  more stack traffic.
- zstd/decompress: `ZSTD_decompressSequences` executes 426M fewer stack
  loads and stores and 476M more moves and 45M more `xchg`.

## 2026-10-25: sqlite3 leads: frame density order, tail duplication after layout, unsigned switches

The three fixable sqlite3 leads of R1 (TODO.md, "Leads 2026-10-25
llvm-test-suite round"), one commit each on branch
`claude_3_sqlite3_leads` from main `4a35fdec`: `aaef1054` frame objects by
frequency-weighted density (l1), `2d90ba5e` tail duplication after layout
and forwarding past lifetime ends (l2), `301c9914` unsigned planning of
narrow switch selectors (l3). Each step is measured against the previous
one, from pinned worktrees, with DynamoRIO executed instructions of the
benchmark image (`-e '' --core any --profiler dynamorio`), no timing. IR as
bench.py builds it (`-march=native`, i5-1340P), state
`~/bench_state_claude3_leads`, runs `run-c0_89hqc` (zstd `train` and
`decompress`; SPEC 2006 `403.gcc train.integrate`, `445.gobmk
train.nicklas4`, `456.hmmer train.leng100`, `462.libquantum train.143_25`)
and `run-pk44_1cd` (27 LLVM test-suite programs: sqlite3, lua, siod, SPASS,
minisat, lencod, oggenc, ClamAV, kimwitu++, hexxagon, lambda, spiff, aha,
mafft, Ptrdist bc, fourinarow, netbench-url, consumer-jpeg, Olden power,
Prolangs-C++ life, evalloop, methcall, fib2, huffbench, queens, fannkuch,
Stanford Perm). "Text" is the executable's `.text` size; "executed bytes"
the bytes of the distinct instructions that ran; "disp32" executions of
rsp-relative accesses with a 4-byte displacement. Instruction counts leave
out alignment padding (`nop*`, `xchg %ax,%ax`), which moves with code size:
with it, l1 adds 164M executed instructions on the LLVM set, all padding
(lambda `reduce_number` +94M, lua +88M), and no other instruction.

| zstd + SPEC (6) | base | l1 | l2 | l3 | llc |
|---|---:|---:|---:|---:|---:|
| text | 6,093,774 | 6,023,007 | 6,023,871 | 6,023,599 | 4,854,588 |
| executed bytes | 1,623,814 | 1,605,918 | 1,605,964 | 1,605,928 | 1,370,493 |
| disp32 executions | 37,634.2M | 5,982.7M | 5,982.7M | 5,982.7M | 40,745.4M |
| instructions | 355,051.2M | 355,051.2M | 355,049.5M | 355,049.6M | 358,314.3M |
| direct jmp executions | 1,683.4M | 1,683.4M | 1,681.7M | 1,681.7M | 1,248.1M |

disp32 executions by program, base to l1: hmmer 24,913.7M to 162.2M, zstd
decompress 9,414.5M to 4,381.1M, zstd train 1,727.6M to 622.9M, gobmk
1,432.3M to 691.8M, libquantum 121.5M to 110.6M, gcc 24.5M to 14.1M.

| LLVM test suite (27) | base | l1 | l2 | l3 | llc |
|---|---:|---:|---:|---:|---:|
| text | 5,293,675 | 5,242,666 | 5,243,898 | 5,243,786 | 4,299,540 |
| executed bytes | 1,320,011 | 1,308,060 | 1,308,046 | 1,308,023 | 1,126,013 |
| disp32 executions | 9,994.9M | 9,487.3M | 9,487.3M | 9,487.3M | 9,158.6M |
| instructions | 449,890.2M | 449,890.2M | 449,872.4M | 449,810.6M | 453,154.5M |
| direct jmp executions | 7,189.8M | 7,189.8M | 7,172.0M | 7,172.0M | 6,533.3M |

| sqlite3 | base | l1 | l2 | l3 | llc |
|---|---:|---:|---:|---:|---:|
| text | 622,415 | 613,871 | 614,319 | 614,271 | 503,375 |
| executed bytes | 137,118 | 134,264 | 134,277 | 134,237 | 117,679 |
| disp32 executions | 609.4M | 393.8M | 393.8M | 393.8M | 332.9M |
| instructions | 14,252.1M | 14,252.1M | 14,235.2M | 14,173.4M | 14,492.3M |
| direct jmp executions | 407.3M | 407.3M | 390.5M | 390.5M | 391.7M |

In `sqlite3VdbeExec` alone (compiled by itself), l2 takes the jumps into a
block of one instruction and a jump from 22 to 1 and conditional branches to
a jump-only block from 18 to 0; l3 shrinks the opcode jump table from 244
entries to llc's 142 and saves 6 instructions. No program executes more
instructions after any step, beyond a few thousand (SPASS +5,362 and gcc
+19,229 with l3, siod +64,255 with l1, out of billions). The front-end
effect on cycles is not measured; a counter window would show whether
sqlite3's L1i and DSB misses fell with its executed bytes.

## 2026-10-25: round leads, sqlite3, methcall and fib2

Root causes for three timed programs of the round below, where llpc
needs more cycles than llc (TODO.md, "Leads 2026-10-25 llvm-test-suite
round", R1-R3). No compiler changes. Sources: the round's perf results
per code position (`work/run-rhre_236/*/*.perf.json`), its DynamoRIO
per-instruction rows (`*.instructions.csv`), and one window of front-end
counters afterwards: `perf stat -x,` in three event groups, one run per
group, of the round's binaries, pinned to CPU 2 at load 0.1. That run
was started from a Nix shell, not with bench.py's small environment, so
its stack sits elsewhere (this matters for methcall). Positions are 0,
16, 32 and 48 bytes of padding; cycles are in G, llpc / llc.

**sqlite3**: cycles 4.463/4.412/4.414/4.350 against 4.263/4.210/4.274/4.248
in the round, slower at every position (+2.4% to +4.8%). DynamoRIO
instructions of the benchmark image are 14.27G against 14.53G (−1.8%), and
`sqlite3VdbeExec` executes +173M (+4.2%).

| Executed code | llpc | llc |
|---|---:|---:|
| 64-byte lines holding executed instructions | 3405 | 2895 |
| lines covering 99% of executions | 1230 | 1047 |
| distinct executed instructions | 32,727 | 30,927 |
| their bytes | 137,745 | 118,849 |
| mean length, weighted by executions | 4.02 | 3.70 |
| distinct executed rsp-memory instructions | 5753 | 3376 |
| their bytes (mean length) | 35,019 (6.09) | 18,941 (5.61) |
| distinct executed push/pop (bytes) | 1000 (1,629) | 2452 (4,053) |
| distinct executed rsp accesses with disp32 | 2255 | 709 |
| their executions | 609.4M | 332.9M |
| `sqlite3VdbeExec` frame (`sub rsp`) | 768 | 344 |
| its distinct rsp offsets (executed) | 77 (57) | 42 (40) |
| its distinct executed disp32 rsp accesses | 188 | 83 |
| direct `jmp` executions | 407.3M | 391.7M |
| of them into one instruction and a `jmp` | 18.3M | 0.8M |

Moving each function's 14 most executed 8-byte slots below offset 128
(above 16 bytes of outgoing arguments) would bring disp32 executions from
609M to about 169M and save about 4.1 KB of executed bytes; the same
estimate for llc gives 333M to 106M and 0.3 KB. The opcode switch of
`sqlite3VdbeExec` has a 244-entry jump table (signed -118 to 125) against
llc's 142 entries (1 to 142).

| Counters, range over the 4 positions | llpc | llc |
|---|---:|---:|
| cycles | 4.38-4.49G | 4.23-4.28G |
| `frontend_retired.l1i_miss` | 65.2-69.4M | 48.2-52.5M |
| `icache_data.stalls` | 78.1-82.1M | 55.8-61.8M |
| `frontend_retired.dsb_miss` | 252-268M | 203-225M |
| `br_misp_retired.all_branches` | 16.7-17.1M | 17.0-17.6M |
| topdown front-end bound | 37.3-39.2% | 33.3-35.3% |
| topdown bad speculation | 7.8-8.3% | 8.2-9.4% |
| topdown back-end bound | 3.9-4.3% | 3.1-3.5% |

**methcall** (Shootout-C++): DynamoRIO counts are equal (20.67G; llpc's
`main` executes 5 instructions more over the whole run). Round cycles
9.68/9.86/10.40/10.25 against 9.74/9.25/9.75/9.74, with the three runs at
each position within 0.8% of each other. In the counter window, the same
llpc binaries took 11.67/11.93/11.67/12.79G (first group) and up to 13.33G
in another group's run; llc took 9.75/9.29/9.84/9.92G. Topdown back-end
bound was 5.5-9.0% against 1.1-1.9%, memory bound 1.2-2.5% against
0.4-0.8%, front-end bound 55.7-57.6% against 57.6-59.6%. L1i misses are
below 0.1M and branch misses at most 1M in both.

**fib2** (Shootout): round cycles 4.564/3.973/3.960/4.193 against
4.313/3.527/3.958/4.500, so the position spread (up to 28%) is far larger
than the 2.6% difference of the means. Runs at one position are within
1.6% of each other. DynamoRIO: 9.69G against 13.26G (−26.9%); calls
(701M), returns (701M) and taken conditional branches (867M) are equal. In
the counter window: fetch latency 14.5-32.2% of slots against 4.7-27.1%,
front-end bound 54-66% against 38-52%. Branch misses are 18-21M at positions
16-48 and 5.7M at 0 for llpc, against 5.7-7.6M for llc. A hand-edited llpc
`fib` with the base case as fall-through (no taken `jb` on leaf calls,
9.42G instructions) took 4.76/3.72/3.74/4.16G (mean 4.10), against llpc's
4.57/4.23/4.13/4.18G (4.28) and llc's 4.32/3.53/3.95/4.50G (4.08) in the
same window.

## 2026-10-25: leads from the LLVM test suite round: life, flops, bintr, lists

Lead generation from the round below, no compiler changes and no new timing:
DynamoRIO counts of that round's run `run-rhre_236`, read per instruction
from `RUN/<config>/<bench>/*.instructions.csv`, and the allocator's trace
(`cg_test.py -d regalloc.regalloc`) on the extracted functions. The leads
are in TODO.md, "Leads 2026-10-25 llvm-test-suite round". Counts are
executed instructions of the executable, llpc - llc.

| Workload | Function | Per execution | Total | Cause | Bound by |
|---|---|---:|---:|---|---|
| Prolangs-C++/life | `living::sums` | +21 per call (123 vs 102) | +303M | 3 arguments spilled across 8 calls, 24 reloads | regalloc |
| Prolangs-C++/life | `grass::next` | +1 per call (22 vs 21) | +12.9M | compare and `cmov` after `operator new`: two values across the call | scheduling |
| Misc/flops-5 | `main` | +1 per round (73 vs 72) | +52.1M | loop invariant stored every round | regalloc |
| Misc/flops-6, -8 | `main` | +3 per round (70 vs 67, 73 vs 70) | +156M each | the same, and fewer folded reloads | regalloc |
| Misc/flops-7 | `main` | +3 per round (47 vs 44) | +156M | one `vmovaps` per FMA, tied input still read | scheduling |
| McCat/17-bintr | `memberOfBinaryTreeRecurs` | +6 per null call | +8.6M (+10.0%) | 3 pushes and pops on the base case | regalloc |
| Shootout-C++/lists | `test_lists` | +1 per node freed | +30.0M (+1.1%) | node pointer kept in r14, copied to RDI per call | regalloc |
| Ptrdist/ft | `DeleteMin` | -1 per round | -18.0M (-13.9%) | none found | |

- **life `living::sums`**: llc moves `this`, the board and the sums array
  into RBX, R14 and R15 once (three pushes, pops and moves); llpc stores
  all three and reloads them after each of the eight virtual calls
  (24 loads, 3 stores, `sub`/`add rsp`). The sums are 14.44M calls.
- **life `grass::next`**: the IR compares the two loaded sums before
  `operator new`; llpc compares and selects after it, so both sums live
  across the call in RBX and R14 and `this` goes to the stack; llc selects
  the vtable before the call and keeps one pointer in R14. 12.88M calls.
- **flops-5, -6, -8**: 52.08M rounds of a loop unrolled three times. The
  scale `piref / (three * N)` and A5 enter the loop in XMM2 and XMM3; the
  body evicts them, stores the scale (`vmovups %xmm2,0x40(%rsp)`) every
  round and the back edge reloads both. Memory reads per round, separate
  and folded: llpc 7 and 1, llc 4 and 3 (flops-8), llc also has a
  `vxorps` per round that llpc does without.
- **flops-7**: llpc 47 instructions per round, llc 44: three `vmovaps`
  that copy x before a `vfmadd213sd` overwrites it, because the two
  `vshufpd` that read x come after the FMA; llc orders them first. So does
  `--scheduler=current`: compiled with it the loop is 43 instructions,
  with the default pressure scheduler 46 (static, the same IR).
- **bintr**: half of the 4.31M calls take the null-pointer exit, where llc
  saves nothing; llpc's position spread for this workload was 10.0%
  (0.958 to 1.058 of the mean), so its cycle ratio is within noise.
- **lists**: 30.0M nodes in the two delete loops, llpc 7 instructions per
  node, llc 6; the comparison loop is one instruction shorter in llpc
  (no `setne`/`test`). That leaves the 1.34% cycle gap unexplained by the
  counts (+0.14% instructions).
- **Ptrdist/ft**: llpc executes 2.5% fewer instructions (DeleteMin's
  pointer increment folded into the address, Connect and Insert trade
  pushes for stack accesses) and 1.16% more cycles at a 0.6% spread;
  branch misses are within 0.3%. Nothing in the counts explains it.

## 2026-10-25: LLVM test suite round, llpc against llc and clang

A measurement round of the LLVM test-suite set on main `bf0a608a`, no
compiler changes. llpc compiler snapshot `d7bdce0f…`; llc and clang
21.1.8; suite `4eee8855a`; IR from clang 21.1.8 `-O3 -march=native`
(Raptor Lake, AVX2/FMA, no AVX-512), the same IR for all three
configurations (`llc -O2 -relocation-model=pic`; clang `-O3` optimizes
it again). Default selection, `--code-size all`: 290 workloads of upstream
`TEST_SUITE_BENCHMARKING_ONLY`, every one passing its output check in all
three configurations. 65 of them are timed; the others are `timed = false`
in `scripts/benchmarks.toml` (too short, I/O bound), checked and counted
only. i5-1340P, fresh state `~/llparse_bench_state_claude2_round_20261025`,
whose `reports/` holds the commands, outputs, JSON and `round.html`.

- **perf**: user-space cycles, instructions, branch misses, `-r 3`, the
  median of the three at each of four code positions (`--offsets 4`; no
  timed entry is marked layout-insensitive) and their mean, pinned to
  P-core CPU 2 (`--cpu 2` in the final run, since the perf key holds the
  CPU), `-j 1`. In batches of 20 workloads, each started at a one-minute
  load below 2 (0.89-1.09 at every start, about 1 during the runs).
- **DynamoRIO 11.3.0** executed instructions of all 290 workloads, built
  and profiled first with `-e '' -j 12` under `nice`, before any timing.

```sh
STATE=~/llparse_bench_state_claude2_round_20261025
nice -n 19 taskset -c 4-15 .venv/bin/python scripts/bench.py --state $STATE \
  --code-size all -c llpc -c llc -c clang -e '' --profile-summary \
  --summary-top 0 -j 12 --json $STATE/reports/profile.json
# perf, in batches of names from that run, each at load < 2
.venv/bin/python scripts/bench.py --state $STATE --code-size all \
  -c llpc -c llc -c clang -r 3 --offsets 4 -j 1 NAMES...
# all cached but one batch, which moved from CPU 6 to CPU 2
.venv/bin/python scripts/bench.py --state $STATE --code-size all \
  -c llpc -c llc -c clang -r 3 --offsets 4 -j 1 --cpu 2 --profile-summary \
  --summary-top 10 --json $STATE/reports/round.json \
  --html $STATE/reports/round.html
.venv/bin/python scripts/bench_diff.py dynamic $STATE/work/run-rhre_236 \
  --a llc --b llpc --top 40 --json $STATE/reports/dynamic_all.json
```

Totals, ratios to llpc (the geometric mean of per-workload ratios in
brackets):

| Set | Metric | llpc | llc | clang |
|---|---|---:|---:|---:|
| 65 timed | cycles | 215.82G | 1.0236 [1.0241] | 1.0192 [1.0157] |
| 65 timed | instructions | 470.79G | 1.0167 [1.0190] | 1.0128 [0.9997] |
| 65 timed | branch misses | 1.131G | 1.0172 [1.0570] | 1.0171 [1.0706] |
| 290 | DynamoRIO, whole process | 2511.05G | 1.0070 | 1.0014 |
| 290 | DynamoRIO, executable | 2316.83G | 1.0076 | 1.0015 |

llpc takes more than 2% more cycles than llc on 5 of the 65 timed
workloads, and more than 2% fewer on 18. The worst by cycles, llpc/llc
and llpc/clang (above 1: llpc slower); `spread` is the larger of llpc's
and llc's range of cycles over the four code positions, relative to the
mean; `sibling` is the most any sample saw the SMT sibling busy:

| Workload | llpc cycles | /llc | /clang | llpc instructions | /llc | /clang | spread | sibling |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Prolangs-C++/life | 2.066G | 1.0538 | 1.0521 | 5.285G | 1.0636 | 1.0637 | 1.2% | 1.7% |
| Shootout-C++/methcall | 10.049G | 1.0452 | 1.0452 | 20.673G | 1.0001 | 1.0001 | 7.1% | 0.4% |
| Applications/sqlite3 | 4.410G | 1.0376 | 1.0604 | 14.918G | 0.9829 | 1.0026 | 2.6% | 0.8% |
| Misc/flops-5 | 1.504G | 1.0372 | 1.4793 | 3.811G | 1.0143 | 1.4068 | 0.0% | 2.3% |
| Shootout/fib2 | 4.179G | 1.0257 | 1.0257 | 9.695G | 0.7306 | 0.7306 | 23.9% | 0.9% |
| McCat/17-bintr | 0.224G | 1.0176 | 1.0135 | 0.157G | 1.0656 | 1.0705 | 10.0% | 0.0% |
| Shootout-C++/lists | 6.900G | 1.0134 | 1.0109 | 21.846G | 1.0014 | 1.0009 | 0.0% | 0.5% |
| Ptrdist/ft | 1.675G | 1.0116 | 1.0357 | 0.701G | 0.9750 | 1.0118 | 1.4% | 2.1% |
| Misc/flops-8 | 1.473G | 1.0107 | 1.0087 | 3.802G | 1.0429 | 1.0405 | 0.0% | 2.4% |
| Misc/salsa20 | 11.639G | 1.0073 | 1.0079 | 44.715G | 1.0212 | 0.9970 | 0.0% | 0.0% |

The worst by instructions:

| Workload | llpc cycles | /llc | /clang | llpc instructions | /llc | /clang | spread | sibling |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Misc/mandel | 0.691G | 0.9604 | 0.9637 | 2.496G | 1.0830 | 1.0820 | 0.0% | 0.0% |
| McCat/12-IOtest | 0.528G | 0.9992 | 0.9992 | 1.044G | 1.0721 | 1.0721 | 8.3% | 5.0% |
| Misc/flops-7 | 1.275G | 1.0038 | 1.0038 | 2.453G | 1.0700 | 1.0700 | 0.0% | 0.0% |
| McCat/17-bintr | 0.224G | 1.0176 | 1.0135 | 0.157G | 1.0656 | 1.0705 | 10.0% | 0.0% |
| Prolangs-C++/life | 2.066G | 1.0538 | 1.0521 | 5.285G | 1.0636 | 1.0637 | 1.2% | 1.7% |
| Misc/pi | 1.360G | 1.0018 | 0.9956 | 0.801G | 1.0527 | 0.9302 | 0.7% | 2.6% |
| Fhourstones-3.1 | 2.325G | 1.0059 | 1.0017 | 4.022G | 1.0455 | 1.0462 | 2.1% | 1.4% |
| Misc/flops-6 | 1.392G | 1.0069 | 1.0069 | 3.646G | 1.0429 | 1.0429 | 0.0% | 2.4% |
| Misc/flops-8 | 1.473G | 1.0107 | 1.0087 | 3.802G | 1.0429 | 1.0405 | 0.0% | 2.4% |
| CoyoteBench/huffbench | 25.927G | 0.9572 | 0.9601 | 76.724G | 1.0390 | 1.0390 | 7.2% | 0.3% |

The largest wins by cycles: Shootout-C++/ackermann 0.6291, Trimaran/enc-md5
0.7881, BenchmarkGame/recursive 0.7920, FreeBench/mason 0.8721,
Rodinia/pathfinder 0.9178, Shootout/methcall 0.9279.

**Per function**, DynamoRIO, executable instructions, llpc - llc, the
largest excess in the timed workloads (`(%rsp)` counts loads, stores and
read-modify-writes):

| Workload | Function | llc | llpc | llpc - llc | `(%rsp)` |
|---|---|---:|---:|---:|---:|
| CoyoteBench/huffbench | `compdecomp` | 73.59G | 76.48G | +2.89G (+3.9%) | +360 |
| Misc/salsa20 | `salsa20` | 39.77G | 41.29G | +1.51G (+3.8%) | -134M |
| Prolangs-C++/life | `living::sums` | 1.473G | 1.776G | +303M (+20.6%) | +404M |
| Adobe-C++/functionobjects | `less_than_function2` | 683M | 911M | +228M (+33.3%) | 0 |
| Misc/mandel | `mandel` | 875M | 1.075G | +200M (+22.9%) | -25M |
| PathFinder | `Bitfield_nodeVisited` | 1.463G | 1.659G | +195M (+13.3%) | 0 |
| Fhourstones-3.1 | `ab` | 3.685G | 3.862G | +177M (+4.8%) | +169M |
| Applications/sqlite3 | `sqlite3VdbeExec` | 4.144G | 4.317G | +173M (+4.2%) | +7M |
| Misc/flops-6, -7, -8 | `main` | | | +156M each | |
| McGill/queens | `find` | 4.209G | 4.339G | +131M (+3.1%) | +379M |
| BitBench/five11 | `main` | 1.759G | 1.875G | +116M (+6.6%) | +49M |

Over all 290 workloads llpc executes 0.8% fewer instructions than llc in
the executable: 14.4G fewer pushes and 11.7G fewer pops, 9.8G more
`(%rsp)` accesses, 2.1G fewer direct and indirect jumps.
`dynamic_all.txt` in the reports lists the 40 largest function changes
over the whole set, untimed workloads included.

What the five cycle losses above 2% look like in the counts:

- **life**: `living::sums` executes 20.6% more instructions, a third of
  them `(%rsp)` accesses (+404M), the program's whole instruction excess.
- **Shootout-C++/methcall**: the same instructions as llc within a few;
  the C version of the same program is 0.9279 the other way, and the
  positions spread 7.1% (C 25.1%). Likely layout, not code.
- **sqlite3**: 1.7% fewer instructions but 3.8% more cycles;
  `sqlite3VdbeExec` executes 173M more, `sqlite3MemCompare` 143M and
  `patternCompare` 110M fewer.
- **flops-5**: `main` 1.4% more instructions, 416M `vmovups` where llc
  has 312M `vmovsd`, and 52M `vxorps` fewer; against clang, which
  reoptimizes, 1.48.
- **fib2**: 26.9% fewer instructions in `fib`, 2.6% more cycles, with a
  23.9% spread over code positions; the C++ `fibo`, the same function,
  is at 0.9929. Within layout noise.

**Noise.** Three samples ran with the SMT sibling busy for more than 5%
(Misc/flops-1 with clang, BenchmarkGame/recursive with llc and clang);
they were measured again with `--remeasure-perf` at loads of 0.8 and
1.3, and the numbers here are those: at most 5.0% sibling activity
(McCat/12-IOtest). Code position dominates the layout-sensitive
programs: yacr2 moves by 26.4%, Shootout/methcall 25.1%, fibo 24.7%,
fib2 23.9%, ackermann 20.2% and 17.5%, so their ratios within that range
say little about code quality. A first pass had batch 4 measured on CPU 6; the
final run on CPU 2 measured those 20 workloads again.

## 2026-10-25: sign extension of a sum of two values, `zext nneg` merged

Branch `claude_2_sext_sum`, TODO.md "Leads 2026-10-22 SPEC (claude_2)"
lead 4. **base** 83dc78ab against **new** bc099e61: `sext(x + y)` of an
`add nsw` of two values becomes `sext(x) + sext(y)` where both extensions
are at hand, fold into a load, or sit outside the sum's loop, and a `zext
nneg` of a sign-extended load becomes that extension. Counts only:
DynamoRIO main-image instructions, `-j 8 -e '' --profile-summary`, state
`~/llparse_bench_state_claude2`, runs `ss_ext/run-8fgam0rn`,
`ss_func/run-lzx9lww4`, `ss_llvm/run-8f1mktwy`.

| Workload | base | new |
|---|---:|---:|
| gcc train.integrate | 2,967,889,211 | -0.004% |
| gcc ref.166 | 57,791,171,198 | -0.002% |
| gcc ref.scilab | 52,047,949,992 | -0.005% |
| gcc ref.c-typeck | 80,661,514,604 | -0.001% |
| gobmk train.arb | 17,199,424,532 | -0.630% |
| gobmk train.arend | 170,903,274,742 | -0.454% |
| gobmk train.arion | 25,088,838,772 | -0.569% |
| gobmk train.atari_atari | 4,646,514,872 | -0.725% |
| gobmk train.blunder | 3,160,480,960 | -0.952% |
| gobmk train.buzco | 38,362,642,473 | -0.459% |
| gobmk train.nicklas2 | 12,633,319,295 | -0.383% |
| gobmk train.nicklas4 | 34,570,430,433 | -0.668% |
| hmmer train.leng100 | 239,836,759,720 | 0 |
| libquantum train.143_25 | 6,120,774,352 | -0.004% |
| zstd test | 5,786,341,481 | -0.000% |
| zstd train | 17,706,499,799 | -0.000% |
| zstd ref | 51,021,046,301 | -0.001% |
| zstd decompress | 54,408,126,558 | -0.002% |

gobmk over its eight inputs: -1.55G (-0.50%); executed extensions 8.64G
at base, 7.49G with new. `do_dfa_matchpat` -641M,
`accumulate_influence` -341M (-5.5%; each neighbour one 64-bit `lea`
where it was a 32-bit `lea` and a `movslq`, the eight direction offsets
extended once in the entry), `compute_connection_distances` -289M,
`do_find_superstring` -124M, `matchpat_loop` -64M, `fastlib` -54M. Worse:
`edge_block_moves` +15.8M, `approxlib` +15.0M (shorter code, but a frame
slot more and the callee-saved spills moved), `influence_callback`
+8.4M. No SPEC or zstd workload gets worse.

function_bench: no change in any of 39 workloads. LLVM test suite (290
workloads, `--code-size all`): -1.53G (-0.066%), 20 better, none worse.
AMGmk -3.83%: `hypre_BoomerAMGSeqRelax` executes 1.47G extensions less,
all it had; oourafft -0.28% (`bitrv2`, `cdft`), bc -0.27%, pifft -0.18%.


## 2026-10-25: strided transposes, stage 4: transposes of YMM registers

The last stage of TODO lead L1, on main `8b527e73`: `4ce591c3` builds the
columns of a transpose of whole YMM registers as interleaves within their
128-bit halves and `vperm2i128` across them, which lets graphs with
transposes take YMM pieces. The setup of stage 1 below: the leads round's
IR at `-march=native`, 19 media and proxy and 36 TSVC programs, DynamoRIO
executed instructions of the benchmark executable, base main against the
branch from pinned worktrees, llc on the same IR. Every program built and
passed its check.

Millions of executed instructions:

| Set | base | new | Δ | llc |
|---|---:|---:|---:|---:|
| media and proxy (19) | 102,385.1 | 102,225.5 | −159.6 | 101,739.2 |
| TSVC (36) | 299,516.1 | 299,516.1 | 0 | 292,674.9 |
| lencod | 20,165.5 | 20,006.2 | −159.3 (−0.8%) | 20,645.0 |

Three functions changed, all of them shorter:

| Function | base | new | Δ | llc |
|---|---:|---:|---:|---:|
| lencod `HadamardSAD8x8` | 517.61 | 358.34 | −159.26 (−30.8%) | 749.87 |
| mpeg2 `Reference_IDCT` | 6.94 | 6.65 | −0.29 (−4.2%) | 5.74 |
| cjpeg `jpeg_fdct_islow` | 0.70 | 0.64 | −0.06 (−8.5%) | 0.67 |

`HadamardSAD8x8`'s first transpose and butterflies are on YMM registers:
35.4M more `vperm2i128` for 35.5M fewer `vpunpcklqdq` and 17.7M fewer
each of `vpunpckldq` and `vpunpckhdq`, 26.5M fewer each of `vpaddd` and
`vpsubd`, 66.4M fewer `vmovups`. It now executes 48% of llc's
instructions. Over the four stages lencod went from 21,282.0M to
20,006.2M (llc 20,645.0M), mpeg2decode from 29.4M to 22.6M (llc 20.6M)
and consumer-lame from 616.3M to 605.9M (llc 588.8M). `Reference_IDCT`
keeps 16% over llc, nearly all of it reloads of spilled coefficients that
llc folds into its `vfmadd231pd` (TODO L1). Statically the media set lost
548 instructions; TSVC is unchanged.

## 2026-10-25: strided transposes, stage 3: reductions without permutations

Stage 3 of TODO lead L1, on main `04cf3f3f`: `0f08463f` reduces the vector
that a sum of shuffles takes every lane of once, without the shuffles
(isel/permuted_reductions.py). The setup of stage 1 below: the leads
round's IR at `-march=native`, 19 media and proxy and 36 TSVC programs,
DynamoRIO executed instructions of the benchmark executable, base main
against the branch from pinned worktrees, llc on the same IR. Every program
built and passed its check.

Millions of executed instructions:

| Set | base | new | Δ | llc |
|---|---:|---:|---:|---:|
| media and proxy (19) | 102,504.5 | 102,385.1 | −119.4 | 101,739.2 |
| TSVC (36) | 299,516.1 | 299,516.1 | 0 | 292,674.9 |
| lencod | 20,285.0 | 20,165.5 | −119.4 (−0.6%) | 20,645.0 |
| lencod `HadamardSAD8x8` | 637.1 | 517.6 | −119.4 (−18.8%) | 749.9 |

It is the only function that changed. Its second transpose is gone, 17.7M
each of `vpunpckldq`, `vpunpckhdq`, `vpunpcklqdq` and `vshufpd`, and its
`abs` takes YMM registers: 17.7M fewer `vpabsd`, 15.5M fewer `vpaddd`,
2.2M more `vextracti128`. Statically the media set lost 54 instructions;
TSVC is unchanged.

## 2026-10-25: strided transposes, stage 2: conversions through dwords, wider sources

Stage 2 of TODO lead L1, on main `cc6d7281`: `d59ce1b1` converts byte and
word lanes to and from floating lanes through dwords, and `004cae62` builds
transpose trees from sources with more lanes than the column (word columns
of `<8 x i16>` pieces) and shuffles units of several lanes as wide integer
lanes. The setup of stage 1 below: the leads round's IR at `-march=native`,
19 media and proxy and 36 TSVC programs, DynamoRIO executed instructions of
the benchmark executable, base main against the branch from pinned
worktrees, llc on the same IR. Every program built and passed its check.

Millions of executed instructions:

| Set | base | new | Δ | llc |
|---|---:|---:|---:|---:|
| media and proxy (19) | 102,521.5 | 102,504.5 | −17.0 | 101,739.2 |
| TSVC (36) | 299,516.1 | 299,516.1 | 0 | 292,674.9 |
| consumer-lame | 616.3 | 605.9 | −10.4 (−1.7%) | 588.8 |
| mpeg2decode | 29.4 | 22.9 | −6.5 (−22.0%) | 20.6 |

Three functions changed, all of them shorter:

| Function | base | new | Δ | llc |
|---|---:|---:|---:|---:|
| mpeg2 `Reference_IDCT` | 13.42 | 6.94 | −6.48 (−48.3%) | 5.74 |
| lame `fft_long` | 16.22 | 10.22 | −6.00 (−37.0%) | 9.55 |
| lame `fft_short` | 11.63 | 7.20 | −4.43 (−38.1%) | 6.76 |

`Reference_IDCT`'s row loop converts its word columns with `vpmovsxwd` and
`vcvtdq2pd` and multiplies with `vfmadd231pd`, where `movswl`,
`vcvtsi2sd` and `vfmadd231sd` per lane were; its transposes are
`vpunpck[lh]wd` and `vpunpck[lh]dq`. What it keeps over llc is in the
straight-line column pass after the loop. lame's FFTs build a vector of
words lane by lane (`vpinsrw`, 3.6M more) and convert it with one
`vcvtdq2ps`, where `movswl`, `vcvtsi2ss` and `vinsertps` per lane were.
Statically the media set lost 2,069 of 659,607 instructions; TSVC is
unchanged.

## 2026-10-25: strided transposes, stage 1: packed abs, transpose trees

Stage 1 of TODO lead L1 ("Leads 2026-10-22 vector and media programs"), on
main `83dc78ab`: `1d025946` selects `llvm.abs` of byte, word and dword
lanes as SSSE3's `pabs*` instead of unrolling it, and `0b8ea507` builds a
shuffle whose result piece takes the same lane of a different source per
lane as a tree of `punpck[lh]dq`/`punpck[lh]qdq` (doc/vector_legalization.md,
"Strided shuffles"). The leads round's sets at `-march=native` (i5-1340P),
with its IR (`~/bench_state_claude3_leads`): 19 media and proxy programs and
36 TSVC programs. DynamoRIO executed instructions of the benchmark
executable (`bench.py -e '' --profiler dynamorio --profile`, then
`bench_diff.py dynamic`), base main against the branch, both from pinned
worktrees, with llc on the same IR. Every program built and passed its
check in every configuration. No cycles were measured.

Millions of executed instructions:

| Set | base | new | Δ | llc |
|---|---:|---:|---:|---:|
| media and proxy (19) | 103,518.7 | 102,521.5 | −997.2 (−0.96%) | 101,739.2 |
| TSVC (36) | 299,516.1 | 299,516.1 | 0 | 292,674.9 |
| lencod | 21,282.0 | 20,285.0 | −997.0 (−4.7%) | 20,645.0 |

Three functions changed, all of them shorter:

| Function | base | new | Δ | llc |
|---|---:|---:|---:|---:|
| lencod `HadamardSAD8x8` | 1,625.8 | 637.1 | −988.8 (−60.8%) | 749.9 |
| lencod `find_sad_16x16` | 22.8 | 14.6 | −8.3 (−36.2%) | 13.1 |
| cjpeg `jpeg_fdct_islow` | 0.81 | 0.70 | −0.11 (−13.8%) | 0.67 |

`HadamardSAD8x8`'s `abs` had kept its whole graph lane by lane: 143M
fewer each of `neg`, `test`, `cmovs`, 287M fewer `mov`. The transposes
took 195M fewer `vshufps`, 71M fewer `vpshufb` and 35M fewer `vorps`, for
53M each of `vpunpckldq` and `vpunpckhdq` and 35M more `vpunpcklqdq`. It
now runs below llc, though on XMM pieces where llc has YMM ones. No
other program moved by more than 0.1M; lencod is now 1.7% below llc. Statically the
media and TSVC sets lost 5,121 of 1,364,146 instructions.


## 2026-10-24: compile time: verifier use lists, register pressure for loops

Branch `claude_3_compile_time` on main da183a8d (merged passes verified
once): 0570b320 checks each operand's use-list membership once and indexes
long use lists for the verifier's walk; bb48ce85 computes the allocator's
register pressure once, and not at all without loops; 93ac7dc1 measures it
in the blocks of loops only. Compile time, not code: all 17 assemblies are
byte-identical to main's.

Setup: `~/llparse_compile_time_claude3/evidence/profile_unit.py`, codex_3's
per-pass hooks around `cg_test.main()` (default options, verification on
as in `llpc`), one process per unit, recording process CPU seconds per pass
and for the after-pass hooks, which are almost all verification. Intel Core
i5-1340P, CPython 3.14.2. Base and new ran at the same time, two units each,
so both saw the same load: about 4, other agents' jobs included. CPU seconds
under load, not quiet wall time. The corpus: gcc `insn-recog.c`,
`insn-attrtab.c`, `reload1.c`, `combine.c`, `calls.c`; gobmk `readconnect.c`,
`owl.c`; zstd `zstd_lazy.c`, `zstd_compress.c` (codex_3's IR); tramp3d-v4,
sqlite3, lua `lapi`, `lparser`, `lvm`, ClamAV `mspack`, `pe`, `htmlnorm`
(LLVM test suite IR of `~/bench_state_claude3_leads`).

| Unit | base CPU | new CPU | change | base verify | new verify | base alloc | new alloc |
|---|---:|---:|---:|---:|---:|---:|---:|
| tramp3d-v4 | 291.5 | 277.6 | -4.8% | 83.8 | 81.0 | 76.0 | 65.8 |
| sqlite3 | 146.4 | 140.8 | -3.9% | 43.6 | 43.0 | 45.7 | 39.0 |
| zstd `zstd_lazy.c` | 77.5 | 75.7 | -2.4% | 20.6 | 20.5 | 24.2 | 22.5 |
| gobmk `readconnect.c` | 76.6 | 76.5 | -0.1% | 3.3 | 2.9 | 4.8 | 4.7 |
| gcc `insn-recog.c` | 70.5 | 62.2 | -11.8% | 28.1 | 24.8 | 17.8 | 12.7 |
| gcc `insn-attrtab.c` | 43.3 | 39.2 | -9.5% | 18.0 | 17.2 | 9.3 | 6.0 |
| gcc `reload1.c` | 43.0 | 42.3 | -1.6% | 8.6 | 8.4 | 19.8 | 19.3 |
| gcc `combine.c` | 24.5 | 23.3 | -5.0% | 8.4 | 8.2 | 6.8 | 5.8 |
| ClamAV `htmlnorm` | 20.9 | 20.8 | -0.4% | 2.1 | 1.9 | 16.1 | 16.0 |
| gobmk `owl.c` | 17.6 | 17.0 | -3.0% | 5.1 | 5.1 | 5.9 | 5.4 |
| zstd `zstd_compress.c` | 14.4 | 13.6 | -5.2% | 5.2 | 5.2 | 3.0 | 2.3 |
| ClamAV `mspack` | 14.2 | 14.1 | -0.8% | 3.5 | 3.4 | 4.4 | 4.2 |
| ClamAV `pe` | 9.1 | 7.1 | -21.7% | 4.0 | 2.5 | 2.0 | 1.6 |
| gcc `calls.c` | 7.1 | 6.9 | -2.9% | 1.8 | 1.7 | 3.1 | 2.9 |
| lua `lparser` | 4.0 | 3.9 | -2.1% | 1.3 | 1.3 | 1.0 | 0.9 |
| lua `lapi` | 3.3 | 3.1 | -5.8% | 1.3 | 1.3 | 0.6 | 0.3 |
| lua `lvm` | 2.2 | 2.2 | -2.1% | 0.7 | 0.7 | 0.6 | 0.6 |
| total | 865.9 | 826.2 | -4.6% | 239.4 | 229.2 | 240.9 | 210.0 |

Where the time goes, CPU seconds over the corpus, base / new: allocation
240.9 / 210.0, verification 239.4 / 229.2, strength reduction 117.3 /
118.9, scheduling 97.2 / 97.0, emission 27.2 / 27.0, selection 19.0 /
19.3, `llvm2mir` 16.1 / 14.9, edge-move hoisting 11.9 / 12.2, frame layout
10.1 / 10.2; parsing and output outside the passes 25.5 / 25.6.

Before the merged verification, the same corpus on 57df37f2, unpaired at
load 0 to 3, took 1,043.3 CPU seconds, 424.7 of them (40.7%) verification
hooks, which then ran after every pass, about 19 seconds after each pass
after allocation alone.

Profiles: py-spy 0.4.2 (`uvx`), raw stacks at 100 Hz for `insn-recog.c`
and 50 Hz for the rest, while other jobs ran; samples give shares, not
times. On 57df37f2 over seven units (61,689 samples): verification 40.7%,
of it dominance 6.7% (a dominator tree per verification), register
lifetimes 5.7%, use-list scans 2.7% (6.2% on `insn-recog.c`, whose values
have long use lists: MIR's operand check repeated the generic one's scan);
allocation 21.1%, of it `compute_flow` 9.2% and register pressure 5.7%,
computed twice, in `carry_loop_invariants()` and `_measure_loop_pressure()`;
strength reduction 10.1%, recurrence description 6.6% (gobmk
`readconnect.c` alone spends 82% of its time there); scheduling 10.1%.
On bb48ce85 over five units (31,332 samples): verification 31.0%, allocation
26.6% (`compute_flow` 11.7%, register pressure, then still of every block of
a function with loops, 5.9%), scheduling 12.6%, strength reduction 7.4%
(gobmk not sampled), dataclass `__init__` 6.7% of self time, spread over
flow summaries and others. TODO.md "Leads 2026-10-24 compile time" ranks
what is left.


## 2026-10-24: merged passes verified once

Branch `claude_2_pass_merge`: 452bdfe3 runs six stretches of small passes
of `pipeline_stages()` as merged passes, verified once after the last
(doc/passes.md), instead of a `check_function()` after each: 18 of 41
verifications per function go. Compile time only, no benchmark executed:
`cg_test.py` on one module, whole runs as `time` user seconds (two runs
each, averaged; they agreed within 0.8 s) and per pass from a scratch
wrapper of the pass runner and `check_mir()`, on an otherwise busy machine
(load 6 to 8 on 16 CPUs) at the base 57df37f2 and at 452bdfe3.

| Module | base | merged | of it verification, base | merged |
|---|---:|---:|---:|---:|
| zstd 12.ll (`ZSTD_compressContinue_internal`, 150 functions) | 21.6 s | 15.3 s | 10.1 s | 5.4 s |
| gcc 145.ll | 11.6 s | 9.2 s | 5.6 s | 3.2 s |
| gobmk 4.ll | 12.4 s | 10.1 s | 6.0 s | 3.3 s |
| lua `lparser` | 5.8 s | 4.7 s | 2.4 s | 1.4 s |

Before, verification took more time than all passes together on these
modules; the small passes themselves take 0.00 to 0.05 s each on zstd's
module, their verifications 0.14 to 0.43 s. What each merged pass saved
on zstd's module, in verification: the call expansions 0.79 s,
`remove_unread_loads` with `cse_constants` 0.17 s, the generic lowering
0.67 s, ABI and scalar legalization 0.52 s, frame layout with the
prologue 0.45 s, the passes after it 1.88 s. The passes' own times did
not change.

The assembly is byte-identical over 760 modules: the 382 `.ll` files of
`test/`, zstd's 27 modules, hmmer's 57, libquantum's 16, function_bench,
every fifth gcc module, every fourth gobmk module and every eighth file of
the LLVM test suite's IR. 746 compile; the 14 others stop in both versions
with the same error (unsupported inline assembly syntax, address spaces,
operand bundles and the like).


## 2026-10-24: miniFE search probes: memory compares, work behind the branch

Branch `claude_3_minife`: 57874e6c selects a comparison once for all its
users in its block, so that it folds the key's load (`cmp %key,
(%p,%half,4)`, `cmp %key, 32(%node)`), folds an address used only by
loads and constant-offset sums into each instead of sharing a `lea`, and
lets cmov conversion sink the work that only one side of the new branch
needs into that side. 281b5eee keeps a comparison out of sharing when an
`adc`/`sbb` would read its `zext` or `sext`. Counts only: DynamoRIO
main-image instructions, `-e ''`, `-march=native` on an i5-1340P, llc
21.1.8 `-O2`, base main c89450f9, new 281b5eee (measured as 761e69bd,
before rebasing onto f52c9a6f), each built in a separate worktree.
States `~/bench_state_claude3_leads` (run `run-cmoz2f19`),
`~/bench_state_claude3_s332ext` (zstd e71fb9c, SPEC `--core any`,
`run-1yh8muwm`), `~/bench_state_claude3_s332fb` (function_bench 0cdf56f,
`run-ioylbpey`).

| Workload | base | new | llc |
|---|---:|---:|---:|
| LLVM test suite, 290 workloads | 2,320,992,097,230 | -735,564,128 | 2,335,581,074,939 |
| miniFE | 15,598,561,404 | -576,757,910 | 14,889,021,140 |
| gobmk, 15 inputs | 360,706,113,357 | -768,236,244 | 359,549,138,811 |
| gcc, 2 inputs | 7,030,286,442 | -78,441 | 7,052,712,250 |
| hmmer, 2 inputs | 253,572,057,549 | -146 | 255,828,346,622 |
| libquantum, 2 inputs | 6,280,086,915 | 0 | 6,938,417,789 |
| zstd test, train, ref, decompress | 128,922,027,887 | -13,748 | 128,964,977,234 |
| function_bench, 39 workloads | 1,159,076,818,341 | 0 | 1,323,046,457,535 |

(miniFE's row is the whole process, as are its llc counts.)

| Function | base | new | llc |
|---|---:|---:|---:|
| miniFE `sum_in_symm_elem_matrix` | 1,659,659,384 | 1,280,574,242 | 1,230,116,453 |
| miniFE `impose_dirichlet` | 1,725,790,476 | 1,537,706,237 | 1,553,780,005 |
| miniFE `find_row_for_id` | 402,619,481 | 393,033,297 | 364,274,849 |

`sum_in_symm_elem_matrix` is the `std::lower_bound` probe: `mov; shr;
cmp mem; jge`, and only the side where the probe is less computes `lea
4(p,i,4); not; add`, -127M `lea` and -77M moves; llc's loop is one
instruction shorter, the `mov`, a copy the allocator does not coalesce.
`impose_dirichlet`'s `std::set::find` loop is the same as llc's, `cmpl
%edi, 32(%rdx)` in place of `movl 32(%r8),%r13d; cmpl`. Also gobmk
`compute_connection_distances` -369.7M on arend and -89.2M on arion,
`store_persistent_reading_cache` -34.6M (both `lea`s no longer shared),
nbench `DoNumSortIteration` -54.3M, lua `luaH_getn` -29.4M, hash2 `main`
-20.0M, gsm `Short_term_analysis_filtering` -18.5M, CLAMR
`calc_finite_difference` -16.3M, Obsequi `sort_moves` -7.6M. Of 97 LLVM
test suite functions that changed, 9 grew, the most enc-rc4 `main` by
+1.2M; gobmk's 31 longer functions are led by `new_position`, +0.7M
(+1.2%) on connect, spills.

Without 281b5eee (run `run-s2uqhxhv`), PAQ8p's `ContextMap::mix1`
executed +1,086M (+2.4%): an `icmp eq i8 (load), 0` read by cmovs, by a
`zext` added to a sum and by a `sext` gave up `cmp $1; adc` for `setcc;
movzx; add` and `setcc; movzx; shl; sar`, and one more value lived across
the block, spilled. With it the function compiles as on main.


## 2026-10-24: andn from memory, and chain links from the rewritten head

Branch `claude_2_andn_mem`, TODO.md's SPEC lead 6, gcc's
`sbitmap_union_of_diff` (`dst = a | (b & ~c)` unrolled by four).
461d7f62 selects ANDN's memory form for a load of its inverted operand.
59288327 generates IV chains from the head's operand as rewriting left
it, as LLVM does; the loop went from six instructions per word, three
pointer IVs, an index and a down counter to five per word with one index
and the counter, the loop llc emits. Counts only: DynamoRIO main-image
instructions, `-j 8 -e '' --profile-summary`, state
`~/llparse_bench_state_claude2`, runs `l6b_ext/run-3aohfxtx`,
`l6b_func/run-c4tr8r0d`, `l6b_llvm/run-ofvp5mqb`.

**base** c89450f9; **andn** 461d7f62; **chain** 59288327, andn and the
chains.

| Workload | base | andn | chain |
|---|---:|---:|---:|
| gcc train.integrate, ref.166, ref.scilab, ref.c-typeck | 194,398,071,145 | -433,665,391 | -928,332,427 |
| gobmk, eight train inputs | 307,229,061,125 | 0 | +25,600,361 |
| hmmer train.leng100 | 239,836,759,878 | 0 | -48 |
| libquantum train.143_25 | 6,120,774,352 | 0 | 0 |
| zstd test, train, ref, decompress | 128,922,027,887 | 0 | 0 |
| function_bench | | 0 | 0 |
| LLVM test suite, 290 workloads | | -11,387,383 | -578,821,115 |

gcc `sbitmap_union_of_diff` -428.8M from the fold and -755.9M with the
chains; the chains also take gcc `sbitmap_a_or_b` -154.3M and
`sbitmap_a_and_b`, `_a_and_b_or_c` and `_a_or_b_and_c` -13.2M, mafft
`G__align11_noalign` -520.6M, lencod `computeSATD` -30.6M and backprop
`bpnn_train_kernel` -30.0M. The
fold also gains espresso -11.4M (`massive_count`, `set_diff`, ...) and
gcc `nonzero_bits` -2.5M. Losses: gobmk `update_liberties` +25.6M and
miniAMR `stencil_calc` +9.8M execute the same loops, but one or two more
padding nops fall through into an aligned loop on every entry (1.86M of
the 2.06M on gobmk's arb); smg2000 `hypre_CyclicReduction` +4.2M reloads
one more value per round, register choice. oggenc `mdct_forward` +0.5M,
bc `_do_sub` +85K: not looked into.

A first version of the chain change took the head's operand at its old
position after rewriting. For a comparison against zero, which
rewriting splits over both sides, that position can hold the invariant,
and zstd's compression timed out: `ZSTD_countSeqStoreLiteralsBytes`
chained its counter from the literal-length position. 59288327 takes
only an operand that rewriting replaced whole.

Static instructions: andn -30 over SPEC and zstd, -30 over the LLVM test
suite; chain -70 over SPEC and zstd, -697 over the LLVM test suite;
function_bench unchanged.


## 2026-10-24: constants by value and casts reused in strength reduction

Branch `claude_2_index_scale`: 7b4dee46 lets the expander's reuse of the
six instructions before an insertion point match constants by value, and
reuse truncations and extensions too, but no instruction with flags. The
entry "a shared index scaling" below kept by-value comparison out over
CrystalMk's +90.0M, which reusing the casts removes. Counts only:
DynamoRIO main-image instructions, `-j 8 -e '' --profile-summary`, state
`~/llparse_bench_state_claude2`, runs `sc6_ext/run-5771qvq6`,
`sc6_func/run-dacyeg5o`, `sc6_llvm/run-ixtfa0wd`.

**rule** afe4b2f0; **cast** 682c82c2, a scratch version of 7b4dee46
without its check of flags. The two compile fannkuch, CrystalMk's
`Crystal_Cholesky` and the files of zstd's `HUF_readDTableX2_wksp` and
gcc's `find_matches` alike.

| Workload | rule | cast |
|---|---:|---:|
| gcc train.integrate, ref.166, ref.scilab, ref.c-typeck | 194,397,868,187 | +202,958 |
| gobmk, eight train inputs | 307,199,616,319 | +51,897,523 |
| hmmer train.leng100 | 239,836,759,878 | 0 |
| libquantum train.143_25 | 6,121,406,819 | -632,467 |
| zstd test, train, ref, decompress | 128,946,454,617 | -24,426,730 |
| function_bench | | -1,275,523,200 |
| LLVM test suite, 290 workloads | | +22,358,653 |

fannkuch computes the trip count of its vector copy loop, `(n - 1) & -4`,
once instead of twice: four instructions fewer each time the loop is
entered. Also zstd `HUF_decompress4X1_usingDTable_internal` -24.8M and
`ZSTD_compressBlock_lazy2_row` -6.2M, gcc `global_alloc` -4.8M, sqlite3
`insertCell` -1.8M, lua `newkey` -1.4M, sgefa -1.2M; CrystalMk unchanged.
Losses: gobmk `propose_edge_moves` +51.9M and SPASS
`top_GetLiteralsForSplitting` +10.4M are register choice and copies;
miniFE's `diffusionMatrix_symm` +6.3M is a block moved so that a hot
path takes a `jmp`; lua `lua_insert` +5.0M loads through a protected
`p - 16`, where the duplicate let the load fold (the entries below);
zstd `HUF_readDTableX2_wksp` +3.5M materializes a scaling shared by
sums that are not only addresses, spills it and reloads it in each
preheader. oourafft `cftmdl` +3.9M, gcc `cse_end_of_basic_block` +2.5M
and `find_matches` +2.4M, zstd `FSE_writeNCount_generic` +3.0M: not
looked into. Static instructions: +24 over SPEC and zstd, -15 over
function_bench, +72 over the LLVM test suite.


## 2026-10-24: a protected pointer plus a constant folded in its own block

Branch `claude_2_index_scale`, scratch only. `protected_addresses()` keeps
a pointer sum that a register consumer needs as a LEA, and every load and
store through it then reads the LEA. lua's `lua_insert` (the entry below)
loads through `p - 16`, which is also its phi input and compared, and pays
a `lea` and a copy per iteration. The experiment exempted a pointer plus a
constant whose addressing uses all lie in its own block. Counts only:
DynamoRIO main-image instructions, `-j 8 -e '' --profile-summary`, state
`~/llparse_bench_state_claude2`, runs `sc5_ext/run-50z_fuhi`,
`sc5_func/run-r0imglbn`, `sc5_llvm/run-wwxt0jrs`.

**rule** afe4b2f0; **fold** edff81e9, rule and the exemption; **cast
fold** 8d266a16, fold, constants compared by value and an identical cast
nearby reused by the expander.

| Workload | rule | fold | cast fold |
|---|---:|---:|---:|
| gcc train.integrate, ref.166, ref.scilab, ref.c-typeck | 194,397,868,187 | +17,280,429 | +15,036,997 |
| gobmk, eight train inputs | 307,199,616,319 | +122,818,448 | +174,715,971 |
| hmmer train.leng100 | 239,836,759,878 | 0 | 0 |
| libquantum train.143_25 | 6,121,406,819 | 0 | -632,467 |
| zstd test, train, ref, decompress | 128,946,454,617 | -56,228,608 | -80,655,338 |
| function_bench | | 0 | -1,275,523,200 |
| LLVM test suite, 290 workloads | | +115,707,541 | +134,272,884 |

Folding saves no instruction: the register use keeps the `lea`, and the
access reads the sum's base and index, which then live up to it rather
than ending at the `lea`. What changes is allocation. gobmk
`do_play_move` +122.8M: the index of `lea 0xc(%r13,%r11,4)` stays live
beside it, and a path taken 4.9M times on buzco takes three more copies.
ray `Group::intersect` +119.8M: in front of a loop entered 30M times the
list head and its first element trade registers, and three copies and
one more callee-saved register follow. Also zstd
`ZSTD_compressBlock_doubleFast_extDict_generic` +39.8M, lua `lua_type`
+20.6M (a copy into a six-way join), siod `leval` +17.1M, the two
stepanov_vector quicksorts +16.7M, gcc `cse_insn` +12.2M and `fold_rtx`
+9.4M. The gains are of the same kind: zstd `ZSTD_compressBlock_fast`
-45.5M, `ZSTD_buildSequencesStatistics` -27.0M and
`HIST_count_parallel_wksp` -23.7M differ in copies and register choice,
and lua `luaD_precall` -55.8M is an alignment `nop` its hot path no longer
runs through. The exemption stays out; cast fold's difference to fold,
fannkuch included, is the cast reuse.


## 2026-10-24: a shared index scaling folded into every address

Branch `claude_2_index_scale`: afe4b2f0 lets the x86 selector fold a `shl`
by 1 to 3 or a `mul` by 2, 4 or 8 into the scale of every address that
reads it, where all its uses are such addresses in its block, instead of
only a scaling with a single use. Main shares no such scaling where it
matters: the change is for strength reduction that does, as floyd-warshall
lost 8.8G to in the entry below. Counts only: DynamoRIO main-image
instructions, `-j 8 -e '' --profile-summary`, state
`~/llparse_bench_state_claude2`, runs `sc2_ext/run-fbiuh1rs`,
`sc2_func/run-s4qd51jn`, `sc2_llvm/run-dcdunm4b`.

**base** b872e8cc (main 709f5a16 and a documentation fix); **rule**
afe4b2f0; **val** afe4b2f0 and a scratch change that lets the expander's
reuse of nearby instructions compare constants by value.

| Workload | base | rule | val |
|---|---:|---:|---:|
| gcc train.integrate, ref.166, ref.scilab, ref.c-typeck | 194,397,868,187 | 0 | +4,680,825 |
| gobmk, eight train inputs | 307,199,616,319 | 0 | +12,462 |
| hmmer train.leng100 | 240,709,438,147 | 0 | +101 |
| libquantum train.143_25 | 6,121,622,391 | 0 | 0 |
| zstd test, train, ref, decompress | 128,946,454,617 | 0 | -21,772,299 |
| function_bench | | 0 | 0 |
| LLVM test suite, 290 workloads | | 0 | +90,085,420 |

The rule alone changes no count, and one static instruction over the
LLVM test suite. With it, comparing constants by value no longer loses
floyd-warshall, queens `find`, SciMark2 `SOR_execute`, linpack or TSVC
s352, and zstd `HUF_decompress4X1_usingDTable_internal` keeps its -24.8M,
but hmmer `P7Viterbi` does not gain the -282M of 27d6c692. CrystalMk's
`Crystal_Cholesky` is +90.0M: two expansions of `zext (trunc (lshr %n, 3))
<< 3` share their `lshr`, which then has two uses, and the shift, mask and
shift stay where each alone becomes `and %n, -8`; the loop around them
spills. Also lua `lua_insert` +5.0M, gcc `find_matches` +2.4M and
`cse_end_of_basic_block` +2.2M, zstd `FSE_writeNCount_generic` +3.0M, not
looked into. By-value comparison stays out.


## 2026-10-24: a counter that both branches advance

Branch `claude_2_htab_reuse`, SPEC lead 3 (TODO.md "Leads 2026-10-22
SPEC"). gcc's `htab_traverse` advances its pointer by a GEP in either
branch and joins the two in the latch. SCEV describes no phi of GEPs, so
LLVM's LSR leaves the loop alone; our recurrences describe it, and the
expander added a new `lsr.iv` incremented once more in the latch. Counts
only: DynamoRIO main-image instructions, `-j 8 -e '' --profile-summary`,
state `~/llparse_bench_state_claude2`.

Final: **base** main d650402b; **reuse** 60829257 (rebased as 25f3dc24), which reuses the header
phi with the join for its increment, lets uses of the phi plus the step
read the branch's own increment, and makes equal branch increments that
only the join reads one at the join. Runs `ht3_ext/run-3l9c4t17`,
`ht3_func/run-vk9ex42a`, `ht3_llvm/run-4pgaat0d`.

| Workload | base | reuse |
|---|---:|---:|
| gcc train.integrate, ref.166, ref.scilab, ref.c-typeck | 196,130,799,393 | -1,732,383,696 |
| gobmk, eight train inputs | 307,229,771,724 | 0 |
| hmmer train.leng100 | 239,836,759,878 | 0 |
| libquantum train.143_25 | 6,121,406,819 | 0 |
| zstd test, train, ref, decompress | 128,946,793,611 | 0 |

All of it is `htab_traverse`, whose hot path is now llc's
`add $8; cmp; jb; cmpq (mem); jb` instead of `lea 8; cmp; jae; add $8;
cmpq (mem); jb`. function_bench: unchanged. LLVM test suite (290
workloads, `--code-size all`): -207, miniAMR `split_blocks` -210 and
analyzer +3. Static instructions: unchanged over SPEC and zstd, -28 over
the LLVM test suite (6 programs smaller, 4 larger).

Alternatives measured on the way (runs `ht_*`, `ht2_*`):

- **narrow** 20ad0291 (branch `claude_2_htab_iv`): the analysis merges a
  phi only of identical binary operators, as SCEV's
  `createNodeForPHIWithIdenticalOperands`, so the loop goes unreduced as
  in LLVM. gcc -1.732G likewise, but the LLVM test suite -127K with 4
  better and 9 worse (sqlite3 +149K, SPASS +128K; ldecod -329K, oggenc
  -119K), and +180 static instructions over SPEC and zstd, +156 over the
  LLVM test suite: other loops lose reductions they had.
- **reuse without the join sinking** 13e948fc: the same gcc gain, but
  SIBsim4's `exon_cores` +88K. Its formulas test before the increment,
  so only the join read the branches' increments, and each branch
  incremented with a copy at the join where main's new phi incremented
  once.
- **reuse with constants compared by value** in the expander's reuse of
  nearby instructions 27d6c692: SPEC and zstd -1.974G (hmmer `P7Viterbi`
  -282M, zstd `HUF_decompress4X1` -25M; gobmk +6.2M), but function_bench
  +678M (queens `find`) and the LLVM test suite +11.1G (floyd-warshall
  +8.8G, SciMark2 `SOR_execute` +1.18G, linpack +337M, TSVC s352 +135M
  each). The accesses of floyd-warshall's unrolled loop shared one
  `shl %j, 2`, which our selector folds into an address's scale only
  where it has a single use: shared, it took a register and an `lea`
  every round. LLVM's x86 address matcher folds a shift into the scale
  whatever its other uses.


## 2026-10-24: s331: packed mask truncations, blends by lane width

Branch `claude_3_s331` on main `d650402b`: `4f7ca70e` (vector truncations
of lanes whose upper half copies their sign pack without the `psll`/`psra`
pair; a YMM of qword masks packs to dwords with `vextracti128` and one
`vpackssdw`) and `9577f4ed` (variable blends by lane width, `blendvps` and
`blendvpd`; two packed pieces joined by one pack of both sources; shuffles
of masks are masks). The lead was L2 of TODO.md "Leads 2026-10-22 vector
and media programs", the remaining Searching gap: TSVC `s331` executed
+640M dbl over llc. Its loop narrows eight `<4 x double>` compare masks to
dwords per iteration, which main did with `vpshufd`, `vextracti128` and
`vpunpcklqdq`, llc with `vextractf128` and `vpackssdw`; now it is llc's
sequence.

DynamoRIO counts of the benchmark executable (`-e ''`, `bench_diff.py
dynamic`), `-march=native` (i5-1340P), base = main `d650402b`, new =
`9577f4ed`, llc 21.1.8 `-O2`, each from its own worktree. No cycles were
measured. The LLVM set is 82 programs: the 36 TSVC, the media/proxy
programs and extras of the s332 round below, and those a scan of the
cached IR of the agents' bench states found with `fcmp`/`icmp` masks that
select narrower lanes or are truncated (oggenc, sgefa, mafft, McCat
18-imp, sim). Every program built, passed its check and has a profile in
all three configurations.

| Program | base | new | llc |
|---|---:|---:|---:|
| TSVC Searching-dbl | 10,486,614,231 | 9,846,614,231 | 9,848,277,726 |
| 82 programs | 1,000,540,032,884 | 999,630,033,722 | 995,257,747,794 |

That is −909,999,162 (−0.09%) in 14 changed functions, all shorter:

| Function | base | new | llc |
|---|---:|---:|---:|
| Searching-dbl `s331` | 4,723,440,037 | 4,083,440,037 | 4,083,680,061 |
| ReedSolomon `rsdec_204` | 13,906,160,240 | 13,641,419,185 | 14,713,123,173 |
| nbench `DoAssignIteration` | 525,805,704 | 524,166,804 | 520,693,281 |
| sgefa `matgen` | 15,536,806 | 13,973,658 | 14,044,884 |
| lame `quantize_xrpow_ISO` | 11,750,874 | 10,507,578 | 10,507,578 |
| lame `iteration_loop` | 3,368,531 | 3,037,331 | 3,014,329 |
| McCat imp `dnon_max` | 2,788,888 | 2,470,207 | 2,084,124 |
| g721encode `update` | 44,175,199 | 43,899,693 | 42,107,119 |

The others are gsm's `Gsm_RPE_Encoding` and `Gsm_LPC_Analysis` in
telecomm-gsm and toast, and oggenc's `setup_tone_curves` and
`floor1_encode`. `s331` is now llc's count; the others save vector
instructions on the same narrowed compare masks of selects of
narrower lanes.
SMG2000's +381,474 (+0.008%) lies outside its functions, none of which
changed.

zstd (zstd_bench `e71fb9c`) and SPEC 2006 redist, all 25 workloads,
`--core any`:

| Suite | base | new | llc |
|---|---:|---:|---:|
| zstd (4) | 130,041,695,414 | 130,033,424,630 | 130,051,947,247 |
| 403.gcc (2) | 7,261,074,054 | 7,261,042,937 | 7,257,118,143 |
| 445.gobmk (15) | 361,514,916,819 | 361,480,593,858 | 360,357,939,187 |
| 456.hmmer (2) | 254,783,304,580 | 254,783,304,464 | 257,039,685,822 |
| 462.libquantum (2) | 6,281,163,775 | 6,281,163,775 | 6,938,831,226 |

gobmk's 66 changed functions are all shorter, led by `dilate_erode`
(−27%, now below llc), and zstd's one, `HUF_validateCTable`, is 7.6%
shorter in each workload; zstd/decompress's other −7,931,785 lies outside
its functions.

function_bench (`0cdf56f`), all 39 workloads: no function changed,
1,171,284,450,201 instructions in base and new (llc 1,333,978,566,235).

The Searching programs now execute about as many instructions as llc in
both precisions, and L2 is closed.

## 2026-10-23: freezes for merged selects, loads folded through freezes

Branch `claude_2_or_freeze`, the follow-up to "two comparisons with one
constant as one" below. Two checkouts: **base** main 925b299e; **new**
cd5b3327 (rebased as 91450a4c), which freezes the second value of a
merged `select` form and folds a load through a single-use `freeze` in x86
instruction selection. Counts only: DynamoRIO main-image instructions,
`-j 8 -e '' --profile-summary`, state `~/llparse_bench_state_claude2`, runs
`fz_ext/run-9hplmuso`, `fz_func/run-sg7mf011`, `fz_llvm/run-eu0d3fo2`.

| Workload | base | new |
|---|---:|---:|
| gcc train.integrate | 2,993,408,776 | -108,519 |
| gcc ref.166 | 58,764,618,673 | -1,272,680 |
| gcc ref.scilab | 52,400,182,717 | -1,314,163 |
| gcc ref.c-typeck | 82,064,686,185 | -1,928,544 |
| gobmk, eight train inputs | 306,218,703,683 | -26,987,715 |
| hmmer train.leng100 | 240,158,740,867 | 0 |
| libquantum train.143_25 | 6,120,755,173 | 0 |
| zstd test, train, ref, decompress | 128,959,949,107 | 0 |

The freezes cost nothing: every change comes from loads that LLVM had
already frozen and that now fold. gobmk's `do_dfa_matchpat` -27.0M, a
`mov; test` that became `cmpl $0, 80(%r15)`; gcc `fold_rtx` -2.9M,
`next_active_insn` -1.4M, `dwarf2out_do_frame` -0.3M.

function_bench: unchanged. LLVM test suite (290 workloads, `--code-size
all`): -227K, 7 better, 2 worse. kimwitu++ -137K, mafft -94K, bison -1.2K;
sqlite3 +6.2K and lua +41. In sqlite3's `sqlite3VdbeHalt` a compare whose
flags feed a `cmov` and a `setcc` now reads memory, and the second compare
before the `setcc` unfolds the load again. Plain loads did this already
(TODO.md "Comparisons: what is left"). Static instructions: -25 over the
LLVM test suite (12 programs smaller, 3 larger), -313 over SPEC and zstd
(17 smaller, none larger).


## 2026-10-23: short rows: extended bounds, shared sums, whole resume index

Branch `claude_3_short_rows` on main `facf42cd`, the vector/media leads L9
and L10 (TODO.md) and the SciMark sparse rows lead:

- `a15ab519`: a row's bounds, compared narrow and sign-extended once the
  row is entered, load with `movslq` and compare through their low halves,
  also when the extensions sit in another block than the loads, and twin
  extensions merge; `sext(a + c)` of a no-wrap add becomes
  `sext(a) + c`; block arguments fed the same values on every edge merge,
  so the remainder join's exit sum (poison on one edge) and the unrolled
  loop's sum share a register; `trunc` of `lshr` by one before `zext` and
  `shl`, strength reduction's odd trip count, becomes one `and`.
- `69cb89f4`: strength reduction keeps the start of an enclosing
  recurrence whole when it reassociates a nested one, as LLVM's
  CollectSubexprs does past depth 3. Linpack's XMM epilogue keeps the
  resume index as its counter instead of rebasing two pointers and a trip
  count on every entry. `lsr_compare.py` against an `opt` with assertions:
  2182 loops alike and 534 different before, 2186 and 530 after, none
  worse.
- `bcc617db`, `b8b274bb`, `31a27ed9`: the `sext(a + c)` rule leaves an
  extended sum that only indexes memory to address matching while the
  narrow sum has other users (TSVC `s123`, below), but still applies when
  nothing else reads the narrow sum (gobmk `fastlib`).

DynamoRIO counts of the benchmark executable (`-e ''`, `bench_diff.py
dynamic`), `-march=native` (i5-1340P), base = main `facf42cd`, new = the
branch, llc 21.1.8 `-O2`, each from its own worktree. No cycles were
measured. The LLVM set is 77 programs: those of the s332 round below and
the FP lead programs Linpack, AMGmk, CrystalMk, SciMark2, HPCCG and
SMG2000. Every program built, passed its check and has a profile in all
three configurations; 44 changed code. They executed 912,434,151,669
instructions with base, 906,259,562,580 with the branch (−0.68%) and
899,030,423,456 with llc. The leads:

| Program | base | new | llc |
|---|---:|---:|---:|
| Linpack | 7,129,306,392 | 6,325,393,607 | 6,369,462,150 |
| AMGmk | 40,180,477,272 | 38,430,457,238 | 37,934,731,769 |
| SciMark2 | 185,034,053,007 | 182,577,964,763 | 183,641,955,741 |
| HPCCG | 3,240,379,298 | 3,184,126,301 | 3,079,480,183 |
| CrystalMk | 24,160,181,614 | 23,946,181,614 | 22,564,181,634 |

| Function | base | new | llc |
|---|---:|---:|---:|
| Linpack `main` | 7,128,472,974 | 6,324,505,270 | 6,368,660,773 |
| AMGmk `hypre_CSRMatrixMatvec` | 15,820,204,000 | 15,070,214,000 | 15,070,198,000 |
| AMGmk `hypre_BoomerAMGSeqRelax` | 24,092,026,000 | 23,092,018,000 | 22,592,018,000 |
| SciMark `SparseCompRow_matmult` | 54,531,012,474 | 52,431,891,450 | 52,431,891,408 |
| SciMark `LU_factor` | 11,328,010,257 | 10,971,204,900 | 10,574,704,394 |
| HPCCG `HPC_sparsemv` | 2,851,104,600 | 2,794,853,400 | 2,701,104,300 |
| CrystalMk `Crystal_Cholesky` | 15,484M | 15,350M | 14,326M |

Linpack `main` (inlined `daxpy`) now executes fewer instructions than
llc's: entering the XMM epilogue takes a `vpshufd` and one reload instead
of 12 instructions of base pointer and trip count setup. Sparse multiply
in AMGmk and SciMark matches llc. Other changes over 0.5%: susan −2.51%,
mpeg2decode −1.77%, SMG2000 −1.32%, miniFE −1.11%, lame −1.04%, miniGMG
−1.02%, CLAMR −0.77%, cjpeg −0.70%. TSVC LinearDependence −0.22% dbl,
−0.33% flt; InductionVariable executes the same as base. Two programs
got longer: agrep +61,533 (+0.65%) and nbench +4,325,800 (+0.07%).

zstd (zstd_bench `e71fb9c`) and SPEC 2006 redist, all 25 workloads,
`--core any`:

| Suite | base | new | llc |
|---|---:|---:|---:|
| zstd (4) | 134,579,316,823 | 134,555,301,408 | 130,051,947,247 |
| 403.gcc (2) | 7,293,560,803 | 7,287,639,887 | 7,257,118,143 |
| 445.gobmk (15) | 367,817,579,596 | 364,239,411,605 | 360,357,939,187 |
| 456.hmmer (2) | 255,264,198,807 | 254,895,166,510 | 257,039,685,822 |
| 462.libquantum (2) | 6,282,123,608 | 6,283,454,787 | 6,938,831,226 |

gobmk runs 0.71% to 1.06% shorter per workload, most from
`incremental_order_moves` (−28.6M of 574M in `test.connection`),
`do_play_move`, `fastlib` and `assimilate_string`, whose board and string
indices `pos ± c` share one extension. hmmer bombesin −0.33%, leng100
−0.13%; libquantum +0.02 to +0.04%. Static size: zstd 172,362 → 171,368
instructions, gcc 766,557 → 764,880, gobmk 204,853 → 203,997, hmmer 77,813
→ 76,854.

function_bench (`0cdf56f`), all 39 workloads: 1,170,454,322,113
instructions in base, 1,171,284,450,494 in new (+0.07%). n-body runs
0.05% shorter, fannkuch 1.05% longer (+445M on `ref`).

The rule's first version, `a15ab519` with `69cb89f4`, cost TSVC
InductionVariable +0.67% dbl and +0.78% flt in `s123`: there `sext(j + 2)`
only indexed memory while the narrow `j + 2` fed a block argument. The
taken path computed from `sext(j)`, `j` died there, and `hoist_edge_moves`
moved the other edge's `inc` in front of the branch. `bcc617db` left such
sums to address matching, which also lost gobmk `fastlib`'s −16.6M and
half of `incremental_order_moves`'s gain; `b8b274bb` restricts the
exception to sums whose narrow value has other users, and both are back.

The three longer programs lose in register allocation. fannkuch's generic
MIR differs only in strength reduction's trip count masks, `and`/`shl` for
`lshr`/`trunc`/`zext`/`shl`, strictly fewer instructions; the allocator
then spills `zext n` inside the outer permutation loop on every iteration
where base spilled it once before the loop, and adds a register swap: +67M
stack stores and +134M moves against −53M shifts. nbench
`DoNumSortIteration` (+16.4M moves) has only mask changes too; a push and
a stack slot disappear, but its copy loops get a different assignment.
agrep's `agrep()` (+61.5K, +51K stack loads) gets the intended changes,
one load extended for three `sext`s, a merged block argument, masks and a
`zext` of a byte load moved up, and pays for them in assignment.

What stays over llc in the lead functions is allocation, recorded in L9
and L10: `hypre_BoomerAMGSeqRelax` +500M, all stack accesses, two reloads
of a base and a `jmp` per row; `HPC_sparsemv` +94M (+3.5%), 37.5M of them
stack accesses; `LU_factor` +396M, +204M stack accesses over base; Linpack
keeps the resume index at `112(%rsp)` and the bounds at `120/128(%rsp)`.

The branch was rebased onto main `925b299e` after these measurements;
the commits above are `5877b923`, `74384a92`, `1fc0dbe1`, `6964c46a` and
`c470ba2a` there.
Main's `1b406693` had meanwhile moved extensions into their load's block
and merged equal ones, the first part of `a15ab519`, and the rebase keeps
main's version of it. Part of the gain above, such as gobmk
`do_play_move`'s −19.3M extensions, was therefore on main already; the
rest of the branch was not measured again against the new main.

## 2026-10-23: BLSR and poison bit-scan-index idioms

Measured baseline **75d00328**, candidate **1f7b160a**. Both use the default
allocator. The selector recognizes full-width `x & (x - 1)` with a private
decrement as BMI BLSR, and private poison-on-zero `ctlz(x) xor (width - 1)`
as BSR unless the target tunes LZCNT faster. The
[selection contract](x86_isel.md) describes feature, sharing, zero and flag
boundaries. No allocator or false-dependency policy changed.

State: `~/llparse_bench_state_codex3_blsr_bsr`. Compiler/source identities are
in `evidence/snapshots.json`; exact commands, complete static and dynamic
ledgers, coverage audits and paired assembly reviews are under `reports/`
and `evidence/assembly-review/`. Scope is all four zstd workloads, all 39
function_bench workloads, four SPEC train inputs and the 33 LLVM
integer/decoder neighbors listed in `evidence/llvm-programs.json`.
A textual scan found no exact new idioms among the earlier 96 LLVM integer
programs; the retained neighbors test behavior and generated-code stability.
That scan is candidate discovery, not execution coverage.

Commands use `-j1 -e '' --core any --profiler dynamorio --profile-summary
--summary-top 0 -c base=llpc:STATE/base
-c new=llpc:/home/matze/dev/llparse_codex_3_blsr_bsr`, where STATE is the
state directory above. External flakes are `/home/matze/dev/zstd_bench`
and `/home/matze/dev/function_bench`; SPEC selects `403.gcc/train.integrate`,
`445.gobmk/train.nicklas4`, `456.hmmer/train.leng100`, and
`462.libquantum/train.143_25` from `bench_suites/spec2006redist`. LLVM adds
`--code-size all` and the explicit selector list. One heavy child runs at
a time. These are **main-image executed instruction counts**, with no cycle,
latency or elapsed-time performance claim.

Source revisions are zstd_bench `e71fb9c8`, function_bench `0cdf56fd` and
llvm-test-suite `4eee8855ad0dcf5683cb11822314401ea7ea1617`. The two compiler
configurations consume the same prepared IR. All 27 zstd IR modules are
byte-identical to the previous study (`reports/zstd-ir-prior-comparison.json`).
Only immutable IR inputs were imported; profiles and compiler snapshots
are new. A matching executable/input/tool identity can reuse a baseline
profile within this run.

### zstd: both leads execute, with an optimal-matcher stack tradeoff

| Workload | Baseline | Candidate | Change |
|---|---:|---:|---:|
| test | 5,935,253,594 | 5,787,331,751 | -2.492% |
| train | 18,003,636,512 | 17,710,613,239 | -1.628% |
| ref | 51,557,767,641 | 51,031,019,549 | -1.022% |
| decompress | 54,480,386,985 | 54,430,984,568 | -0.091% |

No function's executed instruction total increases in these four inputs.
`ZSTD_RowFindBestMatch_noDict_5_4` replaces its candidate-walk LEA/AND
pair with one BLSR. It executes 72,666,456 times in train and 143,153,795
in ref, removing exactly one instruction each time. Test exercises the
`noDict_4_5` variant instead, removing 7,228,115 instructions. The original
lead is not executed by the decompression input.

`ZSTD_compressBlock_opt2` changes from 39 LZCNTs and no BSRs to nine
LZCNTs and 30 BSRs; its static instruction count falls from 1,687 to 1,638.
The remaining LZCNTs feed other arithmetic. All 31 immediate multiplies
remain, preserving the separate record-stride selection win. On ref,
266,047,012 LZCNT/XOR pairs become BSR; the function falls from
7,430,915,623 to 7,067,621,799 executed instructions (-4.889%).

However, opt2 adds **1,647,302 RSP loads and 11,484,703 RSP stores** in ref.
A value previously kept in R10 is saved to `296(%rsp)` on 19,257,323
paths and reloaded for record stores 11,903,378 times. Other removed
accesses partly offset this. The eight hottest branch counts match,
including the 102,605,562-iteration loop and its 19,257,323 update paths;
this is changed allocation from different selection/lifetimes, not a new
allocator policy. Four existing loop reloads still execute 83,348,239 times
each. Test adds 162,217 loads / 3,756,306 stores, and train adds 591,112 /
6,132,010. These tradeoffs remain explicit; lower instruction counts do
not establish lower cycle cost or remove BSR's destination dependency.

Opt2 also executes 8,697,932 more LEAs in ref as table addresses are
rematerialized, but 108,235,787 fewer register moves and 2,666,914 fewer
direct jumps. Branch inversion changes taken/fallthrough categories without
changing the corresponding source decisions. Executed IMUL counts remain
151,391,151 on both sides. Complete opcode deltas and the paired hot record
paths are saved in the state directory.

Decompression saves 49,402,417 instructions, mostly the 47,912,320 XORs
removed in `ZSTD_buildFSETable`. The workload includes compression setup.
The main sequence decoder is unchanged in total: 40,940 removed XORs are
offset by 40,940 added register copies. FSE's optimal-table-log helper and
executed HUF1X1/1X2 paths likewise exchange XOR for MOV with equal totals.
SplitLitBuffer saves 4,960 executed alignment NOPs in decompress; its
1,210 XOR removals are offset by copies. That net is not credited to a
saved bit-scan instruction. HUF4X1 and HUF4X2 have identical executed totals
on this input despite changed static initialization/fallback paths.

Static review also records adverse changes that totals can hide:
`ZSTD_DUBT_findBestMatch` adds three RSP reads while shrinking one
instruction; one folded LZCNT load becomes a separate load and BSR.
`ZSTD_compressBlock_lazy` grows one instruction because register assignment
rematerializes a constant on word-walk paths. HUF1X1/1X2 grow five/three
instructions through six/four extra register copies after one BSR fold.
HUF4X1 adds two direct jumps despite fewer instructions and stack accesses;
HUF4X2's RBP/other-address categories migrate with data-pointer assignment,
rather than denoting new frame accesses. Full static diffs are retained.
Of the 75 function entries with static category changes (74 names), 55 names
are unexecuted in every input, including DUBT and plain lazy
matching. The HUF1X1/1X2 paths exercised have equal dynamic totals; their
additional copies lie on other paths. The full per-input ledger is
`reports/zstd-early-coverage.json`, with later batch coverage audits alongside.
The two local `BIT_initDStream` entries share one dynamic name; the aggregate
count cannot attribute executions to either static body independently.

### Neighbors, coverage and validation

The external batch has **86 OK results / 43 pairs**. The audit finds no
missing profiles, main-total mismatches, or unrecorded conditional branches.
All **39 function_bench pairs have equal counts**, byte-identical assembly
and byte-identical executables. Each candidate reuses its matching fresh
baseline profile; these are not 78 independent profiling runs. File and
profile identities are in `reports/function-binary-identities.json` and
`reports/function-profile-identities.json`. Every positive static and dynamic
category delta is covered above; `reports/external-dossier.json` preserves
the complete per-function opcode ledger.

SPEC completed **eight OK results / four pairs**, with no coverage issues.
GCC executes four fewer instructions: `toplev_main` replaces four LZCNT/XOR
pairs with BSR during alignment-option setup. Its total falls from 6,651
to 6,647; the benchmark total falls from 3,005,496,707 to 3,005,496,703.
There are no adverse category deltas. Gobmk, Hmmer and libquantum have
identical assembly and equal executed counts.

LLVM completed **66 OK results / 33 pairs**, with no coverage issues.
Every assembly pair is byte-identical and every executed count is equal;
there are no static or dynamic category changes in these neighbors.
All three batch commands and comparisons returned successfully.

The implementation was rebased onto main `aead8183` as `c9bf4186`.
`git range-diff` reports an unchanged patch. The numbers above describe
`75d00328` versus `1f7b160a`, preceding the unrelated changes added by the
rebase; they are not measurements of the combined rebased compiler.

Generated tables and lint passed. The measured candidate passed the full
suite: **8,490 passed, 333 skipped**, including the new native LLVM-IR
checker on a BMI/LZCNT host and assembly/flag-reconstruction boundaries.
An initial fixture-order roundtrip failure happened before selection:
functions appended after declarations/attribute groups changed print order.
Moving the fixture definitions before declarations fixed it; the original
failure log and successful rerun are retained. No compiler failure was
hidden and no existing expected output was changed for that issue.
After rebase, generated tables and lint passed again, and all **11 focused
checks passed**: the native idiom checker, assembly expectations, CSE/flag
reconstruction tests and main's comparison-folding regression. The full-suite
result above belongs to the measured candidate; it was not rerun after the
unchanged-patch rebase.

## 2026-10-23: two comparisons with one constant as one

Branch `claude_2_or_setcc` on ce602ef6, TODO.md "Leads 2026-10-22 SPEC
(claude_2)" lead 2. Two checkouts: **base** ce602ef6; **new** 5e96a31d,
the generic rewrite that joins two comparisons with one constant
(`x != 0 || y != 0` as `(x | y) != 0`, and its `and`, sign and -1 forms)
and two masks of one operand before them. Counts only: DynamoRIO
main-image instructions, `-j 8 -e '' --profile-summary`, state
`~/llparse_bench_state_claude2`, runs `or2_ext/run-9veqdf7d`,
`or2_func/run-_9iwejeg`, `or2_llvm/run-5annw6bw`.

| Workload | base | new |
|---|---:|---:|
| gcc train.integrate | 3,008,169,919 | -0.40% |
| gcc ref.166 | 59,712,154,835 | -1.53% |
| gcc ref.scilab | 52,619,557,198 | -0.31% |
| gcc ref.c-typeck | 83,367,362,746 | -1.51% |
| gobmk, eight train inputs | 306,219,209,218 | -0.00% |
| hmmer train.leng100 | 240,158,740,865 | +0.00% |
| libquantum train.143_25 | 6,122,284,015 | 0 |
| zstd test, train, ref, decompress | 133,286,702,475 | 0 |

gcc over its four inputs: -2.35G (-1.18%), of which `bitmap_operation`
-2.30G: the latch of `while (a_elt || b_elt)` was two `setne`, an `or` and
a `test`, now `mov; or` and the branch, as in llc. `ix86_decompose_address`
-16M, `reload` -11M, `find_reloads` -9M. Without the masks joined first,
`reload_reg_free_p` lost 32K: `!(a & bit) && !(b & bit)` became two `and`s
of a shifted mask computed in the entry block instead of two `bt`; it is
now one `bt` of `a | b`. hmmer's +2 is `IsReal`, whose test is shorter but
one zeroing `xor` moved across a branch.

function_bench: -273 in total, no workload worse. LLVM test suite (290
workloads, `--code-size all`): -223M (-0.010%), 21 better, 1 worse.
hexxagon -164M (-0.40%, `BitBoard64::cvb`), Obsequi -54M (-0.70%,
`pack_vuln`), chomp -1.3M; miniGMG +555 is a different register choice in
`project_cell_to_face`, whose three sign tests became `or; or; js`. Static
instructions: -725 over the LLVM test suite (30 programs smaller, 2
larger by 3), -1,031 over SPEC and zstd.


## 2026-10-23: paired-loop attribution of the C++ application batch

This completes the outstanding analysis of the **16709397** measurement
snapshot, not a new measurement of current main. All 22 workloads and 66
llpc/llc/clang configurations in `work/run-fzxhipa3` passed the original
native/reference checks and DynamoRIO profiling. They share optimized native
LLVM IR; the setup, compiler versions and selection are recorded in the
2026-10-22 FP/C++ entry below. TSVC is outside this workstream. No new
profiles, timings, cycles or performance-counter measurements were taken for
this attribution.

Evidence is under `~/llparse_bench_state_codex2_fp_cpp_20261022/reports`:
`cpp_apps.json`, `cpp_apps-dynamic.{txt,json}`, `cpp_apps-run.{txt,json}`, and
`cpp_attribution/`. The latter contains `functions.json` (full symbol names
and category totals), `function-index.txt`, and paired `*-rows.txt`,
`*-hot.txt` and `*-loops.txt` with instruction addresses and execution counts.
Both sides of the loops cited below were read. The automatic backedge windows
are navigation aids: they can overlap or cross branches and are not disjoint
loop totals. Class counts also overlap. The snippets omit unrelated operations;
local opportunities do not explain or promise to remove an entire function gap.
Role-named operands in snippets are schematic; the saved rows retain literal
registers, addresses and instructions.

Totals are main-executable instructions, including executed padding and PLT
stubs, excluding shared-library bodies. Deltas are llpc minus llc, percentages
relative to llc's total for the indicated scope. Counts are not cycle estimates.
Signed-FMA selection, floating memory broadcasts and the subsequently
integrated load-extension folding (`bbc85039` through `1a32c5fc`) and
shift-count-mask selection (`df83e6f5`, `e876e11f`) postdate this snapshot;
their entries record the effects separately. In particular,
Bullet/PENNANT negative-addend sequences below are historical evidence, not
claims that the same gaps remain unfixed.

### All-workload coverage, ranked by extra instructions

| Workload | llc | llpc | Delta | Change |
|---|---:|---:|---:|---:|
| PAQ8p | 87,669,260,233 | 89,867,158,936 | +2,197,898,703 | +2.51% |
| Bullet | 14,760,231,643 | 15,780,609,410 | +1,020,377,767 | +6.91% |
| miniFE | 14,689,462,444 | 15,564,901,372 | +875,438,928 | +5.96% |
| minisat | 15,538,040,404 | 15,862,210,355 | +324,169,951 | +2.09% |
| life | 2,318,603,051 | 2,634,726,430 | +316,123,379 | +13.63% |
| HACCKernels | 1,325,325,751 | 1,535,714,536 | +210,388,785 | +15.87% |
| HPCCG | 3,076,555,093 | 3,237,454,440 | +160,899,347 | +5.23% |
| tramp3d-v4 | 711,448,827 | 755,715,794 | +44,266,967 | +6.22% |
| ALAC encode | 178,775,221 | 188,806,267 | +10,031,046 | +5.61% |
| PENNANT | 2,168,045,079 | 2,175,102,936 | +7,057,857 | +0.33% |
| kimwitu++ | 19,588,355 | 20,792,507 | +1,204,152 | +6.15% |
| ocean | 32,461,326 | 32,933,860 | +472,534 | +1.46% |
| employ | 499,412 | 507,777 | +8,365 | +1.67% |
| primes | 694,810,628 | 694,810,623 | -5 | -0.00% |
| hbd | 461,442 | 439,219 | -22,223 | -4.82% |
| city | 30,444,940 | 29,647,720 | -797,220 | -2.62% |
| ALAC decode | 74,656,853 | 71,334,933 | -3,321,920 | -4.45% |
| simul | 39,026,229 | 35,026,254 | -3,999,975 | -10.25% |
| Obsequi | 7,824,896,726 | 7,758,778,126 | -66,118,600 | -0.84% |
| CLAMR | 6,936,603,581 | 6,841,448,513 | -95,155,068 | -1.37% |
| Lambda | 14,944,073,019 | 13,663,346,898 | -1,280,726,121 | -8.57% |
| Hexxagon | 42,770,468,690 | 41,150,821,288 | -1,619,647,402 | -3.79% |

The largest whole-program percentage losses are HACC, life, Bullet and
tramp3d. The largest local percentage leads include miniFE coordinate
generation, Hexxagon boolean conversion, Lambda indirect tail calls and
Bullet support-point selection; their absolute weights differ substantially.

### Largest losses: paired instruction evidence

**PAQ8p — extensions, setup and control flow; small/medium reductions first.**
`ContextMap::mix1` adds 1,042,528,644 instructions (+2.3%). At llpc `44b2`
and llc `4742`, the same access executes 373,298,930 times:

```asm
# llpc                              # llc
mov    0x60(%rsi),%r10d              movslq 0x60(%rbp),%rdx
movslq %r10d,%r10
```

A second local lead is an unnecessary `movzbl` before `shlx` at llpc `43bd`
(93,008,734 executions): both sides mask the shift amount, and the hardware
shift itself ignores high count bits. These two local extra instructions
account for 466,307,664 executions, not the whole function gap. llpc has
*fewer* RSP-relative accesses in this function; aggregate spilling is not an
adequate explanation. Load-extension folding has since landed on main.
This saved shape identifies the historical cost; first recheck it against
that implementation, including shared uses, before treating it as a remaining
PAQ8p task. Shift-count
selection has also since gained zero-extension bypassing; recheck that local
case against `df83e6f5`/`e876e11f` before assigning new work.

`Mixer::p` adds 989,872,770 (+10.6%), but its main `vpmaddwd` loop is identical
in instruction count: 11 instructions per 499,130,030 iterations, at llpc
`1fa90..1fac1` and llc `1b5f0..1b623`. llpc separately sign-extends factors
before a wide multiply where llc multiplies narrow then sign-extends; it also
repeats max/rounding setup. `contextModel2` adds 635,448,974 (+2.7%); its
`15910..1596f` / `135a0..135ff` main loops both execute 20 instructions per
998,259,682 iterations. Repeated rounding, copies and stack traffic outside
those bodies need focused reductions. Prioritize the surrounding setup and
control flow; the hot vector bodies already match in instruction count.

**Bullet — short-vector selection and FP selects; medium/large.**
`localGetSupportingVertexWithoutMargin` adds 120,466,363 (+41.0%). The
4,954,400-iteration scan at llpc `49a50..49bd2` eagerly computes xyz masks
and blends, with stack traffic; llc `40c70..40d6d` keeps xy packed and branches
on the comparison before updating the result:

```asm
# llpc path                         # llc path
vcmpltss %xmm13,%xmm7,%xmm15        vmovsd -0x38(%rdi),%xmm9
vmaxss %xmm7,%xmm13,%xmm13          vmulps %xmm5,%xmm9,%xmm9
vblendvps %xmm15,%xmm11,%xmm8,%xmm8 # ... dot product ...
# ... repeated masks and spills ... vucomiss %xmm7,%xmm10
                                    ja 40cc0 # update
```

This is a vector/select-placement lead. `convertContact` adds 184,823,090
(+20.0%); paired hot paths run 1,997,879 times. llc retains packed xy
subtraction/shuffles where llpc uses more scalar arithmetic. llpc's `9a720`
path also contains
`vxorps; vmulss; vfmadd231ss` negative-product sequences; signed-FMA work has
since addressed that mechanism. Remaining contact conversion is mixed. A
separate `walkStacklessQuantizedTreeAgainstRay` lead (+115,313,700) is concrete:
llpc `90a92..90ac6` turns scalar comparisons into byte masks with
`movzbl; shl; sar; vmovd; vpinsrb; vpmovmskb`; llc `7c2e6..7c2fd` keeps the
comparison packed (`vpmaxuw; vpcmpeqw; vpxor; vpmovsxwq; vmovmskpd`). This
path executes 3,534,000 times. The following 3,518,000-trip path also uses
separate scalar integer-to-float conversions and inserts in llpc versus
`vpmovzxwd; vcvtdq2ps` in llc. Short-vector legalization, not just allocation,
is an actionable medium/large lead shared with the vector workstream.

**miniFE — binary-search speculation and memory compares; medium.**
`sum_in_symm_elem_matrix` adds 426,135,059 (+34.6%). In the unrolled searches,
llpc `1f8a8..1f8c5` computes the next count and pointer before comparing;
llc `16b08..16b0f` folds the load into the compare and computes those values
only on the branch needing them. Corresponding searches execute 18,816,638
and 20,820,793 times:

```asm
# llpc                              # llc
shr    %mid                         shr    %mid
not    %tmp                         cmp    %key,(%base,%mid,4)
add    %tmp,%next_count              jge    upper
lea    (%base,%mid,4),%ptr           # lower branch computes next base/count
lea    4(%ptr),%next_ptr
mov    (%ptr),%value
cmp    %key,%value
jge    upper
```

`generate_matrix_structure` is the large percentage lead: +86,305,033
(+172.6%). In its 274,625-execution coordinate-generation body llpc uses
repeated scalar compare/cmov/address arithmetic, while llc retains packed
`vpcmpgtd`, `vpand`, `vpaddd`, `vblendvps` after broadcasts. This overlaps the
vector-predicate legalization lead owned by the vector/media workstream;
estimated effort medium/large. `impose_dirichlet` (+180,423,415) supplies an
even tighter load-folding case: its two tree-search loops execute 90,276,766
and 90,319,803 times. llpc `12db0`/`12e00` loads the key then compares;
llc `d3c2`/`d372` uses a
memory compare. The other operations in each search iteration match. These
extra loads contribute 180,596,569 instructions, with small offsets elsewhere.
`gradients_and_invJ_and_detJ` (+90,177,536) is an unrolled matrix calculation:
shared whole-vector loads followed by lane splats and extensive live partial
results differ from llc's scalar memory broadcasts/memory arithmetic. That
shared whole-vector case is outside the scalar-load broadcast fix; schedule
and pressure effects still need a reduction (medium/large).

**Minisat — speculated predicates and duplicate tests; medium.**
`Solver::propagate` adds 467,863,212 (+6.1%). llpc's common watch path repeats
`test $1,%r8d` after `cmove`, then executes `sete %r9b` 146,138,200 times
(`3d12..3d24`). Its materialized predicate is used on a path executed only
41,061,480 times. llc `355c..3565` computes the needed sign on that path:

```asm
# llpc common path                  # llc only where needed
 test $1,%r8d                       mov %r13d,%eax
 cmove ...                          and $1,%al
 test $1,%r8d                       neg %al
 sete %r9b                          or  $1,%al
# later movzbl/shl/dec
```

The remaining gap includes repeated end-pointer construction, copies, stack
traffic and padding. Flag reuse/demand placement is a concrete reduction;
it is not an attribution of all extra instructions to `sete`.

**Life — call-survivor residency; allocator work remains paused.**
`living::sums` adds exactly 303,240,000 (+20.6%), or 21 instructions per
14,440,000 calls. This hot region is an unrolled sequence of virtual calls,
not a backedge loop. llpc spills three inputs and repeatedly reloads them;
llc keeps them in three callee-saved registers:

```asm
# llpc around virtual calls         # llc around virtual calls
mov input,slot(%rsp)                push saved
...                                 mov input,saved
mov slot(%rsp),arg                  ... use saved around calls ...
call *...                           call *...
# repeat reloads                    ...
                                    pop saved
```

There are 25 reloads and 3 stores on llpc's path versus 3 pushes, 3 pops and
3 initial moves on llc's, plus 2 llpc frame-adjustment instructions: the net
is exactly 21. This is a reproducible allocator-cost lead (medium/large),
not part of the selector fixes. Ocean's `initCells` gives a smaller related
case: object-pointer spill/reload across `operator new` versus a saved-register
move, one extra instruction per 500,000 iterations, within a +501,496 gap.

**HACC — permitted fast arithmetic and constant pressure; medium/large.**
`GravityForceKernel6` adds 79,519,193 (+19.0%), with kernels 5 and 4 adding
71,231,774 and 54,191,673. Kernel 6's main body executes 8,330,914 times:

```asm
# llpc 1b90..1cb8                   # llc 18f0..19fd
vmulps ...                          vfmadd... # polynomial/dot products
vaddps ...                          vrsqrtps ...
vsqrtps ...                         # reciprocal refinement
vmulps ...                          vfmadd...
vdivps ...
# accumulator stack traffic         # register accumulators
```

The cached `0_GravityForceKernel.ll` explicitly has `fmul fast`, `fadd fast`,
`llvm.sqrt` with `fast`, and `fdiv fast`; the reduction additions carry
`reassoc arcp contract afn`. Thus a guarded contraction/reciprocal-selection
lead is justified by this input. It is not permission to change strict-FP
semantics elsewhere. Constant reloads and accumulator spills are additional
costs; their counts overlap the arithmetic path. Negative-addend intrinsic
selection alone does not implement general fast multiply/add contraction.

**HPCCG — loop setup, not the sparse multiply body; small/medium.**
`HPC_sparsemv` adds 150,000,300 (+5.6%). Both unrolled main loops have 35
instructions per 54,001,200 iterations. At 18,750,000 row entries, llpc's
round-down expression uses `mov; shr $3; and; shl $3`; llc uses `mov; and`.
Duplicate accumulator zeroing, edge copies and pointers spilled before the
tail also differ. The total is eight extra instructions per row plus setup,
but only part is explained by the round-down expression. Reduce that integer
combine separately from allocation and loop-edge placement.

**tramp3d — induction and predicate arithmetic; medium/large.**
`MomentumfluxZ` adds 3,466,324 (+18.5%), with similarly ranked Y/energy
kernels. At llpc `b8af0..b8c22` versus llc `9e82a..9e921`, the 307,200-trip
body maintains eight separate incremented indices and repeatedly sign-extends
addresses; llc advances a shared index. llpc also forms a boolean mask with
`seta; shl $31; sar $31` where llc subtracts a zero/one predicate. Coalesce
compatible recurrences only after preserving wrap/extension semantics.

### Additional local leads, including in programs that win overall

- **Hexxagon `BitBoard64::operator bool`:** +218,153,176 (+100.0%),
  54,538,294 calls. llpc uses two `xor; cmpl $0,mem; setne` sequences plus
  `or; ret`; llc uses `mov 4(%rdi),%eax; or (%rdi),%eax; setne %al; ret`.
  A boolean-or-of-nonzero combine is small/medium, with load ordering checked.
- **Lambda `var_node::reduce_vars`:** +93,382,296 (+66.7%), 46,691,148 calls.
  llpc `push; mov vtable; call *offset; pop; ret` versus llc
  `mov vtable; mov offset; jmp *reg`. An indirect-tail-call lead needs ABI and
  unwind proof (medium); it does not invalidate Lambda's net win.
- **Obsequi `pack_safe`:** +79,164,657 (+11.1%). At llpc `56a3` the
  `mov; neg; and` idiom executes 10,826,555 times; llc `4b7e` uses `blsi`.
  The local two-instruction opportunity is 21,653,110, not the whole gap.
  BMI1 is enabled on both sides; a guarded combine is small.
- **PENNANT `Mesh::calcVols`:** +15,193,920 (+5.6%) in the old snapshot.
  Its main loop has 38 versus 36 instructions, 7,560,000 iterations.
  Negative-addend FMA is now addressed. The separate predicate-accumulation
  idiom is `xor; vucomisd; setae; add` versus `vucomisd; sbb $-1` (medium,
  condition-code/NaN semantics need a reduction).

### Wins and lower-priority coverage

**Hexxagon** wins overall by 1,619,647,402. `getBit` saves 1,141,616,832:
llc materializes the out-of-range default (`mov $-1,%eax`) on all
2,169,921,317 entries; llpc keeps it in the cold return. llpc unnecessarily
subtracts 32 on 1,028,304,485 high-half shifts, giving the exact net difference.
Preserve cold-default placement while considering masked-shift simplification.
`HexxagonMoveList::addMove` also favors llpc's cheap path: 17 versus 29 executed
instructions per 61,260,197 calls. llc's cold allocation path requires a broad
callee-save prologue on every entry; llpc saves only what the taken path needs.

**PAQ8p**, despite losing overall, has a 585,253,784 (-12.0%) win in
`ContextMap::E::get`. llpc keeps frame preservation off early matches and
places match-index constants at selected exits; llc saves two registers on
all 81,094,822 entries and materializes candidate indices before successive
comparisons. llpc also uses `imul $7` where llc uses `lea`/`sub` for the
record stride. The latter saves instructions but has a different latency
tradeoff; this is not a cycle claim or a reason to force every multiply.

**Lambda** wins overall by 1,280,726,121. `reduce_number` saves 612,554,692
(-38.2%): llc saves/restores six preserved registers on all 47,119,670 calls
for a cold path; llpc uses a small frame and local preservation. Executed llc
alignment padding and other copies also contribute, so not all of the saving
is due to callee saves. **Simul** `pop_around::cycle` executes 28 rather than
32 instructions on each of 1,000,000 hot calls: `test; sete` replaces
`mov; neg; setae` predicates and fewer preserved registers are needed.

**ALAC decode** `dyn_decomp` saves 3,872,994 (-10.3%). llc's threshold chain
sets a new candidate constant before each compare; llpc compares first and
materializes only the selected exit constant. Corresponding bit-load/shift
work is unchanged. More taken branches does not imply a cycle improvement.
**ALAC encode** has scalar four-tap predictor bodies on both sides
(338,864 matching body iterations), with different pointer/coefficient spills;
no missing vector instruction is established. `dyn_comp` also exposes
`sete; shl $31; sar $31` predicate arithmetic. Its +10,031,046 program gap
needs a smaller pressure/idiom reduction before a single cause is assigned.

**CLAMR** wins 95,155,068 overall; `calc_finite_difference` saves 84,542,372.
This remains a mixed result in a large function. llpc's FP selections also
move payloads through GPRs (`vmovq; cmovl; vmovq`, repeated hot sites at
`dacb0`, `dacdf`, etc.). Those floating payloads create a remaining
cross-bank-pressure lead despite fewer executed branches/stores
elsewhere. **City** and **hbd** show path-local preservation versus llc's
broad prologues in `vehicle::move` and `Exp::toString`; their small, call-heavy
workloads make them secondary evidence. **Kimwitu++** mixes byte loads/tests
versus folded memory compares and call-heavy printer/switch code; further
reduction is needed. **Employ** has an 800-call earnings method with FP
payload selection through GPRs versus an always-taken-in-this-input llc branch
(+3,200 locally), but only 499,412 llc instructions in the whole workload.
Its percentage is not a high-weight optimization priority. hbd is similarly
small (461,442 llc instructions). **Primes** is effectively equal; no new
optimization lead is claimed: the dominant `filter::out` body is identical
in executed count (694,228,262), with only register/copy-width and padding
encoding differences in the paired listings.

This closes coverage of the 22-program batch, not every instruction of every
function. Open leads and effort estimates are recorded qualitatively in
TODO.md; reductions must rerun on current main before implementation. There
are no allocator edits or speculative fixes in this attribution change.

## 2026-10-23: floating memory broadcasts at the scalar read

The missed-broadcast lead reproduces on main `4b699663`, after signed FMA
selection. The measured implementation is `b66fd3be` plus the width-policy
correction `f6a0b477` on `codex_2_memory_broadcasts`; there are no allocator
changes. Both llpc
configurations use `--check-regalloc`, with llc as the shared-IR comparison.
The LLVM suite, tools, machine and native target match the signed-FMA entry
below. Measurements use DynamoRIO instruction counts only: no wall-time,
cycles or perf events. Heavy work is serial (`-j 1`, `-e ''`, `--core any`).

Compiler content hashes, including generated tables:

- Before (`4b699663`):
  `ac7ee0389b9324b7d9af717ab378690739cfe3d6c4eb22abed5a936fb9d7afa6`.
- After (`f6a0b477`):
  `af7890a67dafd0d66e94652f27965bfb24d8d65d6d0b3364ac7cc1e15a9d3ed1`.

Reports, exact `*.command.json` arguments, reduced inputs and paired
assembly are in `~/llparse_bench_state_codex2_broadcast_20261023/reports`.
The artifact store remains `~/llparse_bench_state_codex2_fp_cpp_20261022`;
its content keys preserve the pinned before/after code. The primary run is
`broadcast_primary/run-sk2g99of`. Counts below cover the benchmark
executable, including PLT and executed padding, excluding shared libraries.
Deltas are after minus before; percentages use before's same-scope total.
They are not cycle estimates.

### Primary workloads

| Workload | Before | After | llc | Delta | Change |
|---|---:|---:|---:|---:|---:|
| matmul_f64_4x4 | 3,100,000,162 | 2,400,000,162 | 2,400,000,173 | -700,000,000 | -22.581% |
| beamformer | 5,053,533,504 | 4,422,286,656 | 4,470,479,518 | -631,246,848 | -12.491% |

All six configurations pass native/reference checks and profiling.
Three functions change, all downward; executed stack accesses and jumps
are unchanged. Static code decreases by 38 instructions across the two
programs. The function changes are:

| Function | Before | After | llc | Delta |
|---|---:|---:|---:|---:|
| `wrap_mul4` | 2,800,000,000 | 2,100,000,000 | 2,100,000,000 | -700,000,000 |
| `begin` | 5,015,205,861 | 4,388,435,941 | 4,436,291,392 | -626,769,920 |
| `begin_StrictFP` | 38,035,987 | 33,559,059 | 33,896,471 | -4,476,928 |

Matmul's `wrap_mul4` changes from 56 instructions to 42, matching llc.
Fourteen scalar loads were selected before their later broadcasts, often
because output stores consumed their state. The old double-only shortcut
loaded with `vmovddup`; the later YMM broadcast remained. Selection now
forms the full broadcast at the original read, so the aliasing order is
preserved and those register broadcasts disappear:

```asm
# before
vmovddup     104(%rsi), %xmm0
vbroadcastsd %xmm0, %ymm0
# after
vbroadcastsd 104(%rsi), %ymm1
```

The three hot complex FIR loops in beamformer's `begin` execute
110,100,480, 55,050,240 and 146,800,640 times. Each saves two instructions:

```asm
# before, first FIR loop
vmovss       0x4(%r8,%r10,4),%xmm10
vpshufb      %xmm0,%xmm10,%xmm10
vpshufb      %xmm3,%xmm9,%xmm11
vmulps       %xmm10,%xmm11,%xmm11
vmovss       (%r8,%r10,4),%xmm10
vpshufb      %xmm0,%xmm10,%xmm10
vfmadd213ps  %xmm11,%xmm10,%xmm9
# after, corresponding calculation
vpshufb      %xmm0,%xmm5,%xmm9
vbroadcastss 0x4(%r8,%r10,4),%xmm10
vmulps       %xmm10,%xmm9,%xmm9
vbroadcastss (%r8,%r10,4),%xmm10
vfmadd213ps  %xmm9,%xmm10,%xmm5
```

These loops remove 623,902,720 load/shuffle instructions. Eliminating the
splat mask's extra loads accounts for the remaining 2,867,200 saved in
`begin`. The strict-FP copy improves through the same load/splat mechanism;
no floating arithmetic is reassociated. The remaining lane-swap byte
shuffle is a separate opportunity.
`intermediate-b66fd3be/primary-dynamic.{txt,json}` and
`intermediate-b66fd3be/primary-static.txt` retain the function and opcode
comparisons;
`primary-policy-identities.json` confirms both final primary images are
identical to those initial images. `begin-*-hot.txt` records the executed
loop rows.

### Neighboring corpus and validation

The initial implementation widened a scalar read for a YMM splat in another
block, even when the executed path used only narrow values. The first full
neighbor run passed correctness but regressed Ooura by 35,100,351 (+0.182%)
and eks by 8,408 (+0.084%). Paired rows identified low-half extracts in
`cftmdl` and `Jacobi`. That version and its reports remain under
`intermediate-b66fd3be/`; they are not the accepted final result.

The correction requires same-block wide demand before selecting YMM at the
read. Successor-only wide splats keep their original register-broadcast path;
XMM broadcasts can still serve successor users. The targeted
`broadcast_guard/run-2rc3hsyz` checks both programs against baseline and llc:
all six results pass, and both corrected llpc totals exactly match baseline.
The primary results above also repeat unchanged with the corrected policy.

The final `broadcast_neighbors/run-46mggt0k` repeats 27 neighboring LLVM
workloads with before/after checked llpc and llc: all 81 results pass native
reference checking and DynamoRIO profiling. Six workload totals decrease,
21 are unchanged, and none increases. Complete selection and per-function
results are in `neighbors.command.json`, `neighbors.json` and
`neighbors-deltas.txt`. Changed totals:

| Workload | Before | After | Delta | Change |
|---|---:|---:|---:|---:|
| linpack-pc | 7,129,108,380 | 7,084,619,034 | -44,489,346 | -0.62405% |
| bullet | 15,675,371,741 | 15,659,392,537 | -15,979,204 | -0.10194% |
| pifft | 331,493,639 | 331,170,035 | -323,604 | -0.09762% |
| Oscar | 3,956,540 | 3,910,040 | -46,500 | -1.17527% |
| consumer-lame | 624,850,338 | 624,833,069 | -17,269 | -0.00276% |
| pairlocalalign | 68,833,789,352 | 68,833,789,351 | -1 | -0.00000% |

This is not a claim that every function decreases: Linpack's `dgefa` adds
1,338 instructions, with changed stack traffic and copies, while its `main`
saves 44,490,684. Ooura, eks, SciMark and PENNANT are unchanged under the
accepted conservative width policy. The remaining coverage includes flops,
HACC, CoMD, miniGMG, FFTs, ray tracers and scalar numeric kernels; no TSVC.
The cross-block widening gate deliberately gives up some initial gains to
avoid imposing wide values on narrow paths.

The external suites use the same pinned store outputs listed in the
signed-FMA entry below. function_bench compiles its 26 units with checking and passes
all 39 workloads in both configurations (78 successful native checks), in
`broadcast_function/run-_vbiss02`. All 39 before/after loadable-image
identities match (`function-identities.json`), so no additional profiles
are needed for those unchanged programs.

zstd compiles all 27 units with checking and passes decompression plus
test/train/ref in both configurations (eight native checks), in
`broadcast_zstd/run-w_j8pd2x`. All four before/after loadable-image
identities match (`zstd-identities.json`); no changed code needs profiling.

SPEC compiles all 295 translation units with `--check-regalloc` (GCC 155,
gobmk 67, hmmer 57, libquantum 16), and all 37 workloads match their
committed references in `broadcast_spec/run-n6vq1z3i`. This includes all
ref inputs. The invocation-local native watchdog is 3600 seconds for the
known long libquantum ref case; the workload and verification are unchanged.

The final image comparison against the checked signed-FMA baseline
(`spec-identities.json`) finds 34 unchanged workload executables: all GCC,
gobmk and libquantum inputs. Only hmmer's shared executable changes across
its three inputs. The cheap `test.bombesin` input is also checked and
profiled with DynamoRIO before/after in `broadcast_spec_profile/run-j_y3_ial`;
its executed-instruction
total is exactly unchanged at 13,813,716,118 (`spec-profile.json`,
`spec-profile-deltas.txt`).
No instruction-count claim is made for hmmer's train/ref inputs from their
native checks alone.

### Final integration checks

After rebasing onto `ce602ef6`, `bash scripts/lint.sh` passes and the full
`LLPARSE_PYTEST_JOBS=1 bash scripts/test.sh` run reports 8,482 passed and
329 skipped, with the required prysk collection guard. Those logs are
`lint-final.log` and `tests-final.log`.

Main then gained the shift-mask/BZHI work. The final rebase onto `75d00328`
produces code commits `91b42e65` and `2109726c`; lint passes again.
The focused integration run covers `test/x86/vector`, shift-mask runtime
and emission fixtures, extending-load emission, and YMM-shuffle unit tests:
142 passed (`tests-rebased-focused.log`). `lint-rebased.log` records the
final lint check. The full-suite result above precedes this last rebase;
the focused run and primary recheck below validate the combined changes.

The new LLVM runtime checker compares scalar/vector lane bits, signed zeros,
NaN payloads, shared readers, aliasing writes and guarded memory widths.
Both tested module and checker compile with `--check-regalloc`. MIR captures
also guard feature fallbacks and conditional wide splats. No allocator
algorithm changes are part of this work.

The primary comparison is repeated against the pinned `75d00328` baseline
in `broadcast_primary_rebased/run-xc436u34`. All six configurations pass
native checks and DynamoRIO profiling, and both primary totals/deltas are
exactly the same as the table above (`primary-rebased.json`,
`primary-rebased-deltas.txt`). Compiler hashes for this final comparison:

- Before (`75d00328`):
  `84d175842f58e69ed77c09f42b729767d2d77a3eb753562da50fd7ecc3402c7e`.
- After (`2109726c`):
  `5b07170115ad2fed4acd21a52821478de13ab81a6f67a104cd5a411a3a8be746`.

The broad corpus measurements above retain their original pre-rebase
identities; the final rebase is covered by lint, focused integration tests
and this primary comparison.

## 2026-10-23: shift-count masks and BZHI extraction

Measured baseline **16b4a69c**, candidate **ef74ed9d** (implementation
`4decb291` plus the shared nested-mask refinement). Both use the default
allocator; no allocator experiments or BLSR/BSR changes are included. The
selector bypasses safe zero extensions and one redundant count AND for
full-width register shifts/BT, and selects single-use `x & ~(-1 << n)`
as BMI2 BZHI for i32/i64. BZHI retains its original index. See
[the selection contract](x86_isel.md) for definedness and sharing limits.

State: `~/llparse_bench_state_codex3_shift_masks`. Source identities and
compiler hashes are in `evidence/snapshots.json`; commands, raw reports,
coverage audits and complete changed-function deltas are under `reports/`.
The selected scope is all four zstd workloads, all 39 function_bench
workloads, four SPEC train inputs, and 33 LLVM integer/decoder workloads.
The exact LLVM selectors are in `evidence/llvm-programs.json`: the original
25 neighbors plus eight candidates found by a textual IR scan. The scan
identifies possible idioms, not proof that selection or execution changes.
This is a targeted follow-up, not a rerun of the full integer corpus.

Commands use `-j1 -e '' --core any --profiler dynamorio --profile-summary
--summary-top 0 -c base=llpc:/home/matze/dev/llparse_codex_3_leads
-c new=llpc:/home/matze/dev/llparse_codex_3_shift_masks`. The external batch
adds `--external-flake zstd=/home/matze/dev/zstd_bench` and
`--external-flake function=/home/matze/dev/function_bench`; SPEC selects
`403.gcc/train.integrate`, `445.gobmk/train.nicklas4`,
`456.hmmer/train.leng100`, and `462.libquantum/train.143_25` from the local
SPEC flake. LLVM adds `--code-size all` with the explicit selector list.
Only one heavy child runs at a time. All numbers below count executed
**main-image instructions**, not whole-process `Ir`; there are no timing,
cycle, or speed claims.

Source revisions are zstd_bench `e71fb9c8`, function_bench `0cdf56fd`,
and llvm-test-suite `4eee8855ad0dcf5683cb11822314401ea7ea1617`. Both compiler
configurations consume the same prepared IR. All 27 zstd IR units are
byte-identical to the preceding lead investigation, checked in
`reports/zstd-prior-ir-comparison.json`. Old profiles were not imported;
within this run, the harness can reuse a profile for a byte-identical
executable with matching input/tool/runtime identity. In particular, the
function_bench assemblies are identical across the two configurations.

### zstd: fewer instructions, with a sequence-loop stack tradeoff

| Workload | Baseline | Candidate | Change |
|---|---:|---:|---:|
| test | 5,949,442,685 | 5,937,251,781 | -0.205% |
| train | 18,161,835,044 | 18,030,557,648 | -0.723% |
| ref | 52,311,658,219 | 51,685,914,342 | -1.196% |
| decompress | 57,067,209,622 | 54,526,794,794 | -4.452% |

All four baseline counts exactly reproduce the prior lead measurement.
No function's executed instruction total increases in these workloads.
The decompression workload includes its compression setup; its total is
not an isolated decoder-call count. The largest reductions are:

| Function in decompress | Baseline | Candidate | Change |
|---|---:|---:|---:|
| ZSTD_decompressSequences | 32,999,070,700 | 31,570,682,610 | -4.329% |
| HUF_decompress4X2_usingDTable_internal | 6,790,520,560 | 6,232,346,440 | -8.220% |
| HUF_decompress4X1_usingDTable_internal | 4,257,582,300 | 3,761,040,540 | -11.663% |
| ZSTD_decompressSequencesSplitLitBuffer | 505,939,600 | 466,205,060 | -7.854% |
| FSE_decompress_wksp_bmi2 | 132,023,940 | 114,663,760 | -13.149% |

The main sequence decoder executes 648,486,180 BZHI instructions in place
of that many SHLX/ANDN pairs and executes 1,033,533,800 fewer ANDs.
However, its RSP loads increase by **218,787,160** and RSP stores by
**218,788,750**; register moves increase by 32,423,690. Inspection of the
paired assembly and instruction rows finds the same hottest loop count
(216,162,060) and matching branch paths. The candidate loop backedge
restores two carried values from stack slots where the baseline restores
one, and the table-field setup saves an additional carried value. Changed
selection/lifetimes affect the unchanged scheduler and allocator's choices.
This accounts for most of the extra traffic and remains an explicit
tradeoff; a lower instruction count does not establish lower cycle cost.

The same decoder adds loads/stores in test, train and ref as well. In ref,
loads rise by 62,819,701 and stores by 62,820,030 while instructions fall
by 416,547,821. SplitLitBuffer adds stores but removes more loads in every
workload; decompress adds 1,390,700 stores and removes 2,891,610 loads.
The tiny Long path adds 110 loads in decompress while removing 2,780
instructions. FSE initialization and HUF4X2 add some register moves but
remove more mask computation. FSE decompression's RBP-load increase is a
data-pointer reassignment, offset by fewer other-address loads, rather than
additional stack traffic. Alignment NOP choices also affect totals, so the
whole net reduction is not attributed solely to the removed idioms.

Static review finds one instruction-count increase:
`ZSTD_RowFindBestMatch_dictMatchState_4_6` grows from 821 to 822, with two
extra register moves and one fewer AND. A rotate expansion still needs the
masked count for another use while SHRX bypasses it; changed allocation
adds a loop-back reconciliation move. This function, its `_5_6`/`_6_6`
neighbors, and both changed long-distance-matching functions are unexecuted
in all four workloads. Their static changes are a coverage limitation,
not evidence of a measured dynamic regression. In `ZSTD_ldm_fillHashTable`,
RSP loads/stores each rise by one while RBP loads/stores each fall by one
and a push/pop pair disappears: the frame addressing changes. In
`ZSTD_ldm_generateSequences`, RBP references replace other-address data
accesses. The complete static ledger is `reports/zstd-initial-static.json`.

### Neighbor results and coverage

The external batch completed all **86 result rows / 43 pairs** with status
OK. The audit found no missing profiles, main-total mismatches or unrecorded
conditional branches. All **39 function_bench pairs have equal counts**,
byte-identical assembly and byte-identical executables. Each candidate
profile reuses its matching baseline artifact; these are not 78 independent
profiling executions. `reports/function-binary-identities.json` records the
byte comparisons, and `reports/external-audit.json` and
`reports/external-dossier.json` retain every changed function and opcode
count, including the adverse categories above.

The SPEC batch has all eight rows OK and no audit coverage issues:

| SPEC train input | Baseline | Candidate | Change |
|---|---:|---:|---:|
| gcc / integrate | 3,009,481,966 | 3,006,810,513 | -0.089% |
| gobmk / nicklas4 | 35,210,214,245 | 35,210,214,245 | equal |
| hmmer / leng100 | 240,239,235,661 | 240,239,235,661 | equal |
| libquantum / 143_25 | 6,122,284,045 | 6,120,755,203 | -0.025% |

Bitmap set/test/clear account for most of GCC's savings. This includes
three local instruction regressions, all inspected:

- `ggc_alloc`: 83,329,940 -> 84,900,101 (+1,570,161; +1.884%). The original
  AND remains needed after the initial BT and now sinks to the free-bit
  path. That path executes 1,017,329 times and gains a jump plus register
  reconciliation. Net changes are +1,017,329 jumps, +668,771 moves,
  -116,186 ANDs and +247 alignment NOPs, with unchanged stack traffic.
  The bit-scanning loop keeps its execution count. This is a real local
  regression that the aggregate result does not erase.
- `simplify_set`: 959,272 -> 959,352 (+80), from +100 register moves and
  -20 loads after changed count lifetimes across calls.
- `synth_mult`: 103,059 -> 103,069 (+10), from +653 address LEAs and -643
  moves. The `shiftadd_cost` address moves from a successful-candidate edge
  to earlier paths after register/placement changes.

`extract_left_shift` adds 12 RSP loads but removes 15 stores and 54
instructions. No other GCC function adds moves or RSP traffic. Static GCC
review covers 106 changed function records; 35 changed functions are not
executed by this input, listed in `reports/spec-coverage-review.json`.
These include the two `hybrid_search_*` functions and
`expr_reaches_here_p_work`, whose extra static loads/stores must not be
presented as executed costs. Two changed local names,
`mark_set_regs` and `reg_becomes_live`, are duplicated across compilation
units: their merged dynamic totals fall, but the named-function report
cannot attribute that execution to an individual static copy.
The other static instruction increases are
`build_binary_op` and `fold`: a shared masked count still feeds comparisons
while the shift uses its raw input, adding copies. Their dynamic totals
are unchanged for this input; the altered paths are unexecuted.
`mark_reg_store` and `reload_as_needed` also move spill operations among
paths without increasing dynamic stack traffic.

All gobmk and hmmer assemblies are byte-identical. Libquantum has no
function-level instruction increase. `quantum_cnot` adds 5,296 loads and
removes 5,296 stores, with 15,888 fewer instructions; the extra loads are
on shorter-loop setup paths. `quantum_bmeasure` adds 26 stores and removes
26 instructions. `quantum_state_collapse` falls from 127,984,613 to
126,690,473 instructions, but adds 632,441 stores and 632,415 jumps while
removing 1,294,426 loads. Its hot reduction transition executes 632,415
times: it saves a partial index in a stack slot and jumps to the next
reduction block, while other bounds remain in registers. Static code grows
590 -> 609 instructions, illustrating why static and executed costs need
separate review. `quantum_bmeasure_bitpreserve` grows 266 -> 279 but is
unexecuted, along with eight other changed libquantum functions listed in
`evidence/review-notes.md`. No allocator changes were made to tune these
cases. The valid run is `spec/run-2by_zhdv`; `reports/spec-audit.json` and
`reports/spec-dossier.json` retain the complete category/opcode deltas.

### LLVM subset

All **66 rows / 33 pairs** are OK in `llvm/run-9d49r56p`; the audit has no
coverage issues. Five workload totals decrease and 28 are equal. No
function's executed instruction total increases. The changing totals are:

| Workload | Baseline | Candidate | Change |
|---|---:|---:|---:|
| Lua | 97,861,704,449 | 97,748,384,608 | -0.116% |
| ClamAV | 301,878,813 | 301,387,020 | -0.163% |
| SPASS | 13,767,467,891 | 13,767,467,084 | -807 instructions |
| five11 | 1,980,930,138 | 1,970,260,138 | -0.539% |
| Ghostscript | 141,311,927 | 141,305,243 | -0.00473% |

Lua's five changed functions have exactly the expected BZHI-for-SHLX/ANDN
substitutions, plus dead constant removal in `luaH_getstr` and
`luaH_setstr`, without other dynamic path or stack changes. `luaH_get`
accounts for 93,780,444 of the removed instructions. Ghostscript's
`image_init` removes 6,684 count-extension moves.

The paired static review covers 340 assembly units and 33 changed function
records. ClamAV `inflate` grows 2945 -> 2957 instructions: two masks become
BZHI, but a jump-table address LEA moves from the common dispatcher to 23
predecessors, adding 22 static LEAs. On this input those LEAs execute
**5,305 fewer** times, and total instructions fall 2,076,422 -> 2,055,473.
`inflate_fast` falls 40,000,090 -> 39,529,246, with fewer moves and forwarding
jumps. Its RBP loads/stores rise by 1,027,318/243 and other-address
loads/stores fall by exactly those amounts: data pointers move to RBP,
not additional stack accesses. Neither function adds RSP traffic.

Other ClamAV static increases are `lzmaDecode` (+3), `huft_build` (+1),
`decode_f` (+1), `getbits` (+4), `wwunpack` (+1), and `very_real_unpack`
(+5). The first three add spills/reloads after changed count lifetimes;
`decode_f` grows its frame by 16 bytes to preserve a count across `fill_buf`.
`getbits` duplicates error-result constants after register reassignment;
`wwunpack` gains an edge copy. `very_real_unpack` keeps original narrow
indices for BZHI, adds moves and two net RSP loads, and spills an output
bound previously held in a register. `inflateBack` removes 23 static
instructions while redistributing stores/loads across decoding paths.
These functions are all unexecuted: 15 of ClamAV's changed functions are
unexecuted, and `ole2_get_next_block_number` executes only unchanged paths
(72,000 instructions each). Its changed SHLX sites have zero execution
counts. The audit therefore records two changed dynamic functions, one
with equal dynamic counts, and 15 unexecuted functions, not blanket decoder
coverage.

SPASS `tab_SetSplitLevelsRec` grows 275 -> 277: removing one count AND
adds three copies to reconcile the recursive level and bitset index. It
and `clause_IsUnorderedClause` are unexecuted. Three other changed functions
execute fewer instructions; `split_Backtrack` removes 573 instructions,
33 RSP loads and 28 stores. Its increased RBP accesses are list-node
pointer reassignment. Five11's inlined `main` removes 10,670,000 instructions
but adds **one** final RSP load restoring RBP before the closing calls;
its changed `five11` and `read_x_bits` helpers are unexecuted. The changed
`bfread` helper in automotive-bitcount is also unexecuted, so that workload
has equal counts. All adverse static and dynamic categories were reviewed;
`reports/llvm-dossier.json`, `reports/llvm-coverage-review.json`, and
`evidence/review-notes.md` retain the full accounting and assembly evidence.

### Validation and excluded attempts

The first implementation recursively removed nested count masks. Its full
suite had two assembly expectation failures, `odd_wide_asm.mi` and
`wide_integers_asm.mi`: a shared mask feeding a range test kept the masked
value live while bypassing both masks extended the raw count's lifetime and
added copies. The refinement keeps the existing one-AND boundary and both
original expectations pass unchanged. Final-code lint passes; the full
suite reports **8462 passed, 327 skipped**. New assembly captures and a
separately compiled LLVM IR checker cover masked wrapping/negative counts,
zero and width boundaries, sharing, narrower widths, and no-BMI2 selection.
The oracle uses committed mask data, not the tested mask-building expression.

An initial helper named `queue.py` shadowed Python's standard library module
and recursively launched helpers before any valid profile was produced.
Those attempts and their false completion notices are excluded. Recovery
stopped the task's recursive processes, removed only empty/runtime-copy
attempts, and retained diagnostics in `reports/recursive-helper-failure/`.
The replacement helper has a distinct name, a main guard, an exclusive
lock and no automatic prompts; its import path excludes the evidence
folder. The valid external run is `external/run-nlwtwy0b`.

The measurements above precede integration with newer main changes and
must not be attributed to the combined, unmeasured compiler. The final
branch was rebased onto **ce602ef6**, including main's signed-FMA, vector,
strength-reduction, extension-folding and CSE changes. Implementation
commits `df83e6f5` and `e876e11f` match the measured patches under
`git range-diff`. Generated tables and lint pass; the full rebased suite
reports **8481 passed, 329 skipped**. The final logs are
`reports/generated-rebase.log`, `reports/lint-rebase.log`, and
`reports/tests-rebase.log` in the state directory above.

## 2026-10-23: extensions read their loads from memory, one for all

Branch `claude_2_sext_load` on 16b4a69c, TODO.md "Leads 2026-10-22 SPEC
(claude_2)" lead 4 and the NPB `rank` lead. Three checkouts:
**base** 16b4a69c; **ext** c98fc485, the x86 fold past a following store
(f70d5437) and the generic rewrite that moves an extension from another
block to its load, merges the extensions of one load and turns `ashr (shl
x, c), c` into `sext (trunc x)`; **new** 15f5cd5f, with placement's CSE
offering a merged sign extension again to the copies it declined. Counts
only: DynamoRIO main-image instructions, `-j 8 -e '' --profile-summary`,
state `~/llparse_bench_state_claude2`, runs `sy_ext/run-2goa9x5e`,
`sy_func/run-41k8l7ei`, `sy_llvm/run-jf187w52`.

| Workload | base | ext | new |
|---|---:|---:|---:|
| gcc train.integrate | 3,009,481,966 | -0.04% | -0.04% |
| gcc ref.166 | 59,732,276,605 | -0.03% | -0.03% |
| gcc ref.scilab | 52,650,151,723 | -0.06% | -0.06% |
| gcc ref.c-typeck | 83,385,074,045 | -0.02% | -0.02% |
| gobmk train.arb | 17,514,270,462 | -0.75% | -1.95% |
| gobmk train.arend | 174,436,989,522 | -0.83% | -2.09% |
| gobmk train.arion | 25,620,922,067 | -0.82% | -2.01% |
| gobmk train.atari_atari | 4,725,418,654 | -0.74% | -1.85% |
| gobmk train.blunder | 3,213,054,464 | -0.62% | -1.56% |
| gobmk train.buzco | 39,099,406,027 | -0.88% | -2.12% |
| gobmk train.nicklas2 | 12,866,158,090 | -0.78% | -2.07% |
| gobmk train.nicklas4 | 35,210,214,245 | -0.82% | -1.90% |
| hmmer train.leng100 | 240,239,235,661 | -0.03% | -0.03% |
| libquantum train.143_25 | 6,122,284,045 | -0.00% | -0.00% |
| zstd test | 5,949,442,685 | -0.04% | -0.04% |
| zstd train | 18,161,835,044 | -0.15% | -0.15% |
| zstd ref | 52,311,658,219 | -0.24% | -0.24% |
| zstd decompress | 57,067,209,622 | -0.08% | -0.08% |

gobmk over its eight inputs: -2.58G (-0.82%) with ext, -6.41G (-2.05%)
with new; executed extensions 13.30G at base, 10.82G with ext, 8.64G with
new. `do_play_move` -1.20G (extensions 1.26G to 0.30G; static register
`movslq` 86 to 8), `fastlib` -1.00G (static `movslq` 31 to 3),
`is_self_atari` -522M, `compute_primary_domains` -382M, `findlib` -152M.
`accumulate_influence` is unchanged: its extensions are of sums of two
registers (TODO.md lead 4). All 18 SPEC and zstd workloads improve.

function_bench: no change in any of 39 workloads. LLVM test suite (290
workloads, `--code-size all`): -3.27G (-0.140%), 75 better, 9 worse. NPB
`is` -4.33% (`movslq (%rcx,%r9,4),%r10` in `rank`), perlin -2.65%, gsm
-3.14%, AMGmk -0.62% (`hypre_CSRMatrixMatvec` reads both row bounds with
`movslq` and compares the low halves, TODO.md L9(a)), scimark2 -0.57%,
paq8p -0.64%, aha -1.44%. The only worsening above 0.02%: smg2000
+13.9M (+0.28%), from ext: `hypre_CyclicReduction` and `hypre_SMGResidual`
execute fewer extensions but more moves and stack loads, the wide values
living from their loads on.

A first version of the CSE retry offered every merged operation again.
On top of ext it gave gobmk -6.54G, but cost fannkuch +0.76% (its
argument's zero extension, merged into the entry, lived across the vector
loops), bc +1.03% (constants, GOT loads and multiplications of many
switch cases in `execute`), miniAMR +0.83% (`stencil_calc`'s `lea`),
CrystalMk +0.20% and zstd ref +0.06 points. Limiting it to sign
extensions removes all of these and keeps all but 0.14G of gobmk's gain.

## 2026-10-23: s332: one YMM compare and a post-increment exit

Branch `claude_3_s332` on main `16b4a69c`: `9bd76586` (first-match search
loops keep one YMM compare, `cttz.elts` of the mask bits, `movmsk`/shift
extension facts, post-increment joined exit tests) and `1ebd69ff` (joined
exit tests only of the incremented counter). The lead was TODO item 14 and
the largest gap of the vector round: TSVC `s332` executed +5.12G dbl and
+2.24G flt over llc. On main its inner loop was 17 instructions to llc's 9:
two XMM `vcmpltpd`/`vmovmskpd` halves joined by `shl`/`or`, an `and $15`,
and an unrotated loop that kept the old and the incremented counter live,
which cost a `mov` and a `jmp`. Now it is llc's 9 instructions, one
`vcmpltpd` on YMM and `tzcnt` of its `vmovmskpd` in the exit block.

DynamoRIO counts of the benchmark executable (`-e ''`, `bench_diff.py
dynamic`), `-march=native` (i5-1340P), base = main `16b4a69c`, new = the
branch, llc 21.1.8 `-O2`, each from its own worktree. No cycles were
measured. A scan of 2432 cached IR modules of the agents' bench states
(LLVM programs, SPEC, zstd, function_bench) for the shapes the change
touches picked the programs: the 36 TSVC, the 19 media/proxy programs of
the vector round, and 19 more LLVM programs with joined exits, joined
`movmsk` pairs or `cttz.elts` (agrep, SPASS, Bullet, ClamAV, sqlite3,
gnugo, cfrac, ReedSolomon, lua, pifft, gs, PAQ8p, Puzzle, Queens,
kimwitu++, nbench, CLAMR, Olden bh, FreeBench neural). Every program
built, passed its check and has a profile in all three configurations.

The 74 programs with `9bd76586` executed 7,386,099,964 fewer instructions
(−1.1% of 682.9G) in 28 changed functions, but SPASS `subs_PartnerTest`
ran +6,819,525 (+2.2%) and cfrac `pcmp` +183,150 longer. Both are short
searches, `while (i < n && a[i] == x) i++`, whose joined compare reads the
counter before its increment; as post-increment uses their counter started
a step early, one instruction before the loop and an increment ahead of
the first test, against one jump saved per iteration, and they mostly
leave on the first test. llc keeps those compares before the increment,
and `1ebd69ff` does too. The 18 programs with changed functions, rerun
with it:

| Program | base | new | llc |
|---|---:|---:|---:|
| TSVC Searching-dbl | 15,607,485,906 | 10,486,445,906 | 9,848,110,325 |
| TSVC Searching-flt | 6,529,026,597 | 4,286,546,597 | 4,289,095,013 |
| 18 programs | 213,618,198,531 | 206,225,672,872 | 204,614,737,599 |

That is −7,392,525,659 (−3.5%) in 19 changed functions, 17 shorter:

| Function | base | new | llc |
|---|---:|---:|---:|
| Searching-dbl `s332` | 10,883,120,030 | 5,762,080,030 | 5,763,840,042 |
| Searching-flt `s332` | 5,124,560,031 | 2,882,080,031 | 2,884,720,043 |
| PAQ8p `dmcModel` | 664,205,298 | 645,304,728 | 596,946,510 |
| Queens `Try` | 86,450,000 | 82,025,000 | 73,930,000 |
| nbench `DoAssignIteration` | 528,716,772 | 525,805,722 | 520,693,281 |
| sqlite3 `sqlite3BtreeInitPage` | 236,608,665 | 234,672,916 | 208,705,422 |
| SPASS `clause_SetMaxLitFlags` | 11,071,152 | 11,096,438 | 10,083,059 |

The other 56 programs executed the same counts with `9bd76586` as with base,
and `1ebd69ff` only narrows it. Outside `s332` the gains are mostly the
`movmsk` and shift facts dropping masks: PAQ8p's `dmcModel` drops `and
$16777215` masks after `shl` of zero-extended bytes, nbench, sqlite3, cjpeg
and lencod `movzx`/`and`. Queens's `Try` gets the joined exit test: its
counter's new start frees a register and saves spill moves.
`clause_SetMaxLitFlags` (+25,286, +0.2%) is the one longer function: its
outer loop's `and` exit now increments next to the compare, and the
allocator assigns the loop's registers differently, with a few more spills
on the outer path.

zstd (zstd_bench `e71fb9c`) and SPEC 2006 redist, all 25 workloads,
`--core any`:

| Suite | base | new | llc |
|---|---:|---:|---:|
| zstd (4) | 133,490,145,570 | 133,490,760,449 | 128,964,977,234 |
| 403.gcc (2) | 7,089,028,232 | 7,088,915,035 | 7,052,712,250 |
| 445.gobmk (15) | 367,080,597,424 | 367,008,713,853 | 359,549,138,811 |
| 456.hmmer (2) | 254,052,951,782 | 254,052,951,782 | 255,828,346,622 |
| 462.libquantum (2) | 6,281,710,175 | 6,281,710,175 | 6,938,417,789 |

105 functions changed, 102 shorter. gobmk's `matchpat_loop`, `attack2`,
`do_find_break_chain2_efficient_moves` and `find_cap2` (−3.6%) lose the
`and $15` after `movmskps`. The one longer function is zstd's
`ZSTD_RowFindBestMatch_noDict_4_5`, +614,879 (+0.2%) in `zstd/test` only:
its two 16-lane compare masks are now joined by `vinserti128` and one YMM
`vpmovmskb` instead of two `vpmovmskb` and `shl`/`or`, two instructions
fewer, but the allocator then spills two more values around it
(+364,438 stack accesses) and zeroes `ecx` for the rotate count. Static
size: zstd 172,446 → 172,362 instructions, gcc 766,993 → 766,562, gobmk
204,864 → 204,853, hmmer 77,831 → 77,825.

function_bench (`0cdf56f`), all 39 workloads: no function changed,
1,159,522,213,413 instructions in base and new (llc 1,323,046,457,535).

What remains of the Searching gap to llc is `s331` (+640M dbl, TODO.md
"Leads 2026-10-22 vector and media programs"), not `s332`, which now
executes slightly fewer instructions than llc's in both precisions. The
branch was rebased onto main `4b699663` (signed FMA addends) after these
measurements.

## 2026-10-23: signed FMA addends

Negative FMA addends now select FMSUB/FNMSUB alongside FMADD/FNMADD.
The compiler change is `c3de2467`, based on `16b4a69c` and rebased onto
`9e1dfb9a` (documentation only). There are no allocator changes or
experimental options. The comparison uses the same optimized IR for
`before=llpc` at `16b4a69c`, `after=llpc@--check-regalloc`, and llc.

The lead reproduces on the baseline with a reduced `fneg`/`fmul`/
`llvm.fmuladd` chain (`reports/repro.ll`): llpc materializes a sign mask,
XORs the addend factor and emits `vfmadd213sd`; llc emits a multiply and
`vfmsub213sd`. The committed `fma_addends_asm.mi` captures the corrected
sequence, with the broader scalar/vector cases in `fma_addends.mi`.

The LLVM suite, frontend/backend versions, target CPU and machine are
unchanged from the FP/C++ lead round below: llvm-test-suite
`4eee8855ad0dcf5683cb11822314401ea7ea1617`, clang/llc 21.1.8,
DynamoRIO 11.3.0, native Raptor Lake AVX2/FMA on the i5-1340P. Only
DynamoRIO instruction counts were measured; no wall-time, cycle or perf
comparisons. Builds and profiles were serial (`-j 1`, `-e ''`, `--core any`).
Native/reference verification gates each profile. TSVC remains excluded.

Compiler content hashes, including generated instruction tables:

- Before: `0d3f28aa70644aa9c1e6196e18e7583b7fdbc1109a7acc4dc34e3485af2691bf`.
- After: `ac7ee0389b9324b7d9af717ab378690739cfe3d6c4eb22abed5a936fb9d7afa6`.

Artifacts reuse `~/llparse_bench_state_codex2_fp_cpp_20261022`; the baseline
compiler content matches that earlier measurement exactly. New commands,
selections, JSON reports, dynamic/static comparisons and paired assembly
are in `~/llparse_bench_state_codex2_fma_20261023/reports`. The
`intermediate-45bfc156/` directory contains superseded exploratory results
from an overly conservative load-fold guard; they are not the results below.
The final primary run is `fma_primary/run-id_w3p4y` in the artifact state.
The `*.command.json` files retain exact argument arrays. The central flags
are:

```sh
-c before=llpc:$HOME/dev/llparse_codex_2_fma_base \
-c after=llpc@--check-regalloc -c llc -j 1 -e '' --core any \
--profile-summary --summary-top 0
```

Counts below are instructions executed in the benchmark executable,
including PLT and executed alignment padding, excluding shared libraries.
Delta means after minus before; percentages use before's instructions in
the same scope. Whole-process deltas additionally include libraries and
are retained in the report JSON. Counts are not cycle estimates.

### Primary workloads

| Workload | Before main | After main | Delta | Change | Whole-process delta | Status |
|---|---:|---:|---:|---:|---:|---|
| Misc/ffbench | 1,522,254,191 | 1,456,187,855 | -66,066,336 | -4.340% | -66,066,331 | before: ok, after: ok, llc: ok |
| Misc/oourafft | 19,634,405,498 | 19,306,502,603 | -327,902,895 | -1.670% | -327,902,919 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/DOE-ProxyApps-C/miniGMG | 1,653,999,123 | 1,616,487,531 | -37,511,592 | -2.268% | -37,511,581 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/SciMark2-C/scimark2 | 185,777,157,009 | 184,698,762,417 | -1,078,394,592 | -0.580% | -1,078,394,587 | before: ok, after: ok, llc: ok |

All primary configurations pass their output checks. Nine functions change,
all with fewer executed instructions; no primary function increases.
The principal function changes are:

| Function | Before | After | Delta | Change |
|---|---:|---:|---:|---:|
| SciMark `FFT_transform_internal` | 36,885,865,776 | 35,807,471,184 | -1,078,394,592 | -2.924% |
| ffbench `fourn` | 1,520,863,092 | 1,454,796,756 | -66,066,336 | -4.344% |
| Ooura `cftmdl` | 11,503,315,032 | 11,341,313,412 | -162,001,620 | -1.408% |
| Ooura `cft1st` | 2,646,626,466 | 2,519,125,191 | -127,501,275 | -4.818% |
| miniGMG `smooth` | 1,003,017,760 | 972,075,040 | -30,942,720 | -3.085% |
| miniGMG `residual` | 212,085,660 | 206,340,660 | -5,745,000 | -2.709% |

The inspected butterflies now multiply the unnegated addend term and use
`vfmsub` where the old sequence negated it with a sign-mask XOR, multiplied
and used `vfmadd`. Scalar and packed memory operands remain foldable;
the dependency proof checks the selected FMA inputs after sign absorption.
An aliasing store followed by a factor load still prevents a cyclic fold.
The paired `fourn-*.s`, `FFT_transform_internal-*.s`, `cftmdl-*.s`,
`smooth-*.s` and `residual-*.s` excerpts retain the actual loops.

The final ffbench butterfly includes:

```asm
# before: sign-mask XOR, multiply, add to the other product
vxorps       %xmm5, %xmm8, %xmm9
vmulsd       %xmm9, %xmm6, %xmm9
vmovsd       -8(%rcx,%rsi,8), %xmm10
vfmadd231sd  %xmm7, %xmm10, %xmm9
# after: multiply, then subtract that product (register allocation differs)
vmulsd       %xmm6, %xmm3, %xmm6
vfmsub213sd  %xmm6, %xmm4, %xmm5
```

SciMark's FFT now executes 133,161,024 fewer instructions than llc in that
function; ffbench `fourn` is 8,274,798 below llc. Ooura's `cftmdl` still
exceeds llc by 269,102,691 instructions, with lane construction and stack
traffic left to investigate. Its `cft1st` remains ahead of llc. miniGMG's
address-pressure and short-row gaps are separate from signed FMA selection.

### Neighboring corpus

The LLVM neighbor selection covers 25 additional FP/C++ workloads, chosen
from the lead corpus for negations reaching FMA addends plus adjacent
controls. With the primary batch this is 29 LLVM workloads and 87 checked
configurations. All compile and match their references; every after unit
uses `--check-regalloc`. Fourteen neighbor workloads decrease and eleven are
unchanged in executable instructions. No matched function increases.
Static neighbor code decreases by 2,000 instructions across 3,223 functions;
dynamic totals include additional PLT/runtime symbols. The remaining
mafft, Linpack, HACCKernels and basicmath gaps are unaffected by this change.

| Workload | Before main | After main | Delta | Change | Whole-process delta | Status |
|---|---:|---:|---:|---:|---:|---|
| CoyoteBench/almabench | 4,949,468,825 | 4,926,092,825 | -23,376,000 | -0.472% | -23,376,000 | before: ok, after: ok, llc: ok |
| Linpack/linpack-pc | 7,129,108,380 | 7,129,108,380 | +0 | +0.000% | +0 | before: ok, after: ok, llc: ok |
| Misc-C++/Large/ray | 9,070,074,514 | 9,070,074,514 | +0 | +0.000% | +0 | before: ok, after: ok, llc: ok |
| Misc/flops-3 | 3,671,875,127 | 3,671,875,124 | -3 | -<0.001% | -23 | before: ok, after: ok, llc: ok |
| Misc/flops-4 | 1,979,166,802 | 1,979,166,802 | +0 | +0.000% | -14 | before: ok, after: ok, llc: ok |
| Misc/flops-5 | 3,802,083,461 | 3,802,083,461 | +0 | +0.000% | +0 | before: ok, after: ok, llc: ok |
| Misc/flops-6 | 3,645,833,462 | 3,645,833,462 | +0 | +0.000% | +0 | before: ok, after: ok, llc: ok |
| Misc/flops-8 | 3,802,083,462 | 3,802,083,462 | +0 | +0.000% | +0 | before: ok, after: ok, llc: ok |
| Misc/himenobmtxpa | 1,526,662,713 | 1,496,152,760 | -30,509,953 | -1.998% | -30,509,958 | before: ok, after: ok, llc: ok |
| Misc/matmul_f64_4x4 | 3,100,000,162 | 3,100,000,162 | +0 | +0.000% | +0 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/Bullet/bullet | 15,780,609,410 | 15,675,371,741 | -105,237,669 | -0.667% | -105,237,734 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/DOE-ProxyApps-C++/HACCKernels | 1,535,714,536 | 1,535,714,536 | +0 | +0.000% | +0 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/DOE-ProxyApps-C++/PENNANT | 2,175,102,936 | 2,149,324,262 | -25,778,674 | -1.185% | -25,778,824 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/DOE-ProxyApps-C/CoMD | 6,610,796,716 | 6,610,796,716 | +0 | +0.000% | +60 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/FreeBench/distray | 260,826,653 | 256,860,061 | -3,966,592 | -1.521% | -3,966,597 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/FreeBench/pifft | 338,011,251 | 331,493,639 | -6,517,612 | -1.928% | -6,517,604 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/McCat/05-eks/eks | 10,432,573 | 10,046,978 | -385,595 | -3.696% | -385,590 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/MiBench/automotive-basicmath | 47,125,743 | 47,125,743 | +0 | +0.000% | +0 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/MiBench/consumer-lame | 628,356,717 | 624,850,338 | -3,506,379 | -0.558% | -3,506,377 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/MiBench/telecomm-FFT/telecomm-fft | 37,693,887 | 36,956,592 | -737,295 | -1.956% | -737,281 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/Olden/power | 1,289,988,088 | 1,289,797,282 | -190,806 | -0.015% | -190,806 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/VersaBench/beamformer | 5,054,286,144 | 5,053,533,504 | -752,640 | -0.015% | -752,658 | before: ok, after: ok, llc: ok |
| MultiSource/Benchmarks/mafft/pairlocalalign | 68,833,789,352 | 68,833,789,352 | +0 | +0.000% | +0 | before: ok, after: ok, llc: ok |
| SmallPT/smallpt | 13,907,668,240 | 13,493,360,567 | -414,307,673 | -2.979% | -414,307,692 | before: ok, after: ok, llc: ok |
| Stanford/Oscar | 3,980,310 | 3,956,540 | -23,770 | -0.597% | -23,794 | before: ok, after: ok, llc: ok |

The full LLVM-neighbor run is `fma_neighbors/run-km3oj5no` in the artifact
state. `neighbors-{dynamic,static}.{txt,json}` retains function and opcode
comparisons; `neighbor-function-increases.json` is empty. The matmul and
beamformer memory-broadcast lead has not been implemented.

The external suites use these already-built, pinned flake outputs:

- function_bench: `/nix/store/5722rl5z4wklq2czqsfbazy1415jjf3n-function-bench`.
- zstd: `/nix/store/whq6fxz0a628vf501r336kcxqgrkppry-zstd-bench-1.5.7`.
- SPEC redist:
  `/nix/store/5yyxn6gv1dwig08h7q65kllpd3r43zis-spec2006redist-benchmark-0-unstable-2015-06-21`.

function_bench compiles all 26 units with checking and passes all 39 native
workloads (`function.json`). The 39 before/after workload executables have
identical loadable-image identities (`function-identities.json`), so there
is no changed code to profile. The final checked run is
`fma_function/run-_9pwen5i`; the paired identities come from
`fma_function/run-8r3o9ji5`. An initial profiling attempt was stopped after
establishing those identities; it contributes no performance claim here.

zstd compiles all 27 units and passes decompression plus test/train/ref in
both configurations (`zstd.json`, eight checks). All four workload
executables likewise have identical before/after identities
(`zstd-identities.json`); no additional count comparison is needed.
Its run is `fma_zstd/run-0m_ua22_`.

SPEC compiles all 295 translation units with `--check-regalloc`: GCC 155,
gobmk 67, hmmer 57 and libquantum 16. In `fma_spec/run-qjc8rrg2`, 36 of
the 37 workloads exit zero and match their committed references, including
all GCC/gobmk inputs and hmmer's full ref input. Only libquantum's
`ref.1397_8` reaches the normal 120-second watchdog (`spec.json`).

The same libquantum executable passes its committed reference on retry
with the documented invocation-local `bench.RUN_TIMEOUT = 3600`; no input,
compiler or verification policy changes. `spec-retry.json` records the
successful `fma_spec_retry/run-f4q596lx` run, and
`spec-retry-identity.json` confirms the executable identities match. Thus
all 37 SPEC workloads pass, including ref inputs; none has a compiler,
allocator-checker or output-correctness failure. Exact retry arguments are
in `spec-retry.command.json`.

The first SPEC setup attempt encountered a transient ENOSPC error before
producing a compiler result. The successful build used the same pinned
inputs after removing only regenerable private runtime copies from this
agent's completed FMA runs; `removed-runtime-copies.json` records those
paths. Executables, IR, profiles and reports were retained. No external
suite instruction-count claim is made from these native checks.

### Validation

`bash scripts/lint.sh` passes. The full `LLPARSE_PYTEST_JOBS=1 bash
scripts/test.sh` run passes with 8,464 passed and 327 skipped; the required
prysk collection guard is enabled. The new IR runtime checker is compiled
with `--check-regalloc` and covers scalar/packed signs, fused rounding,
signed zero, NaN classification, shared signs and aliasing stores. MIR
captures cover sign propagation, selected register/memory forms, the
non-FMA fallback and emitted butterfly code. No allocator algorithm was
changed. `lint-final.log` and `tests-final.log` retain the complete checks.

## 2026-10-22: floating-point and C++ instruction-count leads

Measurement and lead generation only, on main `16709397`; no backend
changes or performance toggles. LLVM test-suite was
`4eee8855ad0dcf5683cb11822314401ea7ea1617`, clang/llc 21.1.8, DynamoRIO
11.3.0. Native IR targets Raptor Lake on the i5-1340P, including AVX2/FMA
and excluding AVX-512. Suite sources become IR with `clang -O3`, the
suite-specific flags and the harness hardening exclusions. Each workload
shares that IR across llpc, `llc -O2 -relocation-model=pic` and `clang -O3`. The clang configuration optimizes that IR again, so llc is the
primary backend comparison and clang is an additional check, not an
identical middle-end pipeline.

Compiler source snapshot (including generated tables):
`c7f2945b200e34352fdbcf9c113037c31c23f55a8ee225711d0a03a0b8715784`.
Fresh state: `~/llparse_bench_state_codex2_fp_cpp_20261022`. The `reports/`
subdirectory retains the exact TOML selections, commands, result JSONs,
IR hashes, dynamic/static comparisons, instruction CSV references and
paired hot-loop excerpts. Batches use the following command, changing
`GROUP` between `fp_small`, `cpp_small`, `fp_apps` and `cpp_apps`:

```sh
STATE=$HOME/llparse_bench_state_codex2_fp_cpp_20261022
.venv/bin/python scripts/bench.py --state "$STATE" \
  --set "$STATE/reports/GROUP.toml" --code-size all \
  -c llpc -c llc -c clang -j 1 --core any -e '' \
  --profile-summary --summary-top 12 --json "$STATE/reports/GROUP.json"
.venv/bin/python scripts/bench_diff.py dynamic "$STATE/work/RUN" \
  --a llc --b llpc --llc llc --top 35 --exact --json dynamic.json
.venv/bin/python scripts/bench_diff.py run "$STATE/work/RUN" \
  --a llc --b llpc --llc llc --top 35 --exact --json static.json
```

Only instruction counts were collected: no perf counters, wall-time or
cycle comparisons. Builds/profiles were serial, and paused during the
coordinated timing window. Native/reference checks gate the counted runs.
TSVC was excluded for the separate vector-area review. Selection retains
main's upstream `TEST_SUITE_BENCHMARKING_ONLY` and suitability filters;
there is no `--include-unsuitable` override. The FP selection also includes
the integer Polybench workloads, labelled separately below. An overly
broad substring included CoyoteBench huffbench incidentally; its successful
profiles remain in `fp_small.json`, but it is excluded from these area
rankings.

The tables rank **instructions executed in the benchmark executable**,
including its PLT and executed alignment padding, excluding shared
libraries. Deltas are llpc minus llc; percentages use llc's corresponding
scope as denominator. Whole-process change comes from the profiler's Ir
counter. These counts guide investigation and do not predict cycles.
Library-heavy workloads need both scopes: almabench's executable gap is
+14.6% but its whole-process gap is about +1.8%; fbench is +10.6% versus
about +2.3%. Calls into libm agree in the inspected routines. Category
counts overlap and classify address bases, not proven spills.


### Coverage and report interpretation

| Batch | Workloads | Successful configurations | Run directory |
|---|---:|---:|---|
| `fp_small` | 56 | 168 / 168 | `run-kxk74jve` |
| `cpp_small` | 35 | 105 / 105 | `run-pwevpti6` |
| `fp_apps` | 29 | 87 / 87 | `run-k5mb0bpg` |
| `cpp_apps` | 22 | 66 / 66 | `run-fzxhipa3` |

All counts use the shared-IR configuration described above. The exact
per-workload IR SHA-256 values are in each result JSON. The incidental
huffbench result is retained in its batch but excluded from area rankings.
The C++ application selection retains the upstream suitability filter:
the excluded Prolangs-C++ entries are NP, deriv1, deriv2, family, fsm,
garage, objects, office, trees, vcirc and shapes. TSVC was never selected.

Every selected configuration passed the harness native/reference check
and profiling. Verification uses each suite test's declared policy,
including floating-point tolerances where supplied; this does not assert
byte-identical floating-point output.

Successful profile backends: {'dynamorio': 426}.

The small C++ dynamic comparison totals 188,410,158,369 instructions for
llc and 179,094,350,311 for llpc (-9,315,808,058, -4.9%). Its static
comparison has 242,562 versus 265,478 (+22,916, +9.4%). These are different
views, not interchangeable scores: the static mode reads emitted assembly,
while dynamic mode reads the executed linked image, including PLT/runtime
stubs and executed padding. Static and dynamic also weight paths differently.
A static-size increase does not contradict savings on the actual hot paths.

Named C++ cases: Spirit is -339,174,117 (-2.4%) overall despite the local
losses below; Stepanov abstraction is -453,558,252 (-2.8%), Stepanov vector
-333,055,999 (-4.2%), and the older Stepanov v1p2 is +13,250,149 (+0.1%).
The saved reports retain all function/opcode differences. Wins without a
paired-loop diagnosis are observations, not optimization recommendations.

### Largest absolute executable gaps

| Workload | llc | llpc | clang | llpc - llc | Image change | Whole-process change |
|---|---:|---:|---:|---:|---:|---:|
| Polybench/medley/nussinov/nussinov | 31,738,004,781 | 34,359,385,612 | 31,737,183,584 | +2,621,380,831 | +8.3% | +8.3% |
| MultiSource/Benchmarks/SciMark2-C/scimark2 | 183,306,665,159 | 185,777,157,009 | 188,475,335,440 | +2,470,491,850 | +1.3% | +1.3% |
| MultiSource/Benchmarks/ASC_Sequoia/AMGmk | 37,933,707,339 | 40,179,452,851 | 42,681,807,547 | +2,245,745,512 | +5.9% | +5.9% |
| MultiSource/Benchmarks/PAQ8p/paq8p | 87,669,260,233 | 89,867,158,936 | 87,551,653,402 | +2,197,898,703 | +2.5% | +2.5% |
| MultiSource/Benchmarks/ASC_Sequoia/CrystalMk | 19,300,001,723 | 20,896,001,674 | 19,582,001,702 | +1,595,999,951 | +8.3% | +7.1% |
| MultiSource/Benchmarks/Bullet/bullet | 14,760,231,643 | 15,780,609,410 | 14,586,392,370 | +1,020,377,767 | +6.9% | +6.7% |
| MultiSource/Benchmarks/DOE-ProxyApps-C++/miniFE | 14,689,462,444 | 15,564,901,372 | 14,858,475,310 | +875,438,928 | +6.0% | +5.9% |
| Linpack/linpack-pc | 6,369,264,147 | 7,129,108,380 | 5,894,753,720 | +759,844,233 | +11.9% | +11.9% |
| Misc/matmul_f64_4x4 | 2,400,000,173 | 3,100,000,162 | 2,400,000,173 | +699,999,989 | +29.2% | +29.2% |
| CoyoteBench/almabench | 4,320,513,688 | 4,949,468,825 | 4,320,513,688 | +628,955,137 | +14.6% | +1.8% |
| MultiSource/Benchmarks/VersaBench/beamformer | 4,470,479,518 | 5,054,286,144 | 4,470,480,128 | +583,806,626 | +13.1% | +11.3% |
| MultiSource/Benchmarks/ASCI_Purple/SMG2000/smg2000 | 4,582,870,851 | 4,998,717,572 | 4,473,789,069 | +415,846,721 | +9.1% | +9.0% |
| MultiSource/Applications/minisat | 15,538,040,404 | 15,862,210,355 | 15,527,632,681 | +324,169,951 | +2.1% | +2.1% |
| MultiSource/Benchmarks/Prolangs-C++/life | 2,318,603,051 | 2,634,726,430 | 2,318,274,856 | +316,123,379 | +13.6% | +6.4% |
| Polybench/stencils/adi/adi | 19,743,269,700 | 19,984,944,194 | 19,119,224,704 | +241,674,494 | +1.2% | +1.2% |

### Largest percentage executable gaps

| Workload | llc | llpc | clang | llpc - llc | Image change | Whole-process change |
|---|---:|---:|---:|---:|---:|---:|
| MultiSource/Benchmarks/McCat/08-main/main | 88,165,311 | 123,121,972 | 86,816,667 | +34,956,661 | +39.6% | +28.7% |
| MultiSource/Benchmarks/MiBench/automotive-basicmath | 36,157,513 | 47,125,743 | 36,105,364 | +10,968,230 | +30.3% | +0.7% |
| Misc/matmul_f64_4x4 | 2,400,000,173 | 3,100,000,162 | 2,400,000,173 | +699,999,989 | +29.2% | +29.2% |
| Misc/mandel | 900,050,084 | 1,100,045,085 | 900,050,084 | +199,995,001 | +22.2% | +8.7% |
| MultiSource/Benchmarks/DOE-ProxyApps-C++/HACCKernels | 1,325,325,751 | 1,535,714,536 | 1,325,325,751 | +210,388,785 | +15.9% | +15.8% |
| MultiSource/Benchmarks/Olden/power | 1,122,447,580 | 1,289,988,088 | 1,122,447,580 | +167,540,508 | +14.9% | +14.9% |
| CoyoteBench/almabench | 4,320,513,688 | 4,949,468,825 | 4,320,513,688 | +628,955,137 | +14.6% | +1.8% |
| MultiSource/Benchmarks/DOE-ProxyApps-C/miniAMR | 630,050,824 | 721,069,813 | 612,598,310 | +91,018,989 | +14.4% | +5.9% |
| MultiSource/Benchmarks/Prolangs-C++/life | 2,318,603,051 | 2,634,726,430 | 2,318,274,856 | +316,123,379 | +13.6% | +6.4% |
| MultiSource/Benchmarks/VersaBench/beamformer | 4,470,479,518 | 5,054,286,144 | 4,470,480,128 | +583,806,626 | +13.1% | +11.3% |

### Largest executable instruction-count wins

| Workload | llc | llpc | clang | llpc - llc | Image change | Whole-process change |
|---|---:|---:|---:|---:|---:|---:|
| Polybench/linear-algebra/solvers/ludcmp/ludcmp | 46,447,648,988 | 42,473,272,959 | 46,432,288,403 | -3,974,376,029 | -8.6% | -8.6% |
| Polybench/linear-algebra/solvers/lu/lu | 54,453,457,762 | 50,504,852,325 | 54,437,866,555 | -3,948,605,437 | -7.3% | -7.3% |
| Shootout-C++/fibo | 13,263,520,034 | 9,693,230,379 | 13,263,520,034 | -3,570,289,655 | -26.9% | -26.9% |
| Polybench/linear-algebra/blas/syr2k/syr2k | 8,634,087,098 | 6,117,251,984 | 8,628,076,901 | -2,516,835,114 | -29.1% | -29.1% |
| Polybench/linear-algebra/solvers/cholesky/cholesky | 26,641,969,296 | 24,689,819,699 | 26,642,909,195 | -1,952,149,597 | -7.3% | -7.3% |
| Misc-C++/Large/ray | 10,922,991,852 | 9,070,074,514 | 10,882,113,229 | -1,852,917,338 | -17.0% | -16.9% |
| MultiSource/Applications/hexxagon | 42,770,468,690 | 41,150,821,288 | 42,768,464,273 | -1,619,647,402 | -3.8% | -3.7% |
| MultiSource/Applications/lambda-0.1.3/lambda | 14,944,073,019 | 13,663,346,898 | 15,179,248,064 | -1,280,726,121 | -8.6% | -7.6% |
| SmallPT/smallpt | 14,751,138,690 | 13,907,668,240 | 14,751,138,690 | -843,470,450 | -5.7% | -3.5% |
| Polybench/linear-algebra/blas/syrk/syrk | 3,197,806,015 | 2,561,220,769 | 3,185,868,686 | -636,585,246 | -19.9% | -19.9% |
| Polybench/linear-algebra/solvers/gramschmidt/gramschmidt | 8,872,907,455 | 8,240,148,830 | 8,962,821,644 | -632,758,625 | -7.1% | -4.7% |
| Adobe-C++/functionobjects | 7,134,023,879 | 6,541,614,197 | 7,124,659,533 | -592,409,682 | -8.3% | -7.5% |

### Largest function gaps

| Workload / function | llc | llpc | Difference | Change |
|---|---:|---:|---:|---:|
| Polybench/medley/nussinov/nussinov / `main` | 31,738,002,197 | 34,359,383,028 | +2,621,380,831 | +8.3% |
| MultiSource/Benchmarks/SciMark2-C/scimark2 / `SparseCompRow_matmult` | 52,431,891,408 | 54,531,012,474 | +2,099,121,066 | +4.0% |
| MultiSource/Benchmarks/ASC_Sequoia/AMGmk / `hypre_BoomerAMGSeqRelax` | 22,592,018,000 | 24,092,026,000 | +1,500,008,000 | +6.6% |
| MultiSource/Benchmarks/mafft/pairlocalalign / `G__align11_noalign` | 23,759,306,487 | 24,950,147,779 | +1,190,841,292 | +5.0% |
| MultiSource/Benchmarks/ASC_Sequoia/CrystalMk / `Crystal_Cholesky` | 14,326,000,000 | 15,484,000,000 | +1,158,000,000 | +8.1% |
| MultiSource/Benchmarks/PAQ8p/paq8p / `_ZN10ContextMap4mix1ER5Mixeriiii` | 45,018,740,310 | 46,061,268,954 | +1,042,528,644 | +2.3% |
| MultiSource/Benchmarks/PAQ8p/paq8p / `_ZN5Mixer1pEv` | 9,349,259,630 | 10,339,132,400 | +989,872,770 | +10.6% |
| MultiSource/Benchmarks/SciMark2-C/scimark2 / `FFT_transform_internal` | 35,940,632,208 | 36,885,865,776 | +945,233,568 | +2.6% |
| MultiSource/Benchmarks/SciMark2-C/scimark2 / `SOR_execute` | 22,710,246,126 | 23,532,279,632 | +822,033,506 | +3.6% |
| Linpack/linpack-pc / `main` | 6,368,660,773 | 7,128,472,974 | +759,812,201 | +11.9% |
| MultiSource/Benchmarks/SciMark2-C/scimark2 / `LU_factor` | 10,574,704,394 | 11,328,010,257 | +753,305,863 | +7.1% |
| MultiSource/Benchmarks/ASC_Sequoia/AMGmk / `hypre_CSRMatrixMatvec` | 15,070,198,000 | 15,820,204,000 | +750,006,000 | +5.0% |
| Misc/matmul_f64_4x4 / `wrap_mul4` | 2,100,000,000 | 2,800,000,000 | +700,000,000 | +33.3% |
| MultiSource/Benchmarks/PAQ8p/paq8p / `_Z13contextModel2v` | 23,109,320,166 | 23,744,769,140 | +635,448,974 | +2.7% |
| CoyoteBench/almabench / `planetpv` | 3,843,499,080 | 4,449,809,000 | +606,309,920 | +15.8% |
| MultiSource/Benchmarks/VersaBench/beamformer / `begin` | 4,436,291,392 | 5,015,958,501 | +579,667,109 | +13.1% |
| MultiSource/Applications/minisat / `_ZN6Solver9propagateEv` | 7,628,212,946 | 8,096,076,158 | +467,863,212 | +6.1% |
| Misc/oourafft / `cftmdl` | 11,072,210,721 | 11,503,315,032 | +431,104,311 | +3.9% |
| MultiSource/Benchmarks/DOE-ProxyApps-C++/miniFE / `_ZN6miniFE23sum_in_symm_elem_matrixINS_9CSRMatrixIdiiEEEEvmPKNT_17GlobalOrdinalTypeEPKNS3_10ScalarTypeERS3_` | 1,230,116,453 | 1,656,251,512 | +426,135,059 | +34.6% |
| MultiSource/Benchmarks/ASC_Sequoia/CrystalMk / `Crystal_div` | 3,898,000,000 | 4,280,000,000 | +382,000,000 | +9.8% |

### Static size alongside executed weight

`bench_diff.py run` and `dynamic` use the same classifier. These matched
symbols illustrate why static excess alone is not the priority order:

| Function | Static llc | Static llpc | Static change | Executed change |
|---|---:|---:|---:|---:|
| `wrap_mul4` | 42 | 56 | +33.3% | +33.3% |
| `planetpv` | 809 | 948 | +17.2% | +15.8% |
| `cftmdl` | 2,173 | 3,451 | +58.8% | +3.9% |
| `hypre_CSRMatrixMatvec` | 541 | 669 | +23.7% | +5.0% |
| `hypre_BoomerAMGSeqRelax` | 227 | 234 | +3.1% | +6.6% |
| `SparseCompRow_matmult` | 83 | 95 | +14.5% | +4.0% |
| `FFT_transform_internal` | 406 | 467 | +15.0% | +2.6% |
| `Crystal_Cholesky` | 519 | 585 | +12.7% | +8.1% |
| `G__align11_noalign` | 612 | 780 | +27.5% | +5.0% |
| `begin` | 2,815 | 3,367 | +19.6% | +13.1% |

Static counts cover emitted assembly, while dynamic counts cover the linked
executed image. Padding and linker stubs can therefore differ in addition
to path weighting. In particular, a large cold/unroll path can inflate the
static gap even when short-row setup determines the dynamic result.

### Assembly evidence: floating point

These excerpts are from the executed loops in `run-kxk74jve`, paired with
its per-instruction CSVs. Excerpts omit intervening instructions; complete paired routines remain
in the saved reports. Register allocation differs between snippets.
Memory-class counts describe address bases, not proven spills: in particular,
rbp is sometimes an ordinary array base. The spill claims below come from
reading the actual frame and loop instructions.


**Linpack `main`: +759,812,201 instructions (+11.9%).** The YMM, XMM and
scalar update loops have the same 15/6/6 instructions in both backends.
At the XMM remainder entry, visited 20,790,000 times in each of two inlined
stride variants, llpc rebuilds bases and a trip count instead of continuing
with llc's existing scaled element index:

```asm
# llpc: excerpt before the XMM cleanup loop
mov   %r12, %r8
mov   0x80(%rsp), %r13
sub   %r13, %r8
shl   $2, %r13
lea   (%r10,%r13), %r14
add   %r15, %r13
mov   %r11, 0x80(%rsp)
mov   %r8, %r11
xor   %r8d, %r8d
# ... loop starts at index zero ...
# llc: retain the existing element index for the next loop
vbroadcastss %xmm0, %xmm1
# ... alignment nop ...
vmulps 0x4(%r9,%rbx,4), %xmm1, %xmm2
vaddps (%rdi,%rbx,4), %xmm2, %xmm2
vmovups %xmm2, (%rdi,%rbx,4)
add   $4, %rbx
cmp   %rbx, %rbp
jne   .cleanup
```

Scalar cleanup similarly rebuilds bases and spills a live value. The main
function has +147,545,985 rsp loads, +139,204,271 rsp stores, +117,722,406
register moves and +88,116,511 LEAs. This is a medium/high-effort
strength-reduction and allocation-pressure lead around related loops;
the numerical vector bodies themselves do not explain the gap.

**Matrix multiply `wrap_mul4`: +700,000,000 instructions (+33.3%).**
The whole executable is +29.2%; the function is 56 instructions versus 42,
called 50,000,000 times. Fourteen broadcasts use two instructions instead
of one; arithmetic and stores have equal counts:

```asm
# llpc
vmovddup     0x68(%rsi), %xmm0
vbroadcastsd %xmm0, %ymm0
# llc
vbroadcastsd 0x68(%rsi), %ymm5
```

This confirms TODO item 21. The load selector recognizes the splat but
materializes its narrow MOVDDUP form; the later broadcast remains separate.
Direct memory-broadcast selection already exists. Investigate why the
scalar was selected first, then form the full broadcast at its original
read point. Do not simply sink the read: some splat users follow stores
through potentially aliasing output pointers. Small/medium effort with
state-preserving load/splat coverage.

**Ooura FFT `cftmdl`: +431,104,311 (+3.9%), despite a program-wide win.**
The whole program is -123,300,764, with `cft1st` saving 491,404,914.
The two hot `cftmdl` butterflies execute 90,000,900 times each and have
90 versus 84 instructions together. Lane construction contains:

```asm
# llpc
vpsrldq     $8, %xmm14, %xmm13
vxorps      %xmm8, %xmm13, %xmm13
vmovddup    %xmm14, %xmm15
vshufpd     $2, %xmm15, %xmm13, %xmm13
# llc
vshufpd     $1, %xmm2, %xmm2, %xmm11
vxorpd      %xmm13, %xmm11, %xmm11
vpunpcklqdq %xmm2, %xmm11, %xmm11
```

A second duplicate-plus-shuffle pair can also be an unpack, and a scalar
negative addend uses XOR/multiply/fused-add where llc uses multiply/fused-
subtract. Together these account for 540,005,400 extra hot instructions,
offset on other paths. Small/medium-effort shuffle patterns and the same
FMSUB work as ffbench. Static `cftmdl` is +1,278 instructions (+58.8%):
that large cold-code difference overstates its dynamic priority. The
`cft1st` win is retained as a measured result; its more complicated
address/scatter/copy differences have not been fully reduced to a cause.

**ADI backward substitution: +241,674,494 (+1.2%).** In the dominant loop,
llpc reloads the first unrolled step's just-stored result; llc retains it:

```asm
# llpc
vmovsd %xmm8, 0x1f40(%r9)
vmovsd -8(%r13,%rcx), %xmm8
vmulsd 0x1f40(%r9), %xmm8, %xmm8
# llc
vmovsd %xmm7, 0x1f40(%rcx)
vmulsd -8(%r8,%rbx), %xmm7, %xmm7
```

This is 249,001,000 extra hot instructions, partly offset elsewhere. The
IR store address is `base + 8000*i + 8*j`; the later load spells it as
`(base + 8000 + 8*j) + 8000*(i-1)`. There is an intervening coefficient
read, but no intervening store. Medium-effort address normalization plus
state-aware store forwarding; a concrete non-TSVC case for TODO item 22.

**Perlin: +236,342,212 (+3.0%), with fewer stack accesses.** Both dominant
loops were read. Four hash-index loads per iteration remain `mov mem,r32;
movslq r32,r64` in llpc versus `movslq mem,r64` in llc, explaining
170,754,424 extra extension instructions. More constant reloads accompany
681,886,873 fewer rsp accesses; this is not a simple spill regression.
A small load/extension fixture is a useful first step, followed by the
medium-effort constant-rematerialization and mask-selection interaction.


**Almabench `planetpv`: +606,309,920 instructions (+15.8%).** llpc executes
4,449,809,000 against llc's 3,843,499,080. A representative coefficient/call
sequence executes 5,844,000 times. llpc reads an immutable coefficient
before the call and spills it; llc reads it afterward as an arithmetic
operand:

```asm
# llpc: coefficient loaded before sin and carried through its clobbers
vmovsd  (%rax,%r14), %xmm1
vmovups %xmm1, 0xf0(%rsp)
call    sin@plt
vmovups 0xf0(%rsp), %xmm1
vmulsd  %xmm0, %xmm1, %xmm0
# llc: the same coefficient table is addressed after the call
call    sin@plt
vmulsd  (%r14,%r13), %xmm0, %xmm1
```

The IR marks the `ca`, `sa`, `cl` and `sl` tables constant. The selector's
load-fold matcher crosses call barriers only for state-independent loads;
proving those immutable reads independent is a medium-effort placement and
folding lead. It does not justify sinking arbitrary mutable reads. Calls to
sin/cos agree; this is not missing sincos fusion. Other repeated address and
constant materialization also contributes, so the excerpt does not explain
the whole function delta.

**Mandel `mandel`: +199,995,000 instructions (+22.9%).** llpc executes
1,075,045,011 versus 875,050,011; both call `hypot` 25,000,000 times. The hot
iteration has 43 instructions versus 35. Separate accumulator loads where
llc folds `vaddsd` are explicitly **volatile** in the IR; any fold must retain
that access and its state ordering. Another small idiom is the unordered
comparison, shown at their actual registers (the zero is established earlier):

```asm
# llpc
vxorps   %xmm6, %xmm6, %xmm6
# ...
vucomisd %xmm6, %xmm8
# llc
vucomisd %xmm0, %xmm0
```

Extra call-argument copies/reloads, separately loaded constants and a jump
also contribute. The NaN-test idiom is small effort; volatile folding and
call scheduling are medium effort. The entire delta is not a single fix.

**`flops-7` `main`: +156,250,000 instructions (+6.8%).** A 47-instruction
loop versus 44 executes 52,083,333 times. Its three extra instructions are
register copies for FMA ties, with no hot stack traffic:

```asm
# llpc: xmm4 is still needed to assemble packed lanes after the FMA
vmulsd      %xmm4, %xmm4, %xmm5
vmovaps     %xmm4, %xmm6
vfmadd213sd %xmm0, %xmm5, %xmm6
vdivsd      %xmm6, %xmm5, %xmm6
vshufpd     $0, %xmm5, %xmm4, %xmm5
# llc: packed consumers run first; the FMA may overwrite the dead factor
vpunpcklqdq %xmm4, %xmm3, %xmm5
# ... packed arithmetic consumes xmm3 ...
vfmadd213sd %xmm0, %xmm4, %xmm3
vdivsd      %xmm3, %xmm4, %xmm3
```

A medium-effort tie-aware scheduling experiment could remove the copies.
Starting the scalar divide later can lose useful overlap, so fewer
instructions alone would not establish a speedup.

**`flops-6`/`flops-8`: each +156,249,973 instructions.** Function totals are
3,645,833,391 versus 3,489,583,418 and 3,802,083,391 versus 3,645,833,418.
The llpc loop repeatedly stores its unchanged step (`vmovups %xmm2,
64(%rsp)`) and reloads it on the backedge. llc keeps selected constants in
memory from entry and folds their reads into FMA operands. Read-access
counts differ only in cold code; standalone reload instructions and hot
stores distinguish the loops. Revisit TODO item 24 with tie pressure and
folding together, medium/high effort. `flops-5` is a useful control:
llpc has 104,166,678 fewer rsp stores but 52,083,306 more instructions.
Stack-access totals alone do not rank these allocations.

**Fbench `trace_line`: +101,000,000 instructions (+11.6%).** llpc executes
972,000,000 versus 871,000,000. Both call sequences in `fbench-hot.txt`
show the same asin/sin/tan counts. llpc computes a later asin argument
before an earlier asin and spills the intermediate. llc computes it after
the earlier call with stack `vdivsd`/`vmulsd` operands. A doubled coefficient
similarly stays live through tan in llpc; llc consumes it earlier. This
corroborates call-boundary placement/folding, medium effort, rather than a
change to the library-call count. Whetstone shows the same family, plus
loop-carried copies into and out of the log/exp ABI result register.

**FFT `fourn`: +57,791,538 instructions (+4.0%).** llpc executes
1,520,863,092 versus 1,463,071,554. Both hottest butterfly loops execute
33,030,144 times, with 20 instructions in llpc versus 19 in llc:

```asm
# llpc
vxorps      %xmm5, %xmm8, %xmm9
vmulsd      %xmm9, %xmm6, %xmm9
vfmadd231sd %xmm7, %xmm10, %xmm9
# llc
vmulsd      %xmm6, %xmm3, %xmm7
vfmsub231sd %xmm5, %xmm4, %xmm7
```

This removes 66,060,288 sign-XOR executions; other paths offset part of
that saving in the observed net delta. Those XORs are sign flips, not
zeroing idioms. IR has `fneg -> fmul -> llvm.fmuladd` in the addend.
`isel/negation.py` accepts FMA factors as absorption sinks but not addends,
and selection lacks the FMSUB/FNMSUB family. Addend absorption plus those
forms is a small/medium-effort lead, preserving the arithmetic tree,
rounding, signed zero and NaN behavior.

**BiCG and GEMVER initialization: vector narrowing.** Main-image deltas are
+6,502,706 (+12.6%) and +6,999,938 (+11.9%). GEMVER's initialization has
45 versus 31 instructions at 500,000 iterations, accounting for 7,000,000
of its function's 7,001,945 extra instructions. Both numerical-kernel loops
have equal instruction counts. llpc expands low-half 64-bit multiplication
then extracts the low 32-bit lanes; llc extracts first and uses `vpmulld`:

```asm
# llpc: partial excerpt of wide multiply followed by narrowing
vpsrlq       $32, %ymm8, %ymm9
vpmuludq     %ymm6, %ymm9, %ymm9
# ... cross terms, shifts and adds ...
vextracti128 $1, %ymm9, %xmm10
vshufps      $0x88, %xmm10, %xmm9, %xmm10
# llc: narrow before multiplying
vpermd       %ymm14, %ymm7, %ymm15
vpmulld      %xmm13, %xmm15, %xmm0
```

Medium effort in vector demanded bits/truncation propagation; coordinate
with the vector-area review. This is initialization code, not an FP-kernel
improvement. It does not imply that scalar narrowing on main is ineffective.


### Integer Polybench observation

**Nussinov `main`: +2,621,380,831 (+8.3%).** Both compilers branch for the
last maximum in each of two unrolled loops. llpc assigns the join to the
candidate's register, llc to the accumulated maximum:

```asm
# llpc: old maximum ebp, candidate r14d
cmp %r14d, %ebp
jle .loop
mov %rbp, %r14
jmp .loop
# llc: old maximum edx, candidate eax
cmp %eax, %edx
jg  .loop
mov %eax, %edx
jmp .loop
```

Each loop executes 649,090,000 times. The old maximum wins 647,533,120;
the new candidate wins 1,556,880. Thus llpc executes the copy/jump on the
common edge and llc on the rare edge. Across both loops the difference is
2,583,904,960 instructions, most of the gap. Medium-effort join/reduction
coalescing and edge placement, confirming TODO item 13 rather than missing
cmov conversion. The measured bias does not prove every maximum reduction
will have the same behavior.


### Assembly evidence: wins and tradeoffs

**LU, LUDCMP, Cholesky and Gram-Schmidt:** llpc executes fewer instructions
when it carries vector byte offsets and uses scalar gather bases. LU's
`init_array` is 26,133,617,992 versus 30,141,632,038 (-4,008,014,046).
The hot address sequences illustrate the difference:

```asm
# llpc: vector offset is a loop induction variable
vgatherqpd %ymm6, (%r10,%ymm1), %ymm5
# ... arithmetic and stores ...
vpaddq     %ymm2, %ymm1, %ymm1
# llc: reconstruct full vector addresses each iteration
vpmuludq   %ymm1, %ymm6, %ymm7
vpaddq     %ymm7, %ymm2, %ymm7
vpsrlq     $32, %ymm6, %ymm8
vpmuludq   %ymm1, %ymm8, %ymm8
vpsllq     $32, %ymm8, %ymm8
vpaddq     %ymm7, %ymm8, %ymm7
vpaddq     %ymm4, %ymm7, %ymm7
vgatherqpd %ymm9, (,%ymm7), %ymm8
```

At 504,000,000 iterations the address work accounts for 3,528,000,000
instructions; a different backedge adds another 496,000,000 difference,
partly offset on other paths. Cholesky's main-image win is 1,952,149,597
and Gram-Schmidt's 632,758,625. LU/Cholesky chiefly improve initialization;
the factorization arithmetic is similar. Gram-Schmidt still expands
scatter stores, so this is not a claim of superior vector lowering overall.

**Spectral norm:** `eval_AtA_times_u` is 1,321,600,840 versus 1,502,721,180
(-181,120,340). Related-index reuse and fewer induction variables save
integer additions; llpc actually executes 80,000,000 **more** `imul`s.
LLVM's strength reduction keeps several running products and deltas instead.
This is a cost-model tradeoff to time later, not evidence that multiply is
cheaper than add.

**`mandel-2`:** main is 2,352,762,618 versus 2,509,605,579 (-156,842,961).
llc copies the old induction value before updating another register; llpc
compares, then uses flag-preserving LEA to update the same register:

```asm
# llpc
cmp %eax, %r13d
lea 1(%r13), %r13d
jl  .loop
# llc, separated by the floating-point body
mov %ecx, %r12d
cmp %eax, %ecx
jge .exit
# ...
lea 1(%r12), %ecx
```

The removed copy executes 156,841,345 times. FP arithmetic is unchanged.
`flops-3` similarly wins by layout: 78,124,999 fewer unconditional backedge
jumps, not fewer FMA instructions. N-body's `advance` saves 80,000,000
instructions through saved registers and loop/index work, with executed
padding also contributing. These are candidates for `doc/llvm_comparison.md`
with their instruction-count and code-region caveats retained.

### Numerical-kernel gather wins

SYR2K is -2,516,835,114 (-29.1%) and SYRK -636,585,246 (-19.9%).
Their paired loops are in `syr2k-hot.txt` and `syrk-hot.txt`. As in the LU
excerpt below, llpc carries byte offsets and uses a scalar base in each
gather; llc rebuilds full vector addresses with multiply/shift/add sequences.
SYR2K's two update loops are 33 versus 47 instructions, executed 179,700,000
times: 2,515,800,000 of the program delta. Unlike LU/Cholesky initialization,
this improvement is in the numerical update kernel. SYRK similarly saves
14 instructions across its two loops at 44,475,000 iterations. This is a
strong `doc/llvm_comparison.md` lead about address induction, not a claim
that the FP arithmetic or gather hardware cost changed.


### Assembly evidence: C++

#### C++ wins: recursive base cases and call-argument placement

`Shootout-C++/fibo` executes 9,693,230,284 instructions in `_Z3fibm`
with llpc versus 13,263,519,935 with llc: -3,570,289,651 (-26.9%).
The recursive call site executes 701,408,732 times with both compilers.
The base-case path is taken 433,494,437 times. llpc tests before building
its frame; llc saves registers even for the base case. The hot recursive
loop itself has six instructions with both compilers. This is chiefly a
frame-placement win, with initialization/return coalescing and executed
padding also contributing, not a different recursion algorithm.

```asm
# llpc: entry and base case
cmp $0x2,%rdi
jb .Lbase
push %r15
push %rbx
push %rax
# ... recursive loop ...
.Lbase:
mov $0x1,%eax
ret

# llc: entry and shared return
push %r14
push %rbx
push %rax
mov $0x1,%ebx
cmp $0x2,%rdi
jb .Lreturn
# ... recursive loop ...
.Lreturn:
mov %rbx,%rax
add $0x8,%rsp
pop %rbx
pop %r14
ret
```

`Adobe-C++/functionobjects` saves 592,409,682 main-image instructions
(-8.3%). Its function-pointer quicksort
`_Z9quicksortIPdPFbddEEvT_S3_T0_` accounts for -486,834,600
(1,719,060,300 versus 2,205,894,900; -22.1%). Both comparator sites
have matching call counts: 94,854,300 and 97,276,200. llpc reloads the
pivot directly into the comparator argument register, while llc reloads
into an intermediate and copies it before each call. llc also maintains
an extra distance induction variable. llpc's base-case return avoids a
frame on 5,175,000 calls; llc builds its frame on all 9,000,000 entries.
Layout and padding also differ, so these excerpts are contributing causes,
not a claim that one change explains the entire gap.

```asm
# llpc: second comparator scan (backedge reload)
.Lscan:
vmovups 0x10(%rsp),%xmm1
vmovsd 0x8(%rbx),%xmm0
add $0x8,%rbx
call *%r13
test $0x1,%al
jne .Lscan

# llc: second comparator scan (reload after call)
.Lscan:
vmovsd 0x8(%rbp),%xmm0
add $0x8,%rbp
vmovaps %xmm2,%xmm1
call *%rbx
vmovsd 0x10(%rsp),%xmm2
test %al,%al
jne .Lscan
```

These are candidates for `doc/llvm_comparison.md`: preserve both the
frame-placement and ABI-reload examples when revisiting scheduling and
register allocation. Fewer instructions do not establish lower latency.

#### A comparator loss hidden by the quicksort win

`functionobjects`' `_Z19less_than_function2dd` executes 910,604,400
instructions versus 682,953,300: +227,651,100 (+33.3%). It is called
227,651,100 times. The entire function is:

```asm
# llpc                          # llc
xor %eax,%eax                   # no full-register zero
vucomisd %xmm0,%xmm1            vucomisd %xmm0,%xmm1
seta %al                       seta %al
ret                            ret
```

The shared IR returns `zeroext i1` from an ordered FP comparison. The
selector first constructs a full-register boolean (`SETCC` plus MOVZX),
and late SETCC fixup can turn the extension into the pre-zero above.
Investigate demanded return width and byte-subregister uses before that
fixup: llc needs only the ABI's low-byte boolean here. This is a small/
medium-effort ABI/boolean materialization lead, with explicit coverage for
zeroext/signext and callers that need a wider integer. Do not remove zeros
from genuinely full-width conditions. It is independent of the enclosing
quicksort's allocation/frame win.

#### Division-count win that needs a latency check

`Adobe-C++/simple_types_loop_invariant` saves 377,704,753 executable
instructions (-14.6%). The signed-long `test_variable4` instantiation
(`_Z14test_variable4Il31custom_divide_multiple_variableIlEEvPT_iS2_S2_S2_S2_PKc`)
saves 136,001,993: 92,035,067 versus 228,037,060. Each unrolled loop
executes 4,000,000 times, with 23 llpc instructions versus 57 llc instructions.
llpc uses full-width division directly; llc tests whether each division
can take a narrower fast path, which it always does on this workload:

```asm
# llpc: one division
cqto
idiv %r13
# llc: one guarded narrow division
mov %rax,%rcx
or %r12,%rcx
shr $0x20,%rcx
je .Lnarrow
# ... full-width fallback, not executed ...
.Lnarrow:
xor %edx,%edx
div %r12d
```

This is an instruction-count win with a potentially important divide-latency
tradeoff, not evidence that llc's guard is unprofitable. The unsigned-long
instantiation has the same pattern and a 135,999,994-instruction saving.
No timing was taken in this round.

#### Ray tracing: save placement and VZEROUPPER placement

`Misc-C++/Large/ray` saves 1,852,917,338 instructions (-17.0%).
`Group::intersect` accounts for -1,613,460,763 (7,101,803,538 versus
8,715,264,301; -18.5%). Both versions have 112,131,074 entries and
149,745,165 virtual child-intersection calls. The math leading to the
bounding test is comparable. llc pushes six callee-saved registers on
entry and pops them on return. llpc reserves its local frame on entry,
but saves three callee-saved registers only on the path that visits
children, entered 29,949,033 times. It also moves VZEROUPPER before that
loop; llc executes it before every virtual call:

```asm
# llpc: before / inside the child loop
mov %rbx,0x30(%rsp)
mov %r14,0x40(%rsp)
mov %r15,0x48(%rsp)
# ... setup ...
vzeroupper
.Lchildren:
# ... arguments ...
call *0x10(%rax)
# ... XMM-only copies of the child's returned result ...
mov (%r14),%r14
cmp %rbx,%r14
jne .Lchildren

# llc: loop call, after six entry pushes
.Lchildren:
# ... arguments ...
vzeroupper
call *0x10(%rax)
# ... XMM-only result copies ...
mov (%rbp),%rbp
cmp %r15,%rbp
jne .Lchildren
```

The VZEROUPPER placement alone saves 119,796,132 executions. Saved-register
traffic and loop-state choices explain more of the difference; control
layout also changes around the square-root/positive-root paths. Preserve
this as a save-placement and upper-lane-state comparison, not a different
intersection algorithm.

#### Spirit: a hot constructor loss inside a program-wide win

Spirit's `boost::detail::shared_count` constructor from `weak_count`
(`_ZN5boost6detail12shared_countC2ERKNS0_10weak_countE`) executes
1,872,793,978 versus 1,702,539,980 instructions: +170,253,998 (+10.0%).
All 85,126,999 calls take the successful mutex-protected increment path.
llpc has 22 instructions on that path, llc 20. The two avoidable operations
are a cold exception argument and the separate return after unlocking:

```asm
# llpc: before null check, although only exception paths need this
mov $0x8,%edi
# ... successful increment ...
mov %r14,%rdi
call pthread_mutex_unlock@plt
mov (%rsp),%r14
add $0x20,%rsp
pop %rbx
ret

# llc: successful increment's tail
mov %rbx,%rdi
add $0x8,%rsp
pop %rbx
pop %r14
jmp pthread_mutex_unlock@plt
```

The shared IR calls `__cxa_allocate_exception(8)` only on failure paths;
its successful path ends in `tail call i32 @pthread_mutex_unlock` followed
by `ret void`. `_match_tail_call()` currently rejects both a non-void
result discarded by a void caller and any function containing an alloca.
This function has cold exception-object allocas. A medium-effort tail-call
extension needs both discarded-result ABI compatibility and a proof that
no live local storage is passed to the callee; merely ignoring the alloca
restriction would be unsafe. Separately keep exception-only constants on
their demanded paths. This is a hot, non-TSVC case for TODO item 26.

#### Small high-percentage exception case

`Shootout-C++/EH/except` is +349,996 executable instructions (+10.4%),
a much smaller absolute budget than the leading workloads. `hi_function`
and `lo_function` each contribute +100,000. In `hi_function`, llpc has
650,000 instructions versus 550,000; its 50,000 landing-pad executions
retain a type-selector test that llc omits:

```asm
# llpc: landing pad
cmp $0x1,%edx
je .Lcatch
# ... resume path ...
.Lcatch:
mov %rax,%rdi
call __cxa_begin_catch@plt
# llc: landing pad enters the catch directly
mov %rax,%rdi
call __cxa_begin_catch@plt
```

The IR pad has one typed catch and no cleanup clause. A small/medium-effort
EH simplification could exploit the landing-pad/personality contract to
prove the selector, with cleanup and multiple-catch cases kept distinct.
This is a specific emitted-code lead, not permission to remove arbitrary
selector checks. Shared-library unwinding work is outside these image counts.

Spirit's `get_definition<skip_grammar,...>` adds another 127,690,360
instructions (+3.9%; 3,362,514,605 versus 3,234,824,245). Two reference-count
decrements execute 42,563,440 and 42,563,480 times. llpc retains the old
count through mutex unlock, while llc performs an RMW and carries only the
boolean result:

```asm
# llpc, between lock and unlock
mov 0x8(%rbx),%r15
mov %r15,%rax
dec %rax
mov %rax,0x8(%rbx)
# ... unlock call ...
dec %r15
jne .Llive
# llc, between lock and unlock
decq 0x8(%r14)
setne %bpl
# ... unlock call ...
test %bpl,%bpl
jne .Llive
```

The RMW/predicate shape saves 170,253,840 instructions over the two sites,
partly offset by other differences. llpc also spills the grammar pointer
and return value where llc uses saved registers, while llc pushes more
registers. Treat this as a medium-effort interaction between load/update
folding and placing a predicate across a clobbering call; preserve the lock
and the original memory-access ordering. The complete paired routine is in
`spirit-getdef-hot.txt`; this excerpt does not explain every category delta.

#### Largest small-C++ program loss: a loop-carried register copy

`Shootout-C++/random` adds 50,000,002 instructions (+1.2%). Its unrolled
integer random-number loop executes 50,000,000 times: 83 instructions in
llpc versus 82 in llc. The arithmetic expansion is otherwise the same;
llpc carries the result in RSI but its loop header expects RAX:

```asm
# llpc: header and backedge (intervening unrolled rounds omitted)
.Lloop:
imul $0xf25,%rax,%rax
lea 0x7385(%rax),%rsi
# ... remainder expansion and subsequent rounds ...
sub %rdx,%rsi
mov %rsi,%rax
add $-8,%edi
jne .Lloop
# llc: one register for the carried state
.Lloop:
imul $0xf25,%rcx,%rcx
add $0x7385,%rcx
# ... same remainder expansion and subsequent rounds ...
sub %rax,%rcx
add $-8,%edi
jne .Lloop
```

A medium-effort header/backedge coalescing lead around implicit multiply
registers, with no hot spills. It ranks below the FP and hidden C++ function
gaps. Clang reoptimizes the same IR into narrower arithmetic here and has
almost the same count as llpc; its different expansion is not evidence
against the llpc/llc loop-copy diagnosis.

#### SmallPT: cold square-root fallback spills

SmallPT saves 843,470,450 executable instructions (-5.7%); `radiance`
is 13,401,832,421 versus 14,287,769,007 (-885,936,586, -6.2%). The
unrolled sphere-intersection paths in `smallpt-hot.txt` show llpc retaining
ray components in registers and spilling them on the library-square-root
fallback, while llc spills components on entry. For example:

```asm
# llpc: only in the sqrt fallback block
vmovups %xmm3,416(%rsp)
vmovups %xmm2,352(%rsp)
vmovups %xmm6,368(%rsp)
# ... other live values ...
call sqrt@PLT
# ... reloads ...
# llc: before the first discriminant branch, on every entry
vmovsd %xmm4,0x8(%rsp)
vmovapd %xmm5,0x20(%rsp)
vmovsd %xmm6,0x50(%rsp)
vmovsd %xmm7,(%rsp)
vmovapd %xmm8,0x60(%rsp)
vmovsd %xmm10,0x40(%rsp)
ja .Lnext_sphere
```

Both profiles execute zero library `sqrt` calls; hardware square roots
handle the normal path. The `erand48`, recursive `radiance`, `sin` and `cos`
call counts also match. Category deltas include -112,937,734 rsp loads,
-235,356,555 rsp stores and -178,727,964 each pushes and pops. More direct
branch fallthroughs and fewer repeated constant/zero loads contribute too;
llpc also pays extra sign-XORs where llc uses FMSUB. This is a cold-spill/
layout win with remaining local instruction-selection losses, not a change
to path sampling or libm call count.

### Assembly evidence: larger FP and C++ applications

#### Extended precision in basicmath

MiBench automotive-basicmath adds 10,968,230 executable instructions
(+30.3%). `SolveCubic` is 14,212,024 versus 4,634,779: +9,577,245
(+206.6%), across 55,088 calls. Its extended-precision calculation exposes
the cost of the deliberate correctness-first fp80 representation. llpc
keeps values in XMM registers between indivisible, balanced x87 pseudos;
llc keeps chains of arithmetic on the x87 stack. A representative multiply:

```asm
# llpc: XMM fp80 operands through private scratch, empty x87 on exit
movups %xmm2,0x10(%rsp)
movups %xmm1,0x20(%rsp)
fldt 0x20(%rsp)
fldt 0x10(%rsp)
fmul %st(1),%st
fstp %st(1)
fstpt 0x10(%rsp)
movups 0x10(%rsp),%xmm2
# llc: keep the neighboring calculation on the x87 stack
fld %st(4)
fadd %st(5),%st
fmul %st(5),%st
fxch %st(1)
fmul %st(5),%st
fmulp %st,%st(4)
```

The snippets illustrate representation/stack scheduling, not identical
standalone expressions with matching register names. Both complete routines
were inspected in `basicmath-hot.txt`; the shared IR uses internal fp80
arithmetic. `doc/x86_isel.md` already describes the balanced-pseudo tradeoff.
High effort for a stack-aware x87 region scheduler or safe pseudo fusion;
do not replace fp80 arithmetic with double precision. Improve sequence cost
estimates independently so scheduling can see the real expansion. This is
a large relative gap with a much smaller budget than the largest programs,
and library work further dilutes its whole-process impact: 1,645,407,049
versus 1,634,438,818 instructions, only +0.7%.

#### CrystalMk: short-row setup and register pressure

CrystalMk adds 1,595,999,951 executable instructions (+8.3%).
`Crystal_Cholesky` accounts for +1,158,000,000 (15,484,000,000 versus
14,326,000,000; +8.1%); `Crystal_div` adds 382,000,000 (+9.8%).
The paired Cholesky remainder loops each have six instructions and matching
344,000,000 iteration counts. The costly difference is around those short
rows: llpc saves/reloads bases and loop state and reconstructs addresses.
One path bypassing the unrolled body is taken 98,000,000 times:

```asm
# llpc: preserve a register, materialize and spill the zero index
mov %r15,0x58(%rsp)
xor %r15d,%r15d
mov %r15,0xa8(%rsp)
vxorps %xmm1,%xmm1,%xmm1
mov 0x58(%rsp),%r15
jmp .Lremainder
# ... remainder setup reloads 0xa8(%rsp) ...
# llc: the zero index stays in a register
# accumulator was zeroed immediately before the unrolled-body test
xor %r9d,%r9d
jmp .Lremainder
```

The save/restore around materializing zero is especially worth minimizing:
it adds traffic solely to create a spilled constant, before the later index
reload. Other llpc setup uses `shr; and; shl` where a mask may suffice,
and reconstructs scaled bases before both remainder loops. `Crystal_div`'s
main four-way unrolled arithmetic loop has 31 instructions in both versions
at 72,000,000 iterations; row setup and state transitions differ there too.
This is a medium/high-effort LSR/allocation-pressure lead, related to Linpack
and the existing short-row cases, with a smaller local opportunity to store
spilled constants without borrowing and restoring a live register. The
whole delta is not assigned to the displayed zero-materialization sequence.

#### McCat matrix transpose: preserve YMM arithmetic through a wide shuffle

McCat `08-main` adds 34,956,661 instructions (+39.6%).
`MultMatrixHPoint` accounts for 17,550,000: 49,950,000 versus 32,400,000
(+54.2%), or 37 versus 24 instructions per call at 1,350,000 calls.
The IR loads `<16 x double>` and shuffles columns such as lanes
`[1,5,9,13]` into `<4 x double>` multiply/FMA operations. llpc lowers the
calculation to two XMM halves; llc transposes with YMM permutes/unpacks
and retains YMM arithmetic and direct memory broadcasts:

```asm
# llpc: two half-width accumulators and a separately duplicated input
vmovups (%rax),%xmm1
vpunpcklqdq %xmm1,%xmm1,%xmm1
vfmadd213pd %xmm0,%xmm1,%xmm2
vfmadd213pd %xmm3,%xmm4,%xmm1
# llc: full-width accumulator after YMM transpose
vbroadcastsd 0x8(%rsp),%ymm4
vfmadd213pd %ymm1,%ymm2,%ymm4
```

The complete matrix routine is in `mccat-matrix-hot.txt`. This is a
medium/high-effort shuffle legalization/width-preservation case, related to
vector/media lead L1, plus the memory-broadcast opportunity seen in matmul.
The caller's byval argument addresses also remain behind a materialized LEA
in llpc. Other functions (`InsertPoint`, `CalcObject`, `CalcObjectChildren`)
contribute the rest of the program gap; this excerpt explains the largest
single function, not the entire program difference.

#### Olden power: scalar predicate expanded into a vector mask

Olden power adds 167,540,508 executable instructions (+14.9%).
`optimize_node` contributes 165,372,240 (1,260,909,144 versus
1,095,536,904; +15.1%). The principal path executes 8,776,812 times.
A scalar condition selecting a two-double vector becomes a long mask
construction and AND/ANDNOT/OR sequence in llpc:

```asm
# llpc: zero before compare, then materialize full mask and select
xor %eax,%eax
# ... vucomisd and independent arithmetic ...
seta %al
shl $31,%eax
sar $31,%eax
vmovd %eax,%xmm14
vpshufb %xmm11,%xmm14,%xmm14
vpmovsxdq %xmm14,%xmm14
vandps %xmm15,%xmm14,%xmm15
vandnps %xmm9,%xmm14,%xmm14
vorps %xmm14,%xmm15,%xmm9
# llc: only the lane sign bits are needed by blend
seta %al
vmovd %eax,%xmm1
vpbroadcastb %xmm1,%xmm1
vpsllq $63,%xmm1,%xmm1
vblendvpd %xmm1,%xmm0,%xmm2,%xmm5
```

This five-instruction difference accounts for 43,884,060 executions.
Repeated constant loads, FMA tie copies and backedge value transfers
contribute to the rest; llpc's main path is 131 instructions versus 119,
with additional backedge work. A small/medium-effort scalar-condition
vector-select rule should build only the sign-bit mask needed by BLENDV,
with a medium follow-up for constant placement and ties. Preserve scalar
predicate semantics, including unordered FP cases; no reassociation is
needed. Full paired paths are in `power-hot.txt`.

#### SciMark: large kernel losses hidden by a random-generator saving

SciMark's executable total is 185,777,157,009 versus 183,306,665,159:
+2,470,491,850 (+1.3%). LLVM test-suite's `kernel.c` uses fixed `CYCLES`
limits in place of the original stopwatch-based termination, so the
profiled workload does not adapt to instrumentation speed.

`SparseCompRow_matmult` is +2,099,121,066 (+4.0%; 54,531,012,474 versus
52,431,891,408). The six-instruction multiply/accumulate loop matches at
5,242,560,000 iterations. llpc spends two extra instructions per row,
including an accumulator copy for an unrolled path that every measured row
skips:

```asm
# llpc: after the remainder loop, before deciding whether to unroll
vmovaps %xmm0,%xmm1
sub %r15,%r11
cmp $-8,%r11
ja .Lstore_result
# llc: same decision without the unused accumulator copy
movslq %ebx,%r12
sub %r12,%r13
cmp $-8,%r13
ja .Lstore_result
```

The row executes 1,048,512,000 times. Its count/index register setup also has
one extra transfer; two instructions per row explain 2,097,024,000 of the
net gap. Keep edge copies on the edge that needs them, and revisit the
counter/header coalescing. This is a medium-effort short-row lead related
to vector/media L9; hot rsp accesses are absent, and rbp is a column index,
not a frame pointer.

`FFT_transform_internal` adds 945,233,568 (+2.6%; 36,885,865,776 versus
35,940,632,208). Its two principal butterflies each execute 469,995,504
times. llpc has 23 instructions versus 22 because of the same unabsorbed
negative FMA addend seen in ffbench:

```asm
# llpc
vxorps %xmm0,%xmm7,%xmm7
vmulsd %xmm7,%xmm3,%xmm7
vfmadd213sd %xmm7,%xmm5,%xmm6
# llc
vmulsd %xmm3,%xmm5,%xmm6
vfmsub231sd %xmm2,%xmm4,%xmm6
```

The two XORs account for 939,991,008 executions, almost the entire net gap.
This makes negative-addend/FMSUB selection a higher-priority local lead
than the smaller standalone FFT alone suggests. Preserve the original
arithmetic tree and FP semantics.

`SOR_execute` adds 822,033,506 (+3.6%; 23,532,279,632 versus
22,710,246,126). The main unrolled body has 35 instructions in each
backend, but llpc copies its new induction value back to the header's
register on 590,836,512 backedges:

```asm
# llpc
.Lloop:
mov %r12,%r11
# ... matching arithmetic ...
lea 4(%r11),%r12
cmp %r12,%r9
jne .Lloop
# llc
.Lloop:
# ... matching arithmetic ...
add $4,%r12
cmp %r12,%rax
jne .Lloop
```

The scalar cleanup adds another 51,377,088 accumulator copies: llpc's
FMA result is in xmm4 then copied to xmm2, whereas llc writes the carried
xmm2 directly with the 231 form. Row setup contributes the remainder.
Medium-effort loop-carried coalescing/tie placement, not missing arithmetic
vectorization.

`LU_factor` adds 753,305,863 (+7.1%; 11,328,010,257 versus
10,574,704,394). Its unrolled YMM and cleanup bodies match at 15 and six
instructions. At 58,389,012 cleanup entries llpc reloads a saved resume
index, subtracts it from a trip count, scales it, rebuilds both bases,
shuffles registers and restarts an index at zero. llc retains the resume
index, loads/adds one base and enters the same six-instruction loop:

```asm
# llpc: part of cleanup setup
mov 0xb0(%rsp),%rdx
sub %rdx,%r12
shl $3,%rdx
lea (%rbp,%r13),%r14
add %rdx,%r14
# ... more base/register setup, then xor %edx,%edx ...
# llc: retain rsi as the resume index
vbroadcastsd %xmm5,%ymm6
mov -0x70(%rsp),%r14
add %r15,%r14
# ... enter loop indexed by rsi ...
```

This independently confirms the Linpack cleanup/LSR-pressure lead. The
full paired kernels are `scimark-{sparse,fft,sor,lu}-hot.txt`; the examples
show several distinct causes rather than assigning SciMark's whole gap
to one allocator change.

SciMark's offsetting win is `Random_nextDouble`: 45,094,404,096 versus
47,241,756,672 (-2,147,352,576, -4.5%). Every call takes 21 versus 22
instructions. llpc reuses SUB's flags through a flag-preserving LEA and
folds the vector decrement constant from memory; llc inserts TEST and
materializes an all-ones vector. llpc pays one extra instruction extracting
the packed index fields, giving a net saving of one per call:

```asm
# llpc
sub (%rdi,%rcx,4),%eax
lea 0x7fffffff(%rax),%edx
cmovs %edx,%eax
# llc
sub (%rdi,%rcx,4),%edx
lea 0x7fffffff(%rdx),%eax
test %edx,%edx
cmovns %edx,%eax
```

Preserve this flags-reuse/constant-folding win alongside the floating-point
kernel losses; SciMark's program total alone hides both directions.

#### mafft: redundant induction state and a carried FP copy

mafft is slightly better overall (-242,357,802 executable instructions),
but `G__align11_noalign` adds 1,190,841,292 (+5.0%; 24,950,147,779 versus
23,759,306,487). The paired hottest DP loop has the same scalar add/max/
compare/blend arithmetic. llpc advances an independent input pointer as
well as its shared byte index and copies the carried FP score on the
backedge; llc uses a base plus the shared index and retains the score in
its header register:

```asm
# llpc: backedge after its exit test
add $8,%r9
add $8,%rcx
vmovaps %xmm3,%xmm1
# ... next iteration reads (%r14,%rcx) and 4(%r9) ...
# llc: one byte index (advanced before its exit test)
add $8,%rdi
# ... next iteration reads (%rax,%rdi) and 4(%rax,%rdi) ...
```

The two extra backedge operations execute 522,853,386 times. Control
layout and exit setup differ too, so their sum is not the exact function
delta. A separate character-score conversion loop has two pointer advances
plus a decrementing trip counter in llpc versus one scaled index and a
compare in llc: one extra instruction on 130,545,837 iterations. This is
a medium-effort LSR/redundant-IV and loop-carried coalescing lead, with no
hot spill explanation. `L__align11` saves 1,454,200,858 instructions and
masks this loss at program scope; its distinct alignment paths have not
been reduced to one cause in this round. See `mafft-align-hot.txt` for
both complete hot loops.

### AMGmk: short-row setup, extension folding and unused edge copies

AMGmk adds 2,245,745,512 instructions (+5.9%). Its two dominant functions
have identical inner-loop instruction lengths; the loss is paid per row.
`hypre_CSRMatrixMatvec` is 15,820,204,000 versus 15,070,198,000
(+750,006,000, +5.0%). Both execute the same six-instruction sparse dot
product 1,720,000,000 times. The surrounding row path executes 250,000,000
times and is 22 instructions with llpc versus 19 with llc:

```asm
# llpc, row-index loads and later extension
mov     (%rax,%rcx,4),%edx
mov     0x4(%rax,%rcx,4),%r9d
cmp     %r9d,%edx
jge     done
movslq  %edx,%rdx
movslq  %r9d,%r9
# llc
movslq  (%r11,%rax,4),%rsi
movslq  0x4(%r11,%rax,4),%rcx
cmp     %ecx,%esi
jge     done
```

llpc also copies the accumulator and zeros an index for the unrolled path
before the guard that skips that path on every measured row; llc avoids
these operations on the skip path. Other register moves, llc's pointer
reload and executed padding offset part of these differences. This is not
an inner-FMA or vectorization failure. Prioritize extension-load folding
(small/medium) and demand placement/coalescing around the unroll guard
(medium), also seen in SciMark's sparse multiply and the vector review's L9.

`hypre_BoomerAMGSeqRelax` is 24,092,026,000 versus 22,592,018,000
(+1,500,008,000, +6.6%). The selected inner loop is eleven instructions
in both configurations, executed 1,470,000,000 times. llpc's row path has
31 instructions versus 25, again 250,000,000 rows. The skip edge contains:

```asm
# llpc, after the inner loop
vmovaps %xmm2,%xmm3       # for the unrolled path
lea     -0x2(%rcx),%esi
sub     %r11d,%esi
cmp     $0x7,%esi
jb      skip_unrolled
# skip_unrolled
mov     0x10(%rsp),%rsi
mov     0x20(%rsp),%r9
jmp     divide_and_store
# llc
mov     %edi,%ecx
sub     %r8d,%ecx
add     $-2,%ecx
cmp     $0x7,%ecx
jb      divide_and_store
```

llpc also copies the accumulator before the first guard, separately extends
the incremented row index, and executes more alignment padding. The two
base reloads result from using their registers in the inner body. Preserve
bases and avoid setup/copies on skipped paths; this is a medium allocation,
placement and loop-entry issue. Clang is worse than both here because its
reoptimization introduces additional row setup, so its result does not
invalidate the backend comparison against llc.

### Beamformer: memory broadcasts in the complex FIR loops

The program adds 583,806,626 instructions (+13.1%); `begin` accounts for
579,667,109 (+13.1%, 5,015,958,501 versus 4,436,291,392). Three dominant
complex FIR loops execute 110,100,480, 55,050,240 and 146,800,640 times.
They repeat the same two missed memory-broadcast folds:

```asm
# llpc, one coefficient and its contribution
vmovss       0x4(%r8,%r10,4),%xmm11
vpshufb      %xmm3,%xmm11,%xmm11
vpshufb      %xmm4,%xmm10,%xmm12
vmulps       %xmm11,%xmm12,%xmm12
vmovss       (%r8,%r10,4),%xmm11
vpshufb      %xmm3,%xmm11,%xmm11
vfmadd213ps  %xmm12,%xmm11,%xmm10
# llc, corresponding calculation
vshufps      $0xe1,%xmm1,%xmm1,%xmm2
vbroadcastss 0x4(%rdx,%rsi,4),%xmm3
vmulps       %xmm3,%xmm2,%xmm2
vbroadcastss (%rdx,%rsi,4),%xmm3
vfmadd213ps  %xmm2,%xmm1,%xmm3
```

Each loop body saves two instructions with llc. The 623,902,720 extra load/
shuffle instructions explain more than the net function gap; other paths
and loop-end placement offset some. The byte shuffle used for the lane
swap costs one instruction like llc's `vshufps`, but needs a constant mask.
This reinforces the matmul memory-broadcast lead (small/medium), with a
separate local lane-shuffle selection opportunity. Do not change which
memory values are read or move a read across an aliasing store.

### SMG2000: address pressure in an unrolled stencil

The program adds 415,846,721 (+9.1%); `hypre_CyclicReduction` contributes
309,428,151 (+11.8%, 2,926,409,732 versus 2,616,981,581). Its unrolled
stencil body executes 11,394,130 times. Both configurations compute the
same scalar negative FMAs, and both spill address bases. llpc additionally
spills/reloads its trip counter and explicitly reloads a stride that llc
folds:

```asm
# llpc, body tail and backedge
add     $4,%rbp
mov     0x260(%rsp),%r14
add     %r14,%r11
mov     0x288(%rsp),%r14
add     $-4,%r14d
jne     backedge
# backedge
mov     %r14,0x288(%rsp)
mov     0x100(%rsp),%r14   # output base, needed again
# llc
add     $4,%rcx
add     0xd0(%rsp),%rdi
add     $-4,%r11d
jne     body
```

The llpc body has 40 instructions plus two on 9,322,470 backedges; llc has
38. This local difference accounts for 41,433,200 instructions, not the
entire function gap. Both have substantial base construction and spill
traffic at row boundaries; llpc builds and preserves more intermediate
bases. Address/induction selection and keeping loop-control values resident
are medium/high-effort leads. A local reload fold is smaller, but cannot
remove the broader pressure issue. Evidence: `smg-hot.txt`, paired emitted
assembly and the complete dynamic class/opcode report.

### Smaller proxy-app confirmations and remaining attribution

miniAMR adds 91,018,989 (+14.4%). `stencil_calc` contributes 58,160,000
(+16.6%, 408,160,000 versus 350,000,000). Its sixteen-instruction vector
stencil body is the same length in both configurations and executes
10,240,000 times. At row entry, llpc assembles a seed vector in two steps
where llc broadcasts in one:

```asm
# llpc, after loading the initial scalar
vshufpd     $0,%xmm2,%xmm2,%xmm2
vinserti128 $1,%xmm2,%ymm1,%ymm2
# llc
vbroadcastsd %xmm0,%ymm0
```

This accounts for 5,120,000 instructions, not the whole function loss.
The remaining difference includes row-boundary spills/register transfers
and memcpy argument/base setup; the paired routine is saved, but complete
attribution of those paths is left for a focused experiment. Select the
legal broadcast before building partial lanes (small/medium), then treat
row setup as a separate medium/high pressure problem.

miniGMG adds 157,830,128 (+10.5%). `smooth` contributes 71,042,240 (+7.6%,
1,003,017,760 versus 931,975,520), confirming the vector review's FMA
negation lead. Two sign XORs execute 11,960,320 times apiece:

```asm
# llpc, one negative-product addend
vxorps      %ymm1,%ymm4,%ymm4
vmulpd      %ymm4,%ymm12,%ymm4
vmulpd      (%r15,%r9,8),%ymm9,%ymm6
vfmadd213pd %ymm4,%ymm5,%ymm6
# llc, corresponding region (the other factor is retained in ymm6)
vmulpd      %ymm2,%ymm9,%ymm8
vfmsub231pd %ymm6,%ymm7,%ymm8
```

The second snippet also retains a factor across the loop; it is not simply
a local instruction-for-instruction rewrite. The two XORs alone account
for 23,920,640 instructions. Row setup and other placement differences
contribute the rest. `DoBufferCopy` adds 43,913,008 (+48.0%); both versions
have large unrolled address/index calculations, but its complete gap has
not been attributed. Keep that as an address-pressure investigation, not
a claim that the FMA rewrite explains miniGMG as a whole.

### Final C++ application batch: coverage and untriaged gaps

All 22 applications completed in `run-fzxhipa3`, with all 66 configurations
passing native/reference checks and DynamoRIO profiling. The tables include
these results. PAQ8p adds 2,197,898,703 (+2.5%), chiefly `ContextMap::mix1`
(+1,042,528,644) and `Mixer::p` (+989,872,770). Bullet adds 1,020,377,767
(+6.9%), miniFE 875,438,928 (+6.0%), HACC 210,388,785 (+15.9%), and
Prolangs-C++ life 316,123,379 (+13.6%). Lambda saves 1,280,726,121 (-8.6%)
and Hexxagon saves 1,619,647,402 (-3.8%). CLAMR is -95,155,068 (-1.4%);
tramp3d is +44,266,967 (+6.2%).

The paired-loop attribution was outstanding when this batch finished and
was deferred for the negative-FMA implementation. The dated C++ paired-loop
entry above now completes that analysis from the saved profiles, with actual
assembly evidence and explicit limits on each proposed cause.

## 2026-10-22: integer C, zstd and function kernel leads

Measurement snapshot **16709397**, branch `codex_3_leads_20261022`.
This is a counts-only investigation, not an optimization change or a speed
measurement. Fresh state:
`~/llparse_bench_state_codex3_leads_20261022`; external run
`external/run-0u7lkyg7` and LLVM run `llvm/run-fid_7_8j`. Both batches
and their hot-path/coverage reviews are complete. The LLVM scope correction
for the accidentally included numeric `bmm` is recorded below.

All configurations consume the same cached `clang -O3 -march=native` IR:
llpc at the revision above, llc 21.1.8 at `-O2`, and clang 21.1.8 at `-O3`
(the latter reoptimizes that IR). No AVX2 retarget, performance counters or
wall-time comparisons. Commands use `-j1 -e '' --core any --profiler dynamorio
--profile-summary --summary-top 0 -c llpc -c llc -c clang`. There is only one
heavy child at a time; a subprocess gate stops new work during the separately
coordinated timing window, allowing the current child to finish. Source
revisions: zstd_bench `e71fb9c`, function_bench `0cdf56f`, llvm-test-suite
`4eee8855ad0dcf5683cb11822314401ea7ea1617`.

The upstream-filtered configured LLVM inventory has 290 workloads. This
workstream initially selected 96 workloads, including integer MultiSource
applications (95 primary after the scope correction below); floating-point/numeric, all C++, and vector/media
programs belong to the other workstreams. `reports/selection.json` records
a reason for every inventory entry, and `evidence/llvm-programs.json` is the
exact selected list. CLI `--code-size all` materializes this configured
inventory; it does not bypass upstream suitability. The checked-out nbench
uses constant stopwatch stubs and fixed loop counts, so it is not discounted
as time-calibrated work. Its integer subkernels are the relevant leads here.

### zstd: gap narrowed in some workloads, not closed

All four workloads passed native checking and completed DynamoRIO profiling
for all three configurations. Counts below are **main-image instructions**,
from the per-instruction rows, not whole-process `Ir`. Exact counts are in
`reports/zstd-counts.json`.

| Workload | llpc main image | llc main image | clang main image | llpc/llc |
|---|---:|---:|---:|---:|
| test | 5,949,442,685 | 5,931,253,877 | 5,948,291,849 | 1.0031 |
| train | 18,161,835,044 | 17,743,287,305 | 17,686,376,523 | 1.0236 |
| ref | 52,311,658,219 | 51,119,705,189 | 51,112,312,030 | 1.0233 |
| decompress | 57,067,209,622 | 54,170,730,863 | 54,295,201,256 | 1.0535 |

The decompression workload includes one level-1 compression pass to prepare
each frame, then repeats decompression 20 times, alternating the one-shot
and streaming APIs. Its profile therefore legitimately contains compression
functions too; these totals are whole workload counts, not isolated decoder
calls. The hot-function rows separate those contributions.

Whole-process llpc/llc `Ir`, including libraries: test
5,952,493,462 / 5,934,304,654; train 18,190,877,241 / 17,772,329,497;
ref 52,517,856,956 / 51,325,903,926; decompress
57,915,890,051 / 55,019,411,292. Main-image/library attribution therefore
does not hide a reversal of these results. The older headline range used
an AVX2-retargeted Callgrind setup; this native cross-compiler comparison
is not an isolated estimate of the allocator changes' effect.

Largest absolute positive function deltas in decompression, then additional
compression-side leads from ref; functions repeated across inputs are not
summed as independent applications:

| Function / workload | llc | llpc | Extra instructions | Change |
|---|---:|---:|---:|---:|
| ZSTD_decompressSequences / decompress | 31,506,133,840 | 32,999,070,700 | +1,492,936,860 | +4.74% |
| HUF_decompress4X1_usingDTable_internal / decompress | 3,205,405,120 | 4,257,582,300 | +1,052,177,180 | +32.83% |
| HUF_decompress4X2_usingDTable_internal / decompress | 6,592,442,460 | 6,790,520,560 | +198,078,100 | +3.00% |
| ZSTD_compressBlock_lazy2_row / ref | 1,318,739,430 | 1,662,652,196 | +343,912,766 | +26.08% |
| ZSTD_compressBlock_opt2 / ref | 7,296,750,392 | 7,430,915,623 | +134,165,231 | +1.84% |
| ZSTD_RowFindBestMatch_noDict_5_4 / ref | 7,919,317,290 | 8,049,409,836 | +130,092,546 | +1.64% |
| ZSTD_XXH64 / ref | 824,613,716 | 946,775,804 | +122,162,088 | +14.81% |
| HIST_count_parallel_wksp / ref | 688,230,371 | 797,539,002 | +109,308,631 | +15.88% |

The strongest inspected causes, with actual paired loop snippets and effort
estimates in TODO's matching lead section:

- **Shift masking and extraction:** sequence decoding retains explicit
  `and $63` count masks before BMI2 shifts and forms masks with shifts and
  `andn` where llc uses `bzhi`. This is visible in the shared IR and both
  emitted loops, not a frontend-source difference.
- **Huffman byte extraction:** both hot loop latches execute 19,828,400
  times. llpc copies/shifts table entries to extract their high byte;
  llc stores AH directly using an encodable low-register address. The
  instruction deltas include +396,432,040 SHR and +396,983,880 AND.
  High-byte register constraints make this more involved than mask removal.
- **Local table reloads survive, but aggregate spilling is not the cause
  of the whole gap.** The sequence decoder executes 4,557,946,490 explicit
  RSP loads and 5,506,964,800 stores under llpc, versus llc's 4,989,179,540
  and 6,369,891,120. Huffman's corresponding counts are 180,087,700 and
  40,555,940 versus 199,439,560 and 79,941,200. LLVM sometimes spills
  decoded fields or output pointers while retaining bases; llpc's opposing
  choices do not produce more total stack traffic in these functions.
- **Row matcher clear-lowest-bit idiom:** the candidate walk executes
  143,153,795 times. llpc's LEA/AND pair corresponds to one BLSR in llc,
  followed by the same zero-result branch; this adds one instruction per
  walk. Other copies/setup differ, so this local excess is larger than
  the net function gap of 130,092,546.
- **Huffman X2 repeats the shift-mask issue:** the matched hot loop runs
  28,291,220 times. AND counts rise by 576,036,260 under llpc, while raw
  MOV counts fall by 492,298,060. The smaller net function difference
  should not obscure the contained mask-elision lead, or be attributed
  wholesale to spills.
- **FSE repeats the same mask lead:** `FSE_decompress_wksp_bmi2` in
  decompress executes 132,023,940 instructions versus 104,376,420 (+26.49%).
  The matched decoded-symbol path runs 1,135,560 times; llpc explicitly
  masks both shift counts while llc uses the hardware count truncation.
  Table/counter register placement also differs, so the masks alone are
  not claimed to explain its entire delta.
- **Optimal matcher bit-scan idiom and opposing address win:** both hot
  loops execute 102,605,562 times. llpc uses two LZCNT/XOR pairs per round
  where llc uses BSR, explaining 205,211,124 local extra instructions
  before other effects. The selector prefers LZCNT despite the subsequent
  XOR; the shared IR marks zero as poison. In the same loop, llpc's
  immediate IMUL forms a stride of 28 in one instruction where llc uses
  LEA/LEA/ADD, saving 200,087,740 instructions on that path. llpc also
  stores loop values on the frequent no-update arm and reloads them on
  the backedge. These opposing effects explain why neither isolated
  instruction sequence is the complete function-level story.
- **Lazy matcher calls:** both call the hot row matcher 11,357,637 times.
  llpc saves/reloads more live caller state around those calls. Its selector
  dispatch also uses materialized bit masks where llc compares constants.
  The raw MOV rise exceeds the net function delta, so it cannot by itself
  establish that all the difference is spill traffic.
- **XXH64 rematerialization:** the hot loop executes 30,540,560 times on
  both sides. llpc emits four multiplier `movabs` instructions per round
  for destructive memory multiplies; llc keeps the constant and unfolds
  the loads. MOVABS counts are 122,164,541 versus 1,485; IMUL counts match
  at 244,327,550, and ordinary MOV counts are nearly equal. This explains
  the dominant count gap without claiming a latency result.
- **Histogram bytes:** both loops execute 13,670,981 times. Four high-byte
  extractions per round each cost llpc a copy and shift beyond llc's
  `movzbl %dh,index`. Those eight excess instructions per round account
  for 109,367,848 instructions, close to the complete function delta;
  other paths offset the difference slightly.

Large relative expansions worth handing to the vector workstream:
`ZSTD_splitBlock` in decompression rises from 1,638,065 to 5,762,822
(+251.81%), with matching hot-loop counts of 26,832. llpc scalarizes packed
qword absolute values; llc keeps packed subtract/blend operations.
`HUF_compress_internal` rises from 1,130,777 to 2,101,435 (+85.84%);
its paired loop executes 16,853 times. llpc uses a general packed-qword
multiply expansion, while llc exploits zero upper dwords with one
`vpmuludq`. These are legalization/known-bits leads, not allocator evidence.

Verified wins, with both hot loops inspected:

| Function / ref workload | llc | llpc | Delta | Change |
|---|---:|---:|---:|---:|
| ZSTD_btGetAllMatches_noDict_3 | 5,856,139,285 | 5,600,707,764 | -255,431,521 | -4.36% |
| ZSTD_compressBlock_fast | 1,166,139,828 | 1,104,527,157 | -61,612,671 | -5.28% |

The tree matcher's comparable hot path executes 55,512,172 times; llpc
keeps a mask and table base where llc reloads them and needs additional
setup copies. The fast matcher retains its shift count and table base
where llc reloads them. Its hot comparison executes 13,901,920 times on
both sides. The latter wins despite rematerializing its multiplier, so
it is a necessary counterexample to a blanket policy inferred from XXH64.
These are instruction wins, not wall-time claims. Saved paired excerpts
and interpretation notes are under `evidence/` in the state directory.

### Static footprint and relative-gap coverage

The static comparison covers all external binaries, with repeated copies for
run types: llpc 702,648 versus llc 592,251 instructions, and 136,779 versus
76,975 explicit RSP accesses. Those aggregate figures are not unique-code
sizes. The largest distinct static expansion is
`ZSTD_compressBlock_doubleFast` (5,142 versus 4,142 instructions; +540 RSP
accesses). Its ref dynamic difference is only +47,266,582 (+4.34%).
`ZSTD_compressBlock_doubleFast_dictMatchState` grows by 731 instructions but
is unexecuted in all four workloads. `ZSTD_decompressSequencesLong` grows by
655 and executes only 87,110 llpc instructions in decompress and 14,806 in
ref. These remain code-size leads; static expansion must not be mistaken for
hot-path importance or claimed dynamic coverage.

Relative rankings also include colder functions. The paired loops of
`HUF_estimateCompressedSize` (train 203,737 to 459,229, +125.40%) and
`HUF_optimalTableLog` (test 357,633 to 671,813, +87.85%) exhibit the same
unnecessarily general packed-qword multiplication as `HUF_compress_internal`.
Their hottest loops match at 8,635 and 9,698 iterations respectively.
`HUF_compress4X_repeat` in ref is 49,470 versus 108,834 (+120%): llpc copies
stack arguments through GPRs and opens three callee-saved registers, while
llc copies four arguments with vector load/store and writes the constant
argument directly. The 1X wrapper has the same percentage but only 204 extra
instructions. `ZSTD_freeDDict` has a larger +150% ratio from a tiny llc base
of 1,204 instructions (+1,806); it is retained in the full ranking, not a
priority hot-loop lead. Tiny dispatch wrappers can double while adding only
a handful of instructions. None are silently discarded as coverage failures.

### Function kernels: complete external coverage and ranking

All 43 external workloads (4 zstd and 39 function run types) have successful
native checks and DynamoRIO profiles in llpc, llc and clang: **129/129 results,
no failures**. `reports/external.json` retains the complete per-function rows,
configuration command and shared-IR hashes. `external-dynamic.{txt,json}` and
`external-static.{txt,json}` are the official `bench_diff.py` comparisons
(`dynamic` and `run`, `--a llc --b llpc --top 30 --exact`).
`external-ranks.json` ranks all program/function differences, with separate
absolute and percentage program rankings.
The three run types repeat the same kernel with different fixed N, so do not
interpret their sum as independent application coverage. Train is shown below,
sorted by extra executed instructions; all run types remain in the artifacts.

| Kernel, train | llc main image | llpc main image | clang main image | llpc - llc | Change |
|---|---:|---:|---:|---:|---:|
| salsa20 | 39,648,000,196 | 41,056,000,207 | 40,672,000,192 | +1,408,000,011 | +3.551% |
| puzzle | 17,115,507,239 | 17,115,928,362 | 13,167,652,620 | +421,123 | +0.002% |
| fibFP | 25,905,647,797 | 25,905,647,461 | 25,905,647,794 | -336 | ≈0% |
| n-body | 36,340,103,863 | 36,233,708,031 | 36,298,727,683 | -106,395,832 | -0.293% |
| queens | 9,774,421,804 | 9,605,820,284 | 9,774,421,796 | -168,601,520 | -1.725% |
| fannkuch | 25,536,266,193 | 24,989,029,187 | 25,670,529,938 | -547,237,006 | -2.143% |
| takFP | 38,156,111,957 | 37,099,480,291 | 38,156,111,954 | -1,056,631,666 | -2.769% |
| nsieve-bits | 43,536,246,226 | 41,691,901,447 | 43,442,049,824 | -1,844,344,779 | -4.236% |
| spectral-norm | 29,424,573,254 | 27,437,480,478 | 29,429,834,534 | -1,987,092,776 | -6.753% |
| ack | 40,577,020,233 | 38,194,654,515 | 40,577,020,230 | -2,382,365,718 | -5.871% |
| nsieve-byte | 20,844,217,425 | 17,491,747,445 | 20,844,217,421 | -3,352,469,980 | -16.083% |
| fib | 41,855,680,213 | 29,743,463,065 | 41,855,680,210 | -12,112,217,148 | -28.938% |
| tak | 72,301,689,445 | 39,942,543,698 | 72,301,689,442 | -32,359,145,747 | -44.756% |

**Salsa20 is the only material function-suite loss.** Its train kernel body
executes 39,296,000,000 instructions versus llc's 37,856,000,000 (+3.80%).
Both execute 320,000,000 rounds, with identical XOR and RORX counts. Explicit
RSP loads/stores are 2,976,000,000 each under llpc versus 3,040,000,000 each
under llc, so increased aggregate spilling is not the explanation. Register
moves rise from 320,000,000 to 864,000,000; llpc reconciles three register
values on the backedge, while llc's body finishes closer to its header homes.
The whole body has +1,376,000,000 raw MOV, -640,000,000 LEA,
+672,000,000 ADD, +32,000,000 SUB, +32,000,000 JMP and -32,000,000 NOP,
which sum to the exact +1,440,000,000 instruction delta. This decomposition
separates actual instructions from memory-access categories, whose folded
operations overlap other classes.

A concrete cleanup candidate is visible at llpc `0x1508` then `0x1512`:
`mov 0x10(%rsp),%rsi` followed by `mov %rsi,0x10(%rsp)`, with only a load
from another slot between. The entry path also reloads that same slot before
jumping to the store. The store executes 320,000,000 times in train. Prove
identical stack contents across both incoming paths before removing it;
this is evidence for a local post-allocation redundancy check, not a tested
patch. Broader scheduling/reconciliation changes need both instruction and
spill regressions checked across the corpus. No cycle conclusion is drawn.

`puzzle` is effectively equal against llc: the main vector loop has the same
instruction count and the small excess is setup/tail work. Clang's second
optimization of the shared IR produces a narrower vector induction sequence
without the per-round wide-index shuffles; its train kernel body is
13,161,101,510 instructions versus llc's 17,108,956,120. This is a separate
optimizer/legalization lead, not an isolated llpc-vs-llc backend failure.

The largest verified wins have simple paired-loop explanations:

- **tak:** llpc returns before frame setup on 2,275,295,936 of
  3,171,540,352 train invocations. llc saves five registers before testing
  the base case; llpc saves three only on the recursive path. This is a
  real frame-placement win despite llpc's extra explicit stack traffic
  inside recursion. It does not prove that the allocation choices inside
  the recursive arm are optimal.
- **fib:** 1,367,978,052 of 2,213,434,984 train invocations take llpc's
  frameless base case. llc's pushes precede that test. llpc also folds the
  result increment into LEA. The loop's call/iteration shape is shared.
- **nsieve-byte:** llpc uses the zero-extended result of its 32-bit counter
  update directly as the store index. llc adds `mov %r9d,%r10d` before
  `movb $0,(base,%r10)`; the hottest marking loop executes 1,566,043,200
  times. Retain the known-zero upper bits and register-index reuse guard.
- **nsieve-bits:** llpc reuses the `and $30` result for both BT and SHLX;
  llc repeats a MOV and mask before shifting. No hot spill difference is
  needed to explain this local win.
- **spectral-norm:** both hot loops execute 665,845,760 times and perform
  the same scalar FP operations. llpc shares the integer base for adjacent
  triangular-index products; llc repeats LEA plus increment/add for each
  product. The train `spectral_multiply` counts are 27,383,140,560 versus
  29,365,122,880. This is an integer address/index formation win inside an
  FP kernel, not reassociation or removed floating-point work.

`ack/ref` has llpc main-image count 57,291,981,668 versus llc
60,865,530,251. In `ack` itself, the counts are 57,291,960,891 versus
60,865,509,486, saving 3,573,548,595 (-5.87%). Both make 3,578,783,151
recursive calls. llpc's `lea -1(%rax),%esi` saves one instruction against
llc's `dec %eax; mov %eax,%esi` at each such call. The rare llpc zero-case
jump adds 5,234,556 instructions, exactly leaving the measured function
difference. The removed loop-entry jump is offset in instruction counts
by one executed alignment NOP per entry (3,578,785,722); do not attribute
an additional count saving to that layout change. Its taken-branch effects
are separate, and this round measures no timing. The prior Ackermann
explanation in `doc/llvm_comparison.md` remains a useful path-level guard,
with this explicit alignment qualification for the current native profile.

### LLVM integer C: completed coverage and ranking

The serial queue and both official comparisons completed successfully in
`llvm/run-fid_7_8j`, measuring the same **16709397** compiler snapshot.
`reports/llvm.json`, `llvm-dynamic.{json,txt}`, `llvm-static.{json,txt}`,
`llvm-ranks.{json,txt}` and `llvm-coverage.json` are the final artifacts.
The dynamic command is `bench_diff.py dynamic RUN --a llc --b llpc --top 40
--exact`; the static command is `bench_diff.py run RUN --a llc --b llpc
--top 40 --exact`. Each also writes JSON. The full ranked lists remain in
those artifacts; the tables below prioritize reviewable leads.

Coverage: **96 workloads, 288/288 configuration results `ok`**, all using
DynamoRIO, with no missing profiles or summaries, no compilation/checking/
profiling failures, and no unrecorded conditional-branch counts. A separate
serial CSV audit matched all 288 instruction totals to both their summary
rows and summed profile `main` counts. Every selected workload appears once
per configuration. There is no callgrind fallback. Passing the supplied
workload does not establish coverage of all functions in its executable.

**Scope correction:** VersaBench `bmm` was inadvertently selected as integer
C. Its source declares float matrices and the hot loop performs scalar FMA.
Keep its completed result as ancillary numeric evidence for codex_2; exclude
it from the primary **95-workload** integer-program total. The original
selection and raw reports are retained, and `llvm-coverage.json` records the
correction. Mixed applications such as Lua, nbench, fasta and fourinarow
remain in the partition, but the leads here distinguish integer mechanisms
from their FP/vector operations. nbench's fixed stopwatch stubs were checked
in the source; its work counts are not time-calibrated. This is the assigned
partition of the filtered default inventory, not the whole test suite.

| Main-image totals | llc | llpc | clang | llpc - llc |
|---|---:|---:|---:|---:|
| Raw selected 96 workloads | 590,644,319,405 | 589,366,407,001 | 590,474,595,530 | -1,277,912,404 (-0.216%) |
| Primary 95, excluding bmm | 581,857,864,905 | 581,670,214,360 | 581,688,141,030 | -187,650,545 (-0.032%) |

These are sums of workload counts, not a geometric mean or timing result.
A near-equal sum hides substantial opposing gaps. In the raw 96-program
static comparison, llpc emits **981,779** instructions versus **848,861**,
+15.7%; explicit RSP accesses are **134,049** versus **59,960**. Dynamically,
RSP accesses are **39,512,671,284** versus **35,228,646,959** (+12.2%), while
llpc executes fewer push/pop instructions. These classes are evidence to
inspect, not spill attribution: RBP can be a general program pointer and
stack-indexed arrays are not allocator spill slots. Static assembly omits
CRT/PLT code present in the dynamic main-image rows.

Largest whole-program excesses, in descending absolute order (instructions;
MultiSource prefixes abbreviated):

| Workload | llc | llpc | clang | llpc - llc | Change |
|---|---:|---:|---:|---:|---:|
| `CoyoteBench/huffbench` | 73,823,078,775 | 76,705,590,474 | 73,823,078,295 | +2,882,511,699 | +3.90% |
| `Trimaran/netbench-url` | 7,449,075,347 | 9,674,556,308 | 7,449,526,291 | +2,225,480,961 | +29.88% |
| `VersaBench/8b10b` | 17,983,921,569 | 19,781,041,570 | 17,500,441,569 | +1,797,120,001 | +9.99% |
| `Misc/evalloop` | 1,837,403,244 | 3,224,302,461 | 1,837,403,244 | +1,386,899,217 | +75.48% |
| `Misc/salsa20` | 43,773,199,626 | 44,714,558,767 | 44,849,038,634 | +941,359,141 | +2.15% |
| `Trimaran/enc-3des` | 9,506,493,889 | 10,399,104,629 | 9,506,487,899 | +892,610,740 | +9.39% |
| `NPB-serial/is` | 8,715,199,914 | 9,301,878,258 | 8,711,900,551 | +586,678,344 | +6.73% |
| `SIBsim4` | 13,677,205,869 | 14,179,180,096 | 13,084,421,328 | +501,974,227 | +3.67% |
| `Ptrdist/anagram` | 4,528,538,721 | 4,952,765,959 | 4,552,898,482 | +424,227,238 | +9.37% |
| `FreeBench/fourinarow` | 1,649,253,461 | 2,059,651,134 | 1,595,229,292 | +410,397,673 | +24.88% |
| `Fhourstones-3.1/fhourstones3.1` | 3,844,435,805 | 4,056,109,145 | 3,844,412,093 | +211,673,340 | +5.51% |
| `BenchmarkGame/Large/fasta` | 992,734,520 | 1,142,590,409 | 952,734,520 | +149,855,889 | +15.10% |

Additional percentage leaders not already above:

| Workload | llc | llpc | clang | llpc - llc | Change |
|---|---:|---:|---:|---:|---:|
| `Stanford/Perm` | 92,417,262 | 112,257,762 | 92,417,262 | +19,840,500 | +21.47% |
| `Stanford/Treesort` | 68,581,869 | 81,593,869 | 68,335,369 | +13,012,000 | +18.97% |
| `Stanford/Queens` | 74,041,283 | 86,561,068 | 73,641,283 | +12,519,785 | +16.91% |
| `MiBench/security-rijndael` | 153,446,849 | 174,961,909 | 153,446,753 | +21,515,060 | +14.02% |

### LLVM: paired hot-path evidence

Both sides' address/count/assembly rows are saved under
`evidence/llvm-loops/`, with `-hot.txt` indexes as well as full function rows.
The corresponding executables and `.s` files remain in the run directory.
The common IR is under data key
`e4893fa579b2da2e5ad71474953e1b68dcbcc334abd7c69bf31d538baa04c75a.ll_files/ir/`.
The TODO section carries the abbreviated paired snippets, estimated effort
and safety gates; no compiler hypothesis below was implemented.

- **Huffbench `compdecomp`:** 73,593,078,360 llc instructions versus
  76,480,590,060 llpc, **+2,887,511,700 (+3.92%)**. Both table-search loops
  execute 6,154,048,650 comparisons. llpc additionally repeats the same
  CMP after the search's JB on 1,500,000,000 exits; llc uses its flags for
  JNE directly. The encoder's zero-extend-via-XOR plus SETNE and full-width
  ADD contrasts with byte SETNE/OR, and the decoder adds a separate node
  doubling/copy before its child-address LEAs. These are selection/width/
  flags leads, not a spill explanation: explicit RSP access difference is
  only 360. Alignment matters: llc executes an additional NOP at each of
  those 1,500,000,000 search entries, largely cancelling the duplicated-CMP
  count in this binary. Do not add that local CMP saving to the net gap
  without recomputing layout. The raw opcode deltas also include
  +1,687,504,800 XOR and +299,992,800 MOV executions.
- **Lua `luaV_execute`:** 50,662,506,965 to 53,094,498,047,
  **+2,431,991,082 (+4.80%)**. Both dispatch 1,222,889,661 bytecodes.
  llpc's dispatch stores the bytecode pointer and decoded field at RSP+0x20
  and RSP+0x58, versus llc's next-pointer store at RSP+0x8 with the field
  kept in EBP. In the matched 152,240,783-entry arithmetic handler, llpc
  shifts an extracted index back left after zero-extension; llc shifts
  directly to the scaled position and masks with 0xff0. The full function
  has +1,304,543,447 RSP stores but -445,475,401 RSP loads. RBP-based loads
  here include Lua state accesses, not just stack. Dispatch residency and
  field-address combines are separate leads; neither is a complete causal
  decomposition. The program nevertheless wins overall, as below.
- **Netbench URL `find_destination`:** 7,430,427,666 to 9,654,890,652,
  **+2,224,462,986 (+29.94%)**. Both examine 741,764,020 characters in the
  matched search. llpc's common continuation has two home copies plus a
  JMP, then another copy at the header. llc has one header copy and a JLE
  backedge. llpc executes +1,483,463,724 MOV and +741,366,462 direct JMP
  instructions, despite 743,230,177 fewer explicit RSP reads: llc folds
  the limit's stack read into CMP. Allocation/reconciliation and layout,
  not table lookup work, account for the visible structural difference.
- **8b10b:** `runTestbench` rises from 3,200,121,300 to 4,000,121,305
  (**+800,000,005**). Its 400,000,000 calls each have two avoidable-looking
  moves around a shift: ESI to RAX and back, versus extracting DIL first
  and shifting ESI in place. `calc` separately adds **997,120,000 (+6.74%)**;
  both execute 483,480,000 bit-comparison paths in total, where llpc's
  SHR/AND/CMP contrasts with llc's BT/SBB. The latter is a boolean/flags
  selection lead, not another instance of the caller's argument tie.
- **Evalloop `eval`:** 1,427,500,000 to 2,814,500,000,
  **+1,387,000,000 (+97.16%)**. The execute call count is identical:
  204,700,000. llpc's address-taken handlers copy the table and bytecode
  pointer into homes that the shared block immediately copies back, then
  pass the opcode through R14 before RDI. llc sets EDI and jumps to the
  common call, with its bytecode pointer stable in RBX. llpc also separates
  the target load from the indirect jump. Exact opcode differences:
  +1,399,700,000 MOV, -204,600,000 LEA, +191,500,000 JMP,
  +200,000 PUSH and +200,000 POP. This is the strongest percentage lead
  for address-taken join coalescing, not increased useful evaluation work.
- **Salsa20:** the LLVM `salsa20` function rises from 39,772,423,327 to
  41,285,321,932, **+1,512,898,605 (+3.80%)**, with the same copy-heavy
  round pattern as the external suite. Its driver saves 571,539,464
  instructions, leaving the smaller program loss in the table. Explicit
  RSP loads and stores each decrease by 67,239,938 in the kernel. Preserve
  the distinction between the driver, reconciliation copies and spills.
- **3DES `des3_crypt`:** 7,980,000,000 to 8,764,000,000,
  **+784,000,000 (+9.82%)**, across the same 4,000,000 calls to unrolled
  rounds. llpc repeatedly materializes S-box bases with RIP-relative LEA;
  llc reuses several bases across rounds, though it still rematerializes
  some. llpc has +948,000,000 LEA, -132,000,000 MOV and 24,000,000 fewer
  each PUSH and POP. Wider masked arithmetic and missed narrow rotates
  also differ. This is table-address rematerialization plus selection,
  not evidence of repeated spilled-table loads in a loop.
- **NPB integer sort `rank`:** 5,915,501,560 to 6,330,737,734,
  **+415,236,174 (+7.02%)**. The matched scatter runs 92,274,688 rounds
  with four count updates. Each llpc count load is MOV followed by MOVSLQ;
  llc uses a sign-extending memory load directly. These account for
  369,098,752 candidate removable instructions before other changes.
  In the histogram loop, ADD-to-memory versus INC is count-neutral.
  The program's `create_seq` also adds 134,217,725 instructions; its FP
  random generator is not assigned a scalar-selection cause here.
- **SIBsim4 `link_msps`:** 11,839,523,885 to 12,430,842,006,
  **+591,318,121 (+4.99%)**. Both traverse 613,984,973 candidate steps.
  llc loads adjacent fields as one qword and on 21,548,107 accepted paths
  uses packed SUB/ABS; llpc loads them separately and expands ABS to
  NEG/TEST/CMOV. It also calculates a second difference before knowing
  whether the reject branch needs it. Hand the narrow-vector part to the
  vector workstream; scalar demand placement is a distinct lead.
- **Anagram `FindAnagram`:** 3,390,631,867 to 3,921,603,344,
  **+530,971,477 (+15.66%)**. Both test the first word 235,082,872 times.
  llpc loads the second global mask on that path; llc delays it until the
  first test passes (7,452,297). llpc also reloads a carried value at
  RSP+0x30 on 231,325,082 backedges. Both implementations store the
  evolving result state on their reject paths. This supports separate
  demand-placement and carried-residency questions, not a claim that every
  stack access in this loop is avoidable.
- **Four-in-a-row `value`:** 1,623,460,932 to 2,035,577,940,
  **+412,117,008 (+25.39%)**. Repeated mask-subset tests become
  MOV/AND/CMP/CMOVE in llpc versus ANDN/CMOVNE in llc. llpc has
  225,063,900 additional CMP and 204,057,936 fewer ANDN executions,
  with additional mask loads; surrounding scalar FP scoring is shared.
  Test the integer predicate combine separately from allocation and FP.
- **Spiff `G_do_miller`:** **+376,002,533 (+26.98%)** despite a much
  smaller whole-program loss. `_Z_myalloc` executes 22,200,740 times
  on each side. llpc saves three values before the call and reloads them
  in the following arms; llc's corresponding save sequence is narrower.
  The `X_com` call count and rejection counts match. Call-region residency
  is an observed lead; the allocator's exact victim decision is untraced.
- **Fhourstones `ab`:** **+212,328,451 (+5.76%)**. On the matched
  57,098,364 candidate path llpc uses SHLX/OR versus llc's MOV/BTS
  (count-neutral as a pair), but also carries a separate pointer increment
  and a stack reload on 48,330,036 backedges, with a compensating store on
  other paths. Prioritize induction/residency tracing, not a count-saving
  claim for replacing that two-instruction bit-set pair alone.

### LLVM: relative outliers and coverage limits

- **Stanford Perm:** `Permute` adds 19,840,000 instructions. llpc sets
  up a frame before the base test; llc avoids it on 2,520,000 of 4,330,000
  calls. Remaining recursive paths also differ in preservation copies.
- **Treesort:** `Trees` adds 11,751,800. llpc performs a separate field load
  and repeats CMP after JG, while llc folds the load and reuses flags for
  JGE. The first comparison executes 7,066,200 times and its non-greater
  arm 3,280,000 times. More malloc preservation contributes too.
- **Stanford Queens:** `Try` adds 12,520,000. The backedge executes
  3,415,000 times and reloads two invariant homes in llpc, while llc keeps
  them; llpc also rematerializes the true boolean at successive tests.
- **Large fasta:** `main` adds 149,855,889. In four paired table searches,
  llpc advances an integer index as well as a pointer; llc uses the final
  pointer to load the selected character. Those extra increments execute
  124,689,221 times. Both search loops perform the same FP comparisons;
  do not attribute the remaining whole-function difference to this alone.
- **Rijndael:** `decrypt` adds 20,905,807 (+14.11%), across 202,969 calls.
  Its rounds show the same table-base rematerialization/high-byte extraction
  issues as DES and the external Huffman code. `encrypt` is statically
  present but executes zero instructions; it is not runtime evidence.
- **nbench `MoveMemory`:** 1,072,478 to 4,289,912 (+300%). Every invocation
  has PUSH/CALL/POP/RET versus JMP to memmove. Shared IR has a tail
  `llvm.memmove` followed by return. This is a small wrapper tail-call
  propagation lead; libc's copy work is outside these function counts.
- **dbms `penalty`:** 38,866,932 to 73,415,316 (+88.89%). Each of 2,159,274
  calls makes two by-value argument copies with scalar loads/stores versus
  llc's YMM pair and VZEROUPPER, plus extra address formation and saving
  RBX. The FP volume calculation is not the claimed mechanism.
- **Lua `luaL_addlstring`:** 20,241,281 to 36,532,142 (+80.48%). llpc
  pushes/pops five registers before the empty-length check; llc does not.
  The empty case occurs on 1,605,834 of 1,838,355 calls. This opposes
  llpc's frame-placement wins elsewhere and must be a regression guard.
- **SQLite:** the program wins by 212,562,688 (-1.46%), but
  `sqlite3VdbeExec` loses 198,021,116 (+4.78%). Both dispatch 39,697,372
  opcodes and preserve state on the stack. llpc has an extra dispatch
  save/reload on the common no-property path; other opcode handlers also
  differ. The whole interpreter cause remains open. Do not substitute a
  static-size ranking for a complete opcode-path/victim investigation.

Largest static expansions and their llpc dynamic reach (the raw 96-program
comparison counts each emitted instruction once):

| Function | llc static | llpc static | llpc executed |
|---|---:|---:|---:|
| ClamAV `cli_scanpe` | 5,234 | 7,633 | 7,210 |
| typeset `Manifest` | 6,955 | 8,834 | 18,950,616 |
| SQLite `sqlite3Parser` | 7,604 | 9,192 | 228,770,993 |
| SPASS `dfg_parse` | 2,050 | 3,191 | 641,580 |
| ClamAV `lzx_decompress` | 3,336 | 4,213 | 0 |
| ClamAV `cli_html_normalise` | 4,806 | 5,664 | 0 |
| SQLite `sqlite3VdbeExec` | 4,624 | 5,402 | 4,341,772,124 |
| ClamAV `slide_hash` | 174 | 888 | 0 |
| ClamAV `fill_window` | 336 | 1,033 | 0 |

These zeroes are workload reach limits, not profiling failures. ClamAV's
supplied input exercises scanning but cannot validate the runtime quality
of the unexecuted decompressor loops. No new test workloads were added.
The full static ranking remains available for a separate footprint round.

### LLVM: wins and preservation evidence

| Workload | llc | llpc | clang | llpc - llc | Change |
|---|---:|---:|---:|---:|---:|
| `Shootout/fib2` | 13,263,520,007 | 9,693,230,356 | 13,263,520,007 | -3,570,289,651 | -26.92% |
| `lua` | 100,623,324,929 | 97,861,704,449 | 100,808,497,308 | -2,761,620,480 | -2.74% |
| `VersaBench/bmm (ancillary)` | 8,786,454,500 | 7,696,192,641 | 8,786,454,500 | -1,090,261,859 | -12.41% |
| `Misc/ReedSolomon` | 17,503,078,337 | 16,631,727,487 | 17,501,343,772 | -871,350,850 | -4.98% |
| `BenchmarkGame/recursive` | 4,579,181,501 | 3,715,624,838 | 4,579,181,501 | -863,556,663 | -18.86% |
| `siod` | 13,059,590,006 | 12,216,558,540 | 13,219,253,260 | -843,031,466 | -6.46% |
| `SPASS` | 14,442,602,158 | 13,767,467,891 | 14,283,383,075 | -675,134,267 | -4.67% |
| `sim` | 19,822,946,442 | 19,190,231,459 | 20,135,973,865 | -632,714,983 | -3.19% |
| `DOE-ProxyApps-C/Pathfinder/PathFinder` | 10,596,741,809 | 10,095,139,151 | 10,596,424,541 | -501,602,658 | -4.73% |
| `Shootout/heapsort` | 3,766,871,754 | 3,406,516,938 | 3,764,871,755 | -360,354,816 | -9.57% |
| `Shootout/ackermann@12` | 6,083,030,226 | 5,725,247,309 | 6,083,030,226 | -357,782,917 | -5.88% |
| `BenchmarkGame/fannkuch` | 9,378,163,586 | 9,081,667,774 | 9,378,163,586 | -296,495,812 | -3.16% |

The table lists observed program wins, not a completed causal audit of every
function in each program. Inspected preservation cases:

- **fib:** 13,263,519,935 to 9,693,230,284 in the function. Both call it
  701,408,733 times, and 433,494,437 base cases skip llpc's frame; llc
  saves first. The common recursive body has matching call counts. The
  LLVM recursive benchmark's `tak` likewise saves 774,143,651 (-44.73%),
  confirming the external suite's early-return/frame-placement case.
- **Lua `luaD_poscall`:** 3,318,318,457 to 2,090,142,189,
  **-1,228,176,268 (-37.01%)**. Of 70,639,999 calls, 70,638,536 take the
  no-hook path. llpc branches around frame setup; llc saves six registers
  and allocates the frame first. Both result-copy loops have 57,821,931
  body executions. Frame placement is strong evidence, not a claim that
  all the remaining loop differences are free.
- **Lua `luaH_get`:** 7,782,904,632 to 6,496,967,558,
  **-1,285,937,074 (-16.52%)**. llpc's comparison tree avoids llc's
  unconditional three-register save/restore and table dispatch. It still
  allocates a small frame. The numeric-key path also reuses the scalar
  conversion instead of converting again after the equality test. The
  largest cases are 153,012,517 numeric checks and 93,780,436 string-key
  lookups. This distribution does not prove branches always beat tables.
- **ReedSolomon `rsdec_204`:** 14,713,123,173 to 13,937,381,773,
  **-775,741,400 (-5.27%)**. Matching three-lane syndrome paths use
  `imul $255; sub` in llpc instead of llc's `mov; shl $8; sub; add` to
  reconstruct the remainder. The three non-sentinel paths execute
  162,557,120, 162,562,528 and 162,561,952 times. Other phases offset
  part of this local instruction win; no multiply-latency claim follows.
- **Ancillary bmm `matmult`:** 8,760,638,686 to 7,669,885,545,
  **-1,090,753,141 (-12.45%)**. Both perform 1,073,741,824 FMA rounds.
  llpc folds the index increment into LEA; llc has a separate INC.
  llpc has more outer-loop stack traffic, so that single combine is not
  the entire net difference. This FP workload is excluded from the primary
  integer aggregate and is a handoff to the numeric workstream.

The next step is reduced tests for the local folding/tie/flags/bit-predicate
leads, followed by path-level allocator traces for the dispatch and carried
residency cases. No heuristic/default was changed, and no wall-time or cycle
measurements were taken in this round.

### Review validation

The documentation branch was rebased onto main **7f060366**; the intervening
main commits change documentation only. The compiler code/data hash remains
`0d3f28aa70644aa9c1e6196e18e7583b7fdbc1109a7acc4dc34e3485af2691bf`, as checked
against the external compiler snapshot before starting the LLVM batch.
`--allow-dirty` there admits only these documentation edits; the local gate
rejects any compiler change. `scripts/lint.sh` passed, and the full
`scripts/test.sh` run with one worker passed **8,456 tests, 325 skipped**.
Logs are `reports/external-lint.log` and `reports/external-tests.log`.

The LLVM follow-up is documentation only, based on main **78233065**
(the external review above). The full suite already passed on the unchanged
compiler tree; the follow-up lint and `git diff --check` passed. The lint
log is `reports/llvm-review-lint.log`. Raw measurement artifacts and compiler
snapshots remain unchanged.

## 2026-10-22: SPEC timings on main 16709397

The four SPEC CPU2006 programs again, two days after the entry "SPEC
timings with all four programs" below. Since then main has the two-part
eviction cost and the mixed store placement as defaults, removes unread
loads, expands `memcmp`, narrows loads, guards speculative CSE, and
filters the LLVM selection by `TEST_SUITE_BENCHMARKING_ONLY`. llparse
`16709397`; IR from clang 21.1.8 `-O3 -march=native`, llc and clang
21.1.8, all three from the same IR; i5-1340P, perf on P-core CPU 2, `-r 3`,
one code position, a fresh state directory. Each workload started at a
load average below 2. While `ref.166` ran the load rose to 4.9, so it and
`train.integrate` were measured again at a load below 1, and those are
the numbers here. `ref.166` took 4% more cycles the second time, in all
three configurations alike. At most 2.6% of the samples saw the SMT sibling
busy. The table gives llc and clang as ratios to llpc, perf's user-space
cycles and instructions.

| Workload | llpc cycles | llc | clang | llpc instructions | llc | clang |
|---|---:|---:|---:|---:|---:|---:|
| 403.gcc/train.integrate | 1.30G | 0.96 | 0.96 | 3.08G | 0.99 | 0.99 |
| 403.gcc/ref.166 | 37.8G | 0.99 | 0.99 | 60.6G | 1.00 | 1.00 |
| 403.gcc/ref.c-typeck | 52.6G | 0.99 | 1.00 | 84.8G | 1.00 | 1.00 |
| 403.gcc/ref.scilab | 26.0G | 0.97 | 0.97 | 53.8G | 0.99 | 0.99 |
| 445.gobmk/train.arb | 11.7G | 0.97 | 0.97 | 17.6G | 0.98 | 0.97 |
| 445.gobmk/train.arend | 107G | 0.97 | 0.97 | 175G | 0.98 | 0.97 |
| 445.gobmk/train.arion | 16.8G | 0.97 | 0.97 | 25.7G | 0.98 | 0.97 |
| 445.gobmk/train.atari_atari | 3.20G | 0.97 | 0.97 | 4.74G | 0.98 | 0.97 |
| 445.gobmk/train.blunder | 2.25G | 0.97 | 0.97 | 3.23G | 0.97 | 0.96 |
| 445.gobmk/train.buzco | 25.1G | 0.98 | 0.97 | 39.2G | 0.98 | 0.98 |
| 445.gobmk/train.nicklas2 | 9.08G | 0.97 | 0.97 | 12.9G | 0.98 | 0.98 |
| 445.gobmk/train.nicklas4 | 23.3G | 0.98 | 0.97 | 35.3G | 0.98 | 0.98 |
| 456.hmmer/train.leng100 | 56.3G | 1.03 | 0.99 | 241G | 1.01 | 1.03 |
| 462.libquantum/train.143_25 | 1.31G | 1.53 | 1.53 | 6.13G | 1.10 | 1.10 |
| total | 374G | 0.99 | 0.98 | 763G | 0.99 | 1.00 |

Against the entry below, llc/llpc cycles stayed at 0.96-0.99 on gcc and
went from 0.95 to 0.97 on gobmk, 0.91 to 1.03 on hmmer (llpc now 3%
faster than llc, 1% slower than clang) and 1.34 to 1.53 on libquantum;
over everything from 0.96 to 0.99. llpc's own cycles fell by 3.1% (386G
to 374G), its instructions by 6.8% (819G to 763G); llc and clang executed
the same instructions as then within 1%. Branch misses are within 2.5% of
llc's everywhere but libquantum, where llc has 5% fewer and clang 12%
fewer; on gcc `ref.166` clang has 4.5% fewer. Static code
(instructions / `jmp` / `(%rsp)` accesses), llpc against llc: gcc
766,993/30,688/88,787 against 619,499/23,935/26,437, gobmk
204,864/6,037/29,786 against 184,828/5,203/14,460, hmmer
77,831/2,921/11,064 against 67,411/2,191/5,111, libquantum
10,964/374/2,015 against 10,264/343/704.

**Executed instructions**, DynamoRIO for all three compilers on every
workload (`bench_diff.py dynamic --a llc --b llpc`):

| Program | llpc | llc | clang | llpc - llc |
|---|---:|---:|---:|---:|
| 403.gcc, 4 workloads | 198.78G | 0.997 | 0.996 | +0.52G |
| 445.gobmk, 8 workloads | 312.69G | 0.980 | 0.975 | +6.42G |
| 456.hmmer | 240.24G | 1.010 | 1.026 | -2.29G |
| 462.libquantum | 6.12G | 1.105 | 1.097 | -0.64G |

gobmk by class: +20.0G `(%rsp)` accesses against 17.9G fewer pushes and
pops, -6.1G moves, +5.66G extensions, +4.35G `lea`, +1.41G direct jumps.

The largest functions where llpc executes more, summed over a program's
workloads:

| Program | Function | llpc - llc |
|---|---|---:|
| gcc | `bitmap_operation` | +3.15G (+14.8%) |
| gobmk | `incremental_order_moves` | +2.37G (+22.2%) |
| gobmk | `compute_connection_distances` | +1.92G (+15.0%) |
| gcc | `htab_traverse` | +1.73G (+19.9%) |
| gobmk | `fastlib` | +1.66G (+10.1%) |
| gcc | `sbitmap_union_of_diff` | +787M (+28.0%) |
| gobmk | `order_moves` | +735M (+3.9%) |
| gobmk | `matchpat_loop` | +535M (+10.4%) |
| gcc | `cse_insn` | +521M (+15.8%) |
| gobmk | `do_play_move` | +514M (+1.6%) |
| gcc | `constrain_operands` | +452M (+17.3%) |
| gobmk | `compute_primary_domains` | +442M (+8.6%) |
| gobmk | `accumulate_influence` | +419M (+7.3%) |
| gobmk | `is_self_atari` | +407M (+5.7%) |
| gobmk | `do_find_superstring` | +310M (+14.9%) |
| gcc | `compute_use_by_pseudos` | +297M (+51.6%) |
| hmmer | `sre_random` | +283M (+12.7%) |
| gcc | `mark_used_regs` | +281M (+15.6%) |
| gcc | `ggc_mark_rtx_children_1` | +242M (+5.7%) |
| hmmer | `DigitizeSequence` | +81M (+11.7%) |
| libquantum | `quantum_swaptheleads` | +28M (+5.5%) |
| libquantum | `quantum_objcode_put` | +14M (+11.1%) |

And where it executes less:

| Program | Function | llpc - llc |
|---|---|---:|
| hmmer | `P7Viterbi` | -2.58G (-1.1%) |
| gcc | `canon_rtx` | -1.32G (-18.1%) |
| gcc | `compute_dominance_frontiers_1` | -995M (-15.4%) |
| gobmk | `trymove` | -983M (-23.0%) |
| gobmk | `findlib` | -836M (-10.4%) |
| gcc | `splay_tree_splay_helper` | -749M (-20.3%) |
| gcc | `side_effects_p` | -732M (-29.8%) |
| libquantum | `quantum_cnot` | -714M (-48.5%) |
| gcc | `note_stores` | -709M (-23.7%) |
| gcc | `rtx_equal_p` | -498M (-44.7%) |
| gobmk | `approxlib` | -447M (-3.8%) |
| gobmk | `komaster_trymove` | -419M (-8.3%) |
| gcc | `scan_loop` | -381M (-23.8%) |

The causes, with the loops of both compilers, are in TODO.md, "Leads
2026-10-22 SPEC (claude_2)". Of the losses diagnosed in the entry below,
gcc's `GET_CODE` load, its `<2 x i64>` zero test, fastlib's division in the
entry and unfolded `board[pos + 20]`, P7Viterbi's five reloads of the
stored-to row and libquantum's dead lane loads are gone; htab_traverse's
second pointer and the argument stores on gobmk's hot paths remain.

## 2026-10-22: leads round, vector and media programs

A measurement-only round on main `16709397`; the leads it found are in
TODO.md, "Leads 2026-10-22 vector and media programs". There are two sets.
The media/proxy set has 19 programs: JM lencod and ldecod, MiBench
consumer-lame, consumer-jpeg, telecomm-gsm and automotive-susan, mediabench
cjpeg, mpeg2decode, gsm toast and g721encode, SMG2000, AMGmk, miniGMG,
miniFE, CoMD, HPCCG, PENNANT, XSBench and Linpack. TSVC has its 36
programs. llpc, llc and clang 21.1.8 compile the same IR. DynamoRIO counts
with `-e ''` cover the benchmark executable (`bench_diff.py dynamic`, llc
as baseline). Every program built, checked and has a profile in every
configuration. No cycles were measured: claude_2 had the machine's timing
windows.

Millions of executed instructions, at `-march=native` (i5-1340P) and at
`--march x86-64-v3`:

| Program | llc native | llpc native | Δ | llc v3 | llpc v3 | Δ |
|---|---:|---:|---:|---:|---:|---:|
| AMGmk | 37,933.7 | 40,179.5 | +5.9% | 37,932.6 | 38,176.2 | +0.6% |
| miniFE | 14,689.5 | 15,564.9 | +6.0% | 15,064.3 | 15,541.3 | +3.2% |
| Linpack | 6,369.3 | 7,129.1 | +11.9% | 6,382.6 | 7,135.8 | +11.8% |
| lencod | 20,645.0 | 21,338.8 | +3.4% | 23,218.3 | 25,087.8 | +8.1% |
| SMG2000 | 4,582.9 | 4,998.7 | +9.1% | 4,119.3 | 4,546.6 | +10.4% |
| HPCCG | 3,076.6 | 3,237.5 | +5.2% | 3,097.5 | 3,258.4 | +5.2% |
| miniGMG | 1,496.2 | 1,654.0 | +10.5% | 1,505.3 | 1,629.2 | +8.2% |
| telecomm-gsm | 478.0 | 592.8 | +24.0% | 479.2 | 592.8 | +23.7% |
| CoMD | 6,507.4 | 6,610.8 | +1.6% | 6,506.8 | 6,610.4 | +1.6% |
| consumer-lame | 588.8 | 628.4 | +6.7% | 592.8 | 641.9 | +8.3% |
| automotive-susan | 242.2 | 277.6 | +14.6% | 258.9 | 287.5 | +11.1% |
| gsm toast | 59.2 | 73.9 | +24.8% | 59.4 | 73.9 | +24.5% |
| g721encode | 149.7 | 160.7 | +7.3% | 149.7 | 160.7 | +7.3% |
| mpeg2decode | 20.6 | 29.9 | +45.1% | 20.8 | 29.9 | +43.8% |
| PENNANT | 2,168.0 | 2,175.1 | +0.3% | 2,142.2 | 2,166.8 | +1.1% |
| ldecod | 181.7 | 187.1 | +3.0% | 182.6 | 189.2 | +3.6% |
| consumer-jpeg | 14.3 | 15.1 | +5.6% | 14.3 | 15.2 | +6.2% |
| cjpeg | 11.3 | 11.4 | +1.4% | 11.3 | 11.5 | +1.3% |
| XSBench | 2,525.0 | 2,397.9 | −5.0% | 2,542.1 | 2,407.1 | −5.3% |
| total | 101,739.2 | 107,263.2 | +5.4% | 104,280.0 | 108,562.2 | +4.1% |

Including shared libraries (bench.py's Ir), the native set is 118G for
llpc, 112G for llc and 113G for clang. Statically llpc's code is 19.2%
larger at native (673,088 against 564,693 instructions), with 75% more
`(%rsp)` accesses, and 18.7% larger at x86-64-v3.

TSVC, millions of executed instructions, programs off by more than 3% at
either target:

| Program | llc native | llpc native | Δ | llc v3 | llpc v3 | Δ |
|---|---:|---:|---:|---:|---:|---:|
| Searching-dbl | 9,848.1 | 15,607.5 | +58.5% | 9,848.1 | 15,607.5 | +58.5% |
| Searching-flt | 4,289.1 | 6,529.0 | +52.2% | 4,289.1 | 6,529.0 | +52.2% |
| LoopRestructuring-dbl | 3,477.9 | 4,348.9 | +25.0% | 3,588.0 | 4,396.4 | +22.5% |
| LoopRestructuring-flt | 3,435.8 | 4,294.6 | +25.0% | 3,539.8 | 4,348.1 | +22.8% |
| LinearDependence-dbl | 6,176.8 | 6,809.2 | +10.2% | 6,080.6 | 6,867.5 | +12.9% |
| LinearDependence-flt | 5,423.4 | 5,992.7 | +10.5% | 5,339.1 | 5,976.5 | +11.9% |
| CrossingThresholds-flt | 5,702.7 | 6,214.6 | +9.0% | 6,042.7 | 6,502.5 | +7.6% |
| CrossingThresholds-dbl | 6,627.2 | 7,139.0 | +7.7% | 7,138.8 | 7,504.6 | +5.1% |
| IndirectAddressing-dbl | 14,878.7 | 15,278.7 | +2.7% | 14,248.7 | 15,148.8 | +6.3% |
| IndirectAddressing-flt | 14,878.7 | 15,278.7 | +2.7% | 14,248.7 | 15,148.8 | +6.3% |
| LoopRerolling-flt | 9,067.5 | 9,458.8 | +4.3% | 6,845.7 | 6,866.8 | +0.3% |
| ControlFlow-dbl | 10,059.9 | 10,421.6 | +3.6% | 10,717.3 | 11,256.8 | +5.0% |
| Symbolics-dbl | 6,569.5 | 6,916.3 | +5.3% | 6,570.1 | 6,916.5 | +5.3% |
| ControlFlow-flt | 7,288.2 | 7,621.3 | +4.6% | 7,749.4 | 8,094.8 | +4.5% |
| Symbolics-flt | 5,178.6 | 5,498.1 | +6.2% | 5,179.2 | 5,498.3 | +6.2% |
| InductionVariable-flt | 9,067.6 | 9,341.5 | +3.0% | 8,708.1 | 9,063.1 | +4.1% |
| Reductions-flt | 6,083.6 | 6,285.5 | +3.3% | 6,440.4 | 6,722.2 | +4.4% |
| ControlLoops-flt | 3,571.8 | 3,684.2 | +3.1% | 3,692.6 | 3,837.8 | +3.9% |
| GlobalDataFlow-flt | 2,439.0 | 2,538.3 | +4.1% | 2,478.7 | 2,560.8 | +3.3% |
| ControlLoops-dbl | 4,721.5 | 4,808.5 | +1.8% | 4,809.5 | 4,981.9 | +3.6% |
| NodeSplitting-flt | 13,010.2 | 12,824.3 | −1.4% | 14,770.3 | 13,784.3 | −6.7% |
| NodeSplitting-dbl | 13,530.0 | 13,334.2 | −1.4% | 15,410.0 | 14,374.2 | −6.7% |
| InductionVariable-dbl | 11,397.1 | 10,804.0 | −5.2% | 10,855.3 | 10,768.1 | −0.8% |
| total (36) | 292,674.9 | 307,670.1 | +5.1% | 300,558.3 | 314,825.1 | +4.7% |

Packing (`s343`) is now within 0.7% of llc (0.3% at x86-64-v3). Statically
TSVC is 6.4% larger at native and 6.7% at x86-64-v3.

The functions behind the largest gaps at native, llpc − llc:

| Function | Δ | Cause (TODO lead) |
|---|---:|---|
| TSVC `s332` dbl / flt | +5,119M / +2,240M | YMM compare split into XMM halves, loop not rotated (item 14) |
| AMGmk `hypre_BoomerAMGSeqRelax` | +1,500M | row prologue reloads, `jmp`, copies (L9) |
| lencod `HadamardSAD8x8` | +876M | strided transposes scalarize `abs` and the sum (L1) |
| Linpack `main` | +760M | `daxpy` remainder setup and spills (L10) |
| AMGmk `hypre_CSRMatrixMatvec` | +750M | unfolded `movslq`, hoisted edge copies (L9) |
| TSVC `s331` | +640M | qword-to-dword mask narrowing (L2) |
| TSVC `s116` dbl | +457M | intervening store blocks load folding (item 8) |
| miniFE `sum_in_symm_elem_matrix` | +426M | `lower_bound` edge work before the branch (L8) |
| TSVC `s4114` | +400M | extra store pointer IV (L5) |
| TSVC `s292` | +376M | loads repeated after stores to another global (L6) |
| TSVC `s128` flt | +327M | lane-by-lane extract and store (L3) |
| SMG2000 `hypre_CyclicReduction` | +309M | reloads stored back unchanged (L16) |
| TSVC `s172` | +291M | exit test on an offset IV (L5) |
| TSVC `s235` | +234M | one pointer per row, no forwarding (L4, L7) |
| TSVC `s322` / `s211` | +213M each | store-to-load forwarding / count to zero (L7, L5) |
| TSVC `s1232` | +169M (+80.7%) | 12 row pointers (L4) |
| TSVC `s4117`, x86-64-v3 | +500M (+27.8%) | `i/2` recomputed, no recurrence (v3 lead) |
| lencod `FastFullPelBlockMotionSearch`, x86-64-v3 | +260M | invariant stored and reloaded in the loop (item 24) |
| mpeg2 `Reference_IDCT` | +7.7M (+134%) | strided `sitofp`, scalar FMAs (L1) |

Where llpc executes fewer: lencod `FastFullPelBlockMotionSearch` −683M,
TSVC `s122` −291M, `s128` dbl −255M, `s212`/`s241` −160M each, XSBench
`hash` −147M, `s127` −146M, lencod `SetupFastFullPelSearch` −106M, miniFE
`diffusionMatrix_symm` −103M, PENNANT `setCornerDiv` −54M. At x86-64-v3:
TSVC `s244` −480M, `s212`/`s241` −320M each, AMGmk `hypre_BoomerAMGSeqRelax`
−502M; lencod `FastFullPelBlockMotionSearch` changes sides (+260M).

## 2026-10-22: stores at eviction points and displaced edges together

The follow-ups to the entry below. `base` is main at `65662c8a`. Each
variant is a toggle of one scratch commit on it: `pm` offers a store at
each eviction point and displaced edge together (`598577b9` makes it the
default), `xc` restores clean or rematerializable victims behind a loop
exit at full weight, `pmxc` combines them. A first ledger on an earlier
scratch commit measured `df` (dormant victims' restores at full weight),
`xf` (every victim behind a loop exit at full weight), `rs` (the store of
a value waiting for the return divided by the distance) and a first
`pm`, which stored a callee-saved register on two branches that are not
exclusive in gobmk's `order_moves` (+44.6M). The final `pm` leaves out
needs that another need dominates and loses ties with the definition.
The branch compiles every module of the three sets to the same assembly
as the `pm` toggle. DynamoRIO counts with `-e ''`; sets as in the entry
below. The LLVM set now has 290 workloads after the exclusions: main's
selection changed, and CLAMR builds. Every workload has a profile in
every configuration.

| Set | base | df | xf | rs | pm | xc | pmxc |
|---|---:|---:|---:|---:|---:|---:|---:|
| SPEC/zstd, 15 workloads | 695.55G | 1.0012 | 1.0020 | 1.0046 | 1.0000 | 1.0019 | 1.0018 |
| function_bench, 39 workloads | 1159.52G | 1.0000 | 1.0018 | 1.0000 | 1.0000 | 1.0000 | 1.0000 |
| LLVM `--code-size all`, 290 workloads | 2343.16G | 0.9994 | 1.0000 | 0.9985 | 0.9994 | 0.9995 | 0.9988 |

`df`, `xf` and `rs` lose on SPEC/zstd. Their largest rises: `df`
`ZSTD_decompressSequences` +580M, `do_dfa_matchpat` +129M,
`order_moves` +78M; `xf` `ZSTD_compressBlock_opt2` +507M, `approxlib`
+432M, `assimilate_string` +188M, `do_dfa_matchpat` +146M; `rs`
`ZSTD_decompressSequences` +2.11G, `trymove` +439M, `fastlib` +429M.
`xc` loses on every SPEC/zstd workload (zstd `test` 1.0224, gobmk
1.0012), most in `ZSTD_compressBlock_opt2` (+688M), `approxlib` (+296M)
and `order_moves` (+155M), though it settles `s343` and
`hypre_BoomerAMGSeqRelax`; on the LLVM set 323 functions rise under it,
lua's `match` (+62M) the most.

`pm` per SPEC/zstd workload:

| Workload | base | pm |
|---|---:|---:|
| 403.gcc `train.integrate` | 3.01G | 0.9989 |
| 445.gobmk, 8 train inputs | 312.68G | 1.0000 |
| 456.hmmer `train.leng100` | 240.24G | 1.0000 |
| 462.libquantum `train.143_25` | 6.12G | 1.0000 |
| zstd `test` | 5.95G | 0.9999 |
| zstd `train` | 18.16G | 1.0000 |
| zstd `ref` | 52.31G | 1.0000 |
| zstd `decompress` | 57.07G | 1.0000 |

On SPEC/zstd 6 workloads are better and 8 worse, the worst gobmk's
`buzco` by 183k. 17 functions rise, by 2.19M together, against 4.68M of
falls. The 11 that rise by more than 1k:

| Program | Function | Change |
|---|---|---:|
| gobmk | `do_find_defense` | +882k |
| gobmk | `influence_callback` | +629k |
| gcc | `mark_set_1` | +628k |
| gcc | `invalidate` | +16k |
| gcc | `can_combine_p` | +12k |
| gcc | `calculate_dominance_info` | +6.6k |
| gcc | `find_reloads` | +3.7k |
| gcc | `find_dummy_reload` | +3.2k |
| zstd | `ZSTD_decompressSequencesSplitLitBuffer` | +2.7k |
| gcc | `record_address_regs` | +2.7k |
| gcc | `expand_call` | +1.7k |

In `do_find_defense` one store moves from a join onto two paths into it,
which changes the block layout; `influence_callback` stores a value on
two paths that both run more often than the static weights say. The gcc
rises are not diagnosed.

On function_bench no function changes.

On the LLVM set 16 workloads are better and 19 worse; lua gains 1.34%
(`luaV_execute` -1.22G, `luaD_precall` -83.6M, all of the latter's rise
in the entry below), Misc-C++ `ray` 1.22% (`Group::intersect` -112M),
sqlite3 0.44% (`sqlite3VdbeExec` -62M). 57 functions rise, by 8.8M
together, against 1.52G of falls. The 14 that rise by more than 20k:

| Program | Function | Change |
|---|---|---:|
| SciMark2 | `LU_factor` | +3.03M |
| fhourstones | `ab` | +2.44M |
| CrystalMk | `Crystal_Cholesky` | +2.00M |
| JM lencod | `BlockMotionSearch` | +273k |
| Obsequi | `score_and_get_first` | +273k |
| distray | `TraceLine` | +175k |
| SPASS | `st_EntryDeleteHelp` | +149k |
| sqlite3 | `balance_nonroot` | +83k |
| JM lencod | `writeMotionInfo2NAL` | +70k |
| miniGMG | `DoBufferCopy` | +56k |
| JM lencod | `computeBiPredSATD1` | +47k |
| sqlite3 | `sqlite3Insert` | +29k |
| JM lencod | `writeMBLayer` | +28k |
| JM lencod | `submacroblock_mode_decision` | +24k |

The complete lists, at a threshold of 0, are in the bench state under
`reports/fu2/{ext,func,llvm}_{pm,xc,pmxc}_worse_all.txt` and
`reports/fu/ext_{df,rs,xf}_worse_all.txt`.

## 2026-10-22: the two-part eviction cost as the default

`a1d17c43` makes tp6 of the entry below the allocator's default; the
old victim ranking stays as `--regalloc-experiment legacy-evict`.
`base` is main at `fd028740`, the base it was measured on; rebased onto
`9091ddee`, the commit is `4f90e66e`. The configurations are `base` and `new`
with `-e ''` and DynamoRIO counts, and the sets are those of the entry
below. Every SPEC/zstd and function_bench workload has a profile in
both configurations. The LLVM set again leaves out CLAMR (it does not
build), unix-smail (no profile), 7zip, RSBench, SimpleMOC and
`Misc/flops`. Per workload, `new` matches the entry's tp6 within 1000
instructions on all three sets, apart from RSBench and SimpleMOC (left
out, about 2M either way) and siod (2.1k).

| Workload | base | new |
|---|---:|---:|
| 403.gcc `train.integrate` | 3.02G | 0.997 |
| 445.gobmk, 8 train inputs | 315.4G | 0.991 |
| 456.hmmer `train.leng100` | 264.6G | 0.908 |
| 462.libquantum `train.143_25` | 7.29G | 0.957 |
| zstd `test` | 6.12G | 0.972 |
| zstd `train` | 18.68G | 0.973 |
| zstd `ref` | 53.71G | 0.974 |
| zstd `decompress` | 59.49G | 0.959 |
| SPEC/zstd, 15 workloads | 728.3G | 0.9562 |
| function_bench, 39 workloads | 1159.5G | 1.0000 |
| LLVM `--code-size all`, 338 workloads | 2357.6G | 0.9993 |

On SPEC/zstd every workload is better. 190 functions rise, by 0.45G
together, against 32.3G of falls. The 21 that rise by more than 1M:

| Program | Function | Change |
|---|---|---:|
| gobmk | `propose_edge_moves` | +122.3M (+2.2%) |
| gobmk | `do_find_defense` | +73.2M (+1.1%) |
| gobmk | `approxlib` | +63.3M (+0.6%) |
| gobmk | `matchpat_loop` | +51.6M (+0.9%) |
| zstd | `ZSTD_compressBlock_opt2` | +41.8M (+0.3%) |
| zstd | `ZSTD_buildSequencesStatistics` | +27.0M (+3.4%) |
| gobmk | `simple_ladder_defend` | +12.4M (+0.7%) |
| gobmk | `gg_sort` | +8.3M (+14.4%) |
| gobmk | `simple_ladder_attack` | +6.3M (+0.4%) |
| gobmk | `recognize_eye` | +5.9M (+0.6%) |
| gobmk | `edge_clamp_moves` | +5.8M (+0.5%) |
| zstd | `ZSTD_insertBt1` | +3.7M (+0.9%) |
| zstd | `ZSTD_compressBlock_fast` | +3.3M (+0.1%) |
| gobmk | `get_next_move_from_list` | +3.0M (+0.1%) |
| gobmk | `edge_block_moves` | +3.0M (+0.2%) |
| zstd | `FSE_readNCount_bmi2` | +2.5M (+1.2%) |
| gobmk | `originate_eye` | +2.2M (+0.4%) |
| gobmk | `compute_eyes_pessimistic` | +2.2M (+0.4%) |
| gobmk | `find_eye_dragons` | +1.9M (+8.6%) |
| gcc | `ggc_alloc` | +1.1M (+1.4%) |
| gcc | `cse_end_of_basic_block` | +1.1M (+11.5%) |

On function_bench no function rises; 36 workloads fall, by 7.3k
instructions in all.

On the LLVM set 108 workloads are better and 74 worse. 550 functions
rise, by 2.24G together, against 3.95G of falls. The 16 that rise by
more than 10M:

| Program | Function | Change |
|---|---|---:|
| AMGmk | `hypre_BoomerAMGSeqRelax` | +1000.0M (+4.3%) |
| huffbench | `compdecomp` | +300.0M (+0.4%) |
| TSVC Packing-dbl | `s343` | +135.3M (+13.1%) |
| TSVC Packing-flt | `s343` | +135.3M (+13.1%) |
| lua | `luaD_precall` | +83.6M (+1.3%) |
| paq8p | `contextModel2` | +75.5M (+0.3%) |
| minisat | `Solver::propagate` | +66.7M (+0.8%) |
| sim | `diff` | +50.2M (+2.3%) |
| sqlite3 | `patternCompare` | +43.7M (+1.6%) |
| sphereflake | `main` | +42.2M (+0.4%) |
| TSVC LinearDependence-flt | `s115` | +35.3M (+7.3%) |
| TSVC LinearDependence-dbl | `s115` | +33.7M (+5.3%) |
| spiff | `G_do_miller` | +22.1M (+1.3%) |
| nbench | `DoNumSortIteration` | +16.4M (+2.3%) |
| JM lencod | `computeSATD` | +16.4M (+2.7%) |
| nbench | `DoEmFloatIteration` | +13.2M (+4.9%) |

The complete lists, at a threshold of 0, are in the bench state under
`reports/rd/{ext,llvm}_worse_all.txt`. `SeqRelax` and `s343` are
explained in the entry below. lua, paq8p and minisat are not diagnosed
yet.

## 2026-10-21: evict-two-part, loop exits and the LLVM test suite

`evict-two-part` at `c4568d13` (tp5 of the entry below) on the LLVM test
suite, and **tp6**, the commit that adds this entry: the restores divide
by the distance in instructions, without the `LOOP_EXIT_PENALTY` that the
lookahead adds for each loop exit on the way to the next use. Setup as
in the second ledger below; tp6 ran as an option of a scratch commit
whose assembly for AMGmk's `hypre_CSRMatrixMatvec` and the gobmk, hmmer
and zstd modules matches the commit's. Every SPEC/zstd and function_bench workload has a
profile in every configuration; the LLVM set leaves out the same six
workloads as the second ledger. Each run's `base` matches the second
ledger's within 810 instructions per workload.

| Workload | base | tp5 | tp6 |
|---|---:|---:|---:|
| 403.gcc `train.integrate` | 3.02G | 0.997 | 0.997 |
| 445.gobmk, 8 train inputs | 315.4G | 0.993 | 0.991 |
| 456.hmmer `train.leng100` | 264.6G | 0.908 | 0.908 |
| 462.libquantum `train.143_25` | 7.29G | 0.957 | 0.957 |
| zstd `test` | 6.12G | 0.971 | 0.972 |
| zstd `train` | 18.68G | 0.972 | 0.973 |
| zstd `ref` | 53.71G | 0.973 | 0.974 |
| zstd `decompress` | 59.49G | 0.958 | 0.959 |
| SPEC/zstd, 15 workloads | 728.3G | 0.9568 | 0.9562 |
| function_bench, 39 workloads | 1159.5G | 1.0000 | 1.0000 |
| LLVM `--code-size all`, 338 workloads | 2357.6G | 0.9996 | 0.9993 |

tp5 with `carried-entry-store` comes to 1.0004 on the LLVM set; the
second ledger had `ed` at 0.9984, `edces` at 0.9981 and llc at 0.9956.
tp6 is better than base on 108 of the 338 workloads and worse on 74.

**tp5 on the LLVM set.** Rises of 3.27G against 4.25G of falls; the
largest are AMGmk's `hypre_CSRMatrixMatvec` (+1.0G, +6.3%) and
`hypre_BoomerAMGSeqRelax` (+1.0G, +4.3%), huffbench `compdecomp` (+300M,
+0.4%, with no change in stack accesses or moves), TSVC `s343` (+135M,
+13.1%, in both the float and the double build), lua `luaD_precall`
(+84M), paq8p `contextModel2` (+75M) and minisat `propagate` (+67M).
`edb` of the second ledger lost `s343` and `SeqRelax` alike.

In `hypre_CSRMatrixMatvec` the row start is stored and reloaded around
the remainder loop, 250M times each. The eviction that causes it is in
a cold block in front of the loop (weight 0.018), and every candidate's
next use is in the hot loop behind a loop exit: the lookahead puts each
exit at a million instructions, so the restores divide to nothing and
the candidates tie at their stores. The baseline turned out another
value there; tp5 picked the row start, read in the inner loop.

**tp6.** `hypre_CSRMatrixMatvec` executes exactly the baseline's
instructions. On SPEC/zstd, gobmk `do_dfa_matchpat`, the first version's
loss of +437M, falls to 143M below base, and the rises total 0.45G
against 32.3G of falls; `trymove` and `komaster_trymove` stay at the
baseline, P7Viterbi at 233.6G. The functions worse than base by more
than 20M:

| Function | Change | Stack accesses | Moves |
|---|---:|---:|---:|
| gobmk `propose_edge_moves` | +122M (+2.2%) | -78M | +148M |
| gobmk `do_find_defense` | +73M (+1.1%) | -13M | +70M |
| gobmk `approxlib` | +63M (+0.6%) | +76M | +19M |
| gobmk `matchpat_loop` | +52M (+0.9%) | +52M | -42M |
| zstd `ZSTD_compressBlock_opt2` | +42M (+0.3%) | -27M | +8M |
| zstd `ZSTD_buildSequencesStatistics` | +27M (+3.4%) | 0 | +27M |

On the LLVM set the rises total 2.24G against 3.95G of falls; those
worse than base by more than 30M:

| Function | Change | Stack accesses | Moves |
|---|---:|---:|---:|
| AMGmk `hypre_BoomerAMGSeqRelax` | +1.0G (+4.3%) | +500M | 0 |
| huffbench `compdecomp` | +300M (+0.4%) | 0 | 0 |
| TSVC `s343`, float and double each | +135M (+13.1%) | 0 | +7M |
| lua `luaD_precall` | +84M (+1.3%) | +139M | 0 |
| paq8p `contextModel2` | +75M (+0.3%) | +101M | -25M |
| minisat `Solver::propagate` | +67M (+0.8%) | +52M | +15M |
| sim `diff` | +50M (+2.3%) | +50M | 0 |
| sqlite3 `patternCompare` | +44M (+1.6%) | +21M | +15M |
| sphereflake `main` | +42M (+0.4%) | -9M | 0 |
| TSVC `s115`, float / double | +35M / +34M (+7.3% / +5.3%) | +6M / +5M | +20M / +21M |

Against tp5 the largest workload changes are Stanford Oscar (-3.1%),
AMGmk (-2.6%), sgefa (-1.4%), CrystalMk (+1.4%, still 0.8% below base)
and miniAMR (+0.9%).

## 2026-10-21: evict-two-part, revisions

Four revisions of `evict-two-part` after the first version, on SPEC
train/zstd and function_bench, setup as in the second ledger below (`ces`:
with `carried-entry-store`); the load average was 6 to 18, which DynamoRIO
counts do not see. Every workload has a profile in every configuration,
and each run's `base` matches the second ledger's within 260 instructions
per workload.

- **tp2**, `82cc84ba`: a rematerializable value read in a loop around the
  eviction pays its loop weight in full, and a value waiting for the
  return pays its save and its restores in full.
- **tp3**, `2011f498`: as tp2, but the value waiting for the return pays
  only its store, at the entry's weight, in full, and its restores per
  instruction of distance.
- **tp4**: tp3, and a value living through any loop around the eviction
  pays at least that loop's reads (`loop_read_weights`) in full. A
  scratch commit only.
- **tp5**, `c4568d13`: tp3 with the first version's rematerialization
  price, the loop weight divided by distance again.

tp3, tp4 and tp5 ran as options of a scratch commit; its assembly for
fannkuch and the gobmk, hmmer and zstd modules looked at matches that of
the commits named.

| Workload | base | tp | tp2 | tp2ces | tp3 | tp3ces | tp4 | tp5 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 403.gcc `train.integrate` | 3.02G | 0.996 | 1.001 | 1.001 | 1.001 | 1.001 | 1.000 | 0.997 |
| 445.gobmk, 8 train inputs | 315.4G | 0.992 | 0.999 | 1.000 | 0.995 | 0.996 | 0.996 | 0.993 |
| 456.hmmer `train.leng100` | 264.6G | 0.908 | 0.908 | 0.908 | 0.908 | 0.908 | 0.954 | 0.908 |
| 462.libquantum `train.143_25` | 7.29G | 0.957 | 0.957 | 0.957 | 0.957 | 0.957 | 0.956 | 0.957 |
| zstd `test` | 6.12G | 0.973 | 0.964 | 0.994 | 0.965 | 0.996 | 0.986 | 0.971 |
| zstd `train` | 18.68G | 0.976 | 0.976 | 0.993 | 0.970 | 0.986 | 0.995 | 0.972 |
| zstd `ref` | 53.71G | 0.982 | 0.979 | 0.989 | 0.971 | 0.980 | 1.009 | 0.973 |
| zstd `decompress` | 59.49G | 0.989 | 0.977 | 0.977 | 0.959 | 0.960 | 1.032 | 0.958 |
| SPEC/zstd, 15 workloads | 728.3G | 0.960 | 0.961 | 0.963 | 0.957 | 0.959 | 0.984 | 0.957 |
| function_bench, 39 workloads | 1159.5G | 1.0000 | 1.0010 | 1.0009 | 1.0000 | 0.9998 | 1.0001 | 1.0000 |

The SPEC/zstd totals to four places: tp 0.9598, tp2 0.9614, tp3 0.9573,
tp4 0.9840, tp5 0.9568.

**tp2**, each part switched off in turn on gobmk, hmmer and zstd.
Pricing the loop's rematerialization in full is a net loss of 0.71G
against tp2 without it (+1.14G of rises, -0.43G of falls): it gains in
zstd `ZSTD_compressBlock_opt2` (-192M),
`ZSTD_compressBlock_doubleFast_extDict_generic` (-122M) and
`HUF_decompress4X2_usingDTable_internal` (-65M), and loses in
`ZSTD_decompressSequences` (+292M), gobmk `order_moves` (+289M),
`ZSTD_compressBlock_fast_extDict_generic` (+183M) and `do_dfa_matchpat`
itself (+70M), where the global address is no longer recreated in the
innermost loop but the automaton pointer, the first argument, is evicted
there instead and reloaded 582M times on the back edge of the loop
around it. Pricing the return-waiting value's restores in full returns
`trymove` (-219M) and `DigitizeSequence` to the baseline, but costs gobmk
`do_play_move` +979M, zstd `ZSTD_RowFindBestMatch_noDict_5_4` +304M,
`assimilate_string` +285M, `propose_edge_moves` +220M, P7Viterbi +121M,
and fannkuch 1.4% and salsa20 0.2% on function_bench: such values then
rank on the plain scale, all others per instruction of distance, as
under `evict-density-body`.

**tp3** keeps `trymove` at the baseline without tp2's losses; against tp5 it
gains 0.49G in `opt2`, `doubleFast_extDict`, `HUF_decompress4X2` and
`lazy2_row` and loses 0.88G in `order_moves`, `fast_extDict`,
`doubleFast`, `do_dfa_matchpat`, `compute_connection_distances` and
`make_domains`.

**tp4** keeps the automaton pointer, but loses most of tp3's gain: zstd
`HUF_decompress4X2_usingDTable_internal` +1.47G (+18.7%),
`HUF_decompress4X1_usingDTable_internal` +433M,
`ZSTD_compressBlock_fast_extDict_generic` +497M, `ZSTD_encodeSequences`
+249M, and hmmer at 0.954 of base. Not a candidate.

**tp5** is the best variant measured: better than base on all 15
SPEC/zstd workloads and than `edces`'s 0.959 in the second ledger, and
nothing on function_bench gets worse. P7Viterbi executes 233.6G (base
257.9G, llc 236.2G), `ZSTD_decompressSequences` 0.935 of base, gobmk
`do_play_move` 0.976; `trymove` and `komaster_trymove` execute exactly
the baseline's instructions. Its rises total 0.88G against 32.3G of
falls; the functions worse by more than 20M:

| Function | Change | Stack accesses | Moves |
|---|---:|---:|---:|
| gobmk `do_dfa_matchpat` | +437M (+2.4%) | -132M | -74M |
| gobmk `propose_edge_moves` | +122M (+2.2%) | -78M | +148M |
| gobmk `do_find_defense` | +73M (+1.1%) | -13M | +70M |
| gobmk `approxlib` | +63M (+0.6%) | +76M | +19M |
| gobmk `matchpat_loop` | +52M (+0.9%) | +52M | -42M |
| zstd `ZSTD_compressBlock_opt2` | +42M (+0.3%) | -28M | +8M |
| zstd `ZSTD_buildSequencesStatistics` | +27M (+3.4%) | 0 | +27M |

`do_dfa_matchpat` is the first version's loss: the global address
recreated in the innermost loop.
tp5 on the LLVM test suite, and its revision tp6: the entry above.

## 2026-10-21: evict-two-part, first version

`evict-two-part` as first committed (`d27423b1`, on main `a44ca54f`):
victims rank by their store in full plus their restores per instruction
of distance, rematerialization divided by distance like the restores.
Configurations `base`, `tp` and `tpces` (with `carried-entry-store`),
SPEC train/zstd and function_bench, setup and load as in the second
ledger below. All workloads have a profile in every configuration, and
`base` reproduces the second ledger's base counts exactly on every
workload, so the two ledgers compare directly.

| Workload | base | ed | edces | tp | tpces | llc |
|---|---:|---:|---:|---:|---:|---:|
| 403.gcc `train.integrate` | 3.02G | 1.001 | 1.001 | 0.996 | 0.997 | 0.986 |
| 445.gobmk, 8 train inputs | 315.4G | 0.996 | 0.996 | 0.992 | 0.993 | 0.971 |
| 456.hmmer `train.leng100` | 264.6G | 0.923 | 0.907 | 0.908 | 0.907 | 0.917 |
| 462.libquantum `train.143_25` | 7.29G | 0.955 | 0.955 | 0.957 | 0.957 | 0.928 |
| zstd `test` | 6.12G | 0.988 | 0.983 | 0.973 | 0.987 | 0.969 |
| zstd `train` | 18.68G | 0.983 | 0.981 | 0.976 | 0.984 | 0.950 |
| zstd `ref` | 53.71G | 0.980 | 0.979 | 0.982 | 0.986 | 0.952 |
| zstd `decompress` | 59.49G | 0.957 | 0.957 | 0.989 | 0.989 | 0.911 |
| SPEC/zstd, 15 workloads | 728.3G | 0.964 | 0.959 | 0.960 | 0.960 | 0.944 |
| function_bench, 39 workloads | 1159.5G | 1.0000 | 0.9997 | 1.0000 | 0.9998 | 1.1410 |

tp is better than base on all 15 SPEC/zstd workloads, and on gobmk and
403.gcc better than ed: `komaster_trymove` and `fastlib` lose nothing.
Its rises total 0.84G against ed's 1.40G. It keeps less of ed's zstd
decoder gain, and `carried-entry-store` adds nothing to it.

Its losses: gobmk `do_dfa_matchpat` +437M (+2.4%), with fewer stack
accesses and moves but 578M more `lea`: a global address is recreated in
the innermost loop, because its loop rematerialization weight was divided
by the distance as well. `trymove` +219M (+6.6%, half of ed's): a third
callee-saved register saved and restored on the path through
`do_trymove`'s success, priced at the cold block that evicted it although
every path to the return needs its slot. `matchpat_loop` +52M, zstd
`ZSTD_compressBlock_opt2` +42M (+507M under tpces),
`ZSTD_buildSequencesStatistics` +27M. On function_bench tpces costs
`nsieve` and `spectral_multiply` 0.1%.

The revision `82cc84ba` prices both in full; the entry above measures
it and what followed.

## 2026-10-21: spill-choice experiments, second ledger

The same experiments with full coverage and the two later variants, as
llpc configurations of one snapshot, `47ca4135` on main `a44ca54f`:
`base`, `rw` (`loop-read-weight`), `ed` (`evict-density`), `edl`
(`evict-density-loop`), `edb` (`evict-density-body`), `edces`
(`evict-density` with `carried-entry-store`), and llc. DynamoRIO
instruction counts (`-e '' --profile-summary`), IR from clang 21.1.8 `-O3
-march=native`, i5-1340P at a load average of about 2.5 on 16 CPUs.

**Coverage.** All 15 SPEC/zstd workloads and all 39 function_bench
workloads have a profile in every configuration. Of the 344 workloads of
the LLVM `--code-size all` set, CLAMR does not build under any llpc
configuration, base included (an `IndexError` in llpc), and unix-smail
gives no DynamoRIO profile in any configuration, llc included. Four more
are left out of every comparison below because their work is not fixed:
7zip, RSBench and SimpleMOC (host, clock and `time(NULL)` seeds) and
Misc/flops (work calibrated to `gettimeofday`); their raw counts stay in
the report. TimberWolfMC passes, but its test only prints its usage, so
its placement code is unexecuted. That leaves 338 LLVM workloads.

**Totals**, executed instructions of the program's own code, ratio to base:

| Workload | base | rw | ed | edl | edb | edces | llc |
|---|---:|---:|---:|---:|---:|---:|---:|
| 403.gcc `train.integrate` | 3.02G | 0.998 | 1.001 | 1.001 | 1.002 | 1.001 | 0.986 |
| 445.gobmk `train.arb` | 17.64G | 0.999 | 0.996 | 0.999 | 1.000 | 0.996 | 0.971 |
| 445.gobmk `train.arend` | 176.0G | 1.000 | 0.996 | 0.998 | 1.000 | 0.996 | 0.970 |
| 445.gobmk `train.arion` | 25.86G | 1.000 | 0.996 | 0.998 | 1.000 | 0.996 | 0.970 |
| 445.gobmk `train.atari_atari` | 4.76G | 0.999 | 0.996 | 0.999 | 1.000 | 0.996 | 0.971 |
| 445.gobmk `train.blunder` | 3.23G | 0.999 | 0.998 | 1.000 | 1.000 | 0.998 | 0.962 |
| 445.gobmk `train.buzco` | 39.45G | 1.000 | 0.995 | 0.998 | 1.000 | 0.996 | 0.973 |
| 445.gobmk `train.nicklas2` | 12.94G | 0.999 | 0.996 | 0.999 | 1.000 | 0.996 | 0.976 |
| 445.gobmk `train.nicklas4` | 35.49G | 1.000 | 0.996 | 0.999 | 1.001 | 0.997 | 0.973 |
| 456.hmmer `train.leng100` | 264.6G | 0.924 | 0.923 | 0.923 | 0.923 | 0.907 | 0.917 |
| 462.libquantum `train.143_25` | 7.29G | 0.961 | 0.955 | 0.955 | 0.955 | 0.955 | 0.928 |
| zstd `test` | 6.12G | 1.014 | 0.988 | 1.006 | 0.995 | 0.983 | 0.969 |
| zstd `train` | 18.68G | 1.020 | 0.983 | 0.997 | 0.992 | 0.981 | 0.950 |
| zstd `ref` | 53.71G | 1.035 | 0.980 | 0.996 | 0.990 | 0.979 | 0.952 |
| zstd `decompress` | 59.49G | 1.089 | 0.957 | 0.981 | 0.969 | 0.957 | 0.911 |
| SPEC/zstd, 15 workloads | 728.3G | 0.982 | 0.964 | 0.969 | 0.968 | 0.959 | 0.944 |
| function_bench, 39 workloads | 1159.5G | 1.0001 | 1.0000 | 1.0000 | 1.0040 | 0.9997 | 1.1410 |
| LLVM `--code-size all`, 338 workloads | 2357.6G | 1.0018 | 0.9984 | 0.9992 | 1.0012 | 0.9981 | 0.9956 |

**hmmer.** `P7Viterbi` executes 257.9G instructions in base, 237.5G under
ed, 233.5G under edces and 236.2G with llc; its stack accesses fall from
57.7G to 41.3G under ed and 37.4G under edces (llc 36.7G). The row
pointer and the other values reloaded before each use are no longer the
first victims, and with `carried-entry-store` the carried argument that
the inner loop gives up is stored on the edges into the loop instead of
in it: statically, the two innermost loops have one stack store and one
reload fewer.

**Where ed and edces lose** (functions worse by more than 5M on SPEC/zstd
or 20M on the LLVM set, summed over a program's inputs; every one has a
changed body):

- gobmk `trymove` +439M (+13.3%), all `(%rsp)` traffic: the callee-saved
  entry values are saved on the entry path, now measured with `arend`.
  `komaster_trymove` +269M (+5.8%: 182M fewer stack accesses, 187M more
  moves), `fastlib` +264M (+1.4%), `matchpat_loop` +47M,
  `special_rescue_moves` +17M. `order_moves` gains (-0.35%).
- zstd `ZSTD_compressBlock_opt2` +223M (+1.5%) under ed, +73M under edces;
  `ZSTD_encodeSequences` +50M; `ZSTD_insertBt1` +12M.
- Lua's `luaV_execute` +652M (+1.2%: 1.75G more stack accesses, 0.98G
  fewer moves) and `luaD_precall` +84M, under both.
- sphereflake's `main` +503M (+4.3%) as in the first ledger: its rare-path
  header arguments are not carried, so `carried-entry-store` does not
  apply. sim's `diff` +86M (+3.9%), linpack-pc `main` +30M under edces.
- flops-5 `main` +104M (+2.7%) under ed only: edces turns it into a gain.

**Where they gain:** `P7Viterbi` above; `ZSTD_decompressSequences` -7.0%
under edces (-3.10G); enc-3des `des3_crypt` -16.2% (the table base stays
in a register instead of an `lea` before every access, for six pushes);
paq8p `ContextMap::mix1` -1.6%; SciMark2 `LU_factor` -3.2%; IRSmk
`rmatmult3` -8.1%; perlin `main` -4.4%; gobmk `do_play_move` -2.5%;
libquantum `quantum_toffoli` -5.2%.

**Marginal ledgers.** Adding `carried-entry-store` to ed (edces against
ed) saves 4.26G and costs 0.16G on SPEC/zstd, with four functions worse
(gobmk `compute_connection_distances` +95M, zstd
`ZSTD_RowFindBestMatch_noDict_5_4` +40M, gobmk `originate_eye` +15M,
`do_find_defense` +7M), and on the LLVM set saves 0.97G against 0.11G
(paq8p `contextModel2` +34M, linpack-pc `main` +32M). On function_bench
it only gains (fannkuch -0.5%).

edl, density inside loops only, leaves gobmk's `trymove`,
`komaster_trymove` and `fastlib` and Lua as they are, but gives back
1.81G of ed's `ZSTD_decompressSequences` gain and 0.80G of `do_play_move`,
so it saves less than ed on every program but 403.gcc and hmmer, where
the two are even.

edb, plain cost for values that only wait for the return, also leaves
`trymove` alone but loses where base and ed agree: function_bench's
`nsieve` +1.8%, `salsa20` +1.1% and `fannkuch` +1.4%, gobmk's
`incremental_order_moves` +2.4% and `assimilate_string` +2.3%. It ranks
those values by their plain cost and all others by cost per distance,
two scales that do not compare.

**rw** alone again loses: `ZSTD_decompressSequences` +14.6%, FreeBench
fourinarow's `value` +56.7% (1.16G more stack accesses), Lua
`luaV_execute` +1.9%, flops-5/6/8 `main` +18% to +22%, sim's `small_pass`
+5.9%, miniGMG `smooth` +10.3%. Its 7.6% on hmmer is no more than ed's.

Reports: `reports/ra2/{ext,func,llvm}.json` and the per-function rows
`*_dyn.json` in the benchmark state.

## 2026-10-21: spill-choice experiments, first ledger

The default-off allocator experiments of doc/regalloc_ideas.md, measured
with DynamoRIO instruction counts (`-e '' --profile-summary`), each as an
llpc configuration of one snapshot: `f81fd37d` on main `4e15b959`, before
the read counting was settled and before `carried-entry-store`,
`evict-density-body` and `evict-density-loop` existed. Configurations:
`base` (no experiment), `rw` (`loop-read-weight`), `ed` (`evict-density`),
`both` (the two), and llc. IR from clang 21.1.8 `-O3 -march=native`;
i5-1340P under other agents' load (load average 10 to 50 on 16 CPUs).

**Coverage.** Every workload passed its output check where it ran. Ten
SPEC/zstd runs gave no profile, nine at DynamoRIO's one-hour limit under
load and one (gobmk `arend` for base) at the native time limit before
profiling: hmmer `leng100` for base and rw; gobmk `arend` for base, rw and
ed; gobmk `buzco` for both and `nicklas4` for ed; zstd `train` for both,
`ref` and `decompress` for rw. These certify nothing for their
configuration; the totals below leave each such workload out of the
comparisons it is missing from. function_bench (39 workloads) and the LLVM
default set (145) are complete.

**Totals**, executed instructions of the program's own code, ratio to base:

| Workload | base | rw | ed | both | llc |
|---|---:|---:|---:|---:|---:|
| 403.gcc `train.integrate` | 3.020G | 0.998 | 1.001 | 0.999 | 0.986 |
| 445.gobmk `train.arb` | 17.61G | 1.001 | 0.997 | 0.997 | 0.972 |
| 445.gobmk `train.arion` | 25.84G | 1.001 | 0.996 | 0.997 | 0.971 |
| 445.gobmk `train.atari_atari` | 4.751G | 1.001 | 0.997 | 0.997 | 0.972 |
| 445.gobmk `train.blunder` | 3.227G | 1.001 | 0.999 | 0.999 | 0.963 |
| 445.gobmk `train.buzco` | 39.43G | 1.001 | 0.996 | - | 0.973 |
| 445.gobmk `train.nicklas2` | 12.92G | 1.001 | 0.997 | 0.997 | 0.977 |
| 445.gobmk `train.nicklas4` | 35.47G | 1.001 | - | 0.998 | 0.974 |
| 456.hmmer `train.leng100` | - | - | 244.1G | 244.3G | 242.5G |
| 462.libquantum `train.143_25` | 7.291G | 0.961 | 0.955 | 0.955 | 0.927 |
| zstd `test` | 6.124G | 1.014 | 0.988 | 0.986 | 0.969 |
| zstd `train` | 18.68G | 1.021 | 0.983 | - | 0.950 |
| zstd `ref` | 53.71G | - | 0.979 | 0.981 | 0.952 |
| zstd `decompress` | 59.49G | - | 0.957 | 0.968 | 0.911 |
| function_bench, 39 workloads | 1159.5G | 1.0001 | 1.0000 | 1.0001 | 1.1410 |
| LLVM default set, 145 workloads | 1127.1G | 1.0021 | 1.0001 | 1.0002 | 1.0158 |

Over the twelve SPEC/zstd programs both base and ed profiled, ed executes
4.75G fewer instructions (-1.9%): 3.59G fewer `(%rsp)` loads, 0.49G fewer
`(%rsp)` stores and 1.25G fewer moves, against 0.34G more direct jumps.
The function kernels compile to the same code under ed: none has the
pressure. On the LLVM set ed is neutral (27 workloads better, 24 worse).

**Where ed loses** (functions over 1M instructions worse, summed over a
program's inputs; 20 on SPEC/zstd, together +0.65G against -5.40G of
gains):

- zstd `ZSTD_compressBlock_opt2` +223M (+1.5%), more moves and stack
  traffic; `ZSTD_encodeSequences` +50M; `ZSTD_insertBt1` +12M.
- gobmk `trymove` +117M (+13%), all of it `(%rsp)` traffic: two
  callee-saved registers saved on the entry path and restored on the early
  returns. The caller's values in them wait only for the return, so their
  cost per distance is tiny and they are evicted first.
  `komaster_trymove` +83M (+5.8%), `fastlib` +92M (+1.5%, with 173M fewer
  stack accesses but more other work), `matchpat_loop` +30M.
- 403.gcc `reload_cse_simplify_operands`, `mark_used_regs`, `ggc_alloc`,
  1.1-1.5M each; their code changes under ed, so these are no layout
  effect.
- LLVM set: sphereflake's `main` +503M (+4.3%, +725M stack accesses). Two
  arguments of an inner loop header, a running best hit that a rare path
  updates and stores, become victims for their distant next use; their
  slots hold their values on every path, but the allocator does not know
  it and stores them at the eviction, every round. flops-5 `main` +104M
  (+2.7%). flops `main` +63M is no evidence: Misc/flops doubles its work
  until `gettimeofday` reports its time limit, so its count measures how
  much work fit; flops-1 to flops-8 do fixed work.

**Where ed gains:** `ZSTD_decompressSequences` -6.5% to -6.8% on every
zstd input (-2.28G on `decompress`, -1.74G `(%rsp)`): the three table
bases stay in registers and the decoded fields are spilled, as llc does.
`HUF_decompress4X1_usingDTable_internal` -3.2%, `ZSTD_btGetAllMatches`
-4.0% to -4.5%, libquantum `quantum_toffoli` -4.9% and `quantum_cnot`
-8.3%, gobmk `do_play_move` -2.4% and `accumulate_influence` -5.0%.
Statically, ed takes P7Viterbi from 103 to 93 `(%rsp)` accesses and its
inner loop's hot path from about ten stack reloads per round to four.

**rw** loses on its own: `ZSTD_decompressSequences` +335M (+14.8%), whose
loop fields lose their registers to invariants weighted by all their reads,
`ZSTD_compressBlock_opt2` +195M, gobmk `do_dfa_matchpat` +94M, and on the
LLVM set flops-5/6/8 `main` +18% to +22% (TODO.md item 24's loops: every
XMM invariant is priced at all of its reads, and the values the hot loop
computes become the victims). Combined with ed (`both`) it saves 1.6% on
the programs both profiled, less than ed alone.

**Tests.** With rw as the default the test suite's expectations are
unchanged. With ed, `regalloc_loop_dormant_exchange.mi` gets worse (two
header arguments stored and reloaded every round where the baseline folded
two reads into `xor`) and `dynamic_stack_arguments_asm.mi` changes, neutral
to better.

**Value-flow check.** All 57 hmmer units pass `--check-regalloc` under
base, rw, ed, `carried-entry-store` and all three, with codex_2's checker
fixes `69f3d136` and `f6c4bca9` cherry-picked onto `46c51b3c` for this check
only.

## 2026-10-21: compile-time flow propagation, bounded investigation

Branch `codex_3_compile_time`: `853240f8` initializes backward flow in CFG
postorder; `dba20887` separately fixes identity-order dependence in LLVM
LoopSimplify. Both are based on main `6bb13e1f`. Initial profiling measured
`fd028740` against the original flow candidate `2c485f5c`; those frozen
artifacts are retained. The final gate applies the determinism fix to both
sides, as described below. No allocator cost or victim heuristic changed.

The performance investigation stopped after this small fix. Validation then
exposed an independent identity-order defect, diagnosed and fixed during the
separately authorized bounded follow-up below.

Cached IR and original manifests are listed in
`~/llparse_compile_time_codex3/evidence/units.json`: GCC 155 units, HMMER 57,
gobmk 67, zstd 27, plus the LLVM tramp3d unit. GCC's ordered `inputs.json`
and each IR `source_filename` identify `insn-recog.c` as `85.ll`, `reload1.c`
as `116.ll`, and `calls.c` as `21.ll`. No input was regenerated or edited.

Per-pass hooks around normal `cg_test.py` compilation record process CPU
seconds and wall seconds, separately from the after-pass hooks. The latter
are mostly the default MIR verification. Whole-unit totals include parsing
and output, but exclude Python imports; pass logging adds a little overhead.
The machine is an Intel Core i5-1340P with 16 logical CPUs, Linux
7.3.0-rc2; Python is CPython 3.14.2. Each side has one complete run per unit,
with two compiler workers per side. Other agents ran builds and tests, and this task's
full tests overlapped the queues too. Bounded sampling overlapped the initial
queues only. Load was high and variable (the final receipt range is recorded
below). These are loaded-machine CPU observations, not quiet wall-time
speedup claims. Changing contention/frequency also moves unchanged passes. Deterministic
propagation counts are the strongest evidence for the algorithmic improvement.

The timing and final assembly gate compare `0107a0c4` (main `6bb13e1f`
plus the predecessor-order fix) with `dba20887` (the same tree plus the
postorder flow change). Their compiler difference is only `regalloc/flow.py`.
The five slowest baseline units and the requested `calls.c` follow; seconds:

| Unit | Before CPU | After CPU | Before wall | After wall |
|---|---:|---:|---:|---:|
| llvm `tramp3d-v4.cpp` | 586.76 | 521.35 | 588.82 | 523.30 |
| gcc `insn-recog.c` | 236.62 | 172.59 | 237.72 | 173.33 |
| gcc `reload1.c` | 171.44 | 89.56 | 171.99 | 89.93 |
| zstd `zstd_lazy.c` | 152.18 | 127.73 | 152.77 | 128.17 |
| gcc `insn-attrtab.c` | 96.38 | 59.07 | 96.73 | 59.27 |
| gcc `calls.c` | 30.96 | 15.45 | 31.03 | 15.49 |

Selected pass CPU seconds; each cell is before / after. Complete per-pass
and per-function records are in `baseline_stable/*.passes.jsonl` and
`after_stable/*.passes.jsonl` under the artifact directory:

| Unit | Allocation | Verification hooks | Scheduling | Strength reduction |
|---|---:|---:|---:|---:|
| llvm `tramp3d-v4.cpp` | 255.44 / 106.12 | 175.67 / 218.85 | 43.50 / 59.12 | 36.90 / 45.52 |
| gcc `insn-recog.c` | 104.84 / 35.59 | 89.60 / 92.01 | 16.25 / 18.91 | 0.05 / 0.05 |
| gcc `reload1.c` | 137.52 / 35.21 | 17.01 / 28.44 | 5.09 / 7.86 | 3.28 / 4.77 |
| zstd `zstd_lazy.c` | 73.73 / 33.35 | 42.56 / 50.09 | 10.61 / 13.07 | 9.58 / 11.36 |
| gcc `insn-attrtab.c` | 22.70 / 9.70 | 49.32 / 33.17 | 9.87 / 5.97 | 0.04 / 0.03 |
| gcc `calls.c` | 25.37 / 5.55 | 3.23 / 5.82 | 0.73 / 1.43 | 0.28 / 0.47 |

Receipt load averages ranged from 3.33 to 11.45.
Unchanged passes also vary; use the raw CPU tables and deterministic block
visit counts, not wall-time ratios, to assess this change.

The initial `fd028740` scoped cProfile of GCC `recog_16` makes the cause explicit:
5,914 blocks required 75,099 `_summarize` calls with the old initial order.
The postorder version needs 5,914, one per block. Its final assembly is
byte-identical. In the full recognizer unit's unprofiled pass logs,
`recog_16` allocation took 35.37 CPU seconds before and 10.24 in the first
candidate trial. These scoped numbers are distinct from the frozen complete
unit runs above. The cProfile run itself took 372.53 profiler seconds and
recorded 444,850,411 calls; its overhead makes it unsuitable as a normal
compile-time measurement. `compute_flow` accounted for 140.61 cumulative
seconds, including 75,099 `_exit` calls and repeated summary/dataclass
replacement. No memoization or changed summary representation was needed.

Bounded py-spy windows sampled the expensive functions of tramp3d,
`reload1.c`, `calls.c`, `zstd_lazy.c`, and `insn-attrtab.c`, in addition to
the recognizer profile. Once the whole-unit ranking exposed gobmk's
`readconnect.c`, a further bounded window sampled
`compute_connection_distances`, completing hotspot sampling of the slowest
units. They corroborate repeated `compute_flow`
propagation in `reload`, the early calls-unit functions, a zstd lazy match
finder and `CanonicalCentering<3>`. The attrtab window is more dominated by
verification. Each window is at most 90 seconds at 10 Hz, so it is hotspot
evidence, not a whole-unit time distribution. An initial short reload
helper sample was replaced by a `reload` sample. A first recognizer
cProfile attempt stopped profiling after its first emitted function because
`dump_stats` disables profiling; it was interrupted and preserved as
incomplete, then the helper was corrected before the valid `recog_16` run.

Other costs were deliberately left alone:

- Gobmk `compute_connection_distances` spends 154.34 baseline CPU seconds
  in strength reduction on `fd028740`. Its sample has 876 of 892 valid stacks
  there (7 sampling errors), mostly recurrence description, `_warm_up`, phi
  merges and `linear` expression normalization, before formula selection.
  `_merge` invalidates provisional descriptions after analysing a phi:
  retaining these cache entries without proving cycle handling could change
  answers. No recurrence-cache or canonicalization change was attempted.
- `ir.verify.check_op_operand` and MIR's operand check scan `value.uses`
  lists for membership. Repeating this over high-fanout values is quadratic
  in their use count, and both layers do work. Verification is enabled on
  the normal driver path; it was not disabled or weakened for this change.
  A reusable membership index would need explicit mutation/lifetime rules.
- Register-pressure matching (`analysis/register_pressure.py::_match_count`)
  and repeated verifier contexts are visible in samples. Neither was shown
  to admit an equally small, obviously safe fix in this timebox.
- Parsing, scheduling and strength reduction remain material for some
  units. Sparse SSA liveness was not the dominant finding, and the old
  tramp3d edge-hoisting diagnosis was not assumed to describe current code.

The first byte gate exposed a separate determinism defect:

- The original gate compiled every unit successfully: 306 of 307 assemblies
  matched, and `zstd-19` (`zstd_ldm.c`) differed in `ZSTD_ldm_gear_feed`.
  This was a failed strict gate, not an accepted exception.
- Three whole-unit repeats per compiler reproduced the respective variants;
  three isolated-function repeats per compiler all matched. Comparing both
  flow orders in one process found equal entry, exit and suffix summaries
  throughout all 9 functions of the unit. The candidate then emitted the
  baseline variant, pointing to Python allocation-history sensitivity.
- Allocation traces showed different CFGs at allocator entry. Per-pass
  captures placed the first difference immediately after LLVM strength
  reduction. `isel.loop_simplify._split_predecessors` converted an ordered
  predecessor list to `set`, then rewired terminators by iterating it.
  `BasicBlock.predecessors()` follows the resulting use-list order; LCSSA
  inherits that order for phi operands, and LSR splits a different incoming
  critical edge. This is upstream of MIR and register allocation.
- `dba20887` uses ordered deduplication (`dict.fromkeys`). The reduced LLVM
  shared-exit fixture forces adversarial block hashes and checks predecessor
  and LCSSA input order. It fails with the original set iteration and passes
  with the fix. The full zstd unit then matches for both flow traversals.
  The original mismatch, repeats, pass captures and split-order traces remain
  under `~/llparse_compile_time_codex3/{profiles,reports}/ldm-*`.

Validation and reproducibility:

- The fresh gate on `0107a0c4` versus `dba20887` compiles all 307 units and
  matches every assembly byte: GCC 155, HMMER 57, gobmk 67, zstd 27 and
  tramp3d 1. No assembly differences or compilation failures remain in this
  comparison. It compares full files without normalization.
- `reports/assembly-gate-stable.json` is the authoritative final report.
  `evidence/compare_results.py` validates source hashes, successful final
  receipts, ordinary driver flags, absence of cProfile overhead and assembly
  hashes. Run it on `baseline_stable/`, `after_stable/`, `evidence/units.json`
  and the report path, under `~/llparse_compile_time_codex3`; its README
  gives the artifact layout. Opportunistic queue comparisons made before the
  other side completed a unit are provisional, not final failures or passes.
- Existing flow fixtures produced equal entry, exit and suffix summaries
  under both orders: 13 direct comparisons across 23 passing tests. The
  focused allocation tests passed (96). No expectation was changed for the
  flow optimization. LoopSimplify/strength-reduction tests passed (31), and
  the new order test was separately confirmed to fail against the old code.
- `scripts/lint.sh` passed on the rebased branch. The full
  `scripts/test.sh` run passed: 8,450 passed and 327 skipped. Both fixes
  were present, and the full run required the prysk tests to execute.

Recommendation: integrate the separate predecessor-order fix and the small
flow traversal correction together. The latter reaches the same summaries
with fewer revisits; the former prevents a pre-existing address-order choice
from changing generated code. Verification stays enabled. Recurrence
construction, verifier membership scans and pressure matching are deferred;
no further optimization was attempted in this bounded investigation.

## 2026-10-21: unread loads removed after vector legalization

Branch `claude_3_dead_lanes`, measured as `7dff0686` over main `fd028740`
and rebased onto `aed81121` as `f0b92a40` (`remove_unread_loads()`,
doc/vector_legalization.md "Unread pieces").
DynamoRIO, whole process, `--profiler dynamorio -e '' --core any`,
462.libquantum train from `bench_suites/spec2006redist` with
`--march native` (host clang 21.1.8), `-c base=llpc:<fd028740> -c
new=llpc:<7dff0686> -c llc`:

| Function | base | new | new - base | llc |
|---|---:|---:|---:|---:|
| quantum_toffoli | 4,846,814,473 | 4,176,921,729 | -669,892,744 (-13.8%) | 3,949,375,400 |
| quantum_cnot | 1,040,162,058 | 866,659,034 | -173,503,024 (-16.7%) | 1,473,429,295 |
| quantum_swaptheleads_omuln_controlled | 88,926,955 | 77,131,915 | -11,795,040 (-13.3%) | 72,890,089 |
| libquantum train, all | 7,291,496,559 | 6,436,305,751 | -855,190,808 (-11.7%) | 6,762,668,264 |

All of the difference is loads, none of them stack accesses
(`bench_diff.py dynamic`: `other_load`). The loop vectorizer's interleaved loads read the state field of
16-byte records as the even lanes of `<8 x i64>`; their compares unroll,
and the odd lanes' scalar loads, 16 per iteration of `quantum_toffoli`,
had no reader. llpc now executes 4.8% fewer instructions than llc in
libquantum; `quantum_toffoli` still runs 5.8% more, as all its 16 loads go
to the top of the loop, with four spills. No wall time was measured (load
average 16 to 25 from other agents' jobs).

Statically, over the 334 benchmark IR files of the entry below (CLAMR's
`PowerParser` fails on main as well), 38 functions change, 161
instructions fewer in all, and only `Reference_IDCT` grows (+1, a
`vxorps` of another schedule):

- 19 functions, 15 of them JM's (`read_one_macroblock` -6,
  `SetModesAndRefframeForBlocks` -5, ...): a load whose other reader was
  dead now folds into its extension, `movslq (mem)` instead of `movl` and
  `movslq`.
- `printPerformanceResults` (CoMD) -14 and Bullet's
  `btQuantizedBvh::calcSplittingAxis` -12 and `sortAndCalcSplittingIndex`
  -6: unread scalar loads of split vector loads.
- sqlite3's `checkList` -12: four byte loads, unread in part, now combine
  into one `movbe`.
- JM's `computeBiPredSATD1` -14, `update_offset_params` -11 and others:
  unread loads with the address arithmetic and moves that only they used.

## 2026-10-21: LLVM benchmarking-only selection audit

Selection policy `0530c310` on main `f8f4da6b`, audited using
llvm-test-suite `4eee8855ad0dcf5683cb11822314401ea7ea1617` and the full
`SingleSource/Benchmarks;MultiSource` CMake configuration. A second configuration
with `TEST_SUITE_BENCHMARKING_ONLY=ON` supplied the eligible source/target
inventory; no manually copied upstream exclusion list drives selection.

| Set | Previous default | Suitable default |
| --- | ---: | ---: |
| small | 145 | 126 |
| medium | 199 | 164 |
| all | 344 | 290 |

Upstream excludes 45 previously selected workloads, including both wc inputs.
An additional 9 are marked with TOML reasons: RSBench and SimpleMOC seed work
from the clock; 7zip's benchmark mode depends on host defaults and time
calibration; Misc/flops calibrates its iteration count; lowercase and both
nestedloop/objinst versions lose their intended workload under clang.
`--include-unsuitable --code-size all` restores all 347 catalog entries,
including the 3 previously skipped library/input-dominated variants.
The complete program groups and policy are in `doc/bench.md`.

Short-workload review retained gesummv, hbd and employ as untimed workloads.
The saved `base` executable summaries from claude_2's allocator ledger report
158,524, 443,336 and 507,777 main-image executed instructions respectively;
these are useful work, not merely process startup. Three cheap native runs of
each saved executable, with private copies of its saved runtime data, all
exited zero. Median launch-to-exit wall times were approximately 4 ms, 7 ms
and 16 ms respectively. These unpinned observations ran alongside tests and
include process/pipe overhead: they identify timing-review candidates, not
compiler speed comparisons. The five folded-workload main-image counts were
only 74–570 instructions. None of these checks changed the preserved ledger.

XSBench's configured `VERIFICATION` uses a fixed seed, and nbench's suite
stopwatch is stubbed with fixed iteration counts, so neither was excluded
based on its original source comments. PAQ8p's fork does fixed compression
work before its waiting parent decompresses/checks. Deterministic file writers
remain eligible with private runtime data; unix-smail is excluded upstream.
The companion inventory and opt-in CLI were checked with Shootout/hello:
normal selection rejects it with the flag hint; the explicit opt-in builds
with clang and passes the reference check.

Artifacts: `/tmp/codex2-selection/{selection-final.json,short-runs.json,hello.json}`.
Saved executables/runtime data came from
`~/llparse_bench_state_claude2/ra2_llvm/run-3gqxh0av`; saved summaries from
`~/llparse_bench_state_claude2/reports/ra2/llvm.json`. Larger fixed inputs for
short-but-real workloads remain a possible follow-up; no duration threshold
silently removes them.

## 2026-10-21: CLAMR void-call legalization and build coverage

`a4957605` on main `fd028740` fixes CLAMR's baseline `IndexError` in
`PowerParser::get_rb_satsize`. The vector mask-reader analysis queries the
legality of scalar consumers of extracted lanes, including `llvm.assume`.
The integer min/max classifier had indexed the call's first MIR result,
which a void assume does not have. It now reads the declared return type.
`llvm-extract` isolated the function and `llvm-reduce` reduced its crash to
13 lines; the checked-in LLVM/MIR regressions retain a defined input path
and cover stateful and state-free void readers as well as assume.

The input is the exact cached clang 21.1.8 `-O3 -march=native` IR from the
second spill-choice ledger (`~/llparse_bench_state_claude2/reports/ra2/llvm.json`),
whose `--code-size all` selection contains 344 workloads and 2,198 translation
units. A fresh compile audit used a detached `fd028740` checkout, with no
allocator experiments. CLAMR's `8_PowerParser.ll` was its only compiler
exception. The audit artifacts are `/tmp/codex2-clamr/audit.json`; the reduced
input and original traceback are in the same directory.

For native validation, all 31 CLAMR translation units were assembled and
linked: the 30 successful main audit outputs plus PowerParser rebuilt with
the fix. Separate fresh clang and llc builds used the same IR. All three
executables, run with the suite's `-n 64 -t 1000`, exit zero and produce
byte-identical stdout, matching the suite reference exactly when the
`exit 0` trailer is appended. Stderr is empty. The outputs and comparison
record are under `/tmp/codex2-clamr/{llpc,clang,llc}` and
`/tmp/codex2-clamr/validation.json`. No profiler or timing comparison was run;
the frozen allocator-ledger artifacts were not changed.

SQLite exceeded the initial 600-second audit budget but compiled successfully
on retry with bench.py's normal 1,800-second limit. No other program in this
selection had a compiler failure on main. The retry-adjusted audit is
`/tmp/codex2-clamr/audit-final.json`.

## 2026-10-20: odd lane counts, and the chunks commits measured

Branch `claude_3_odd_masks`, measured over main `63233663` and rebased
onto `9dcde361`: `223373f9` (masks of odd compares split along their
data), `087c1f3a` (no chunk or folded load past an odd vector's end) and
`76a33d51` (min/max of odd lane counts as compare and select), with the dynamic counts of the `claude_3_chunks` commits on
main (`aab427ba`, `90adc4a4`, `6d0d4d53`) that were not measured before.
DynamoRIO, whole process, `-e '' --core any`, IR of
`~/llparse_bench_state` (clang `-O3`), the programs where the static
comparison of the chunks commits moved most; `before` is `4e15b959`,
`chunks` `63233663`:

| Program | before | chunks | chunks - before | odd - chunks | llc |
|---|---:|---:|---:|---:|---:|
| JM lencod | 21,894,691,139 | 21,712,009,105 | -182,682,034 (-0.83%) | +24,420 | 20,874,247,103 |
| jpeg-6a cjpeg | 11,715,673 | 11,661,209 | -54,464 (-0.46%) | -7 | 11,482,971 |
| MiBench consumer-jpeg | 15,413,401 | 15,413,396 | -5 | +5 | 14,785,188 |
| MiBench consumer-lame | 655,765,083 | 655,765,083 | 0 | 0 | 611,675,788 |
| SMG2000 | 5,058,130,106 | 5,058,138,599 | +8,493 | 0 | 4,642,460,952 |

The odd branch's 24,420 in lencod are mostly `intrapred_luma8x8` (+16,380),
`LowPassForIntra8x8Pred` (+5,610) and `BlockMotionSearch` (+1,386): a
`pmovzx` that read eight bytes of a four-byte load now loads them with a
`movd` first, as llc does. Statically, over the 334 benchmark IR files of
the chunks comparison (sqlite3 timed out on both sides under load, CLAMR
fails on main as well), the branch changes 17 functions, each by 1 to 28
instructions, 91 in all, every one a four-byte load, `<2 x i16>` or
`<4 x i8>`, that `pmov{s,z}xwd` or `pmov{s,z}xbw` had read eight bytes of
(JM's
`ercWriteMBMODEandMV` +28, `main` of `top` +10). No odd-lane compare,
select, min/max or cast of these kinds runs in SPEC, zstd or
function_bench; in the llvm-test-suite IR only `sps_is_equal` of JM
ldecod compares a `<9 x i32>`.

## 2026-10-20: memcmp/bcmp expanded, 32-byte memcpy/memset, compare-mask zero tests

Three commits of `claude_3_mem_expand`, measured over main `4e15b959` as
`481e271e`, `d4f31797` and `c2919211`, rebased onto `63233663` as
`a21fa363` (zero tests of compare masks, byte masks without SSE4.1),
`c208e875` (memory intrinsics with 32-byte vectors, byte splats, LLVM's
store budgets alone, the `.inline` variants) and `9f32fbf8` (`memcmp`/`bcmp`
expansion, doc/isel.md "Comparing memory"). DynamoRIO instruction counts
(`--profiler dynamorio -e '' --core any`), `-c base=llpc:<4e15b959>
-c new=llpc -c llc`, IR as bench.py builds it with `--march native` (host
clang 21.1.8): SPEC from `bench_suites/spec2006redist` (all train inputs of
the four programs), zstd from `~/dev/zstd_bench`, function_bench. Other
agents' jobs were running; counts need no quiet machine.

Whole process, libc included (the inlined calls' instructions were libc's):

| Workload | base | new | new - base | llc |
|---|---:|---:|---:|---:|
| 403.gcc train.integrate | 3,099,238,101 | 3,091,000,028 | -8,238,073 (-0.27%) | 3,047,088,607 |
| 445.gobmk train.arend | 176,459,325,338 | 176,334,438,323 | -124,887,015 (-0.07%) | 171,115,853,149 |
| 445.gobmk train.buzco | 39,584,489,134 | 39,548,700,020 | -35,789,114 (-0.09%) | 38,466,087,547 |
| 445.gobmk train.nicklas4 | 35,603,960,929 | 35,572,746,234 | -31,214,695 (-0.09%) | 34,617,789,186 |
| 445.gobmk, other 5 inputs | 64,649,316,551 | 64,611,269,034 | -38,047,517 (-0.06%) | 62,737,951,512 |
| 456.hmmer train.leng100 | 265,461,925,627 | 265,461,912,924 | -12,703 | 243,405,177,326 |
| 462.libquantum train | 7,291,712,152 | 7,291,712,131 | -21 | 6,762,883,836 |
| SPEC total | 592,149,967,832 | 591,911,778,694 | -238,189,138 (-0.04%) | 560,152,831,163 |
| zstd, 4 workloads | 139,085,903,083 | 139,076,180,294 | -9,722,789 (-0.007%) | 130,059,879,070 |

function_bench executes exactly the same instructions (39 programs).

In the executables alone SPEC executes 215.8M more (10.6M calls fewer), as
the stores of an inlined `memset` now count there: gobmk's
`do_find_superstring` clears three 400-byte local arrays per call, 39
32-byte stores instead of three `memset` calls (+75.7M in `arend`, all of
them stack stores; llc inlines them alike), and `attack`/`find_defense`
13 stores per former call (+19.0M and +5.0M). In gcc the `bcmp` calls of 4,
8 and 24 bytes (`expr.c`, `fold-const.c`, `tree.c`, `varasm.c`) are now
loads and compares; `insn_extract` executes 1.67M more instructions for
0.21M fewer calls. zstd makes 435 fewer calls, the HUF table memsets.
hmmer and libquantum hardly change (-12,703 and -21).

## 2026-10-20: gobmk without speculative CSE, with peeled index offsets

Two of the gobmk gaps of the SPEC timings entry below, measured on branch
`claude_2_gobmk_gaps` over main `28e2866b`, before the GCC load narrowing
of the next entry. Rebased onto `78ea5ab7`, they are `ac6ea969` (the
edge-move fix), `61b70193` (CSE) and `395d9022` (index peeling):

- `cc354276` rejects CSE merges that would run on paths needing neither
  computation (doc/cse.md). Before it, `fastlib` and its relatives divided
  the position by 20 in the entry, for two assertion blocks that never
  run.
- `2f638792` peels the constant off `sext(x +nsw c)` indices of the
  `PtrAdd`s that `lower_geps()` makes (doc/isel.md), so the neighbour
  squares fold their constants into the displacement instead of
  computing `lea` and `movslq` for each.

`82832af8` comes first: the changed placement exposed a `hoist_edge_moves`
bug in `move_reasons.c`, also present on main (doc/block_layout.md).

Configurations: main (`base`), main with the edge-move fix and the CSE
rule (`cse`, `cc354276`), the whole branch (`new`, `2f638792`), and llc
21.1.8. IR from the host's clang 21.1.8 `-O3 -march=native`; i5-1340P,
perf on P-core CPU 2, `-r 3`, one code position. The load average was
about 1 throughout, and at most 1.5% of the samples saw the SMT sibling
busy. Instruction counts from DynamoRIO agree with perf's.

| gobmk train | base cycles | cse | new | llc | base instructions | cse | new | llc |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| arb | 12.0G | 0.99 | 0.98 | 0.95 | 18.8G | 0.96 | 0.94 | 0.92 |
| arend | 110G | 0.99 | 0.98 | 0.95 | 188G | 0.96 | 0.94 | 0.91 |
| arion | 17.1G | 0.99 | 0.98 | 0.95 | 27.5G | 0.96 | 0.94 | 0.91 |
| atari_atari | 3.25G | 0.99 | 0.98 | 0.96 | 5.06G | 0.96 | 0.94 | 0.92 |
| blunder | 2.28G | 0.99 | 0.99 | 0.95 | 3.41G | 0.97 | 0.95 | 0.92 |
| buzco | 25.7G | 0.99 | 0.97 | 0.95 | 42.1G | 0.96 | 0.94 | 0.91 |
| nicklas2 | 9.26G | 0.99 | 0.98 | 0.95 | 13.8G | 0.96 | 0.94 | 0.92 |
| nicklas4 | 23.7G | 0.99 | 0.98 | 0.96 | 37.6G | 0.96 | 0.95 | 0.92 |
| total | 203G | 0.99 | 0.98 | 0.95 | 336G | 0.96 | 0.94 | 0.91 |

Branch misses are unchanged. Over all eight inputs (`bench_diff.py
dynamic`), the branch executes 19.8G fewer instructions (-5.9%). llc still
executes 2.8% fewer than the branch, against 8.5% fewer than main.

- **CSE rule: -13.2G instructions (-3.9%).**
  - Division by a constant: `imul` -1.93G, `shr` and `sar` -1.01G each,
    `sub` -1.01G, `add` -0.96G, `lea` -2.54G.
  - `push` and `pop` -1.88G each: with no division in the entry, fewer
    calls need callee-saved registers.
- **Index peeling: -6.6G (-2.0%).** `lea` -3.45G, `movslq` -2.05G, moves
  -1.50G. `push` and `pop` +0.23G each.
- **By function, across both changes:** `fastlib` -25%, `approxlib` -27%,
  `is_suicide` -29% and `is_ko` -26% on arend. `approxlib` and `is_ko`
  now execute fewer instructions than llc's versions; `is_suicide` executes
  1% more, and `fastlib` 11% more.
- **Static code:** 402 instructions shorter; there are 96 more `(%rsp)`
  accesses.

The output checks pass for gcc (test and train), hmmer (test and train),
libquantum (test and train) and every gobmk train input with the branch.

## 2026-10-20: ptest for vector zero tests, and BOLT on 403.gcc

Two items from the gap list of the SPEC timings below: `bitmap_operation`'s
`<2 x i64>` zero tests (`9a8a40c3`, doc/x86_vectors.md "Zero tests") and
BOLT's refusal of multi-object programs (`93bba521`, doc/bench.md "BOLT
instrumentation instead of callgrind"), measured on top of `a948ed6e`; IR as
bench.py builds it from `bench_suites/spec2006redist` (host clang 21.1.8,
`--march native`), workload `403.gcc/train.integrate`. Instruction counts
only, no timing: `-e ''`, `--core any`, other agents' jobs running.

**ptest.** In gcc's 155 units llpc now selects 18 `vptest`, in
`bitmap.c` (6), `cfgcleanup.c` (4), `real.c`, `local-alloc.c`,
`combine.c` and `cse.c` (2 each); llc has 16 in 10 units. llc's others
are `bcmp` of 24 bytes expanded inline (`expr.c`, `fold-const.c`,
`tree.c`, `varasm.c`) and masks combined from several compares, tested
against a constant of their sign bits (`dependence.c`, `reload.c`,
`rtlanal.c`); llpc leaves both as before. The 26 units with a candidate
shape compile with `--check-regalloc`. DynamoRIO counts of the executable,
`-c base=llpc:a948ed6e -c ptest=llpc`:

| Function | base | ptest | |
|---|---:|---:|---:|
| `bitmap_operation` | 138.3M | 125.2M | -9.5% |
| `cleanup_cfg` | 14.86M | 14.79M | -0.5% |
| executable | 3.094G | 3.080G | -0.43% |

`find_free_reg` executes 188 more. llc's `bitmap_operation` executes
109.5M (DynamoRIO, same IR); the rest of the gap is the loop's spills.

**BOLT on gcc.** With dynamic symbols named by section
(`loaded_identity()`), `--profiler bolt` runs 403.gcc built by llc and by
llpc. Its rows against DynamoRIO's of the same executables
(`instructions.csv` row by row):

| | llc | llpc |
|---|---:|---:|
| functions BOLT lists / non-simple | 4,443 / 122 | 4,443 / 99 |
| non-simple functions that run | 85 | 70 |
| their instructions (BOLT counts 0) | 636M | 650M |
| executable, DynamoRIO / BOLT | 2.978G / 2.340G | 3.080G / 2.428G |
| covered functions with equal totals | 4,283 / 4,375 | 4,337 / 4,398 |
| sum of their differences, absolute | 1.90M | 1.80M |
| conditional branches, same split | 68,408 / 68,593 | 70,260 / 70,345 |
| PLT stubs, `_init`, `_fini` (not counted) | 1.56M | 1.77M |

- Every non-simple function is "failed to post-process indirect
  branches": jump tables whose base address both compilers keep in a
  register across a loop (`bitmap_operation` in llc's code: `lea` of the
  table into r12 before the loop, `movslq (%r12,%rcx,4)`, `jmp *%rcx`;
  `ggc_mark_rtx_children_1` in llpc's), and indirect tail calls through
  gcc's hooks (`statement_code_p`: `jmp *%rax` of
  `lang_statement_code_p`). They hold 21% of the executable's
  instructions, so BOLT's totals do not compare gcc builds.
- In covered functions the difference is 0.08%, but not zero, unlike zstd
  and function_bench (2026-10-20 BOLT entry below). The fdata itself is
  off: it records 370 calls from `find_sub_basic_blocks` to
  `compute_outgoing_frequencies`, which run 185 times, and BOLT's own
  counts inside the callee add up to 185. BOLT instruments only the edges
  off a spanning tree and infers the others at exit, which assumes flow
  conservation; non-simple and uninstrumented code entering and leaving
  breaks it. `--conservative-instrumentation` changes which functions
  differ (4,299 equal, 1.92M) without removing it.
- In llpc's build `bitmap_operation` is covered and BOLT's count equals
  DynamoRIO's, 125,225,692.

## 2026-10-20: GCC masked-load narrowing and the hashtab pointer copy

**Scope and provenance.** Baseline compiler `5395b3df` (compiler sources
unchanged at `7d116098`); narrowing measured at `9ef0bd4e`, including the
truncation-flag correction. An earlier profile at `f714be2e` was retained
separately; final binaries were rebuilt and freshly profiled because the flag
correction changes register assignment in `global.c` (`69.ll`). The branch
was then rebased onto `28e2866b`, with identical compiler-source SHA-256
`1de4577d13ba731c132f18048c3bce27ea9c99ad63aaab17a6ce5c6b5b06a451`.
Profiler tooling stays pinned to the pre-rebase version for this comparison.
Fresh final profiles reproduce the earlier per-function category totals,
despite the changed register assignments.

The initial scratch CSE build `fe1d2683` added `c7cc0eff`. After its owner
reported the gobmk `move_reasons.c` RCX overlap failure in `hoist_edge_moves`,
the replacement was rebuilt as `6ba2efd9`: `9ef0bd4e` plus the edge-move fix
`82832af8`, then CSE `cc354276`, in that order. Every one of the 155 assembly
units and all three linked GCC executables are byte-identical to the earlier
scratch build. Native reference checks pass again; the ordinary DynamoRIO
cache validates the same binary/input/tool identity and returns identical
per-function category rows. Thus the CSE counts below also apply to the
replacement. Its edge-move and placement regression tests pass. These are
GCC results, not a broader validation of the placement change. Neither CSE
nor the independent sext-index change is included in the narrowing branch.

Inputs: SPEC CPU2006 403.gcc, clang 21.1.8 `-O3 -march=native` IR,
llc 21.1.8 comparison from the retained run. Every one of the 155 IR files
matches the retained baseline byte for byte. All three workloads pass their
reference-output checks natively and after profiling, including the scratch
CSE build. i5-1340P, Linux 7.3.0-rc2. Counts use DynamoRIO 11.3.0-1,
client SHA-256
`040df1f1b93c55ece9706638bb5c113b11ef977dd1951878b10a30aa351f42bc`.
These are exact main-image instruction counts from the shared instruction
rows, not whole-process `Ir`; libc and the loader are excluded. Profiles
ran sequentially in a private state directory while compiler builds and
tests were active. Load was recorded in the reports; this is not a timing
experiment and makes no speed or cycle claim. DynamoRIO handles the GFNI
instructions in this GCC executable, which Callgrind rejects.

**Narrowing alone.** Fresh baseline profiles exactly reproduce the retained
main-image totals for every workload. The loaded low RTX code now uses
`movzwl`, or `cmpw` against memory when only a comparison needs the value.

| Workload | Before | Narrowing | Change | llc |
|---|---:|---:|---:|---:|
| train.integrate | 3,093,649,495 | 3,034,220,563 | -1.921% | 2,977,580,034 |
| ref.scilab | 54,185,307,431 | 53,135,836,143 | -1.937% | 52,195,924,146 |
| ref.166 | 62,348,098,656 | 60,943,021,860 | -2.254% | 59,835,251,167 |

In `reg_is_remote_constant_p`, the masked loads and comparisons were the
specific gap identified in the previous SPEC report:

| Workload | Before | Narrowing | Change | llc |
|---|---:|---:|---:|---:|
| train.integrate | 8,925,079 | 7,143,890 | -19.957% | 7,388,457 |
| ref.scilab | 101,669,657 | 80,289,679 | -21.029% | 83,099,849 |
| ref.166 | 2,640,645,668 | 2,120,820,973 | -19.686% | 2,183,472,341 |

Main-image category changes (narrowing minus baseline); categories can
intersect and are not an additive partition of total instructions:

| Workload | Extensions | Moves | LEAs | `%rsp` loads | `%rsp` stores |
|---|---:|---:|---:|---:|---:|
| train.integrate | -44,320,590 | +139,928 | -406,404 | +697,564 | -139,850 |
| ref.scilab | -803,654,474 | +6,348,464 | -7,856,364 | +22,608,473 | +4,886,627 |
| ref.166 | -1,043,927,822 | +994,859 | -9,173,162 | +7,703,041 | -1,033,396 |

The extension reduction is accompanied by some changed register allocation
and stack traffic. The total remains lower on each workload; the result
should not be read as an equivalent wall-time improvement.
The largest function regression is `find_reloads` on `ref.scilab`:
929,942,996 → 941,144,451 instructions (+1.205%), accompanied by 4,775,453
additional `%rsp` loads and 4,874,159 additional `%rsp` stores despite
6,366,777 fewer extensions. The retained dynamic report includes the other
function-level regressions as well as the improvements.

**Separate htab experiment.** Narrowing alone leaves `htab_traverse`'s
instruction counts unchanged. The input IR already has a single pointer
induction; placement merges successor-arm `slot + 8` computations into the
header. The old pointer remains live for the load/callback, forcing a copy
on the backedge. Rejecting speculative CSE keeps those computations in their
arms and removes that copy. It still leaves a LEA for the end comparison
and an ADD for the latch update: the empty-slot loop has six instructions
versus llc's five. The removed per-iteration MOV is replaced by ADD, so the
copy removal does not itself reduce hot-loop instruction counts. The measured
saving is five instructions per function invocation: two pushes, two pops,
and one setup move. A shared update/comparison latch remains open in `TODO.md`.
No placement or CSE change is included in the narrowing commits.

| Workload, htab_traverse only | Before / narrowing | Scratch CSE | Change | llc |
|---|---:|---:|---:|---:|
| train.integrate | 126,336,871 | 126,317,826 | -0.015% | 105,334,388 |
| ref.scilab | 1,821,365,888 | 1,820,576,168 | -0.043% | 1,520,308,298 |
| ref.166 | 4,052,928,774 | 4,052,799,389 | -0.003% | 3,377,755,909 |

**Reproduction and artifacts.** Private state:
`~/llparse_bench_state_codex3_gcc`; retained baseline, read only:
`~/llparse_bench_state_claude2/work/run-sut3ukrf`.
The pinned suite output is
`/nix/store/8ln447m7xax97n0qfwni0zg42gwbvkhx-spec2006redist-benchmark-0-unstable-2015-06-21`.
`reports/build.json` and `build-final.json` record the ordinary bench builds
and output checks. `reports/collect.py`, `collect-final.py`, and
`collect-cse.py` collect sequential profiles through `bench.cached_dynamorio`, with private runtime directories
and reference-output checks. `reports/final-narrow.json` and
`cse-narrow.json` hold the shared category/function rows and process counts;
`quiet-narrow` is a historical artifact name, not a claim of a quiet host.
`reports/final-build-comparison.json` records the assembly differences, and
`reports/provenance.json`, `final-compiler.json`, and `cse-compiler.json`
record source snapshots. The replacement is recorded in
`reports/build-csefixed.json`, `csefixed-compiler.json`,
`csefixed-equivalence.json`, and `csefixed-narrow.json`;
`collect-csefixed.py` repeats the normal cache and reference-check path.
`reports/narrow-diff.{txt,json}` and
`cse-diff.{txt,json}` are the ordinary dynamic comparisons.

A fresh checkout can run the suite through its flake (use a separate state
for each sequential checkout run):

```sh
.venv/bin/python scripts/bench.py --state ~/gcc_narrow_repro \
  --external-flake spec=bench_suites/spec2006redist \
  -c llpc -c llc -e '' --profiler dynamorio --profile-summary --core any \
  train.integrate ref.scilab ref.166
```

The retained profiles can be compared without rebuilding:

```sh
.venv/bin/python scripts/bench_diff.py dynamic \
  ~/llparse_bench_state_codex3_gcc/work/final-narrow \
  --a before --b after --llc llc --exact --top 15
.venv/bin/python scripts/bench_diff.py dynamic \
  ~/llparse_bench_state_codex3_gcc/work/cse-narrow \
  --a after --b cse --llc llc --exact --top 15
```


## 2026-10-20: SPEC timings with all four programs, and where llpc loses

The first timing of all four SPEC CPU2006 programs since 403.gcc and
456.hmmer compile (entry below). llparse `5395b3df`; IR from the host's
clang 21.1.8 `-O3 -march=native`, llc and clang 21.1.8; i5-1340P, perf on
P-core CPU 2, `-r 3`, one code position. The load average was 5.1 at
the start, left over from a finished run; while the timing ran it was
about 1 (1.08 at the end), and at most 2.5% of the samples saw the SMT
sibling busy. Timed: the train inputs, and gcc's `ref.166`, `ref.scilab`
and `ref.c-typeck`. The test inputs are `timed = false`, and hmmer's
`ref.retro` takes minutes.

| Workload | llpc cycles | llc | clang | llpc instructions | llc | clang |
|---|---:|---:|---:|---:|---:|---:|
| 403.gcc/train.integrate | 1.31G | 0.96 | 0.96 | 3.17G | 0.96 | 0.96 |
| 403.gcc/ref.166 | 38.0G | 0.99 | 0.99 | 63.2G | 0.96 | 0.96 |
| 403.gcc/ref.scilab | 26.1G | 0.96 | 0.96 | 55.5G | 0.96 | 0.96 |
| 403.gcc/ref.c-typeck | 52.6G | 0.99 | 0.99 | 88.0G | 0.96 | 0.96 |
| 445.gobmk/train.arb | 11.9G | 0.95 | 0.95 | 18.8G | 0.92 | 0.91 |
| 445.gobmk/train.arend | 110G | 0.95 | 0.95 | 188G | 0.91 | 0.91 |
| 445.gobmk/train.arion | 17.1G | 0.95 | 0.95 | 27.5G | 0.91 | 0.91 |
| 445.gobmk/train.atari_atari | 3.25G | 0.96 | 0.95 | 5.06G | 0.92 | 0.91 |
| 445.gobmk/train.blunder | 2.27G | 0.96 | 0.96 | 3.41G | 0.92 | 0.91 |
| 445.gobmk/train.buzco | 25.7G | 0.95 | 0.95 | 42.1G | 0.91 | 0.91 |
| 445.gobmk/train.nicklas2 | 9.28G | 0.95 | 0.95 | 13.8G | 0.92 | 0.91 |
| 445.gobmk/train.nicklas4 | 23.7G | 0.96 | 0.95 | 37.6G | 0.92 | 0.92 |
| 456.hmmer/train.leng100 | 63.0G | 0.91 | 0.89 | 265G | 0.92 | 0.93 |
| 462.libquantum/train.143_25 | 1.50G | 1.34 | 1.34 | 7.29G | 0.93 | 0.92 |
| total | 386G | 0.96 | 0.95 | 819G | 0.93 | 0.93 |

llc and clang are given as ratios to llpc; below 1 means fewer than
llpc. Branch misses are within 1% of llc's except on gcc `ref.166`, where
llc has 3% fewer and clang 5% fewer. gobmk and libquantum are as on
2026-10-19. Static code
(instructions / `jmp` / `(%rsp)` accesses), llpc against llc: gcc
781,170/30,571/89,671 against 619,499/23,935/26,437, hmmer
78,010/2,918/11,329 against 67,411/2,191/5,111.

**Executed instruction classes**, `bench_diff.py dynamic --a llc --b llpc`.
The profiler differs by program:

- hmmer and libquantum (train): BOLT (`--profiler bolt`).
- gobmk (`train.arb`, `atari_atari`, `blunder`): callgrind.
- gcc (`train.integrate`, `ref.166`, `ref.scilab`): DynamoRIO.

BOLT refused gcc and gobmk with "linking with relocations changed the
program". The `--emit-relocs` link keeps the empty `.note.GNU-stack` of
each object, which renumbers the later sections. The `st_shndx` of a
defined dynamic symbol (gobmk's `getopt_long_only`) therefore changes, at
the same address, and `loaded_identity` hashes `.dynsym`. Callgrind
cannot run gcc: both llc and llpc select `vgf2p8affineqb` (GFNI) for
`tree.c`'s bit reversal at `-march=native`, which valgrind does not
decode.

- **hmmer** +9.1% instructions, nearly all of it in `P7Viterbi`'s inner
  loop (+21.8G of +22.6G), which runs about 4.0G times. The loop has more
  live array pointers than registers, so both compilers reload some from
  the stack. llpc spills the pointer of the array that the loop stores
  to (`0xb0(%rsp)`) and reloads it five times per iteration, before
  nearly every use, plus two register copies.
  llc keeps the stored-to bases in registers and reloads read-only
  pointers instead. That makes 14 stack loads and 62 instructions per
  iteration against 9 and 57: +20.6G `(%rsp)` loads and +8.4G moves in
  total. This is a spill choice: the allocator does not weigh a value
  by its uses inside the loop. `sre_random` (+283M) pushes r15, r14
  and rax on every call, for a seeding loop that runs once; llc's version
  pushes nothing.
- **libquantum** +7.7% instructions, yet 25% fewer cycles. In
  `quantum_toffoli`'s vectorized loop llc tests each lane's mask with
  `vpcmpeqq`, `vpextrb` and `test`. llpc splits the interleaved load
  into scalar loads and tests each lane with `and`, `cmp` and `jne`,
  which is faster. llpc still keeps the 16 loads of the lanes that the
  shuffle discards. They load into rax and are overwritten, about 670M
  dead loads, and three of the live lanes are spilled.
- **gobmk** +9.0% instructions over the three inputs (24.85G against
  27.09G). By class:
  - +1.58G `(%rsp)` loads and stores against 1.13G fewer pushes and
    pops;
  - +796M `lea`;
  - +556M extensions (`movslq`).

  `fastlib` (+45%) shows the three causes:
  - `abortgo` assertion blocks that never run each compute
    `sdiv`/`srem` of the position by 20. Function-wide CSE merges the two
    and places the result in their common dominator, the entry, so every
    call pays `imul`, `sar`, `shr`, `add`, `imul`, `sub` and two `lea`.
  - `board[pos + 20]` is `sext (add nsw i32 %pos, 20)`. llpc computes
    `lea 0x14(%rcx),%esi; movslq %esi,%rsi` for each neighbour, where llc
    uses the `nsw` to fold the constant into the address
    (`0x14(%r15,%r12)`) and extends once.
  - The arguments live across the cold calls are stored to the stack on
    the hot path, where llc pushes callee-saved registers.
- **gcc** +4.0% instructions (115.0G against 119.6G over three inputs).
  By class:
  - 8.2G fewer pushes and pops against 4.5G more `(%rsp)` loads and
    stores, 3.7G fewer instructions on balance;
  - +1.66G extensions, +1.59G `lea`, +1.05G zeroing, +1.13G vector.

  By function:
  - `reg_is_remote_constant_p`: rtx's 16-bit `code` bitfield is read as
    an `i32` load and a mask. llpc emits `mov (%r14),%eax; movzwl
    %ax,%eax; cmp $0x3d,%eax`, while llc narrows the load (`movzwl
    (%r14)`, `cmpw $0x3d,(%rax)`). This `GET_CODE` pattern runs throughout
    gcc, and the opcode totals show it: `cmpw` -684M, `cmpq` -1.06G,
    `movzwl` +600M.
  - `htab_traverse` (+20%): the scan loop keeps the old and the new
    pointer, `mov %rbp,%rbx; lea 0x8(%rbx),%rbp`, because it loads
    through the old one. llc increments one register and compares
    through it, 5 instructions against 6.
  - `bitmap_operation` (+28%): a test of a `<2 x i64>` for zero becomes
    `vshufpd`, `vorps`, `vmovq` and `test` where llc uses one `vptest`.
    `a != 0 || b != 0` becomes two `test`/`setne` and an `or` where llc
    has `or` and `je`.

  The largest functions where llpc executes less are
  `splay_tree_splay_helper` (-20%), `canon_rtx` (-14%) and `side_effects_p`
  (-30%). They save fewer callee-saved registers than llc, so fewer
  pushes and moves.

## 2026-10-20: SPEC gcc and hmmer meet all available references

The CMOV eligibility fix (`932abd84`) and odd-width bitreverse legalization
(`5503e329`), together with the out-of-bounds store fix (`cc545f70`),
remove the three compile failures in the 2026-10-19 SPEC entry below.
`P7WeeViterbi` reduced to three interleaved selects: an operation between
two members of one CMOV group would move behind their merge while supplying
an incoming value to it. Such groups now keep their CMOVs. GCC's `tree.c`
reduced to one `llvm.bitreverse.i13`; widening, reversal, shifting and
truncation preserve all logical bits and the target's bitreverse selection.

Validation uses the locked `bench_suites/spec2006redist#benchmark` output
`8ln447m7xax97n0qfwni0zg42gwbvkhx-spec2006redist-benchmark-0-unstable-2015-06-21`,
with IR extracted by host clang 21.1.8 at `-O3 -march=native`. All 155 GCC
units and all 57 hmmer units compile with llpc. The independent unit audit
continued past individual units rather than stopping at a program's first
failure; none failed. Both complete executables use llpc for every unit,
including `tree.c`.

All 11 GCC workloads (test, train and nine ref inputs) and all three
available hmmer workloads (`test.bombesin`, `train.leng100`, `ref.retro`)
exit zero and match their committed references exactly. No additional
compile or correctness blocker was found for either program. The upstream
hmmer `nph3.hmm`/`swiss41` input remains absent, as described by the suite's
README; it is not one of these three workloads.

The checks used `--no-run`, which still executes and verifies output.
Hmmer's full reference input initially exceeded the normal, load-adjusted
181-second watchdog. It passed when rerun with an invocation-local
3600-second base limit; correctness checks and workload arguments were
unchanged. Reproduce the full checks from the checkout with:

```bash
uv run python -c \
  'from scripts import bench; bench.RUN_TIMEOUT = 3600; bench.main()' \
  --external-flake spec=bench_suites/spec2006redist \
  403.gcc 456.hmmer -c llpc --no-run --core any -j 2 \
  --state /tmp/spec-validation --json /tmp/spec-validation.json
```

No perf or Callgrind measurements were collected: compilation and regression
tests were running concurrently, so these runs establish correctness, not
a performance comparison.

## 2026-10-20: 403.gcc's reload.c compiles

Combining removes ordinary stores outside their local stack object
(`cc545f70`, doc/x86_isel.md "Stack"), which made `@find_reloads` report
the caller's R15 lost at a call. Compile audit with `cg_test.py` at
`cc545f70` of the IR of the 2026-10-19 entry below (host clang 21.1.8
`-O3 -march=native`), eight units at a time: 154 of gcc's 155 units
compile; only `tree.c` (`llvm.bitreverse.i13`) does not. The slowest are
`insn-recog.c` (446 s), `reload1.c` (371 s) and `calls.c` (142 s), wall
time under that load.

With those 154 units and llc's `tree.c` linked by clang, `check.py` runs
all 11 gcc workloads, test, train and the nine ref inputs, and each meets
its reference. They were run six at a time, so their times are not
measurements; bench.py needs `tree.c` too before it can time llpc's gcc.
ClamAV's `nsis_bzlib.c` (`@nsis_BZ2_bzDecompress`, the caller's RBX lost
at a call on main `18bde1ce`), the same shape, compiles as well.

## 2026-10-20: optional DynamoRIO profiler mode

Implementation commits `a4c50c4b` and `bb83660a`, based on `c7e2e430`.
The measured commit is retained as `codex_3_dynamorio_measured`; its
Callgrind recovery change rebases to `a8589810` on main `ca305741`, followed
by the process-policy and shared-counter coverage in `9e9b044c`.
The final reader fix is `7943bf66`; it changes only interpretation of
fixed-address ELF startup costs, outside the measured execution intervals.
DynamoRIO 11.3.0-1 and the BSD-3-Clause client now live in the locked
`tools/dynamorio` flake (nixpkgs 26.05). This is source packaging, not a
vendored runtime: clang avoids the upstream GCC/C23 bool configuration
failure, `-fno-builtin` keeps libc calls out of the freestanding runtime,
the pinned elfutils submodule is fetched separately, and installed stock
clients receive their missing extension RUNPATHs. The implementation uses
atomic block counters for all application threads, expands main-image
blocks to instruction offsets, and counts ordinary branch predicates inline.
Library blocks contribute only to whole-process totals. No single-thread
shortcut was used for the measurements below. All accepted timing batches
used the same client SHA-256:
`040df1f1b93c55ece9706638bb5c113b11ef977dd1951878b10a30aa351f42bc`.

The mode shares `asm_summary.py`, cached instruction CSVs, annotated
assembly, dynamic `bench_diff.py`, and DuckDB with Callgrind. Reports label
the profiler; the cache includes its version, client binary hash, store
path, options, counting policy, CPU and workload identity. A profile is
published only after its expected root exit and terminal process segments
have been checked. Fork resets inherited counters; pre-exec snapshots are
disjoint even when exec fails. PIE/non-PIE fork/exec/thread fixtures,
failed execve/execveat, cross-image attribution, expected nonzero returns,
fatal root signals, and conditional-tail-call fixtures exercise the gates.
Successful execveat is **not followed by the pinned upstream runtime**:
its missing terminal segment is rejected, as are exec attempts with live
sibling threads. This also limits fexecve implementations using execveat.
Programs must wait for children and propagate their failures.

REP is deliberately a machine-instruction count in DynamoRIO, rather than
Callgrind's VEX-loop count. The committed REP fixture copies 16 bytes:
DynamoRIO records 1 instruction and Callgrind records 17. This policy is in
cache identities and is exposed by the comparison tool; neither the
whole-process totals nor REP-heavy functions should be silently equated.

Accuracy used `bench.py --external-flake` with clang and `--march x86-64-v3`
for `test/bench_external`, every program in function_bench, and zstd's test
workload. Function_bench's **full** test repeat counts and problem sizes were
used; self-checks and the zstd/hello reference checks passed. Sources were
function_bench `717f74b` and zstd_bench `e71fb9c8`; their flake outputs are
retained with the run JSON. The shared reader at `bb83660a` compares every
instruction and conditional branch, not just aggregate totals.

Two Callgrind adapter issues surfaced and were fixed: conditional tail
jumps into another function use `calls=` associations rather than `jcnd=`,
and ELF init/fini/PLT instructions can appear under the unknown object at
runtime addresses. `--skip-plt=no` now keeps PLT work at its own addresses;
direct PLT calls with matching source/call counts establish a unique load
bias for recovering unknown-object rows. Fixed-address ET_EXEC images
also establish a zero load bias directly from their ELF header. Ambiguous
mappings and old
PLT-propagating profiles retain their original scope. With those fixes,
all 15 programs have **identical main-image totals, per-function totals,
per-instruction counts, and recorded taken/fallthrough counts**, including
startup and PLT code. No policy waiver is needed for this batch:

| Program, test workload | Main-image instructions, both profilers |
|---|---:|
| hello/program/hello | 65 |
| function/ack/test | 20,288,510,212 |
| function/fib/test | 20,927,840,202 |
| function/fibFP/test | 12,952,823,994 |
| function/tak/test | 36,150,844,818 |
| function/takFP/test | 19,078,056,074 |
| function/fannkuch/test | 12,868,831,303 |
| function/n-body/test | 18,202,562,479 |
| function/nsieve-bits/test | 20,568,120,824 |
| function/nsieve-byte/test | 11,058,087,221 |
| function/puzzle/test | 6,586,912,370 |
| function/queens/test | 4,887,210,995 |
| function/salsa20/test | 20,336,000,192 |
| function/spectral-norm/test | 16,042,388,614 |
| zstd/test | 5,974,073,455 |

Raw profiles, run JSON, the exact row comparisons, replay plans and timing
samples are retained under
`~/llparse_bench_state/reports/dynamorio-mode-2026-10-19/`. The reusable
`scripts/profile_compare.py` can run both profilers itself or compare two
existing bench JSON reports without repeating execution. It rejects
mismatched executable identities and fails on unexplained differences.

**Wall-time method.** Measured profiler implementation `bb83660a` (the
uncommitted changes during measurement only document process policies and
extend thread/database coverage).
Intel i5-1340P, Linux 7.3.0-rc2, efficiency CPU 8 pinned with `taskset`,
Clang/LLVM 21.1.8, Valgrind 3.26.0. All modes run the **same clang executable**
from `bench.py -c clang --march x86-64-v3` (its clang backend uses `-O3`).
Three repetitions rotate native/Callgrind/DynamoRIO order. Timed intervals
include process startup, execution, profile writing and Callgrind's normal
probe/collection work; Nix setup and later disassembly/comparison are outside.
No perf events or layout averaging are involved in these wall-time samples.
The runtime and filesystem caches were already warm. Function kernels use
one tenth of their test repeat counts, rounded down, with unchanged sizes;
the separate accuracy batch above uses their full test counts. This keeps
quiet timing windows shorter. Their exact repeat counts and sizes follow.

| Function | Repeats (`--benchmark_min_time=Nx`) | Size |
|---|---:|---:|
| ack | 85 | 8 |
| fib | 31 | 32 |
| fibFP | 17 | 32 |
| tak | 84 | 8 |
| takFP | 78 | 8 |
| fannkuch | 18 | 9 |
| n-body | 98514 | 32 |
| nsieve-bits | 60 | 1000000 |
| nsieve-byte | 60 | 1000000 |
| puzzle | 2105 | 500000 |
| queens | 22 | 11 |
| salsa20 | 1600000 | 16 |
| spectral-norm | 508 | 512 |

Zstd uses its unmodified test, train and decompress workload arguments;
SPEC uses libquantum `143 25` and gobmk's `train.blunder` input with
`--quiet --mode gtp`. LLVM Shootout uses fib2 `35`, sieve `1700`, and
heapsort `100000`. `startup/hello` measures a tiny executable's startup floor.
The replay plan includes complete argv, stdin, executable and working-directory
paths. Suite revisions: function_bench `717f74b`, zstd_bench `e71fb9c8`,
LLVM test suite `4eee8855ad0d`. SPEC uses the locked flake from
`llparse_claude_2/bench_suites/spec2006redist`; its flake and lock are copied
into the evidence directory and the exact source-store paths are in the plan.

Each cell below is **median [minimum, maximum] wall seconds**, not compiler
speed or cycles. CG/DR is the Callgrind-to-DynamoRIO wall-time ratio; DR/native
is DynamoRIO's slowdown. The startup row should not be used to extrapolate
steady-state instrumentation overhead.

| Workload | Native s | Callgrind s | DynamoRIO s | CG/DR | DR/native |
|---|---:|---:|---:|---:|---:|
| function/ack/test | 0.9683 [0.9652, 0.9725] | 27.5698 [27.5432, 27.6015] | 8.3862 [8.3123, 8.3896] | 3.29x | 8.66x |
| function/fib/test | 0.2744 [0.2744, 0.2785] | 18.2340 [17.8603, 18.5854] | 5.0244 [5.0239, 5.0257] | 3.63x | 18.31x |
| function/fibFP/test | 0.2744 [0.2741, 0.2785] | 16.9003 [16.8742, 16.9034] | 3.9085 [3.9080, 3.9102] | 4.32x | 14.24x |
| function/tak/test | 0.3010 [0.3001, 0.3540] | 23.8990 [23.8889, 24.0442] | 5.9882 [5.9873, 5.9896] | 3.99x | 19.90x |
| function/takFP/test | 0.3366 [0.3364, 0.3400] | 22.3957 [22.3637, 22.3984] | 5.5445 [5.5429, 5.6240] | 4.04x | 16.47x |
| function/fannkuch/test | 0.3664 [0.3663, 0.3713] | 10.4116 [10.4079, 10.4721] | 3.6825 [3.6822, 3.7583] | 2.83x | 10.05x |
| function/n-body/test | 0.4813 [0.4808, 0.4824] | 5.6101 [5.6014, 5.6115] | 1.1718 [1.1708, 1.1734] | 4.79x | 2.43x |
| function/nsieve-bits/test | 0.3200 [0.3193, 0.3230] | 16.9008 [16.8694, 16.9816] | 7.8568 [7.8526, 7.9323] | 2.15x | 24.55x |
| function/nsieve-byte/test | 0.3167 [0.3166, 0.3188] | 10.3524 [10.3426, 10.3757] | 4.3600 [4.3580, 4.4372] | 2.37x | 13.77x |
| function/puzzle/test | 0.1559 [0.1546, 0.1569] | 2.5100 [2.5068, 2.5209] | 1.0936 [1.0926, 1.0943] | 2.30x | 7.02x |
| function/queens/test | 0.2468 [0.2455, 0.2502] | 4.1733 [4.1703, 4.1835] | 1.9027 [1.9026, 1.9028] | 2.19x | 7.71x |
| function/salsa20/test | 0.2450 [0.2445, 0.2482] | 1.8364 [1.8351, 1.8432] | 0.4854 [0.4845, 0.4858] | 3.78x | 1.98x |
| function/spectral-norm/test | 0.4072 [0.4072, 0.4103] | 10.0564 [10.0549, 10.1383] | 1.1492 [1.1483, 1.1496] | 8.75x | 2.82x |
| zstd/test | 1.0125 [0.9371, 1.0145] | 27.5647 [27.5358, 27.6250] | 11.5065 [11.4910, 11.5679] | 2.40x | 11.36x |
| zstd/train | 2.9021 [2.8921, 2.9123] | 86.1353 [85.8476, 86.1717] | 33.7014 [33.6188, 33.7039] | 2.56x | 11.61x |
| zstd/decompress | 7.9314 [7.9177, 7.9872] | 253.7757 [253.6354, 253.8271] | 79.7091 [79.6189, 79.7703] | 3.18x | 10.05x |
| spec/462.libquantum/train.143_25 | 1.2142 [1.2133, 1.2157] | 38.7824 [38.7705, 38.8085] | 17.3458 [17.2603, 17.3520] | 2.24x | 14.29x |
| Shootout/fib2 | 0.0400 [0.0399, 0.0429] | 2.6042 [2.6037, 2.6808] | 0.7615 [0.7611, 0.7619] | 3.42x | 19.04x |
| Shootout/sieve | 0.0428 [0.0427, 0.0464] | 2.3595 [2.3587, 2.3703] | 0.9297 [0.9291, 0.9301] | 2.54x | 21.72x |
| Shootout/heapsort | 0.0179 [0.0172, 0.0210] | 0.4589 [0.4576, 0.4600] | 0.2001 [0.1996, 0.2002] | 2.29x | 11.19x |
| spec/445.gobmk/train.blunder | 0.9154 [0.9145, 0.9934] | 37.2909 [37.1631, 37.3033] | 12.3384 [12.3352, 12.3423] | 3.02x | 13.48x |
| startup/hello | 0.0029 [0.0028, 0.0031] | 0.1914 [0.1912, 0.1925] | 0.0811 [0.0799, 0.0814] | 2.36x | 28.41x |

Across the non-startup workloads, DynamoRIO is 2.15–8.75x faster
than Callgrind. Callgrind takes 7.49–79.41x native wall time, and DynamoRIO
takes 1.98–24.55x. These ranges describe this pinned E-core/input set.

**Load control.** Timing windows were serialized with claude_3's BOLT work.
Each began below 2 in the one-minute load average. A full pytest run from
another checkout overlapped the original second window: its load rose from
1.63 to 11.86. That entire window is excluded, retained as `timing-02`, and
replaced by `timing-12` after both test suites finished and load decayed.
An occasional single background source-generation process was visible before
the interference. Remaining windows had no competing profiler/test batch.
Times below are local PDT; the first window was October 19, the rest October 20.
Per-sample load observations for replacement/subsequent windows are retained
with the samples, in addition to these boundary readings. The full zstd
train and decompress batches required longer windows to preserve their
workload arguments and three repetitions.

| Batch | Start | End | One-minute load before | After |
|---|---|---|---:|---:|
| 01 | 23:47:08 | 23:51:13 | 0.90 | 1.06 |
| 12 | 00:11:21 | 00:15:01 | 1.68 | 1.06 |
| 03 | 00:15:01 | 00:17:24 | 1.06 | 1.02 |
| 04 | 00:17:24 | 00:18:37 | 1.02 | 1.00 |
| 05 | 00:18:37 | 00:20:40 | 1.00 | 1.13 |
| 06 | 00:20:40 | 00:26:50 | 1.13 | 1.07 |
| 07 | 00:26:50 | 00:43:56 | 1.07 | 1.01 |
| 08 | 00:43:56 | 00:46:49 | 1.01 | 1.01 |
| 09 | 00:46:49 | 00:47:12 | 1.01 | 1.00 |
| 10 | 00:47:13 | 00:49:47 | 1.00 | 1.06 |
| 11 | 00:49:47 | 00:49:48 | 1.06 | 1.06 |

**Additional accuracy.** Every timed executable was compared address by address
after profiling; complete function totals and all differing rows are in its
`timings.json`.

All timed main-image instruction, function and conditional-branch counts
agree exactly, with no policy exception.

A final whole-image audit of `test/unit/inputs/bench_processes.ll` found an
additional adapter edge case: the last non-PIE exec image does not call a PLT
entry, leaving its init/fini costs without a call-based relocation proof.
Before `7943bf66`, Callgrind's reader omitted 11 such instructions (277 versus
DynamoRIO's 288). ET_EXEC's fixed addresses now recover those rows without
guessing a mapping. The complete fork/exec/thread fixture is exact at every
address and branch: 303 main-image instructions for PIE, 288 for non-PIE.
Both forms are regression gates. This does not change any measured workload's
rows or execution timings.

Whole-process totals are retained separately and can differ in libc/loader
code: these paths include REP operations with different counting conventions,
and instrumentation runtimes can affect library startup paths. For example,
the reduced ack workload has CG Ir 2,012,443,085 versus
DR Ir 2,012,431,812, despite identical main-image rows.
This residual was not decomposed into individual library instructions;
only main-image equality is claimed.

**Setup/start cost.** Rebuilding only `#client` with the pinned runtime and
dependencies already in the Nix store took 1.612 seconds
(`nix build --rebuild --no-link` including evaluation; load
1.06 before, 1.06 after).
The first measured cached setup lookup took 0.558 seconds.
A cold runtime/dependency build was not timed in this series; the earlier
experiment records its packaging work. The hello row above includes actual
launcher/client startup rather than the cached Nix lookup.

**Verification and recommendation.** `scripts/lint.sh` passed and the full
`scripts/test.sh` run passed 8,299 tests with 294 skips. The optional DuckDB
checks also passed with `--group bench`. A live external hello comparison
passed with llpc, llc and clang under both profilers, with no differing rows;
DuckDB retains both profiler histories and the correct latest labels. All
22 timed workloads were compared again after rebasing onto the BOLT
integration and applying the final reader fix, with unchanged exact totals. `bench_diff.py dynamic`
read all 15 retained external program profiles through the neutral link.
The pinned decoder accepts bytes `62 f1 7d 48 ef c0` as `vpxord zmm0`;
no AVX-512 execution was attempted because this host lacks AVX-512.

Keep Callgrind as the default for now. DynamoRIO is useful as an explicit
faster instruction-analysis mode for the validated workloads, but it still
needs successful execveat/fexecve following, a safe concurrent-exec protocol,
validation of vfork/posix_spawn, and a deliberate resolution of the REP
convention before being a drop-in default. JIT/self-modifying code remains outside the ELF/objdump interface.
No backend miscompile or crash was found in this profiler-only validation;
the committed LLVM fixtures cover profiler regressions and policy limits.


## 2026-10-20: BOLT instrumentation as instruction profiler

`bench.py --profiler bolt` (doc/bench.md, "BOLT instrumentation instead of
callgrind"), added in ed25625a on main a4c50c4b, against callgrind with
`--collect-jumps=yes` as of cea1be3c (before `--skip-plt=no`), measured
with the branch on cea1be3c. llpc of cea1be3c and llc 21.1.8, `--march x86-64-v3`
so that valgrind decodes the code; llvm-bolt 23.1.0 (`nix build .#bolt`),
21.1.8 for the first zstd comparisons, with identical counts.

**Accuracy.** The per-instruction rows of BOLT and callgrind, compared
instruction by instruction on the same executables:

- function_bench `train` (13 programs, llpc and llc, 26 executables) and the
  `hello` example: every instruction and every conditional branch's taken
  count agrees, except crt's `register_tm_clones` and
  `deregister_tm_clones` (15 instructions, not rewritten), `_start`'s `hlt`
  (+1, after the call of `__libc_start_main` that does not return) and calls
  through the PLT, which that callgrind charged with the stub (fannkuch:
  231M instructions, its `memcpy` calls; n-body 2.0M). Executable totals differ
  by those alone.
- zstd `test`, llc: the same, plus two conditional tail calls BOLT counts as
  taken and that callgrind adapter not at all (main counts them since). llpc: the same plus
  `HUF_readDTableX1_wksp` (422K instructions), which BOLT does not rewrite.
- zstd `decompress`: BOLT misses `ZSTD_compressBlock_fast_extDict_generic`
  in both (2.52G of 59.6G instructions for llpc, 2.50G of 53.8G for llc) and
  llpc's `HUF_readDTableX1_wksp` (54M); all else agrees as above. Callgrind's
  `Ir` adds the loader and libc: 6.20G against BOLT's 6.16G for llpc on
  `zstd/test`, 162K against 34 for `hello`.
- Not rewritten in zstd (`-print-cfg` IsSimple 0): llpc
  `HUF_readDTableX1_wksp`, `ZSTD_compressBlock_fast_extDict_generic`,
  `ZSTD_compressBlock_doubleFast_extDict_generic`; llc `ZSTD_fillHashTable`,
  `ZSTD_fillDoubleHashTable`, `ZSTD_dedicatedDictSearch_lazy_loadDictionary`,
  `ZSTD_compressBlock_fast_extDict_generic`; clang and llc `-march=native`
  builds also `ZSTD_compressBlock_doubleFast_extDict(_generic)`. All are
  indirect jumps whose table BOLT does not find ("failed to post-process
  indirect branches"), one an indirect tail call it rejects. In function_bench
  only the crt pair.

**Speed.** Wall time, one run under callgrind, the minimum of three
otherwise, of instrumented binaries prepared beforehand (rewriting takes
llvm-bolt 0.3 s for zstd, 0.01 s for a function_bench kernel).
function_bench at a quarter of its `test` iterations; one window with the
one-minute load average at 1.10 before and 1.05 after, other agents idle:

| program | config | native | BOLT | callgrind | callgrind/BOLT |
|---|---|---:|---:|---:|---:|
| zstd/test | llpc | 0.57 s | 2.95 s (5.2x) | 15.3 s (27x) | 5.2 |
| zstd/test | llc | 0.57 s | 3.46 s (6.1x) | 14.8 s (26x) | 4.3 |
| fib | llpc | 0.44 s | 2.54 s (5.8x) | 23.5 s (53x) | 9.3 |
| fib | llc | 0.42 s | 3.60 s (8.6x) | 23.8 s (57x) | 6.6 |
| salsa20 | llpc | 0.37 s | 0.61 s (1.6x) | 2.3 s (6x) | 3.8 |
| salsa20 | llc | 0.35 s | 0.42 s (1.2x) | 2.3 s (7x) | 5.5 |
| fannkuch | llpc | 0.57 s | 1.79 s (3.1x) | 14.0 s (25x) | 7.8 |
| fannkuch | llc | 0.56 s | 1.68 s (3.0x) | 13.5 s (24x) | 8.0 |
| n-body | llpc | 0.42 s | 0.98 s (2.3x) | 5.9 s (14x) | 6.0 |
| n-body | llc | 0.43 s | 0.97 s (2.3x) | 5.3 s (12x) | 5.5 |

On a busy machine (load 1-9, other agents' tests) earlier: zstd
`decompress` 4.8 s native, 14.8 s (llpc) and 18.1 s (llc) instrumented. A
whole `bench.py -e '' --callgrind-summary` of function_bench `train`, both
configurations, with cached builds: 14 min with callgrind, 4 min with BOLT.
BOLT's counter updates save and restore the flags around a locked
increment, so code with many short blocks or calls (fib, zstd) slows down
most.

**AVX-512 and GFNI.** This machine has no AVX-512: llvm-bolt rewrites an
llc `-mattr=+avx512f,+avx512bw,+avx512vl` loop with every EVEX instruction
unchanged but its relocated RIP displacement, and valgrind stops at the
first one; running it needs another CPU. GFNI does run here: llc's and
clang's `-march=native` zstd builds (12 and 14 GFNI instructions) instrument
and reproduce zstd/test's reference output under BOLT, while valgrind 3.26
stops with "Unrecognised instruction".

**Processes.** Four threads running a loop: exact, the counters are shared.
A fork: with a profile per process, the child repeats the parent's counts
before the fork; in one file the merge is inconsistent (the pre-fork call
counted twice, its loop once). An exec: no profile at all, BOLT writes it at
exit. bench.py therefore refuses runs that leave other than one profile.

## 2026-10-19: DynamoRIO counting experiment

Timeboxed investigation on branch `codex_3_dynamorio`, rebased from
`55294e2b` onto `cea1be3c` to use the shared `scripts/asm_summary.py`
classifier and Callgrind branch parser. No backend or bench.py change.
The new standalone repository `/home/matze/dev/dynamorio_flake`, prototype
commit `86b1f96`, packages DynamoRIO `release_11.3.0-1` from source and
provides a C client plus a converter to bench.py's existing instruction CSV.
The measured client binary SHA-256 is
`5dee95472a501fe907d988ebc55b4cd5ece0227113cd8cdfc0aac03f03ba31af`;
its C source hash is
`9088afd49eca480fb7f63fdac2be37d02cf73f74c1ee3f5654db5c024bd9d4d8`.
The standalone repository is finished at `7741373`; its later fixture-runner
and documentation edits do not change that client.

**Setup.** i5-1340P, efficiency CPU 8, Linux 7.3.0-rc2, Clang/LLVM 21.1.8,
Valgrind 3.26.0. DynamoRIO uses locked nixpkgs 26.05 `f3a73bcf`, Clang 21,
zlib/lz4/snappy/libunwind, and the release's exact elfutils submodule commit.
The source build needed Clang instead of GCC 15 (C23 bool probing),
`-fno-builtin` (an unwanted runtime wcslen dependency), a CMake compatibility
policy, and installed stock-client RUNPATH repairs. No kernel privilege,
ptrace/personality workaround or prebuilt binary fallback was needed.
The core, stock samples, extensions and tools build; optional Intel PT and
minizip were omitted. The package retains upstream license notices.

The benchmark executables came through `bench.py --external-flake`:
`test/bench_external`, function_bench `717f74b`, and zstd_bench `e71fb9c8`.
The latter two are standalone repositories. Commands used for preparation:

```sh
.venv/bin/python scripts/bench.py \
  --external-flake hello=test/bench_external \
  --external-flake function=$HOME/dev/function_bench \
  --external-flake zstd=$HOME/dev/zstd_bench \
  --no-run -c clang --offsets 1 -j 4 \
  hello function/fib/test zstd/test
.venv/bin/python scripts/bench.py \
  --external-flake zstd=$HOME/dev/zstd_bench \
  --no-run -c clang --march x86-64-v3 --offsets 1 -j 4 zstd/test
```

These prepare binaries; this experiment then invokes those binaries directly
with reduced repeat counts to keep profiling within the timebox. Salsa20 and
nsieve reuse the identical Clang binaries prepared by the preceding function
suite experiment (`3a5ba9b4` harness). The profiled compiler is Clang, not
llpc; this does not measure llpc code quality. The sampling workloads are:

| Workload | Arguments |
| --- | --- |
| hello | none |
| fib | `--benchmark_min_time=20x --size=32` |
| salsa20 | `--benchmark_min_time=1000000x --size=16` |
| nsieve-bits | `--benchmark_min_time=40x --size=1000000` |
| zstd-v3 | `-b 131072 -l 3 -d 400 data/silesia/dickens` |

Function drivers self-check every iteration. zstd checks round trips, and
native/DynamoRIO/Callgrind stdout agrees on the v3 executable. This is a
sample of the suites, not a full test/train/ref coverage run.

**Accuracy.** The client counts the main image only. Inline atomic basic-block
counters expand to instruction offsets at exit; inline setcc counters record
conditional outcomes. Direct-jump/call elision is disabled. The converter
uses the shared objdump reader and classifier, emitting the same 9-column
rows as Callgrind. Raw block-expansion deltas can repeat an offset; conversion
combines them into one row per disassembled instruction.

| Workload | Callgrind main-image Ir | DynamoRIO main-image count | Difference |
| --- | ---: | ---: | ---: |
| hello | 53 | 65 | +12 |
| fib | 1,332,983,622 | 1,332,983,634 | +12 |
| salsa20 | 1,271,000,180 | 1,271,000,192 | +12 |
| nsieve-bits | 1,448,068,532 | 1,448,068,544 | +12 |
| zstd-v3 | 985,288,888 | 985,288,900 | +12 |
| two-thread IR fixture | 1,000,091 | 1,000,103 | +12 |

Every discrepancy is at an init/fini/PLT instruction or a call to a PLT
entry. Callgrind's default `--skip-plt=yes` charges trampoline work to the
caller: for example hello's puts call receives 6 Ir although it executes
once. Disabling that option removes the call-site inflation. This host's
Callgrind places `.init`, `.fini` and some PLT addresses under object `???`
with relocated addresses, outside bench.py's executable-object filter.
The net missing main-image work is 7 init instructions, 4 fini instructions
and 1 cxa-finalize trampoline instruction. These are attribution differences,
not unexplained kernel discrepancies. For example nsieve's function total
differs by 44 because of its memset call-site costs; the loop addresses agree.
All ordinary conditional branch taken/fallthrough counts agree exactly;
there are no other instruction-address discrepancies or unmapped offsets.
All 24 repeated atomic/single-thread profiles have identical aggregated
instruction and branch counts to their initial corresponding profile.

A deliberate `rep movsb` fixture copying 16 bytes exposes a separate semantic
difference: DynamoRIO counts 1 architectural instruction; Callgrind assigns
17 Ir (iterations plus termination), with internal loop arcs 15 taken and
1 fallthrough. This needs an explicit policy before claiming interchangeable
profiles. Shared-library, dynamic-loader and vDSO instructions are excluded
from both sets of main-image rows. Callgrind's process-wide summary is a
different metric and is not the total shown above; its REP and startup
behavior must not be silently equated to the prototype's main-image count.

**Runtime.** Median of three sequential wall-clock runs, each pinned to CPU 8;
one executable layout, including startup and profile writing. Native samples
are intentionally short, so these are experiment-scale slowdown estimates,
not the project's normal multi-offset compiler comparison. Initial online
tracer timeouts left child processes; those were killed before this repeated
measurement set. No other substantial CPU workload was observed then.

| Workload | Native s | DR atomic s | DR single-thread s | Callgrind s | DR atomic/native | Callgrind/native | Callgrind/DR atomic |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| fib | 0.17736 | 3.25326 | 0.55368 | 12.05313 | 18.34x | 67.96x | 3.70x |
| salsa20 | 0.15420 | 0.31434 | 0.23699 | 1.22951 | 2.04x | 7.97x | 3.91x |
| nsieve-bits | 0.21176 | 5.06789 | 2.29251 | 11.30346 | 23.93x | 53.38x | 2.23x |
| zstd-v3 | 0.09739 | 1.86933 | 0.88382 | 6.10326 | 19.19x | 62.67x | 3.26x |

Atomic-mode run ranges are within 0.22%; native within 1.50%. The largest
range is 6.85% for single-thread nsieve and 4.85% for Callgrind fib. These
are observed ranges, not confidence intervals. The earlier clean-call branch
prototype was not consistently faster; the final inline branch implementation
is faster on all four samples. Atomic counters preserve correctness across
application threads but impose considerable overhead. A thread-local design
could reduce that cost; it was not implemented here. DynamoRIO instruments
only the main image, while Callgrind instruments libraries too: this is a
comparison of ways to obtain the required main-image rows, not equal-scope
whole-process profiling.

**Stock tools and ISA.** `libinscount.so -only_from_app` returns the same 65
instructions for hello but no address rows; drcov supplies coverage, not
frequencies. Offline drcachesim tracing, opcode_mix and view work. Online
opcode_mix/view with instruction encodings timed out on hello and were not
debugged further. All timed-out experiment processes were cleaned up.

Native zstd at `-march=native` executes GFNI `vgf2p8affineqb` at ELF offset
`0x86d3` in HUF_buildCTable_wksp. DynamoRIO executes it and preserves the
round-trip output; Callgrind reports an unrecognised instruction and SIGILL.
The v3 build above allows an apples-to-apples accuracy/runtime comparison.
DynamoRIO's drdisas decodes `62 f1 7d 48 ef c0` as AVX-512 vpxord. This CPU
does not support AVX-512: native, DynamoRIO and Callgrind all receive SIGILL
when executing the LLVM fixture. AVX-512 execution support is therefore
**unverified**, not a demonstrated success or a DynamoRIO failure.

**Decision.** Worth pursuing, but this timebox stops at a packaged prototype.
There is no new bench.py option and no duplicated classifier. General
integration still needs fork counter reset, disjoint pre-exec/execveat dumps,
failed-exec handling, child-image attribution, abnormal-exit validation and
cache keys containing runtime/client identities. The current prototype
rejects fork and does not preserve work before exec. It also needs an
explicit REP/PLT policy and a decision about whole-process versus main-image
Ir. These correctness gaps outweigh exposing an apparently interchangeable
profiler immediately, despite the measured speed and GFNI advantage.

The standalone `check.py` runs the thread/REP fixtures through both tools,
checks every worker instruction and branch, verifies that single-thread mode
rejects a second thread, and checks AVX-512 decoding. It passes in the pinned
dev shell. Flake evaluation, package builds and the documented app launcher
also pass. llparse lint passes; the full suite reports 8,262 passed and
295 skipped in 208.08 seconds. No llpc failure was found: no compiler regression test is implied
by the Callgrind ISA rejection. Raw commands, profiles, comparison JSON,
timing samples and stock-tool diagnostics are retained in
`/home/matze/llparse_bench_state/reports/dynamorio-2026-10-19/`.

## 2026-10-19: SPEC CPU2006 redistributable sources

The suite `bench_suites/spec2006redist` (doc/bench.md) through
`--external-flake`: 403.gcc, 445.gobmk, 456.hmmer and 462.libquantum,
37 workloads, of which the default selection runs the 21 test and train
inputs. Compiler: llparse `3a5ba9b4`; IR from the host's clang 21.1.8
`-O3 -march=native`, llc and clang 21.1.8; i5-1340P, perf on P-core CPU 4,
three runs each, one code position, at most 3% sibling activity. The
references come from the suite's locked shell (nixpkgs nixos-26.05 at
`f3a73bcf`, clang 21.1.8 -O2) and are met exactly by gcc 15.3.0 and by
clang and gcc at -O0 and at -O3 -march=native (with fused multiply-adds)
on all 37 inputs, so every check is a `diff` without tolerances.

llc and clang pass all 21. llpc compiles 445.gobmk (69 units) and
462.libquantum (16 units) completely, and all 17 of their workloads meet
the references. It does not compile three translation units, so 403.gcc
and 456.hmmer report BUILD (TODO.md, "SPEC CPU2006 redist: what fails"):

| Program | Unit | Failure |
|---|---|---|
| 403.gcc (155 units) | `reload.c` | `@find_reloads`: the caller's R15 is lost at a call |
| 403.gcc | `tree.c` | unsupported `llvm.bitreverse.i13` |
| 456.hmmer (57 units) | `core_algorithms.c` | `@P7WeeViterbi` fails verification after `x86_convert_cmovs` |

Cycles of the timed train inputs, llc and clang as a ratio to llpc (below 1:
faster than llpc):

| Workload | llpc | llc | clang |
|---|---:|---:|---:|
| 445.gobmk/train.arb | 11.9G | 0.95 | 0.95 |
| 445.gobmk/train.arend | 110G | 0.95 | 0.94 |
| 445.gobmk/train.arion | 17.2G | 0.95 | 0.95 |
| 445.gobmk/train.atari_atari | 3.25G | 0.96 | 0.95 |
| 445.gobmk/train.blunder | 2.27G | 0.96 | 0.96 |
| 445.gobmk/train.buzco | 25.7G | 0.96 | 0.95 |
| 445.gobmk/train.nicklas2 | 9.27G | 0.95 | 0.95 |
| 445.gobmk/train.nicklas4 | 23.7G | 0.96 | 0.95 |
| 462.libquantum/train.143_25 | 1.50G | 1.34 | 1.34 |
| 403.gcc/train.integrate | BUILD | 1.25G | 1.25G |
| 456.hmmer/train.leng100 | BUILD | 58.2G | 56.4G |

On gobmk llpc executes 8-9% more instructions than llc (188G against 171G
on arend) and its code is 11% larger, with twice the `(%rsp)` accesses
(30329 against 14287); branch misses are the same. libquantum's train
input runs 25% fewer cycles with llpc with 8% more instructions; not
analyzed yet. The ref inputs were not timed (20 s to 5 min each natively).

## 2026-10-19: standalone self-checking function kernels

The standalone repository `/home/matze/dev/function_bench`, commit `717f74b`
(identical source/workload outputs to `2710ac3`), provides thirteen kernels and 39 test/train/ref workloads through the locked
external-flake contract. Compiler measured: llparse `3a5ba9b4`, with no backend
changes. The suite pins nixpkgs 26.05, Clang/LLVM 21.1.8 and GCC 15.3.0; source
provenance is llvm-test-suite `4eee8855ad0dcf5683cb11822314401ea7ea1617`.

All 39 workloads passed for each of llpc, llc and Clang: 117 successful
self-checking runs. llpc compiled both translation units of every executable,
including all empty-asm barriers. No crash or miscompile was found, so there
was no compiler failure requiring a minimal LLVM reproducer. No bench.py or
external-suite contract change was needed.

Each executable has separate C driver and kernel translation units, exact
`--benchmark_min_time=Nx` counts, Google Benchmark-style empty-asm barriers,
and committed per-call expected values. Every iteration restores the same
input state and aborts on mismatch. Native expectations agree between Clang
-O2 and GCC -O2. Corrupting Fibonacci's base case and returning a wrong value
only on its second invocation both abort; the checks do not rely on the last
result or cancellation-prone accumulated checksums. Workloads intentionally
have no VERIFY; bench.py emits an exit-status-only warning for each, reported
to the orchestrator without changing the harness.

Native Clang -O2 scaling was measured on the i5-1340P's efficiency CPU 14
(no SMT sibling), using child user+system CPU time. Each row shows the same
executable/input at N and 2N, with every call self-checked. The two sieves and
Salsa20 use medians of three repeated pairs after the full repository tests
finished; the other rows are single pairs. Other agents were compiling on
this shared machine, so these are work-retention/calibration checks, not
precise cross-kernel speed comparisons. Ratios are 1.916–2.035, consistent
with linear work; no call was optimized out. The first CPU-6 pass overlapped
heavy compilation and showed unreliable ratios, including 3.19 for fib; it
was discarded in favor of the CPU-14 pass below.

| Kernel | Size | test N | O2 CPU seconds N | O2 CPU seconds 2N | 2N/N |
| --- | ---: | ---: | ---: | ---: | ---: |
| ack | 8 | 857 | 12.468 | 24.813 | 1.990 |
| fannkuch | 9 | 185 | 4.130 | 8.232 | 1.993 |
| fib | 32 | 314 | 2.493 | 5.073 | 2.035 |
| fibFP | 32 | 175 | 2.517 | 4.823 | 1.916 |
| n-body | 32 | 985,147 | 4.810 | 9.467 | 1.968 |
| nsieve-bits | 1000000 | 600 | 3.351 | 6.781 | 2.024 |
| nsieve-byte | 1000000 | 600 | 3.200 | 6.396 | 1.999 |
| puzzle | 500000 | 21,055 | 2.535 | 5.109 | 2.015 |
| queens | 11 | 227 | 3.036 | 5.966 | 1.965 |
| salsa20 | 16 | 16,000,000 | 2.766 | 5.547 | 2.005 |
| spectral-norm | 512 | 5,080 | 4.105 | 8.320 | 2.027 |
| tak | 8 | 848 | 4.215 | 8.560 | 2.031 |
| takFP | 8 | 780 | 3.669 | 7.222 | 1.968 |

Train uses 2N and ref 3N with the same size and expected per-call answer.
All native O2 workloads exceed one second on the measurement core. Reset and
checking overhead is included: n-body copies a pristine array each call,
queens clears occupancy arrays, and FP/vector outputs are hashed each time.
The O2 regeneration builds use `-ffp-contract=off`; bench.py retains that flag
but generates shared IR at its normal O3/native policy for the comparison.

The suite checks passed with Clang, GCC, and the llpc-produced binaries at
all committed sizes (three calls each). UBSan found no issue. Both intentional
Fibonacci corruptions exited by SIGABRT (-6), including an error only on call
two of three. Repeated pinned regeneration preserved all committed expected
values and header formatting. llparse lint passed; the full test run passed
8,157 tests with 294 skips in 255.95 seconds, using four workers.

The compiler comparison ran all thirteen `test` workloads on efficiency
CPU 8 (`cpu_atom`, no SMT sibling), taking the median of three perf runs at
one code position. Counters below are billions of user-space cycles; ratios
are llpc divided by the other compiler, so lower is faster in this sample.
All 39 timed configuration/workload combinations passed their self-checks.

The initial P-core attempt reported no idle core (80% observed activity) and
was stopped. The E-core run still shared the machine with other benchmarks
(load average 5.2 at launch). Its SMT-disturbance field is zero because there
is no sibling; that does not establish a quiet machine. These are provisional
single-position baselines, not averaged-layout or isolated-machine claims.
Close ratios should not be ranked. Reset and verification code is included.

| Kernel | llpc Gcycles | llc Gcycles | clang Gcycles | llpc/llc | llpc/clang |
| --- | ---: | ---: | ---: | ---: | ---: |
| ack | 23.227 | 27.793 | 26.154 | 0.836 | 0.888 |
| fannkuch | 9.537 | 9.999 | 10.100 | 0.954 | 0.944 |
| fib | 6.528 | 8.005 | 7.820 | 0.815 | 0.835 |
| fibFP | 7.575 | 6.517 | 8.039 | 1.162 | 0.942 |
| n-body | 11.866 | 12.859 | 12.846 | 0.923 | 0.924 |
| nsieve-bits | 8.844 | 9.186 | 8.416 | 0.963 | 1.051 |
| nsieve-byte | 8.422 | 8.788 | 8.262 | 0.958 | 1.019 |
| puzzle | 6.402 | 6.455 | 3.824 | 0.992 | 1.674 |
| queens | 6.526 | 6.821 | 6.768 | 0.957 | 0.964 |
| salsa20 | 6.856 | 6.493 | 6.512 | 1.056 | 1.053 |
| spectral-norm | 10.887 | 10.858 | 10.858 | 1.003 | 1.003 |
| tak | 7.492 | 10.871 | 8.613 | 0.689 | 0.870 |
| takFP | 7.896 | 9.468 | 8.997 | 0.834 | 0.878 |

Timing command, also inside the pinned suite shell:

```sh
.venv/bin/python scripts/bench.py \
  --external-flake function=/home/matze/dev/function_bench test \
  -c llpc -c llc -c clang --march native --core e --offsets 1 -r 3 -j 4 \
  --allow-dirty --json /tmp/function-timing.json
```

`--allow-dirty` allowed only the pending benchmark-log edit. All shared IR
hashes match the clean validation run, and all 78 timing assembly files are
byte-identical to their clean-validation counterparts. The compiler code is
therefore exactly `3a5ba9b4`. Timing artifacts are in
`/home/matze/llparse_bench_state/work/run-vy3wh0iq`; the raw JSON retains
instruction and branch-miss counters as well as cycles. No benchmark numbers
were added to the suite README or design documents.

Validation command (inside the suite's pinned dev shell, using llparse's
Python environment):

```sh
.venv/bin/python scripts/bench.py \
  --external-flake function=/home/matze/dev/function_bench \
  --no-run -c llpc -c llc -c clang --march native -j 4 \
  --json /tmp/function-validation.json
```

The final joined store output was
`/nix/store/bw7jz6zf590crdkmzsnipwxawy9fsxy7-function-bench`. It contains 26
compilation-database entries and 39 exit-status workloads, with no sandbox
paths or bench.toml. Validation artifacts are in
`/home/matze/llparse_bench_state/work/run-xio1gjiz`; JSON, logs and scaling
samples are retained under
`/home/matze/llparse_bench_state/reports/function-2026-10-19/`.

## 2026-10-19: zstd on the Silesia and Canterbury corpora

**Suite:** `~/dev/zstd_bench` at `e71fb9c` (doc/bench.md, "zstd on the
Silesia and Canterbury corpora"): zstd 1.5.7 without assembly or threads,
four workloads over Silesia and Canterbury's large corpus, run with
`--external-flake zstd=~/dev/zstd_bench`. Compiler `claude_3_zstd`
(`0ddab0d2` plus docs); LLVM/Clang 21.1.8; i5-1340P under other agents' load
(load average 5 to 8 of 16 CPUs).

**Coverage:** llpc compiles all 27 translation units, and all four workloads
print their references exactly with `-march=native` and with
`--march x86-64-v3`. Before this branch, seven units stopped at
`llvm.prefetch` and `llvm.x86.bmi.bzhi.64`, the program did not link for
want of `.weak` on zstd's extern_weak tracing hooks, and with x86-64-v3 nine
units failed an assertion zeroing the destination of a 32-bit `lzcnt` or
`popcnt` (false-dependency tuning). Each has a test now (`prefetch_asm.mi`,
`bzhi_asm.mi`, `weak_declarations_asm.mi`, `count_false_dependency_asm.mi`).

**Instructions** (callgrind `Ir`, `--march x86-64-v3`; llc's and clang's
native code uses GFNI, which valgrind 3.26 cannot run):

| Workload | llpc | llc | clang | llpc / llc |
|---|---:|---:|---:|---:|
| `zstd/test` | 6.20G | 6.01G | 6.02G | 1.03 |
| `zstd/train` | 19.1G | 18.3G | 18.2G | 1.04 |
| `zstd/ref` | 55.7G | 53.3G | 53.2G | 1.05 |
| `zstd/decompress` | 63.3G | 57.6G | 57.7G | 1.10 |

`perf stat` instructions with `-march=native` give the same picture: llpc
139G, llc 130G, clang 130G over the four.

**Cycles** (`-march=native`, `-r 5`, P-core): only `zstd/decompress` ran
undisturbed for all three: llpc 18.5G, llc 18.2G, clang 18.2G. The others
had a busy SMT sibling in most runs (llpc/llc 24.0G/20.7G for `ref`,
2.19G/2.31G for `test`, 7.44G/7.11G for `train`) and need a quiet machine.

**Static:** llpc 169,003 instructions, 7,137 `jmp`, 38,428 `(%rsp)`
accesses (x86-64-v3); llc 137,860 / 4,689 / 18,675.

**Where the instructions go** (`zstd/decompress`, x86-64-v3):
`ZSTD_decompressSequences` 35.3G against llc's 31.5G and
`HUF_decompress4X1_usingDTable_internal` 4.30G against 2.91G make most of
the gap. Both inner loops spill under pressure in either compiler; in the
first, llpc reloads the same table bases from the stack for each of their
uses (`mov 0xe0(%rsp),%r12` before every access), where llc loads each once
per iteration. The cause in the allocator is not verified yet.

## 2026-10-19: llpc versus llc next candidates

**Scope:** docs-only follow-up to the first wins audit below. Compiler
`38520c6e`; LLVM/Clang 23.1.0; i5-1340P; shared `znver2` IR from suite
`4eee8855ad0dcf5683cb11822314401ea7ea1617`. The supplied halves still measure
`0283f861`, suite `95569a773`, native Rome/Genoa targets. The local suite
revision differs and the VM assembly is unavailable; local results verify
mechanisms, not a bit-identical replay of those machines.

**Selection:** the next ten unexamined cycle candidates are ranks 10–19,
including wc, which was listed but not investigated in the first audit.
Add functionobjects, C++ heapsort and primes for the leading remaining
instruction/static candidates. C fib2 and C Ackermann duplicate mechanisms
already covered by their C++ versions; no new profile is claimed for them.
This is not an arbitrary combined score: the columns show each source rank
independently, across valid pairs from both halves. Static ranking includes
untimed entries. All ratios are llpc / llc; lower is better.

| Benchmark | Half | Cycle rank / ratio | Instruction rank / ratio | Static rank / ratio |
|---|---:|---:|---:|---:|
| Shootout-C++/wc@stdin20000000 | 1 | 10 / 0.95604 | 40 / 1.00569 | 31 / 1.00787 |
| MultiSource/Benchmarks/Ptrdist/ks | 1 | 11 / 0.96529 | 11 / 0.96158 | 138 / 1.12721 |
| Shootout-C++/random | 1 | 12 / 0.96549 | 59 / 1.08328 | 18 / 1.00000 |
| Shootout/heapsort | 2 | 13 / 0.98166 | 9 / 0.94958 | 83 / 1.07724 |
| MultiSource/Benchmarks/VersaBench/bmm | 1 | 14 / 0.98219 | 32 / 1.00031 | 158 / 1.13531 |
| MultiSource/Benchmarks/Trimaran/enc-rc4 | 2 | 15 / 0.98529 | 46 / 1.03033 | 273 / 1.31992 |
| Misc/richards_benchmark | 1 | 16 / 0.98546 | 19 / 0.99756 | 72 / 1.06637 |
| BenchmarkGame/spectral-norm | 1 | 17 / 0.98548 | 10 / 0.95643 | 44 / 1.03207 |
| CoyoteBench/huffbench | 2 | 18 / 0.98746 | 47 / 1.03521 | 94 / 1.09217 |
| McGill/queens | 1 | 19 / 0.99098 | 48 / 1.03767 | 86 / 1.08202 |
| Adobe-C++/functionobjects | 1 | 24 / 0.99683 | 4 / 0.92599 | 70 / 1.06405 |
| MultiSource/Benchmarks/Prolangs-C++/primes | 1 | 37 / 1.00238 | 21 / 1.00000 | 4 / 0.91026 |
| Shootout-C++/heapsort | 1 | 53 / 1.02365 | 8 / 0.94936 | 5 / 0.94304 |

**Local instruction confirmation.** Every configuration passed the harness's
reference-output check; the same IR hash feeds both backends for each pair.
Callgrind totals include libraries; exclusive hot-function counts below do
not. RSP references exclude pushes/pops and RBP-relative frame accesses.
Static instruction counts exclude emitted alignment padding and measure
instructions, not bytes.

```sh
# LLVM 23 clang-wrapper and llvm bin directories first in PATH
.venv/bin/python scripts/bench.py \
  --state /home/matze/bench_state_codex3_llvm_comparison --march znver2 \
  -c llpc -c llc --callgrind -e '' --core any -j 4 \
  --json /tmp/codex3_llvm_comparison_next.json \
  'Shootout-C++/wc@stdin20000000' MultiSource/Benchmarks/Ptrdist/ks \
  Shootout-C++/random Shootout/heapsort MultiSource/Benchmarks/VersaBench/bmm \
  MultiSource/Benchmarks/Trimaran/enc-rc4 Misc/richards_benchmark \
  BenchmarkGame/spectral-norm CoyoteBench/huffbench McGill/queens \
  Adobe-C++/functionobjects Shootout-C++/heapsort \
  MultiSource/Benchmarks/Prolangs-C++/primes
.venv/bin/python scripts/bench_diff.py run \
  /home/matze/bench_state_codex3_llvm_comparison/work/run-ppvsnuw3 \
  --a llc --b llpc --top 25
```

| Program | llpc Ir | llc Ir | Ir ratio | Static llpc / llc |
|---|---:|---:|---:|---:|
| Shootout-C++/wc@stdin20000000 | 3,825,579,663 | 3,803,939,599 | 1.00569 | 128 / 127 |
| MultiSource/Benchmarks/Ptrdist/ks | 4,227,846,987 | 4,396,772,896 | 0.96158 | 1400 / 1242 |
| Shootout-C++/random | 5,202,932,021 | 4,802,932,990 | 1.08328 | 68 / 69 |
| Shootout/heapsort | 3,422,682,089 | 3,613,859,506 | 0.94710 | 148 / 158 |
| MultiSource/Benchmarks/VersaBench/bmm | 7,698,454,034 | 7,696,103,784 | 1.00031 | 344 / 303 |
| MultiSource/Benchmarks/Trimaran/enc-rc4 | 4,966,171,546 | 4,660,171,519 | 1.06566 | 437 / 360 |
| Misc/richards_benchmark | 3,921,171,793 | 3,930,745,286 | 0.99756 | 707 / 663 |
| BenchmarkGame/spectral-norm | 1,760,817,840 | 1,841,057,975 | 0.95642 | 354 / 343 |
| CoyoteBench/huffbench | 77,184,305,299 | 74,596,785,631 | 1.03469 | 630 / 587 |
| McGill/queens | 4,339,504,737 | 4,181,934,150 | 1.03768 | 343 / 317 |
| Adobe-C++/functionobjects | 7,768,463,167 | 8,359,757,148 | 0.92927 | 3384 / 3185 |
| Shootout-C++/heapsort | 3,425,446,578 | 3,616,624,203 | 0.94714 | 148 / 158 |
| MultiSource/Benchmarks/Prolangs-C++/primes | 706,304,403 | 706,304,408 | 1.00000 | 71 / 78 |

**Attribution:**

- KS `FindMaxGpAndSwap`: 4,219,526,540 / 4,388,380,803 Ir.
  llc's nonempty-net entry jump executes 137,446,368 times; llpc's null
  test branches directly into the scan instead. Total unconditional jumps
  are 36,791,385 / 174,294,884; integer moves 1,090,638,964 / 1,122,249,118.
  This explains most of the work reduction, without claiming fewer spills:
  explicit RSP accesses are 507,849 / 474,099.
- C and C++ heapsort `main`: both local variants are
  3,422,516,870 / 3,613,694,287 Ir. Integer moves are
  349,213,718 / 535,180,832; comparisons, floating comparisons, sign
  extensions and heap data accesses agree. Reusing the selected child index
  removes recurrent copies; llc also executes 11,999,999 padding NOPs where
  llpc executes essentially none. C++'s static win also reproduces,
  including a smaller uncalled out-of-line heapsort. Both local variants
  have the same static counts, unlike the native-target VM pair.
- Spectral-norm `eval_AtA_times_u`: 1,760,640,460 / 1,840,880,600 Ir.
  Each inner loop runs 80,000,000 times; the transposed half retains a
  multiply in llpc while llc uses a sum recurrence, a copied old sum, a
  growing step and extra counter updates. The ordinary half multiplies on
  both sides. This accounts for the extra 80,000,000 llc instructions plus
  outer-loop setup, not a different FP computation.
- Functionobjects' function-pointer quicksort specialization:
  1,719,060,300 / 2,205,894,900 Ir. llc executes 192,130,500 pivot-register
  copies, 94,854,300 distance-counter increments, 54,000,000 pushes and
  54,000,000 pops; llpc reloads directly into comparator arguments, computes
  the distance at exit, and has 15,300,000 pushes and pops each. Each of the
  four inlined-comparator quicksort specializations is
  434,196,300 / 490,013,400 Ir. Those both guard base returns before frames;
  their difference includes the distance counter and less saved state.
  LLVM's before/after `loop-reduce` dump creates `%lsr.iv` / `%lsr.iv.next`
  on the backward scan, feeding an outer continuation check. This isolates
  the origin of that counter, not the entire timing difference.
- Richards `workfn`: 137,257,069 / 151,215,415 Ir; `schedule`:
  2,307,917,030 / 2,327,222,582; `idlefn`: 215,000,067 / 195,000,071;
  `handlerfn`: 776,939,816 / 773,249,418. Cheap frame-free return paths
  and different dispatch layout save work, partly offset by other paths.
- WC `main`: 1,859,360,096 / 1,837,720,095 Ir. Both scan stream buffers;
  whitespace comparison order and increment/exit placement differ. No
  instruction saving supports the VM cycle lead.
- C++ random `main`: 5,200,000,051 / 4,800,000,054 Ir. The extra
  recurrence copy executes 400,000,000 times; the magic-number signed
  remainder sequence is otherwise the same, with no hot stack traffic.
- BMM `matmult`: 7,669,881,465 / 7,669,595,360 Ir. Its explicit stack
  accesses are 33,575,168 / 30,310: llpc saves a row pointer on entry to
  the inner loop, llc keeps it in a register. The dominant load/FMA/index
  loop has the same work with different instruction order.
- RC4 `main`: 4,951,200,303 / 4,645,200,290 Ir. Key setup's index-reset
  zero is rematerialized 307,200,000 times in llpc, kept in a register by
  llc. The standalone `rc4_crypt` is not executed; comparing only that
  listing would miss the dominant inlined setup.
- McGill queens `find`: 4,339,337,343 / 4,181,766,753 Ir; explicit RSP
  accesses 432,984,097 / 54,351,509. That reference gap excludes llc's
  pushes/pops, but the extra llpc recursive-path copies and spills are real.
- Primes `filter::out`: 694,228,262 Ir on each side. `main`:
  182,299 / 182,304. Fewer saved registers and different residency make
  wrappers smaller, not the hot recursive virtual-call/divide loop.
  `sieve::out` is not entered: its source work is already inlined in main.
- Huffbench `compdecomp`: 76,968,125,262 / 74,380,606,242 Ir. The llpc encoder
  materializes a full-width zero/SETNE/add where llc ORs into the shifted
  byte accumulator; decoder control flow also differs. More executed work
  does not support the VM lead as a bit-packing improvement.

The preserved LSR dump was produced by LLVM 23:

```sh
llc -O2 -relocation-model=pic -print-before=loop-reduce \
  -print-after=loop-reduce \
  -filter-print-funcs=_Z9quicksortIPd17less_than_functorEvT_S2_T0_ \
  STATE/ll_files/ir/Adobe-C++_functionobjects.ll -o /tmp/functionobjects.s
```

Artifacts: `work/run-ppvsnuw3` under the state above holds executable checks,
assembly, Callgrind profiles and annotated disassembly. `reports/next/` holds
the JSON, logs, ranking/profile extraction scripts, static diff and LSR dump.

**Exploratory cycles across code positions.** Same compiler and target,
`--core p --offsets 4 --all-offsets -r 3 -j 2`, without Callgrind, on the
same thirteen programs. The instruction profiles had finished before this
sweep began. CPU 2, SMT sibling 3; the controller excludes both. Startup
reported load average 2.3. No exclusive quiet window was reserved; sibling
activity below limits the strength of timing conclusions.

Artifacts: `work/run-nec268lw`, per-position `*.perf.json`, with aggregate
JSON and log in `reports/next/`. Each average is the mean of four position
medians, each median from three perf runs. Ranges are the minimum and maximum
of those medians, in billions of cycles. Disturbance is the larger maximum
sibling activity of the two configurations. Position ranges are not
statistical confidence intervals.

| Program | Cycle ratio | llpc range (G) | llc range (G) | Disturbance |
|---|---:|---:|---:|---:|
| Shootout-C++/wc@stdin20000000 | 0.9711 | 1.229–1.313 | 1.294–1.365 | 7.5% |
| MultiSource/Benchmarks/Ptrdist/ks | 0.9495 | 1.194–1.306 | 1.292–1.318 | 7.9% |
| Shootout-C++/random | 1.0272 | 5.781–5.795 | 5.624–5.664 | 2.6% |
| Shootout/heapsort | 0.9927 | 6.048–6.331 | 5.974–6.373 | 3.2% |
| MultiSource/Benchmarks/VersaBench/bmm | 1.0066 | 2.565–2.574 | 2.550–2.555 | 2.8% |
| MultiSource/Benchmarks/Trimaran/enc-rc4 | 0.9804 | 2.587–2.753 | 2.638–2.781 | 1.3% |
| Misc/richards_benchmark | 0.9990 | 1.519–1.541 | 1.524–1.545 | 2.2% |
| BenchmarkGame/spectral-norm | 1.0018 | 0.642–0.644 | 0.642–0.642 | 4.5% |
| CoyoteBench/huffbench | 0.9611 | 25.479–26.645 | 26.627–27.339 | 2.5% |
| McGill/queens | 0.9716 | 4.993–5.579 | 5.230–5.503 | 2.0% |
| Adobe-C++/functionobjects | 0.9857 | 8.295–8.443 | 8.444–8.520 | 1.3% |
| Shootout-C++/heapsort | 0.9573 | 6.034–6.311 | 6.325–6.681 | 0.6% |
| MultiSource/Benchmarks/Prolangs-C++/primes | 1.0031 | 0.525–0.528 | 0.524–0.526 | 5.0% |

**Interference retry.** The first sweep flagged WC's llpc result (7.5%)
and KS's llc result (7.9%); retain those rows as disturbed observations,
not confirmations. Repeat only those two with `--cpu 6 --remeasure-perf`,
otherwise the same four positions and three repetitions. `--allow-dirty`
permits the pending documentation changes; compiler code is still exactly
`38520c6e`. CPU 6, sibling 7, excluded from controller affinity. Startup
load average 1.8. Neither retry triggers the harness's disturbance warning;
residual activity is shown rather than calling the run exclusive.
Artifacts: `work/run-wfv1klz3`, retry JSON/log in `reports/next/`.

| Program | Cycle ratio | llpc range (G) | llc range (G) | Disturbance |
|---|---:|---:|---:|---:|
| Shootout-C++/wc@stdin20000000 | 0.9496 | 1.209–1.271 | 1.297–1.357 | 4.9% |
| MultiSource/Benchmarks/Ptrdist/ks | 0.9558 | 1.191–1.304 | 1.269–1.314 | 2.6% |

KS's repeat retains its lead and its instruction saving; WC retains a lead
with separated position ranges but no identified throughput mechanism.
Random and BMM reverse their VM leads locally. Richards, spectral-norm and
primes are effectively tied. Heapsort and functionobjects have both verified
work reductions and local average leads, with different position sensitivity.
RC4, huffbench and queens retain local leads despite more instructions;
their dependency/layout causes remain unresolved. These observations do not
justify labelling every small VM lead noise or promising a portable speedup.
No compiler bug was found during these output checks; no compiler code or
regression fixtures were changed.

## 2026-10-19: llpc versus llc wins audit

**Scope:** `doc/llvm_comparison.md`; compiler `b2e07d0b`, no compiler changes.
The supplied VM results measure `0283f861`, LLVM 23.1.0 and suite `95569a773`.
Sources: `/home/matze/dev/llparse_bench_results/half1_vultr1.json` and
`half2_vultr2.json`, with their READMEs. Half 1 ran on EPYC Rome; half 2 on
EPYC Genoa. Both used native targets, a single code position and three perf
samples. These are separate machines, not a combined same-host experiment.
All ratios below are **llpc / llc**; lower is better. Rank only pairs whose
status is `ok` and whose relevant counters are present.

**Supplied cycle ranking, first ten:**

| Benchmark | Half | Cycles | Instructions | Static instructions |
|---|---:|---:|---:|---:|
| Shootout-C++/ackermann | 1 | 0.6354 | 0.9412 | 0.9747 |
| BenchmarkGame/recursive | 2 | 0.8289 | 0.8114 | 1.0357 |
| MultiSource/Benchmarks/Ptrdist/yacr2 | 2 | 0.8885 | 0.9749 | 1.1693 |
| Misc/salsa20 | 2 | 0.9054 | 1.0381 | 1.0312 |
| MultiSource/Benchmarks/Trimaran/enc-md5 | 1 | 0.9069 | 1.0548 | 1.0711 |
| Shootout/sieve | 2 | 0.9207 | 1.0040 | 0.8953 |
| MultiSource/Benchmarks/Fhourstones-3.1/fhourstones3.1 | 1 | 0.9267 | 1.0779 | 1.2075 |
| Misc/mandel-2 | 2 | 0.9341 | 0.9376 | 1.0676 |
| MultiSource/Benchmarks/BitBench/drop3 | 2 | 0.9509 | 1.0235 | 1.0433 |
| Shootout-C++/wc@stdin20000000 | 1 | 0.9560 | 1.0057 | 1.0079 |

**Supplied instruction ranking, first ten:**

| Benchmark | Half | Instructions | Cycles |
|---|---:|---:|---:|
| Shootout/fib2 | 1 | 0.7308 | 1.0017 |
| Shootout-C++/fibo | 2 | 0.7309 | 1.0000 |
| BenchmarkGame/recursive | 2 | 0.8114 | 0.8289 |
| Adobe-C++/functionobjects | 1 | 0.9260 | 0.9968 |
| Misc/mandel-2 | 2 | 0.9376 | 0.9341 |
| Shootout/ackermann@12 | 2 | 0.9412 | 1.2000 |
| Shootout-C++/ackermann | 1 | 0.9412 | 0.6354 |
| Shootout-C++/heapsort | 1 | 0.9494 | 1.0237 |
| Shootout/heapsort | 2 | 0.9496 | 0.9817 |
| BenchmarkGame/spectral-norm | 1 | 0.9564 | 0.9855 |

**Supplied static ranking, first five (including untimed entries):**

| Benchmark | Half | Static instructions |
|---|---:|---:|
| Misc/evalloop | 1 | 0.7468 |
| MultiSource/Benchmarks/Prolangs-C++/fsm | 2 | 0.8646 |
| Shootout/sieve | 2 | 0.8953 |
| MultiSource/Benchmarks/Prolangs-C++/primes | 1 | 0.9103 |
| Shootout-C++/heapsort | 1 | 0.9430 |

**Local confirmation.** i5-1340P, LLVM/Clang 23.1.0, Python 3.14;
suite `4eee8855ad0dcf5683cb11822314401ea7ea1617`, target `znver2` for both
backends. The VM suite revision is unavailable in the local clone. Each
local pair consumes the same optimized IR, with identical hardening options;
JSON records its SHA-256. This is not an exact replay of the VM binaries.
All twelve programs passed the harness's output checks for both backends.

Commands (LLVM 23's clang-wrapper and llvm bin directories first in PATH):

```sh
.venv/bin/python scripts/bench.py \
  --state /home/matze/bench_state_codex3_llvm_comparison --march znver2 \
  -c llpc -c llc --callgrind -e '' --core any -j 4 \
  --json /tmp/codex3_llvm_comparison.json \
  Shootout-C++/ackermann BenchmarkGame/recursive \
  MultiSource/Benchmarks/Ptrdist/yacr2 Misc/salsa20 \
  MultiSource/Benchmarks/Trimaran/enc-md5 Shootout/sieve \
  MultiSource/Benchmarks/Fhourstones-3.1/fhourstones3.1 Misc/mandel-2 \
  Shootout-C++/fibo MultiSource/Benchmarks/BitBench/drop3 \
  Misc/evalloop MultiSource/Benchmarks/Prolangs-C++/fsm
.venv/bin/python scripts/bench_diff.py run \
  /home/matze/bench_state_codex3_llvm_comparison/work/run-yda_760s \
  --a llc --b llpc --top 18
```

Artifacts: the above run directory retains assembly, executables, raw
Callgrind profiles and annotated disassembly. Copies of the JSON, logs,
static comparison and function-count extraction script are under that
state's `reports/` directory. Whole-run Callgrind counts include libraries;
function counts below are exclusive executable instructions. NOPs count as
instructions. Explicit stack references exclude pushes/pops and do not
alone measure all stack traffic.

| Program | llpc Ir | llc Ir | Ir ratio | Static llpc / llc |
|---|---:|---:|---:|---:|
| Shootout-C++/ackermann | 5,728,178,717 | 6,085,961,298 | 0.94121 | 77 / 79 |
| BenchmarkGame/recursive | 3,715,795,926 | 4,579,352,589 | 0.81142 | 174 / 168 |
| MultiSource/Benchmarks/Ptrdist/yacr2 | 4,269,152,836 | 4,377,867,557 | 0.97517 | 7187 / 6141 |
| Misc/salsa20 | 45,790,560,937 | 44,109,562,541 | 1.03811 | 264 / 258 |
| MultiSource/Benchmarks/Trimaran/enc-md5 | 6,929,014,892 | 6,569,013,148 | 1.05480 | 1295 / 1209 |
| Shootout/sieve | 21,847,203,417 | 21,976,913,450 | 0.99410 | 45 / 53 |
| MultiSource/Benchmarks/Fhourstones-3.1/fhourstones3.1 | 4,076,741,786 | 3,782,167,366 | 1.07789 | 1606 / 1330 |
| Misc/mandel-2 | 2,354,894,383 | 2,511,737,344 | 0.93756 | 156 / 148 |
| Shootout-C++/fibo | 9,696,159,233 | 13,266,449,831 | 0.73088 | 66 / 66 |
| MultiSource/Benchmarks/BitBench/drop3 | 1,915,160,573 | 1,871,158,176 | 1.02352 | 313 / 300 |
| Misc/evalloop | 3,224,465,476 | 1,639,466,228 | 1.96678 | 348 / 466 |
| MultiSource/Benchmarks/Prolangs-C++/fsm | 2,938,343 | 2,938,342 | 1.00000 | 281 / 269 |

**Attribution from annotated hot functions:**

- `recursive::tak`: 956,490,934 versus 1,730,634,585 Ir. llpc's base return
  executes 54,381,566 times without pushes or frame allocation. llc saves
  and restores five registers on every call, base cases included.
  `ack` is 1,430,968,031 versus 1,520,381,025; `fibFP` is
  1,328,165,690 versus 1,328,165,691. The main gain is `tak`, not `fibFP`.
- C++ `Ack`: 5,725,247,225 versus 6,083,030,142 Ir. llc's entry jump
  executes 357,815,670 times; llpc avoids it but executes a padding NOP
  that often. The argument decrement/copy becomes a single LEA. The
  common loop exit falls through in llpc instead of taking llc's exit jump.
- C++ `fib`: 9,693,230,284 versus 13,263,519,935 Ir. The base case lies
  before llpc's pushes; llc sets up its saved-register accumulator first.
- Mandel's inlined loop in `main`: 2,352,768,788 versus 2,509,611,749 Ir.
  llc's old-counter copy executes 156,841,345 times. llpc compares the old
  register then increments it with flag-preserving LEA, avoiding the copy.
- `Maze3`: 3,383,684,320 versus 3,506,493,280 Ir, with 132,935,260 versus
  167,421,200 explicit stack references. The dominant scans have register
  bounds in both builds. llc also executes more alignment NOPs; this is
  not a new vector or addressing-mode advantage in the scan itself.
- `salsa20`: 41,285,321,932 versus 40,108,623,017 Ir, with 6,253,314,234
  versus 6,387,794,110 explicit stack references. Same scalar RORX rounds,
  different schedules, allocation and red-zone/frame choices.
- `md5_process`: 6,871,630,630 versus 6,503,650,410 Ir; 327,982,370 versus
  407,978,070 explicit stack references. llpc's additional XOR/move work
  trades against llc's ANDN/OR forms and extra stack accesses.
- `ab`: 3,847,431,563 versus 3,555,699,135 Ir; 468,869,555 versus
  242,855,682 explicit stack references. The VM timing lead cannot be
  credited to fewer instructions or better spill counts.
- `drop_0xx`: 1,914,990,600 versus 1,870,988,220 Ir. No hot explicit
  stack accesses; branch layout and bit-packing sequences differ.
- `evalloop::eval`: 269 versus 378 static instructions, but 2,814,500,000
  versus 1,229,400,000 executed instructions. Shared dispatch saves code
  size while adding jumps/transfers and an unfused target load.
- `fsm`: the supplied static ratio does not reproduce. Locally llpc has
  281 static instructions versus llc's 269, and the test runs little of
  either state-machine implementation. Original VM assembly is needed
  before assigning the discrepancy to the target, frontend or suite.

**Exploratory local cycles, four positions.** Same compiler, target and
state as above; `--core p --offsets 4 --all-offsets -r 3 -j 2`, without
`--callgrind`, on the eight programs below. Artifacts:
`work/run-dyh925_i`, with per-position `*.perf.json`; aggregate JSON and
log are copied to `reports/`. CPU 6, SMT sibling 7, controller excluded
from both. The harness reported load average 2.1 at startup. This was not
an exclusive quiet window. In particular, reject Fibonacci as cycle evidence:
its llc samples reached 100% sibling disturbance.

Each average is the mean of four per-position medians; each range is the
minimum and maximum of those medians, in billions of cycles. Disturbance
is the larger maximum sibling activity of the two configurations. These
are exploratory comparisons, not claims about cross-host speedups.

| Program | Cycle ratio | llpc range (G) | llc range (G) | Disturbance |
|---|---:|---:|---:|---:|
| Shootout-C++/ackermann | 0.6360 | 1.671–1.979 | 2.549–2.944 | 3.6% |
| MultiSource/Benchmarks/Ptrdist/yacr2 | 1.0608 | 1.167–1.381 | 1.120–1.211 | 5.9% |
| Misc/salsa20 | 1.0042 | 11.682–11.691 | 11.629–11.644 | 1.0% |
| MultiSource/Benchmarks/Trimaran/enc-md5 | 0.8788 | 3.123–3.131 | 3.557–3.561 | 1.1% |
| Shootout/sieve | 0.8625 | 5.520–6.944 | 7.082–7.980 | 0.6% |
| MultiSource/Benchmarks/Fhourstones-3.1/fhourstones3.1 | 1.0199 | 2.523–2.560 | 2.424–2.534 | 2.6% |
| MultiSource/Benchmarks/BitBench/drop3 | 0.9799 | 0.381–0.399 | 0.382–0.419 | 0.0% |
| Shootout-C++/fibo | 0.8727 | 4.007–4.564 | 4.302–5.351 | 100.0% |

Ackermann, enc-md5 and sieve retain their leads across these local positions.
Yacr2 and Fhourstones reverse the VM ranking; salsa20 is nearly tied.
Drop3's small local lead has overlapping position ranges. Fibonacci's
instruction saving remains valid, but its disturbed cycle samples do not.
Mandel and recursive were confirmed by instruction profiles, not newly timed
in this sweep. Do not mistake less executed work for a measured cycle gain.

**Rejected MD5 hypothesis.** To test whether llc's three-input LEAs explain
its loss, an analysis script replaces 63 `lea disp(base,index), dst` operations
inside `md5_process` with `lea (base,index), dst; add disp, dst`. It verifies
that the straight-line function has no EFLAGS consumers and leaves memory
accesses and register assignments unchanged. Both original and perturbed
assembly are linked with the same LLVM 23 clang wrapper; all outputs match
for argument `10` at offsets 0/16/32/48. This changes no compiler code.
The script alternates variants over three repetitions, pinning the program
to CPU 6 and the perf controller to CPU 0, with cycles/instructions user events.
A later activity snapshot found sibling 7 busy, so these are also exploratory.

| MD5 assembly | Offset 0 cycles | 16 | 32 | 48 | Average |
|---|---:|---:|---:|---:|---:|
| llc original | 3,662,282,822 | 3,651,376,977 | 3,558,909,795 | 3,702,109,167 | 3,643,669,690 |
| Split LEAs | 4,180,632,427 | 4,155,990,573 | 4,088,631,728 | 4,161,218,493 | 4,146,618,305 |

Splitting makes this build slower (1.1380), rather than closing the gap.
LLVM 23 `llvm-mca -mcpu=alderlake -iterations=1` on the function, with CFI
removed, agrees in direction: 813 instructions / 633 modeled cycles become
876 / 696. These are model estimates, not hardware latency measurements;
MCA ignores the return's control transfer. This rejects the simple LEA
explanation without identifying which remaining allocation/scheduling or
boolean-expression difference causes the win.

Probe source, assembly, binaries, raw perf files and JSON:
`/home/matze/bench_state_codex3_llvm_comparison/md5_lea_probe/`;
the script and MCA reports are also in `reports/`. No compiler bug was
found during the successful local output checks. No code or regression
fixtures were changed; the design note proposes tests for the confirmed
mechanisms and explicitly leaves unresolved timing causes open.

## 2026-10-19: portable static gaps and packed saturation in GSM

**Scope and setup:** follow-up to the vultr investigation below, excluding
AVX-512, the previously repaired wide comparisons and masked accesses, and
the timed cases already investigated there. Baseline for this follow-up is
`cb2d8e2d`: main `750399e1` plus truncated-square narrowing. The latter was
retained while rebasing; the superseded comparison fix and its overlapping
report were dropped.

Clang and llc 23.1.0, `scripts/bench.py --march znver2 --code-size all
--no-run`, local llvm-test-suite `4eee8855ad0dcf5683cb11822314401ea7ea1617`,
i5-1340P. Both configurations compile the same IR. All programs below pass
their reference-output checks, including HACC (its old local failure is no
longer present). These are instruction counts, not byte sizes. `%rsp`
references include locals and saved registers as well as spills. No local
cycles are extrapolated to the vultr machines.

Artifacts under `/home/matze/llparse_bench_state/codex_2_bench/`:
`work/run-b7unb552` is the baseline and llc comparison;
`reports/codex2-portable-main.json` records IR hashes and checks.
`scripts/bench_diff.py run ... --a llpc --b llc` ranks the functions;
the explanations below also compare their assembly.

| Program | Baseline instructions | llc instructions | Baseline / llc `%rsp` references |
|---|---:|---:|---:|
| mediabench/gsm/toast | 17,908 | 8,371 | 1,558 / 449 |
| MiBench/telecomm-gsm | 17,908 | 8,371 | 1,558 / 449 |
| ASC_Sequoia/IRSmk | 2,424 | 1,648 | 1,007 / 679 |
| BitBench/uuencode | 963 | 667 | 57 / 10 |
| Misc/mandel | 107 | 81 | 15 / 10 |
| Shootout-C++/lists1 | 671 | 516 | 122 / 54 |
| Shootout-C++/ary2 | 135 | 126 | 21 / 0 |
| Stanford/Puzzle | 1,053 | 947 | 30 / 6 |
| HACCKernels | 1,318 | 1,037 | 229 / 123 |
| TSVC Expansion-dbl | 10,168 | 10,159 | 198 / 7 |
| TSVC Searching-dbl | 9,442 | 9,364 | 170 / 28 |

### Fixed: GSM's scalarized packed saturation

`llvm.{s,u}{add,sub}.sat` on byte and word vectors was unrolled, despite
SSE2 and AVX2 having exact packed forms. GSM's saturated word subtraction
turned into extracts, scalar overflow tests, conditional moves and inserts.
The shared opcode lookup now keeps these calls packed through legalization
and selects `padds*`, `psubs*`, `paddus*` or `psubus*`. VEX conversion and
memory folding cover XMM and YMM; subtraction never commutes its arguments.
Other lane widths keep their scalar fallback.

**Change:** `69359227`. Both GSM copies now have 10,629 instructions and
857 stack references: 40.65% fewer instructions than the rebased baseline.
Artifacts are `work/run-xpib_cc9` and
`reports/codex2-saturation-gsm-final.json`; both pass their suite checks.

| Function | Before / after / llc instructions | Before / after / llc stack references |
|---|---:|---:|
| `Gsm_Long_Term_Predictor` | 3,641 / 1,174 / 737 | 410 / 158 / 9 |
| `Gsm_LPC_Analysis` | 3,939 / 1,939 / 1,527 | 146 / 70 / 76 |
| `Gsm_Coder` | 2,469 / 295 / 295 | 370 / 49 / 33 |
| `Gsm_Long_Term_Synthesis_Filtering` | 762 / 239 / 208 | 52 / 0 / 0 |

Callgrind 3.26, MiBench's `-fps -c large.au`, whole process including
libraries: baseline 671,236,022 Ir, candidate 602,930,192, llc 486,143,703.
The candidate saves 10.18% of executed instructions; this is an observed
dynamic benefit, not just shorter cold code. Profiles come from the retained
executables through `scripts/bench.py:cached_callgrind()` with the original
runtime directories. The executable-adjacent `.callgrind` and
`.callgrind.asm` links retain the profiles; counts and paths are in
`reports/codex2-saturation-profiles.json` (baseline/llc) and
`reports/codex2-saturation-final-profile.json` (final candidate).

The remaining GSM gap includes qword widening/renarrowing and clamp
sequences, reduction/shuffle choices and allocation around `gsm_norm`.
For example, `Gsm_Long_Term_Predictor` still widens shifted dwords to qwords
and reconstructs signed low words with shifts, XOR and subtraction. These
are separate from the now-packed saturation; existing TODO items on casts,
clamps, shuffles and reload retention cover them.

### Remaining portable causes

- **IRSmk:** `rmatmult3` is 1,809 versus 1,083 instructions, with 905 versus
  637 stack references. There are 716 extra `movq` instructions: spilled
  base pointers reload at nearby memory users, and address preparation and
  edge copies add instructions around the FMA loops. This confirms the
  existing reload-retention and per-row setup items (15 and 16); it is not
  a missing vector ISA operation.
- **uuencode:** `encode_line` is 360 versus 205 instructions with no stack
  references in either version. The excess is chiefly byte-shuffle plans:
  llpc has 72 `vpshufb`, 40 `vorps` and 92 `vmovups`, mostly mask loads,
  where llc uses wider unpack/interleave sequences. Its inlined copy in
  `main` has the same pattern. Improving composition of shuffles of two
  nonconstant inputs is more promising than allocator tuning here (item 8).
- **mandel:** the core function is 89 versus 66 instructions. Both call
  `hypot` and `__muldc3`; llpc saves full XMM values and moves/reloads call
  arguments that llc keeps or assigns directly. The false-dependency fix
  is already present. Remaining stack traffic and argument placement fit
  items 15 and 20; no separate numerical or vectorization issue was found.
- **lists1:** `main` is 603 versus 453 instructions, with 114 versus 54
  stack references and 56 versus 19 direct jumps. Inspecting the assembly
  shows repeated list-sentinel address preparation, copies around library
  calls and cleanup/control-flow edges. Some stack references address the
  actual list objects, so treating them all as spills would be wrong. The
  earlier next-node carry fix is present; this is a residual allocation and
  edge-layout case, not evidence that that fix was absent.
- **ary2:** without scatters the gap is small. llpc's 21 stack references
  versus none in llc are mostly values preserved around allocation/output
  calls and exception paths; the counted loops are already vectorized.
  No additional vector lowering was justified by this portable case.
- **Puzzle:** `Place` is 149 versus 117 instructions, `Trial` 268 versus
  216. The native masked stores are already present. `select_mask()` in
  `x86/isel/_isel_vectors.py` builds register-only integer comparisons:
  each of `Place`'s four unrolled YMM loads remains a separate instruction
  before `vpcmpeqd`, where llc folds it. Loop/remainder boundaries also
  spill pointers and bounds; llc has no stack accesses in `Place`. Compare
  load folding is a concrete separate follow-up; `Trial` also duplicates
  return/epilogue sequences.
- **HACC:** the driver is 643 versus 528 instructions and has 162 versus
  84 stack references around calls. Kernels 4/5/6 are 207/217/220 versus
  156/159/162. Besides the already tracked contraction/reciprocal-square-
  root opportunities (item 10), each kernel's three `fast` floating
  reductions become ordered scalar adds with lane extracts. llc combines
  vector halves and uses a packed reduction tree. `isel/vector_intrinsics.py`
  deliberately uses ordered lowering regardless of reassociation flags;
  a tree when allowed would remove these dependent scalar chains. The
  loops also spill accumulators while keeping constants in registers,
  related to the loop-entry pressure issue in item 24.
- **Expansion/Searching:** the large Genoa size ratios largely disappear
  without AVX-512 and with square narrowing. Shared `init` is 8,398 versus
  8,361 instructions. Its 136 versus 4 stack references are still an
  allocation opportunity, even though instruction totals are similar.
  Shared `check` is 189 versus 122: llpc retains `printf` calls, stack pops
  and returns on its result paths while llc tail-calls `printf`. Searching's
  `s332` is 95 versus 92 overall; its hot search still has two XMM compares
  and movemask calls rather than one YMM pair. The earlier movemask fixes
  are present, but this compare also feeds the first-matching-lane value,
  so the narrow mask still escapes beyond the joinable movemask users.
  Item 14 remains relevant for this shape. Static near-parity is not a
  claim that the hot loops execute the same number of instructions.

### Retained fix: truncated vector squares

`cb2d8e2d` extends `_narrow_truncated_arithmetic()` to `mul x, x` when every
user truncates to the same lane width. It shares one input truncation and
drops the original overflow flags; a full-width escaping use prevents the
rewrite. This is useful without AVX-512 too. Earlier isolated measurements
against `0283f861` (before the other main fixes), LLVM 23.1.0, znver2:
TSVC Expansion-dbl fell from 10,374 to 10,186 static instructions, while
Callgrind Ir went from 7,617,922,973 to 7,617,893,530 (llc 6,843,604,585).
Both passed the output check. Most of this saving is cold initialization,
so it does not explain the remaining dynamic gap.

Those artifacts remain in `work/run-kcwbg9_z` and `work/run-it5ert82`, with
`reports/codex2-square-baseline-profile.json` and
`reports/codex2-square-znver2.json`. The portable table above includes the
subsequent main changes and must not be compared to that older baseline as
if square narrowing were the only difference.

## 2026-10-19: the llc gaps of the vultr half runs

**Data:** the half runs of `0283f861` on vultr-2 (AMD EPYC Genoa, AVX-512,
`-march=native`) and vultr-1 (EPYC Rome, AVX2), one code offset, three runs.
Reproduced here with clang and llc 23.1 and `--march znver4` or `znver2`;
code built for AVX-512 does not run on this machine, so its numbers below
are static or come from the same IR retargeted to `x86-64-v3` (the
vectorized code unchanged, the AVX-512 features off).

**Changes** (branch `claude_2_llcgap`): `c8fcbeab` (calls write only their
results for false dependencies), `28031336` (a join of constants takes a
register), `84c5ffaa` (masked loads and stores wider than a YMM register
split into `vmaskmov*`), and the build and wrong-code fixes of ecbdes,
blowfish, floyd-warshall, g721 and Bullet.

Timed here, `-march=native` (Raptor Lake), one offset, cycles and
instructions, base `0283f861`:

| program | base | branch | llc |
|---|---|---|---|
| McCat bintr | 239M / 156M | 223M / 158M | 221M / 148M |
| Misc/pi | 1.36G / 882M | 1.36G / 800M | 1.36G / 760M |
| Shootout/ackermann@12 | 1.98G / 5.73G | 1.98G / 5.73G | 1.67G / 6.09G |
| Prolangs-C++/life | 2.05G / 5.29G | 2.05G / 5.29G | 2.02G / 4.97G |
| Misc/flops-8 | 1.48G / 3.81G | 1.48G / 3.81G | 1.46G / 3.65G |

ackermann over 8 offsets: 1.76G (±9%) against llc's 1.77G (±10%); its
vultr-2 ratio of 1.20 is code position. The Rome gaps (backprop 1.27,
flops-5 1.10, CRC32 1.09 in cycles) do not show here with `--march
znver2`: backprop 1.45G against llc's 1.56G, flops-5 and CRC32 even.

TSVC ControlFlow-dbl, znver4 IR, static instructions / `(%rsp)` accesses:
base 70860/5592, branch 51780/754, llc 25182/13 (the rest is mostly
AVX-512: ZMM registers, `vpmullq`, scatters). Retargeted to `x86-64-v3`
and run: base 3.38 s, branch 1.075 s, llc 1.074 s, the same output. Other
static sizes, base to branch (llc): Puzzle 2790 to 1417 (1028), neural
6099 to 3633 (2913), Obsequi 23557 to 18313 (11783), HACCKernels 3666 to
2875 (1607). The `vxorps` in front of conversions in mafft: 116 to 3 in
`mltaln9`, 57 to 0 in `Galign11`.

## 2026-10-19: byval inventory note archived from TODO

The following inventory was recorded in `83b8a1f2` and is preserved here
during the TODO cleanup. This is an existing result, not a new run.

Byval scan on 2026-10-19 (vultr-1, znver2 IR, llvm-test-suite `95569a773`):
the 16 programs whose IR passes `byval` memory (voronoi, McCat 08-main and
09-vor, lencod, RSBench, ALAC encode and decode, Olden bh, SimpleMOC,
Bullet, mason, city, oggenc, dbms, XSBench, obsequi) build with llpc and
pass their checks. Their byval blocks are 12 to 152 bytes, and one of 8216
in lencod; none passes a first-class aggregate.

## 2026-10-18: shuffle chains, in-place blends, YMM lane splats and masks

**Change:** `cac188d5`, rebased as `03ceb977` (shuffle chains of constants and a splat composed
into one blend; 128-bit in-place shuffles as `vpblendd`, `blendps` or
`pblendw`), measured against main `e945ed09`; and before it `c981bd65`,
`0712ed89` and `fab29812` (YMM lane splats from memory and by `vpermq`,
integer lane-0 inserts by `vpblendd`, one `vmovmskps` and the like of a
256-bit mask in a YMM register), measured as `17b4377a` against main
`45fbe1fa`.

Callgrind Ir as `scripts/bench.py --callgrind -e '' --core any -j 4`
gives it, from the same IR, one run each at low priority. All passed the
suite's output checks. No cycles were measured.

| Program | main Ir | branch Ir | Change |
|---|---:|---:|---:|
| *shuffle chains, `cac188d5`* | | | |
| JM/lencod | 26,532,287,624 | 26,408,265,613 | −0.47% |
| jpeg-6a/cjpeg | 11,861,029 | 11,823,571 | −0.32% |
| JM/ldecod | 222,362,485 | 222,361,968 | −0.00% |
| MiBench/consumer-jpeg | 15,620,988 | 15,620,974 | −0.00% |
| *splats, inserts and masks, `17b4377a`* | | | |
| Shootout-C++/matrix | 3,219,963,885 | 3,171,963,899 | −1.49% |
| mafft/pairlocalalign | 77,168,486,764 | 77,168,486,732 | −0.00% |
| Linpack/linpack-pc | 7,163,138,759 | 7,163,138,825 | +0.00% |

lencod gains in `HadamardSAD8x8` (868 to 815 instructions), whose
butterflies keep lanes in place; cjpeg in `jpeg_fdct_islow`, `_ifast` and
`_float` (44, 41 and 53 fewer), which consumer-jpeg, a decoder, does not
run. Over 334 benchmark IR files with vector shuffles, inserts or masks,
`cac188d5` makes 39 functions shorter and none longer. linpack-pc's
`dmxpy` is 65 instructions longer statically after `0712ed89`, spills of
the vectorizer's runtime alias checks moving around, but they run 66
instructions more in all. 7zip's `GetCompressRating` falls from 7642 to
4760 instructions by its 256-bit masks, cold code (the entry below).

## 2026-10-18: ordinary comparisons before parity in AMGmk row guards

Compared main `e945ed09` with `1e7ac97e` on the Intel Core i5-1340P,
Linux, clang/llc 21.1.8 and Valgrind 3.26.0. Both configurations compile the
same cached LLVM IR and pass the suite's output check. Separate invocations
of `scripts/bench.py --callgrind -e '' --core any -j 2 AMGmk` used
`-c before=llpc:/home/matze/dev/llparse_codex_3_perf_base` and
`-c after=llpc:/home/matze/dev/llparse_codex_3`, with state under
`/home/matze/llparse_bench_state/codex_3_perf`. Artifacts are
`run-eubpamht` and `run-c5en9vx3`.
The host was busy, so this measures executed instructions, not cycles.

| Scope | Before Ir | After Ir | Change |
|---|---:|---:|---:|
| Whole program, including shared libraries | 43,435,354,396 | 43,185,350,382 | -250,004,014 |
| `hypre_BoomerAMGSeqRelax` | 23,342,034,000 | 23,092,034,000 | -250,000,000 |
| `hypre_CSRMatrixMatvec` | 15,820,218,004 | 15,820,214,004 | -4,000 |

Whole-program Ir falls by 0.58%. Function rows are exclusive
instruction counts from the annotated executable disassembly. Static code
is unchanged at 6,682 instructions; the assembly differs
only at compound floating-point branches in `1_csr_matvec.s` and
`6_relax.s`.

In `hypre_BoomerAMGSeqRelax`, the diagonal guard used `jp 1f; je skip; 1:`.
It now uses `jne 1f; jnp skip; 1:`, letting an ordinary nonzero diagonal
bypass the second jump. OR conditions likewise test the ordinary flags
before parity. NaN results and branch layout remain unchanged.

The initial `--no-run -c main=llpc:... -c llc` inventory at `1c961dc6`
covered AMGmk, IRSmk, miniGMG and scimark2 (`run-ggf9t71n`). llc's AMGmk
assembly already checks inequality before parity. Its optional full
Callgrind run was stopped; no llc dynamic count is used here. The final
before/after comparison uses the same parent revision to exclude the vector
changes merged while that inventory was running.

This addresses the parity-test component of TODO's per-row setup item.
Materialized guards, sign extensions and register copies remain open.

## 2026-10-18: min/max without an instruction as a compare and a select

**Change:** `307bdd75` (`2e8c5f26` before integration): integer min/max of
a power of two lanes without its own instruction becomes `pcmpgt` and a
blend, qwords with SSE4.2's `pcmpgtq`; min/max reductions of split types
first combine their halves. Measured as `2e8c5f26` against main
`403ce0bf`. Its commit message attributes `specul_time_r` to mpeg2; the
function is FreeBench analyzer's.

Callgrind Ir as `scripts/bench.py --callgrind -e '' --core any -j 4` gives
it, from the same IR, one run each at low priority, of the eight programs
whose code changed. All passed the suite's output checks.

| Program | main Ir | branch Ir | Change |
|---|---:|---:|---:|
| MiBench/telecomm-gsm | 652,170,362 | 645,835,616 | −0.97% |
| gsm/toast | 79,760,518 | 78,954,152 | −1.01% |
| FreeBench/analyzer | 204,111,788 | 204,108,371 | −0.00% |
| JM/lencod | 26,526,324,007 | 26,526,244,655 | −0.00% |
| MiBench/consumer-jpeg | 15,620,998 | 15,620,984 | −0.00% |
| jpeg-6a/cjpeg | 11,929,148 | 11,929,134 | −0.00% |
| MiBench/automotive-susan | 276,143,797 | 276,143,811 | +0.00% |
| DOE-ProxyApps-C/CoMD | 6,970,291,916 | 6,970,291,950 | +0.00% |

gsm gains in `Gsm_RPE_Encoding`, whose clamp of eight qwords to the i16
range is now four compare/blend pairs in YMM registers instead of sixteen
`cmp`/`cmov`. The clamp and truncation alone, as a function of their
own, take 33 instructions where llc takes 22, which packs the clamped
qwords with `vpackssdw` (TODO.md). Statically, analyzer falls from
3210 to 2850 instructions (`specul_time_r` 1329 to 1071, `specul_time_o`
585 to 483), but those functions run rarely. No cycles were measured.

## 2026-10-18: back-edge copies of commutable tied results

Backends: `e945ed09` (base) and the change (new), which passes the header
register a back edge wants on to the operands a tied operand commutes with.
`scripts/bench.py --callgrind -e '' --core any` on the programs TODO item
13 names, callgrind Ir:

| Program | base | new |
|---|---:|---:|
| Misc/salsa20 | 46.2G | 44.7G (0.97) |
| Polybench/medley/nussinov | 34.4G | 34.4G |
| Trimaran/netbench-url | 9.7G | 9.7G |
| SciMark2-C/scimark2 | 187G | 186G |
| mafft/pairlocalalign | 77.2G | 77.2G |
| TSVC/Searching-dbl | 15.6G | 15.6G |
| TSVC/Searching-flt | 6.53G | 6.53G |

PAQ8p did not build with either: `join_movmsk_pairs()` takes a call of two
arguments for a `movmsk`. salsa20's back edge keeps three register copies of
nine, `SOR_execute` none of its floating-point ones; nussinov, netbench-url,
mafft and s332 carry their values through other operations and are
unchanged.

## 2026-10-18: 7zip's static gap is cold code

Backend: `22be3eb8`. Same machine and compilers as the dynamic stack entry
below; 7zip-benchmark built by `scripts/bench.py --no-run -c llpc -c llc`.

The whole program has 272,695 instructions with llpc against 231,031 with
llc (+18%), and 42,559 `(%rsp)` accesses against 18,825. The 53k extra
instructions of `GetCompressRating` at `3dc8709e`, its `<32 x i1>` search
masks scalarized lane by lane, were gone by then (between `b12aac63` and
`8ba145ba`); it is 7,642 instructions against llc's 3,686, the rest being
256-bit mask bitcasts as two `vmovmskps` of the XMM halves (TODO item 14).
The remaining gap spreads over 2,090 functions:

- Stack traffic around calls, about 8k stores and 10k loads more than llc
  counting pushes and pops: a value live across a call is spilled where llc
  keeps it in a callee-saved register (TODO item 15).
- `ud2` after every `unreachable`, 2,727 against 23, and duplicated return
  blocks, 6,931 `retq` against 2,854: code size only.

Executed, it hardly shows: `7z b 1 -md18 -mmt1`, a fixed amount of work,
retires 6.899e9 user instructions with llpc against 6.850e9 with llc
(+0.7%, `perf stat`), with the same profile in both
(`LzmaDec_DecodeReal2` 90%, `LzmaEnc_CodeOneBlock` 3%, `CrcUpdateT4` 3%,
`Bt4_MatchFinder_GetMatches` 1.3% against 1.4%). Valgrind cannot run llc's
build (an instruction it does not know), so there is no callgrind count.

## 2026-10-18: dynamic stack programs

Backends: `3dc8709e` (`llvm.stacksave`/`stackrestore`) for 7zip and
DOE-ProxyApps-C/SimpleMOC, `b911687e` (stack arguments with a dynamic
stack) for Applications/oggenc, `e44238b9` (allocas aligned beyond 16
bytes) for UnitTests/C++11/frame_layout. Same suite, compilers and
machine as the 2026-10-17 inventory; correctness only, `scripts/bench.py
--no-run -c llpc -c llc`.

All four build, link and pass their check with llpc and with llc, which
leaves Misc/evalloop and Applications/minisat of the seven programs the
2026-10-17 inventory left. 7zip is built with `NO_REFERENCE_OUTPUT`: its
benchmark mode prints its own speed and checks its decompression itself,
so the suite only checks its exit status, and `bench.py` now does the same
for a test without a VERIFY line instead of comparing the output with
llc's. The three MultiSource programs join `scripts/benchmarks.toml`,
`timed = false`.

Static counts of the whole program, instructions / `jmp` / `(%rsp)`
accesses:

| Program | llpc | llc |
|---|---:|---:|
| 7zip | 348836 / 13300 / 66306 | 255094 / 9872 / 19309 |
| DOE-ProxyApps-C/SimpleMOC | 14613 / 423 / 2788 | 11601 / 261 / 1459 |
| Applications/oggenc | 86432 / 2666 / 15048 | 70338 / 1802 / 6894 |
| UnitTests/C++11/frame_layout | 28818 / 130 / 7417 | 24520 / 53 / 7475 |

7zip has 37% more instructions than llc's build and 3.4 times the stack
accesses; nothing has looked at its code yet.

## 2026-10-18: where llc executes fewer instructions, re-measured

Backend: `07b56296`, main of that morning; the renames up to `188649cc`
change no code. The later commits on main are not in these numbers: the
YMM shuffle plans (`68d0b40d` to `ae85c5af`, the entry above) and the
PAQ8p entries above them. Their effect is noted at the programs they
touch.

The subset is the 189 programs that executed at least 2% more instructions
than llc in "2026-10-17: where llc executes fewer instructions" below, with
the same set-up: `scripts/bench.py --callgrind -e '' --core any -j 4
-c llpc=llpc:PATH -c llc`, `timed = false` lifted, the same IR, inputs and
arguments, one run each at low priority on CPUs 4–15. The ratio is llpc ÷ llc
of callgrind's Ir in the executable's own code. valgrind still stops on llc's
GFNI and AVX-VNNI code, and now also on llpc's GFNI `bitreverse` in
revertBits. The eight such programs marked "(perf)" give `perf stat`
user-space instructions, libraries included, as before; they were counted
on an E-core (`--core e -e instructions`). Those are instruction counts;
no cycles were measured. llc's counts are those of the earlier run, with
two exceptions:

- **PAQ8p**: callgrind now counts the compressing child process
  too (`7eeec6c`), and llc's count went from 43.8e9 to 87.7e9. The old
  ratio 2.84 set llpc's two processes against llc's one; compared like
  with like it was 1.42.
- **Misc/flops**: llc's count went from 8.94e9 to 10.41e9, while llpc's
  stayed the same. That is not explained, so its old ratio of 1.19 is
  suspect.

Two programs were not measured. `Prolangs-C/unix-smail` (11e3 Ir) forks
past `pthread_atfork`, and bench.py now refuses that profile for both
compilers. ClamAV no longer compiles with llpc: "`@nsis_BZ2_bzDecompress`:
the caller's RBX is lost at a call" from `x86/unwind.py`, at `07b56296` and
`188649cc`, and it passed at `330b077`. The 146 programs that were within
2% of llc or faster were not run again.

Over the 187 measured programs, the geometric mean of the ratio falls from
1.236 to 1.070. llpc now executes at least 2% fewer instructions than llc
in 12 of them, within 2% in 35 and at least 2% more in 140. Of those 140,
47 are 10% or more over llc and 16 are 20% or more. The extra instructions
of the programs where llpc executes more add up to 6.4e10, against 5.3e11
before. The 15 largest gaps hold 4.0e10 of that. Where llpc executes
fewer instructions, the total saved is 1.6e10.

The programs left unexamined in the earlier entry have caught up.
Expansion-dbl is at 1.03 (1.61 before), InductionVariable-dbl at 0.99
(1.31) and SmallPT at 0.95 (1.30). JM/lencod is at 1.05 (perf, 1.60). Its
own code went from 33.2e9 to 21.8e9 Ir. `SetupFastFullPelSearch` went from
14.5e9 to 5.7e9 and `computeBiPredSAD1` from 4.8e9 to 3.1e9. llc's
lencod can still not be profiled, so the remaining gap of 1.1e9
instructions (perf) has no per-function split.

The causes come from comparing the hottest blocks and the instruction mix
of the functions with the most extra Ir. They are first diagnoses, and
the Ir ratio still overstates the cycle cost of gathers and masked moves.

| Program | Ir ratio | 10-17 | Extra Ir, 10⁹ | First diagnosis |
|---|---:|---:|---:|---|
| `TSVC/Searching-dbl` | 1.58 | 2.82 | +5.76 | `s332`: `<4 x double>` compare as two XMM `vcmpltpd`, two `vmovmskpd`, `shl`/`or`/`and`; exit test `cmp`/`je` and a `mov`/`jmp` back edge; 17 instructions per iteration against llc's 9 |
| `mediabench/mpeg2/mpeg2dec/mpeg2decode` | 1.54 | 1.91 | +0.01 | `Reference_IDCT`: XMM spills (`vmovups`), `vpunpcklqdq` lane packing; 1.46 on later main |
| `TSVC/Searching-flt` | 1.52 | 4.96 | +2.24 | `s332` as in Searching-dbl, with `<8 x float>` |
| `TSVC/LoopRerolling-flt` | 1.37 | 2.22 | +3.39 | `s351`: interleave of five vectors by `vpshufb`/`vorps` per piece, masks reloaded in the loop, lane-0 `vinserti128`; later main: 5.02e9 Ir against llc's 4.65e9 |
| `mediabench/gsm/toast` | 1.37 (perf) | 2.39 | +0.02 | llc not profiled; `.text` 15.8e3 against 8.9e3 instructions |
| `MiBench/telecomm-gsm` | 1.34 (perf) | 2.37 | +0.17 | as toast |
| `MiBench/automotive-basicmath` | 1.30 | 1.34 | +0.01 | `SolveCubic`: x87 `long double` spilled by 16-byte `movups` and `fldt`/`fstpt`; own code is 2% of the run |
| `Trimaran/netbench-url` | 1.30 | 1.60 | +2.23 | `find_destination`: the loop leaves by `jg` and returns through `mov`, `mov`, `jmp`; llc has one `jle` back edge |
| `Misc/matmul_f64_4x4` | 1.29 | 1.29 | +0.70 | 14 of 16 splats as `vmovddup` from memory then `vbroadcastsd` from the register; llc `vbroadcastsd` from memory. Same code on later main |
| `FreeBench/neural` | 1.26 | 1.55 | +0.07 | `runcont`: a `vxorps` before each `vcvtsi2ss`; llc zeroes `xmm15` once and converts into it |
| `TSVC/LoopRestructuring-dbl` | 1.25 | 1.26 | +0.87 | `s235`, `s233`: each row reloads the value the previous statement stored; one base register per row and a compare with the end, where llc counts to zero |
| `FreeBench/fourinarow` | 1.25 | 1.25 | +0.41 | `value`: board tests as `cmp` from memory, `cmove`, `and` (not examined further) |
| `Misc/mandel` | 1.25 | 1.25 | +0.23 | doubles live across `hypot` spilled as 16-byte vectors; pool constants loaded, not folded; zeroing at each entry |
| `TSVC/LoopRestructuring-flt` | 1.25 | 1.25 | +0.85 | as LoopRestructuring-dbl |
| `Stanford/Perm` | 1.21 | 1.21 | +0.02 | `Permute`: values in memory around the recursion (`addl`/`cmpl` on memory, reloads) |
| `ASC_Sequoia/IRSmk` | 1.20 | 1.20 | +0.77 | `rmatmult3`: 27 spilled base pointers, one shared by three FMAs reloaded for each; `setb`/`and` loop guards |
| `BenchmarkGame/Large/fasta` | 1.19 | 1.21 | +0.19 | search loops count an index beside the pointer (`inc` per iteration) |
| `Stanford/Treesort` | 1.18 | 1.15 | +0.01 | `Trees`: compares and loads (not examined further) |
| `Olden/power` | 1.18 | 1.34 | +0.20 | `optimize_node`: SLP pairs of doubles, lane 1 by `vpsrldq`, `vandps` masks and copies |
| `DOE-ProxyApps-C/miniAMR` | 1.17 | 1.26 | +0.11 | `stencil_calc`: copies, jumps and pool constants in the loop |
| `DOE-ProxyApps-C++/HACCKernels` | 1.16 | 2.42 | +0.22 | `GravityForceKernel*`: `vpblendvb` selects and `vdivps`, no `rsqrt` or fast-math contraction |
| `Misc/pi` | 1.16 | 1.16 | +0.12 | a `vxorps` per conversion; copies |
| `McCat/08-main/main` | 1.15 | 1.15 | +0.01 | `MultMatrixHPoint` lane shuffles (`vpunpcklqdq`, `vshufpd`); x87 `InsertPoint` through memory |
| `TSVC/LinearDependence-flt` | 1.15 | 1.25 | +0.79 | `s116`: `vpshufb`/`vorps` lane moves and a `vmulss` that cannot fold its load (TODO item 8) |
| `CoyoteBench/almabench` | 1.15 | 1.17 | +0.63 | `planetpv`: more XMM copies around the libm calls, multiplies not fused |
| `TSVC/LinearDependence-dbl` | 1.14 | 1.50 | +0.89 | `s116` (since blended, the entry above), `s118` |
| `MiBench/automotive-susan` | 1.14 | 1.23 | +0.03 | `susan_smoothing`: spills, `vpmovzx` widening chains |
| `Prolangs-C/allroots` | 1.14 | 1.19 | +0.00 | `fabs` select as `vcmpltsd`/`vblendvpd` where llc uses `vmaxsd`; 228 Ir |
| `Misc/flops-7` | 1.14 | 1.14 | +0.31 | high lane by `vpsrldq` and copies, where llc uses `vshufpd` |
| `VersaBench/beamformer` | 1.14 | 1.14 | +0.61 | `begin`: complex float lanes by `vpshufb` and separate `vmovss` loads |
| `MiBench/office-ispell` | 1.13 | 1.14 | +0.00 | 229 against 184 Ir |
| `Linpack/linpack-pc` | 1.13 (perf) | 1.19 | +0.83 | llc not profiled |
| `Misc/fbench` | 1.13 | 1.15 | +0.13 | `trace_line`: XMM spills around calls |
| `Prolangs-C++/garage` | 1.13 | 1.18 | +0.00 | 287 against 248 Ir |
| `Polybench/.../bicg` | 1.13 | 1.15 | +0.01 | qword index multiply by `vpmuludq`, shifts and adds |
| `MiBench/network-dijkstra` | 1.12 | 1.18 | +0.02 | `dijkstra`: more loads, an extra `jg` |
| `Prolangs-C++/life` | 1.12 | 1.12 | +0.28 | `living::sums`: values live across virtual calls reloaded after every call; llc keeps them in callee-saved registers |
| `Polybench/.../gemver` | 1.12 | 1.14 | +0.01 | as bicg |
| `mediabench/g721/g721encode/encode` | 1.12 | 1.12 | +0.02 | `update`: spills |
| `DOE-ProxyApps-C/miniGMG` | 1.11 | 1.13 | +0.17 | `smooth`: spills, `setb`/`and` guards, pool constants |

The largest absolute gaps:

| Program | Ir ratio | Extra Ir, 10⁹ | 10-17, 10⁹ | First diagnosis |
|---|---:|---:|---:|---|
| `PAQ8p/paq8p` | 1.07 | +5.85 | (+80.46) | `ContextMap::mix1` +4.5e9: the back edge's block copies three registers, reloads four values and rematerializes two constants, 9 instructions in 335e6 iterations; `Mixer::p` +1.3e9: one `lea` per iteration for the second address. Later main: 90.3e9 against llc's 87.7e9 |
| `TSVC/Searching-dbl` | 1.58 | +5.76 | +17.92 | see above |
| `SciMark2-C/scimark2` | 1.02 | +3.46 | +21.72 | `SparseCompRow_matmult` +2.1e9: two copies and the accumulator copy per row before the unrolled loop; `SOR_execute` +1.5e9: two loop-carried copies per iteration; `LU_factor`, `FFT` +1e9 each |
| `TSVC/LoopRerolling-flt` | 1.37 | +3.39 | +11.10 | see above |
| `Polybench/medley/nussinov` | 1.08 | +2.68 | +1.45 | both hot loops end in `cmp`/`jle` with a `mov` and a `jmp` on the other path; llc branches back directly |
| `CoyoteBench/huffbench` | 1.03 | +2.58 | +3.07 | bit loops: `setne` into a zeroed register plus `add` where llc ORs the byte; one more compare per decoded bit |
| `Misc/salsa20` | 1.06 | +2.45 | +2.45 | the 16 words rotate through registers at the back edge: eight copies, two spills and three reloads per round |
| `TSVC/Searching-flt` | 1.52 | +2.24 | +16.97 | see above |
| `Trimaran/netbench-url` | 1.30 | +2.23 | +4.45 | see above |
| `ASC_Sequoia/AMGmk` | 1.05 | +2.06 | +8.31 | `hypre_BoomerAMGSeqRelax` +1.3e9 and `hypre_CSRMatrixMatvec` +0.75e9: per-row `lea`/`movslq`, a copy and a `jp` test |
| `VersaBench/8b10b` | 1.10 | +1.80 | +1.80 | `calc` +1.0e9: an extra `cmp`/`je`/`add` chain and `cmovne`; `runTestbench` +0.8e9: the call's argument computed in `rax` and copied into `rsi` |
| `mafft/pairlocalalign` | 1.03 | +1.75 | +12.02 | `G__align11_noalign`: a `vxorps` before each of the unrolled `vcvtsi2ss` (0.9e9); FP selects as `vucomiss`/`jb` branches; a back-edge copy |
| `ASC_Sequoia/CrystalMk` | 1.08 | +1.48 | +3.09 | `Crystal_Cholesky`: reloads (+0.75e9), `vxorps` zeroing, `xchg` |
| `Bullet/bullet` | 1.08 | +1.15 | +2.08 | spread over solver functions: spills, `vpshufb` lane moves |
| `JM/lencod` | 1.05 (perf) | +1.13 | +12.59 | see above |

By cause, from the functions they explain (estimates; they overlap):

| Cause | Extra Ir | Programs |
|---|---:|---|
| Loop-carried values copied on the back edge, often in a block of its own ending in `jmp` | 1.5e10 | PAQ8p `mix1`, salsa20, nussinov, netbench-url, scimark2, Searching, mafft |
| `<N x i1>` compare masks of YMM vectors built from two XMM halves | 6e9 | TSVC Searching `s332` |
| Shuffles by `vpshufb`/`vorps` per piece (`s351` fixed on later main) | 5e9 | LoopRerolling, LinearDependence `s116`, beamformer, Bullet, Oscar |
| Spilled values reloaded at each use; values across calls not in callee-saved registers | 3e9 | IRSmk, CrystalMk, life, anagram, Perm, dijkstra, g721 |
| Per-row loop setup: guards (`setb`/`and`), copies, sign extensions | 3e9 | AMGmk, IRSmk, miniGMG, scimark2 |
| Bit loops: `setcc` into a zeroed register and `add` | 2.6e9 | huffbench |
| A zeroing `vxorps` before each `vcvtsi2ss`/`sd` in a loop | 1.6e9 | mafft, CrystalMk, mandel, pi, neural |
| Address arithmetic not folded or kept: table `lea`s per round, a second-address `lea` | 1.6e9 | enc-3des, PAQ8p `Mixer::p`, s452, miniFE |
| Call arguments computed in another register and copied | 0.8e9 | 8b10b |
| Splat of a memory double as `vmovddup` + `vbroadcastsd` | 0.7e9 | matmul_f64_4x4, 08-main |
| A stored value reloaded by the next statement | 0.5e9 | LoopRestructuring `s235`, `s233` |

The largest improvements since `330b077`, ratios before and after:
ControlFlow-flt 5.44 → 1.05, revertBits 4.41 → 1.01 (perf), syrk 2.81 →
0.80, Searching-flt 4.96 → 1.52, ControlFlow-dbl 3.32 → 1.05, ludcmp
2.39 → 0.91, syr2k 1.76 → 0.71, cholesky 2.21 → 0.93, lu 2.19 → 0.93,
HACCKernels 2.42 → 1.16, Expansion-flt 2.03 → 1.00, ReedSolomon 1.79 →
0.95, puzzle 1.91 → 1.02, telecomm-gsm 2.37 → 1.34 (perf), toast 2.39 →
1.37 (perf), Shootout-C++/matrix 1.60 → 1.02 (perf).

Grown since `330b077`, llpc's own Ir with llc's unchanged: Ptrdist/anagram
+4.2% (ratio 1.06 → 1.10), Misc/whetstone +3.7% (1.04 → 1.08), nussinov
+3.7% (1.05 → 1.08), Stanford/Treesort +2.5% (1.15 → 1.18),
Prolangs-C/cdecl +2.2%, spiff +2.0%, BitBench/five11 +1.4%; not bisected.

## 2026-10-18: YMM lane inserts, vpshufb, lane splats and wide shuffles

**Change:** `68d0b40d` (a float or double lane-0 insert into a 256-bit
vector as `vblendpd`/`vblendps` of the scalar's XMM register read as YMM,
`x.vr128<in x.vr256>`), `4aba61be` (byte and word shuffles within the
halves as `vpshufb`), `a382bf4c` (a lane of an XMM vector splat by
`vbroadcastss` and the like; result pieces that read more than two
pieces planned as the two-input shuffles they are folded into; two halves
joined by one `vinserti128`), `9a2ccaca` and `ae85c5af` (both plans only
where they beat 128-bit halves). Measured before the rebase onto
`cf3f5482`, as `5bab52a1` (`ae85c5af`) against main `188649cc`.

Own-code callgrind Ir of 35 vectorized programs (the programs of the
2026-10-18 YMM shuffle entry, PAQ8p, McCat/18-imp, mpeg2dec, Obsequi,
both jpegs, syrk and syr2k), from the same IR, one run each at low
priority on CPUs 4–15. All configurations passed the suite's output
checks. valgrind cannot run llc's code of JM/lencod, gsm/toast,
telecomm-gsm and consumer-jpeg. Programs not in the table changed by less
than 0.05%.

| Program | main Ir | branch Ir | Change | llc Ir |
|---|---:|---:|---:|---:|
| TSVC/LoopRerolling-flt | 12,459,275,709 | 9,564,171,695 | −23.24% | 9,067,733,411 |
| TSVC/LinearDependence-dbl | 7,067,894,534 | 6,839,450,220 | −3.23% | 6,177,013,940 |
| Adobe-C++/loop_unroll | 3,279,898,920 | 3,176,618,920 | −3.15% | 3,061,138,067 |
| mpeg2dec/mpeg2decode | 31,993,012 | 30,372,364 | −5.07% | 20,827,409 |
| gsm/toast | 82,199,983 | 80,403,941 | −2.18% | — |
| MiBench/telecomm-gsm | 671,334,872 | 657,223,574 | −2.10% | — |
| MiBench/consumer-lame | 680,405,473 | 668,394,832 | −1.77% | 621,671,350 |
| FreeBench/pifft | 362,984,461 | 361,547,986 | −0.40% | 331,425,927 |
| jpeg-6a/cjpeg | 11,977,144 | 11,928,651 | −0.40% | 11,521,385 |
| syrk | 2,572,862,905 | 2,567,104,119 | −0.22% | 3,200,200,352 |
| TSVC/LinearDependence-flt | 6,213,272,068 | 6,202,621,168 | −0.17% | 5,423,667,394 |
| syr2k | 6,130,500,291 | 6,124,741,491 | −0.09% | 8,636,482,021 |
| TSVC/Expansion-flt | 4,165,324,763 | 4,162,754,189 | −0.06% | 4,176,851,469 |
| JM/lencod | 26,572,484,955 | 26,557,928,249 | −0.05% | — |

The sum over the 35 programs is 575.76e9 before and 572.43e9 after. TSVC
`s351` falls from 7,911,837,479 to 5,016,733,479 Ir (llc 4,646,679,970):
its interleave of five vectors stays in YMM registers, and its gathers
take four lanes each from YMM indices, 20 of them instead of 40. `s116`
falls from 2,513,712,734 to 2,285,268,434 (llc 1,828,413,541) by the
blend; what is left is llc folding the scalar product's load across the
vector store, which it proves apart. Before `9a2ccaca` and `ae85c5af`,
oourafft's `cft1st` (+27.9e6) and consumer-jpeg's `h2v2_fancy_upsample`
(+27.6e3) took 256-bit plans dearer than the halves. No cycles were
measured.

## 2026-10-18: PAQ8p pointer joins, word builds and narrow shifts

Following the shared-address change, three independent instruction-count
reductions target `ContextMap::mix1`, the largest remaining source of extra
Ir. Implementations are `3bd21c1f` (common-base pointer joins), `5128903e`
and `10291178` (word builds and shuffles), and `157c3bee` (extending narrow
loads for promoted shifts). The setup, input and process aggregation match
the shared-address entry below. Counts exclude libraries.

| Stage | Executable Ir | `ContextMap::mix1` Ir | `Mixer::p` Ir |
|---|---:|---:|---:|
| Shared-address baseline | 91,401,675,635 | 48,091,180,082 | 10,037,137,470 |
| Common-base pointer joins | 90,927,048,597 | 47,616,553,044 | 10,037,137,470 |
| Word builds and shuffles | 90,681,252,253 | 47,383,339,860 | 10,024,554,318 |
| Extending narrow loads | 90,307,953,323 | 47,010,040,930 | 10,024,554,318 |
| llc | 87,669,260,216 | 45,018,740,310 | 9,357,648,406 |

Pointer joins save 474,627,038 instructions (0.52%). Field pointers derived
from one base no longer remain live through joins: edges pass constant
byte offsets and the joined address folds into its memory uses. The
`mix1` frame falls from 136 to 104 bytes, with the same six callee-save
pushes; executed stack MOVs fall from 4,496,888,446 to 3,642,245,430.
Some edge immediates are added, so the net saving is smaller than the
reduction in stack traffic.

Word selection saves 245,796,344 instructions (0.27%). In `mix1`,
`MOVD; VPSHUFLW $8` builds `<v,0,v,v>` directly: MOVD clears source word 2,
which supplies the zero lane without needing an explicit extension of
source word 0. This removes two rematerialized vector constants on each
of 116,606,592 executions. An intermediate immediate-shuffle-only version
saved only 62,406,500 instructions because zero-extending the scalar
introduced extra work on another path; the measured final version includes
the scalar-build/shuffle match. Defined lanes and nonzero scalar carrier
bits are checked by the LLVM IR oracle.

The narrow-load change saves 373,298,930 instructions (0.41%), all in
`mix1`. Its repeated `movzwl; movswl; sar` becomes `movswl; sar`.
Arithmetic shifts count as signed-extension users, logical shifts as
zero-extension users; mixed-use ties retain zero extension. The LLVM IR
checker covers every i8 and i16 value against wider reference operations.

The annotated hot blocks explain the priority order. Before these three
changes, the null-state StateMap update executes 183,389,844 times and
contains 48 instructions, versus 40 in llc. It includes the redundant
narrow extension and extra stack copies. The other update path executes
189,909,086 times and has 71 instructions versus llc's 73; its local
instruction count alone would therefore give the wrong diagnosis.
Different fallthrough and footer layouts also prevent attributing the
whole function gap to a single corresponding basic block. `contextModel2`
is unchanged at 23,549,748,160 Ir versus llc's 23,109,320,196; its packed
training loop already has folded widening loads and the same instruction
count as llc. Remaining work includes scalar boolean-mask/flag sequences
and copies around joins and loop edges.

A subsequent serialized quiet window compared the shared-address baseline,
pointer joins alone, and word builds plus narrow shifts on top of joins.
CPU 0, controller CPUs 4–15, four code offsets and three repetitions per
offset used the mean of per-offset medians. All output checks passed.
Counters are billions:

| Counter | Shared addresses | Pointer joins | Final |
|---|---:|---:|---:|
| Cycles | 44.200467 | 44.955286 | 44.373830 |
| Instructions | 91.599254 | 91.126728 | 90.503887 |
| Retired uop slots | 94.329274 | 93.952346 | 93.020861 |
| Branch misses | 0.258814 | 0.257319 | 0.258755 |

Pointer joins alone are 1.0171 times baseline cycles (+1.71%); final is
1.0039 times baseline (+0.39%) and 0.9871 times joins (−1.29%). These
changes are within the 2–3% noise threshold: the instruction reduction
has no demonstrated cycle win. Word builds and narrow shifts were timed
together, so this run does not assign an individual cycle effect to them.
Per-offset cycle medians span 43.987–44.421G, 44.664–45.332G and
44.157–44.635G, respectively. No disturbed warning fired; maximum sibling
activity was 0.245%, 0.243% and 1.230%. After the requested 20-second
settling period there was no startup load warning. The earlier llc timing
belongs to a different window and is not a contemporaneous cycle reference.
The report is `paq-final-perf.json`, with raw artifacts in
`work/run-p093hrj8` and the command in `/tmp/codex2-paq-final-timing.sh`.

Frozen snapshots under `~/bench_state_codex_2_multiply` are
`paq-join-prototype` (`eedc7d58`, same code as `3bd21c1f`),
`paq-after-words-final` (`10291178`) and `paq-after-narrow` (`157c3bee`).
Reports are `paq-joins.json`, `paq-words-final.json` and `paq-narrow.json`;
annotations are in `work/run-az2tq0pf`, `work/run-izlnp8ms` and
`work/run-e93_tbsp`, respectively. The original llc reference remains
`work/run-8em5prfi`.

## 2026-10-18: PAQ8p shared address descendants

Implementation `9afa5263` follows constant-offset pointer descendants when
checking whether a shared pointer only addresses memory. It was measured
as `a11e77f7` against `07b56296`, then rebased over the package renames and
symbol-reference typing. This isolates the address change from later main.

The new combined-main PAQ8p baseline is 93.52G executable-only Ir, rather
than 120.46G: the latter entry below measured item 8 alone, without the
multiply idioms and widening loads now also on main. LLVM/clang 21.1.8 and
Valgrind 3.26.0 used the same native input and `-4 file1.in`; both fork
phases are aggregated. All output checks passed. The state is
`~/bench_state_codex_2_multiply`, with frozen checkouts
`paq-before-07b56296` and `paq-after-address-a11e77f7`.

| Function / executable | Before Ir | Address folding Ir | llc Ir |
|---|---:|---:|---:|
| PAQ8p | 93,520,638,765 | 91,401,675,635 | 87,669,260,216 |
| `ContextMap::mix1` | 49,538,834,640 | 48,091,180,082 | 45,018,740,310 |
| `Mixer::p` | 10,699,847,818 | 10,037,137,470 | 9,357,648,406 |
| `contextModel2` | 23,549,748,160 | 23,549,748,160 | 23,109,320,196 |

The main remaining excess before this change was `ContextMap::mix1`
(+4.52G), followed by `Mixer::p` (+1.34G), then `contextModel2` (+0.44G).
The address change saves 2.27% overall. In `mix1`, it removes 373.30M
pointer adds and reduces executed stack MOVs from 5.503G to 4.497G as
register pressure falls. Its LEA count is unchanged. In `Mixer::p`, the
unrolled PMADDWD loop now has eleven instructions, matching llc: the
shared base/index sum used at offsets 0 and 32 no longer needs a LEA.
The packed training loop in `contextModel2` already uses four folded
`vpmovsxwd` loads on main; it is not the earlier wide-load/extract sequence.

A serialized quiet-window check pinned execution to P-core CPU 0, with the
controller on CPUs 4–15, four offsets and three repetitions per offset.
Each counter below is the mean of four per-offset medians, in billions:

| Counter | Before | Address folding | llc |
|---|---:|---:|---:|
| Cycles | 51.433651 | 50.067251 | 50.251206 |
| Instructions | 93.721295 | 91.597775 | 87.865738 |
| Retired uop slots | 95.456722 | 94.337915 | 91.448821 |
| Branch misses | 0.264757 | 0.259203 | 0.266247 |

Address folding is 0.9734 times the baseline cycles (−2.66%) and 0.9963
of llc's. This is a modest observed improvement near the 2–3% noise
boundary, not evidence that the remaining instruction gap is free.
Per-offset cycle medians span 50.811–51.888G before, 50.012–50.202G after,
and 49.947–50.612G for llc. No disturbance flag fired: maximum sibling
activity was 0.98%. Startup warned of load average 3.1, decaying after
other jobs were stopped; this caveat remains with the measurement.

Raw profiles and annotations are in `work/run-x8xqqmw7` (before),
`work/run-udju6e64` (after) and `work/run-8em5prfi` (llc). JSON reports are
`paq-07b56296-baseline.json`, `paq-a11e77f7.json` and
`paq-address-perf.json`; timing artifacts are `work/run-0p7r5k5o`.
The remaining `mix1` work includes fixed field pointers held across joins,
stack traffic, and scalar sign/boolean extension sequences.

## 2026-10-18: gathers under variable masks; scalar-lane gathers dropped; lu load pacing

**Change:** gathers under a variable mask (`391de216`) and vector GEP lanes
that add their shared operands first (`6e238ddc`). A rule that expanded
gathers of scalar lanes under a constant mask into scalar loads was measured
and then dropped. It is kept on branch `claude_3_1c` (`1434b47d`). Ir as
in "AVX2 gathers and per-lane address arithmetic", against the gathers of
item 1 (`cd7334e`), from builds of the same code before the rebase onto
`f73abf7`.

| Program | item 1 | variable masks | + scalar lanes expanded (dropped) | llc |
|---|---:|---:|---:|---:|
| `Misc/ReedSolomon` | 33.96G | 19.98G | 19.98G | 20.16G |
| `JM/lencod` | 28.11G | 28.11G | 28.12G | 20.87G (perf) |
| `Polybench/.../lu` | 50.57G | 50.57G | 71.57G | 54.49G |
| `Polybench/.../ludcmp` | 42.52G | 42.52G | 63.52G | 46.49G |
| `Polybench/.../cholesky` | 24.72G | 24.72G | 35.22G | 26.65G |
| `Polybench/.../syrk` | 2.85G | 2.85G | 4.83G | 3.20G |
| `Polybench/.../syr2k` | 6.14G | 6.14G | 12.26G | 8.64G |
| `Adobe-C++/loop_unroll` | 3.30G | 3.30G | 4.44G | 3.06G |
| `TSVC/LoopRerolling-flt` | 15.99G | 15.99G | 19.93G | 9.07G |
| `TSVC/LinearDependence-dbl` | 8.85G | 8.85G | 9.00G | 6.18G |

Cycles with the gathers, with the scalar-lane rule, and of llc, in a quiet
window, `--offsets 1 -r 2` on P-core CPU 2, no run disturbed:

| Program | gathers | rule | llc |
|---|---:|---:|---:|
| `Polybench/.../syr2k` | 16.6G | 16.1G (0.97) | 16.4G (0.99) |
| `Polybench/.../syrk` | 2.87G | 3.16G (1.10) | 2.97G (1.03) |
| `Adobe-C++/loop_unroll` | 1.23G | 1.77G (1.44) | 1.18G (0.96) |
| `TSVC/LoopRerolling-flt` | 10.0G | 12.1G (1.20) | 8.17G (0.81) |

lu, one run each on CPU 4: 128.0G with the scalar loads before item 1
(`8969cb8`), 135.0G with item 1's gathers, 133.0G with the rule, 134.4G for
llc. The rule loses on three of the four programs above and gains little
on lu, so it was dropped.

**lu's load pacing.** `main` is the same in all builds; the difference is
in `init_array`'s column walk, 32 loads 16000 bytes apart in a row, each on
another page. The scalar base computes each address with
`lea`+`imul`+`add`, the rule's code uses one register and displacements.
The same assembly as the rule's with one `leaq` and an `imulq $1` (or an
`addq $0`) in front of each of those loads, linked by hand, runs in 114.7G
and 116.3G (115.3G and 117.3G with `addq`), against 131.5G and 138.6G
unchanged: faster than the scalar base. Issuing these loads back to back
is slower than spacing them out. TODO.md has it as a candidate item.

## 2026-10-18: YMM shuffles across the halves, the low half in place

**Change:** `8a36166e` (reading the low half of a YMM register in place
instead of `vextracti128 $0`, and an XMM result as the YMM value instead of
`vinserti128 $0` into a zeroed register), `4675ae01` (shuffles of 256-bit
vectors by plan: `vperm2f128`/`vperm2i128`, `vpermpd`/`vpermq`,
`vpermps`/`vpermd` and the in-lane shuffles, alone or two in a row),
`44d2acd7` (`trunc(add C)` narrowed to the truncated width, the truncation
of qwords to dwords as a shuffle, `vmovhps` for qword lane 1), `1a88017a`,
`766e9055` and `fec1df5a` (fixes). Measured before the rebase onto
`884ac641`, as `a16b624f` and `b0425ae9` against the baseline `4366789b`.

Own-code callgrind Ir of 67 vectorized programs, from the same
`clang -O3 -march=native` IR and llc 21.1.8 as the entry for AVX masked
loads and stores, one run each at low priority on CPUs 4–15. All
configurations passed the suite's output checks. JM/ldecod, JM/lencod,
MiBench/telecomm-gsm and mediabench/gsm/toast were measured at `b0425ae9`
(`fec1df5a`), the rest at `a16b624f`; the fix in between only changes
reload folds that would have failed the build. `cacd6605`, which adapts
the YMM estimate to the shuffle costs of the rebase, is not measured.
valgrind cannot run llc's GFNI and AVX-VNNI code in JM/lencod,
consumer-jpeg, telecomm-gsm and gsm/toast. Programs not in the table
changed by less than 0.01%.

| Program | Before Ir | After Ir | Change | llc Ir |
|---|---:|---:|---:|---:|
| PAQ8p/paq8p | 124,635,683,667 | 120,458,091,361 | −3.35% | 87,669,260,216 |
| TSVC/LoopRerolling-flt | 15,825,238,987 | 12,492,749,266 | −21.06% | 9,067,543,906 |
| TSVC/InductionVariable-dbl | 12,920,757,499 | 11,319,376,698 | −12.39% | 11,397,107,675 |
| TSVC/LinearDependence-dbl | 8,758,227,979 | 7,216,077,765 | −17.61% | 6,176,776,184 |
| Misc/ReedSolomon | 26,933,575,755 | 25,753,560,932 | −4.38% | 17,503,078,325 |
| Misc/oourafft | 21,469,227,940 | 20,360,569,409 | −5.16% | 19,757,706,250 |
| TSVC/Expansion-flt | 5,239,463,843 | 4,219,036,838 | −19.48% | 4,175,474,796 |
| TSVC/Expansion-dbl | 7,138,376,561 | 6,135,805,923 | −14.04% | 5,900,893,059 |
| TSVC/InductionVariable-flt | 10,461,499,873 | 9,697,285,066 | −7.31% | 9,067,598,259 |
| BenchmarkGame/puzzle | 644,554,315 | 344,553,340 | −46.54% | 336,934,433 |
| TSVC/GlobalDataFlow-flt | 2,923,064,769 | 2,702,185,964 | −7.56% | 2,438,972,112 |
| JM/lencod | 23,208,689,097 | 23,053,047,587 | −0.67% | — |
| TSVC/LinearDependence-flt | 6,371,505,186 | 6,299,812,452 | −1.13% | 5,423,445,778 |
| TSVC/GlobalDataFlow-dbl | 4,404,541,676 | 4,335,531,276 | −1.57% | 3,989,699,467 |
| floyd-warshall/floyd-warshall | 290,453,472,546 | 290,398,570,146 | −0.02% | 290,246,885,772 |
| DOE-ProxyApps-C/miniAMR | 786,824,530 | 735,624,107 | −6.51% | 630,050,812 |
| Benchmarks/nbench | 5,301,570,517 | 5,251,072,636 | −0.95% | 5,113,527,970 |
| NPB-serial/is | 9,337,529,811 | 9,301,878,258 | −0.38% | 8,715,199,902 |
| Adobe-C++/loop_unroll | 3,294,549,950 | 3,282,177,688 | −0.38% | 3,058,186,867 |
| MiBench/consumer-lame | 666,317,739 | 653,976,619 | −1.85% | 588,754,609 |
| FreeBench/pifft | 356,732,975 | 355,097,452 | −0.46% | 316,331,250 |
| obsequi/Obsequi | 7,919,088,543 | 7,917,828,157 | −0.02% | 7,824,896,714 |
| MiBench/telecomm-gsm | 1,139,247,579 | 1,138,013,579 | −0.11% | — |
| DOE-ProxyApps-C++/CLAMR | 7,467,037,360 | 7,465,911,589 | −0.02% | 6,936,604,813 |
| VersaBench/beamformer | 5,104,653,312 | 5,103,705,313 | −0.02% | 4,470,479,506 |
| 18-imp/imp | 347,330,047 | 346,829,266 | −0.14% | 384,508,736 |
| jpeg-6a/cjpeg | 12,179,612 | 11,826,539 | −2.90% | 11,258,078 |
| mpeg2dec/mpeg2decode | 36,238,912 | 35,922,688 | −0.87% | 20,606,661 |
| gsm/toast | 144,038,455 | 143,802,875 | −0.16% | — |
| MallocBench/espresso | 1,493,785,096 | 1,493,600,552 | −0.01% | 1,480,773,660 |
| TSVC/Equivalencing-flt | 999,363,724 | 999,240,716 | −0.01% | 999,066,704 |
| JM/ldecod | 195,866,002 | 195,824,566 | −0.02% | 181,727,175 |

The sum over all 67 programs is 992.4e9 before and 975.7e9 after
(−16.8e9). The functions behind the largest changes:

| Function | Before Ir | After Ir | llc Ir |
|---|---:|---:|---:|
| InductionVariable-dbl `s128` | 3,057,710,035 | 1,893,183,034 | 2,002,328,444 |
| InductionVariable-flt `s128` | 2,220,564,637 | 1,674,783,036 | 1,274,634,648 |
| InductionVariable-dbl `s127` | 1,456,404,034 | 1,019,585,834 | 1,147,038,441 |
| Expansion-dbl `s254` | 1,398,216,035 | 865,736,035 | 832,404,123 |
| Expansion-flt `s254` | 973,929,316 | 433,096,036 | 482,964,124 |
| LinearDependence-dbl `s116` | 3,960,526,635 | 2,589,825,135 | 1,828,413,541 |
| LoopRerolling-flt `s351` | 11,277,984,997 | 7,945,501,479 | 4,646,679,970 |
| puzzle `main` | 644,554,273 | 344,553,298 | 336,934,391 |
| ReedSolomon `rsenc_204` | 8,869,727,795 | 8,225,302,187 | 2,455,820,603 |
| ReedSolomon `rsdec_204` | 17,720,627,474 | 17,185,038,912 | 14,713,271,464 |

s116 stays 0.76e9 above llc: llc puts the scalar into lane 0 of the
`vpermpd` result with one `vblendpd`, where we take `vshufpd` and
`vinserti128`, and it folds the load of the scalar product. (Corrected: this
said that llc loaded the shifted vector and the scalar with one load; its
loop has the vector load, `vpermpd` and `vblendpd`.) No cycles were
measured.

## 2026-10-18: lencod runtime shifts and bounded gather indices

**Change:** packed runtime shared-count shifts on SSE2, independent dword
and logical-qword shifts on AVX2, and the additional word/arithmetic-qword
forms on AVX-512VL/BW. Gather formation keeps bounded word differences in
dword indices and compacts sparse masked-load permutations. AVX-512 CPUs
without fast-gather tuning use our AVX2 gathers only for at least a YMM of
data; explicit gather avoidance still wins. Source snapshot `933d4b5b`
contains the implementation and its LLVM IR execution checkers.

This is AMD EPYC Genoa with native features, clang/LLVM 23.1.0 and
Valgrind 3.27.1, using llvm-test-suite
`95569a773206d4ea96522bec400817478efa1511`. The same native IR is used
before and after (aggregate SHA-256
`e00fbce27bcd3443943deb28ddf023bfe5f544c26cc1b6f4ee9160ae8c3131b8`).
Baseline `9a954498` is `884ac641` plus the fixed-vector last-active
intrinsic expansion required by this LLVM version's `rc_quadratic` IR;
`884ac641` alone cannot compile it. The suite's standard lencod input and
arguments are unchanged. A one-entry benchmark set marks lencod timed;
the sparse suite build sets `TEST_SUITE_SUBDIRS` to its lencod directory.
Both compilers pass the suite's reference-output comparison.

| Counter | Before | After | Change | llc |
|---|---:|---:|---:|---:|
| Whole-process Ir | 30,397,356,605 | 29,922,757,050 | -1.56% | unavailable |
| Hardware instructions | 26,029,474,774 | 25,554,798,286 | -1.82% | 17,958,105,556 |
| Hardware cycles | 8.918G | 8.695G | -2.50% | 8.756G |

Callgrind counts the whole process, including libraries; hardware
instructions are reported separately. LLVM's native executable still
fails Valgrind with an unrecognized instruction, so there is no llc Ir
comparison. Hardware timing uses CPU 30, three repetitions at each of four
code offsets, taking each median and averaging the positions.

No SMT sibling disturbance was recorded in any configuration of this
four-offset timing run (`timing-policy.json`). The single-offset build and
profiling report is `policy-native.json`; its timing is superseded by the
four-offset report.

The default input executes no scalar variable-count shifts in
`SetupFastFullPelSearch`: weighted-prediction paths are cold. The shift
improvement is covered separately: an eight-dword shared arithmetic shift
changes from eight scalar shifts, loads/stores and saved registers to
`vmovd` of the count, one vector load, `vpsrad`, and one vector store.
Independent counts use `vpsravd`, folding a legal single-use count load.

The measured hot issue is table-lookup packing. Initially admitting all
AVX-512 gathers with our AVX2 forms regressed whole-process Ir to
44,604,981,313. Bounded dword indices and compact sparse loads reduced that
to 30,681,359,307, still above baseline. Four-lane gathers of sparse words
caused the remaining regression: their packing, extensions and vector-mask
setup outweighed scalar accesses on this CPU. Keeping these short untuned
gathers scalar while admitting longer vectors gives the final result.

`SetupFastFullPelSearch` stays at 7,985,012,221 own Ir: its short sparse
lookups still scalarize. Its complete static body, including cold weighted
paths, shrinks from 7,658 to 4,021 instructions (llc: 2,492), but that is not
a dynamic improvement. Most of the whole-program saving is elsewhere:
`HadamardSAD4x4` drops from 886,837,965 to 450,240,813 own Ir with packed
table lookups. Its old lane assembly executes 204,654,915 `vextracti128`
and 181,915,480 `vinserti128` instructions; the new profile has neither and
executes 18,191,548 `vpgatherdd` instructions instead.

Reduced shared-count assembly comparison (`<8 x i32>` arithmetic shift):

```asm
# Before: scalar load, count move, shift and store for each of eight lanes,
# plus saved-register setup and restoration.
movl    (%rsi), %eax
movq    %rdx, %rcx
sarl    %cl, %eax
movl    %eax, (%rdi)
# ... repeated for the remaining lanes ...

# After: one packed shift; count load uses only the defined scalar bits.
vmovd   %edx, %xmm0
vmovups (%rsi), %ymm1
vpsrad  %xmm0, %ymm1, %ymm1
vmovups %ymm1, (%rdi)
vzeroupper
retq
```

Remaining work is the dominant search function's sparse lookup packing,
EVEX gathers with mask-register operands rather than AVX2 pieces, and
byte/other independent variable shifts without native forms. The native
instruction gap to llc remains; the default input does not measure the
weighted search shift improvement.

Artifacts are in `/tmp/codex12-lencod-state`; JSON reports and the reduced
before/after shift assembly are in `/tmp/codex12-lencod`. The final source
passes lint, the full pytest suite, and the prysk runtime tests; every new
checker is LLVM IR compiled by `cg_test.py` and linked from assembly.

## 2026-10-17: packed multiply idioms and scalar lane loads

**Change:** adjacent signed word products as PMADDWD, bounded qword
products as PMULDQ/PMULUDQ, and memory forms for dword multiplies and scalar
lane inserts. The measured final snapshot is `e278af28`, based on
`4366789b`; the implementation was subsequently rebased onto `14a44847`.
The comparison isolates item 5 from the intervening main changes.

LLVM/clang 21.1.8 and Valgrind 3.26.0 ran the same llvm-test-suite inputs
before and after, at low priority on CPUs 4–15, without perf timing during
concurrent work. All outputs matched. The state is
`~/bench_state_codex_2_multiply`, with clean comparison checkouts
`before-4366789b` and `after-final`. Counts below sum the executable's
annotated disassembly, excluding libraries. PAQ8p counts both compression
and decompression with the aggregate fork-profile collector.

| Program | Before Ir | After Ir | Change | llc Ir |
|---|---:|---:|---:|---:|
| PAQ8p | 124,635,683,667 | 101,415,647,665 | −18.63% | 87,669,260,216 |
| MiBench/telecomm-gsm | 1,139,247,579 | 783,480,327 | −31.23% | 479,193,622 |
| mediabench/gsm/toast | 144,038,455 | 98,760,695 | −31.43% | 59,400,818 |
| Shootout/matrix | 11,580,000,522 | 8,880,000,522 | −23.32% | 8,454,000,484 |
| Shootout-C++/matrix | 5,136,903,018 | 4,563,803,015 | −11.16% | 3,216,702,528 |

Native llc uses GFNI instructions that Valgrind cannot execute in GSM,
toast and C++ matrix. For those three rows, a supplementary
`--march haswell` sweep supplies the llc reference; both backend checkouts
use the same Haswell inputs, and their executable-only counts match their
native counts exactly. PAQ8p and C matrix use the native inputs throughout.
The native input hashes match between the two configurations; JSON reports
and raw annotations are in `before-all.json`, `after-final.json`,
`before-haswell.json` and `after-final-haswell.json` under the state.

PAQ8p runs `-4 file1.in`, with the same input IR hash
`3ba011d44ec7d5ae5dffe455e3464c164c0bbe49094b18e8b49c80a4573c5edd`
as item 3. Aggregate `Mixer::p` Ir falls from 34,465,151,860 to
11,245,115,858; llc uses 9,357,648,406. The hot dot-product loop falls
from 59 instructions to 13, against llc's 11: even/odd shuffles, widening,
products and pairwise sums become two memory `vpmaddwd` instructions.
Two address LEAs remain in our loop where llc folds base/index/displacement
into the loads. `contextModel2` and `ContextMap::mix1` counts are unchanged.

GSM's `Gsm_Long_Term_Predictor` falls from 610,140,436 to 273,207,508 Ir;
llc uses 111,266,991. The equivalent toast function falls from 77,659,611
to 34,775,547, against llc's 14,166,008. A hot loop falls from 241
instructions to 98: twenty qword products formerly used sixty
`vpmuludq` instructions plus cross-product shifts/adds; they now use twenty
`vpmuldq`, also reducing spill traffic. The remaining XMM choice is a
verified legalization restriction: the 27-operation component costs 208
with XMM pieces versus 199 with YMM, but direct `sext <32 x i16>` to
`<32 x i64>` would require quarter extraction from a YMM source, which
`_ymm_conversion()` rejects. Staged widening or folded PMOVSX loads could
remove that restriction. Separate widening loads and other multiply-add
shapes remain in TODO item 5.

The XMM memory multiply forms need explicit VEX mappings: AVX permits
unaligned folded operands, while the legacy instructions require alignment.
The final code includes those mappings and unaligned XMM execution cases;
the earlier `48352ce2` intermediate is not the final measured code. Its
C++ matrix count was 4,857,803,015 before untied VEX destinations removed
additional copies. Benchmarks and records here use the corrected snapshot.

A serialized quiet-window cycle check used CPU 0 (P-core, sibling CPU 1),
`--offsets 4 --all-offsets -r 3`, the same before/after snapshots, native
llc, and events `cycles,instructions,uops_retired.slots,branch-misses`.
The controller stayed on CPUs 4–15. Each number is the mean of the four
per-offset medians, in billions of user-space cycles:

| Program | Before cycles | After cycles | llc cycles | After/before | After/llc |
|---|---:|---:|---:|---:|---:|
| PAQ8p | 57.451847 | 48.284612 | 44.193957 | 0.8404 | 1.0926 |
| MiBench/telecomm-gsm | 0.318522 | 0.217839 | 0.152014 | 0.6839 | 1.4330 |
| Shootout/matrix | 3.566901 | 2.309079 | 2.142986 | 0.6474 | 1.0775 |

No result crossed the harness's 5% sibling-activity disturbance threshold.
Maximum sibling activity was 0.46% for PAQ8p, 0% for GSM, and 1.64% for
matrix; reported cycle spreads were at most 1%. Retired uop slots fell
from 124.463G to 99.212G in PAQ8p, 1.155G to 0.799G in GSM, and
13.354G to 10.962G in matrix. PAQ8p branch misses stayed near 260M,
consistent with the improvement coming from the shorter vector sequence.
The complete run took less than ten minutes. Results and all offset samples
are in `perf-final.json` and `work/run-946w950l` under the state directory.

## 2026-10-18: bypassing the PLT for nonlazybind and generated calls

Implementation: the commit adding this entry, based on `87720ab9`.
Claude's `f2fddbdd` already duplicates returns into cold sqrt-libcall
predecessors; the conversion memory forms and untouched undefined-lane
register were covered earlier. This takes the remaining `-fno-plt` item
under "Smaller items" instead.

`test/x86/calls/no_plt.ll` now selects memory calls and memory tail jumps
through the GOT for ELF `nonlazybind` declarations. Lowered memory intrinsics
and floating-point helpers follow `RtLibUseGOT` through a per-call marker,
including when an explicit call of the same symbol still uses the PLT.
For example, `normal` changes `callq sink@PLT` to
`callq *sink@GOTPCREL(%rip)`, and `tail` changes `jmp sink@PLT` to
`jmpq *sink@GOTPCREL(%rip)`. `copy` and `sine` make the corresponding
changes for `memcpy` and `sin`. Wrapper instruction counts are unchanged;
each executed GOT call or jump bypasses the PLT stub's indirect jump.
These call targets match llc 23.1.0. Local callees still branch directly,
and ordinary unmarked source calls still use the PLT.

The execution checker links the wrappers to an independent shared library,
checking integer edge values, varargs, frame teardown before a tail jump,
byte-exact copy/move/fill, and `sin` results. On vultr-1's AMD EPYC Genoa,
clang 23.1.0 builds the checker and shared library with `-O2` (`-fPIC` for
the library), with Nix hardening disabled. One million iterations of a
normal and a tail call, plus the correctness checks, execute 31,208,052 Ir
before and 29,211,651 after under valgrind 3.27.1 callgrind: -6.40%.
Both executables pass the checker. Most of the reduction is the two million
PLT jumps; eager binding adds some process-startup work.

A longer version with 100 million iterations uses `perf stat` for seven
alternating before/after runs, pinned to CPU 0 with `nice -n 10`. Median
cycles fall from 2,298,546,783 to 2,069,700,236 (-9.96%). Before cycle
counts range from 2,241,686,207 to 2,352,162,255, after from 2,022,414,105
to 2,168,307,189. These are single-code-position shared-library probes,
including startup, on a machine also running compiler tests; they are not
whole-suite benchmark timings or averages across code positions.

## 2026-10-18: nsieve join-register cycle check

Compare `2f991995` with `f5f17843`, adding only the preference for an
already allocated loop-header register at the join. This uses
`test/inputs/nsieve.ll`, with arguments 10000000 and 50000000, on nix76's
Core i5-1340P, clang 21.1.8. Each build passes its output check. Four code
offsets and three repetitions use CPU 4; the controller excludes that CPU
and its SMT sibling. Cycles and instructions include user-space libraries.

| Input | Before Mcycles | After Mcycles | After / before | Before Minst | After Minst | Disturbed before / after |
|---|---:|---:|---:|---:|---:|---|
| 10M | 559.309 | 568.341 | 1.0161 | 261.963 | 242.502 | 0.0% / 10.0% |
| 50M | 3,357.869 | 3,356.878 | 0.9997 | 1,327.981 | 1,230.642 | 7.1% / 8.2% |

The instruction reductions agree with the earlier Callgrind result. Cycle
results are provisional: the harness flags sibling activity above 5%.
A second CPU 4 comparison gives after/before ratios 0.9923 and 0.9976;
a CPU 6 comparison gives 1.0018 and 0.9986, but both comparisons also flag
sibling activity (up to 19%). These data do not demonstrate a cycle gain
or regression. Assembly shrinks from 61 to 56 instructions and three to
two jumps. No llc timing was taken for this check.

## 2026-10-18: reuse remainder setup and live induction exits

Implementations: `7d4c7b0a` (live induction exits), `214128ea` (tested
invariants), and `2f991995` (allocated vector zeroes). The isolated
snapshot `31f5c496` applies these changes to the FMA snapshot `1e95a46f`;
no concurrent allocator, layout, or vector changes are included. The
bounded temporary-storage follow-up `4366789b` does not change assembly.
The host, compiler versions, inputs and own-executable Callgrind counting
are the same as in the FMA entry below.

| Program | FMA Ir | FMA + cleanup Ir | llc Ir | Cleanup / FMA |
|---|---:|---:|---:|---:|
| SciMark2-C | 197,057,648,199 | 189,177,556,263 | 183,306,665,147 | 0.9600 |
| AMGmk | 42,745,647,473 | 40,743,879,443 | 37,933,707,327 | 0.9532 |

SciMark's `SparseCompRow_matmult` falls from 61,870,596,474 to
54,531,012,474 own Ir, and `LU_factor` from 12,696,433,098 to
12,155,925,162. AMGmk's `hypre_CSRMatrixMatvec` falls from
17,570,220,004 to 16,570,218,004, and `hypre_BoomerAMGSeqRelax` from
24,873,284,000 to 23,873,284,000. The other large SciMark kernels keep
their counts.

The remainder count now reuses an invariant that a dominating branch
already tested, including the original low-bit mask instead of a new
subtraction and extension. Both the induction phi and its update must die
before exit-value reconstruction is worthwhile; live address counters
remain available after the loop. Late combine also reuses an allocated
vector zero across a bounded unique-predecessor path when no overlapping
register write or call clobber intervenes. Entry boundaries, joins, cycles,
and distinct XMM/YMM zero widths remain barriers. Native tests exercise
guarded remainder paths and both live-counter cases; single-pass MIR tests
cover register writes, calls, joins and width mismatches for zero reuse.

The same CPU 4 quiet-window measurement as the FMA entry uses four offsets
and three repetitions. AMGmk takes 14,607.069 million user cycles with FMA
alone and 14,464.282 million after cleanup (0.9902 times); llc takes
14,114.811 million. Maximum sibling activity is 0.5%, 3.2% and 3.9%,
respectively. The combined cycle ratio against the original baseline is
0.9799, within the usual 2-3% noise range despite the clear instruction
reduction.

## 2026-10-18: FMA ties follow the dying operand

Implementation: `565745cf`. Measured snapshots are `885a9674` before and
`1e95a46f` after, applying the FMA change alone, before the concurrent
scalar-selection, branch-layout and allocator changes on main. Both use
the same LLVM IR inputs from llvm-test-suite. On nix76 (Core i5-1340P),
clang/llc 21.1.8 and Valgrind 3.26.0, `scripts/bench.py --callgrind -e ''`
runs at nice 19 with affinity 4-15 in a separate state directory. These are
own-executable instructions, summed by address from the profiles; shared
libraries are excluded.

| Program | Before Ir | FMA Ir | llc Ir | FMA / before |
|---|---:|---:|---:|---:|
| SciMark2-C | 204,786,328,450 | 197,057,648,199 | 183,306,665,147 | 0.9623 |
| AMGmk | 46,248,147,473 | 42,745,647,473 | 37,933,707,327 | 0.9243 |
| syrk | 2,851,214,106 | 2,671,514,106 | 3,197,806,003 | 0.9370 |

SciMark's `SparseCompRow_matmult` falls from 68,161,668,474 to
61,870,596,474 own Ir, and `LU_factor` from 14,134,041,348 to
12,696,433,098. The other large kernels keep their counts.

AMGmk's `hypre_CSRMatrixMatvec` falls from 19,540,220,004 to
17,570,220,004 own Ir; `hypre_BoomerAMGSeqRelax` falls from 26,343,284,000
to 24,873,284,000. The memory FMA in Matvec's scalar remainder loop
previously overwrote its factor and copied the result back to the sum:

```asm
vfmadd132sd (%r9,%rdi,8), %xmm1, %xmm2
vmovaps    %xmm2, %xmm1
```

The allocator now ties the dying sum directly:

```asm
vfmadd231sd (%r9,%rdi,8), %xmm2, %xmm1
```

The same commutation registry covers YMM register and memory forms and
negative products. Copies remain when both register inputs stay live.

In a quiet timing window on CPU 4 (a P-core), the controller excludes both
CPU 4 and its SMT sibling, CPU 5. Each build uses four code offsets and
three repetitions at each offset. These are mean user-space cycles, in
millions; the disturbance column is the maximum sibling activity across
all repetitions, ordered before/FMA/llc.

| Program | Before Mcycles | FMA Mcycles | llc Mcycles | FMA / before | Disturbed |
|---|---:|---:|---:|---:|---|
| AMGmk | 14,761.383 | 14,607.069 | 14,114.811 | 0.9895 | 3.7% / 0.5% / 3.9% |
| syrk | 3,273.178 | 3,209.612 | 3,266.844 | 0.9806 | 1.8% / 1.0% / 1.0% |

Both reductions are below the usual 2-3% cycle-noise threshold. The
instruction savings are repeatable; these timings alone do not establish
a cycle improvement. All output checks pass. The successful syrk run uses
the suite's compile settings, including its PolyBench include path.

## 2026-10-18: mafft spilled-left comparison folding

Implementation: the commit adding this entry, following `6540e684`.
Use the same six-sequence mafft probe and host/toolchain as the hot-loop
entry below: Lalign11.c compiled with llpc, all other translation units with
clang, `-b 62 -g 0.100 -f 2.00 -h 0.100 -L`, stdin the first six records of
pyruvate_decarboxylase.fasta. Both alignment output and hat2 match.

| Version | Whole-process Callgrind Ir |
|---|---:|
| `6540e684` | 385,224,690 |
| Commuted comparison fold | 380,486,054 |

The reduction is 4,738,636 instructions (1.23%), without cycle timing.
The alignment loop's `lgth2` bound is the left operand of CMP32rr and
arrives only in memory. Before, it reloads into the just-freed RBX on every
round, then compares with the next index:

```asm
    movq -96(%rbp), %rbx
    cmpl %r11d, %ebx
    je exit
```

The comparison now reads that slot directly as `cmpl -96(%rbp), %r11d`.
Equality's condition stays the same; every signed or unsigned condition
consumer changes to its reverse when operands swap. This removes the
separate reload and its temporary register demand while the bound remains
in memory. The original probe profile recorded 4,772,978 executions of
that bound reload; surrounding layout and other folded comparisons account
for the difference from the whole-process reduction.

Reduced allocation and assembly tests cover signed/unsigned comparisons,
multiple flags users, unchanged edge probabilities, all four scalar widths,
and an SF-only user that cannot commute. The runtime oracle compares all
signed/unsigned orderings and equality at 8, 16, 32 and 64 bits against C,
including signed extremes and pseudo-random operand pairs across a call.

## 2026-10-18: seidel carries and shared addresses

Implementation: the commit adding this entry, following `0709951c`.
The same LLVM suite/toolchain/host as the hot-loop probes below, compiling
seidel-2d with `-O3 -march=x86-64-v3 -fomit-frame-pointer`, disabling Nix
hardening, `FP_ABSTOLERANCE=1e-6` and `POLYBENCH_USE_SCALAR_LB`.
`MINI_DATASET` sets N=40 and TSTEPS=20; both executables complete
the suite's numerical comparison successfully with identical empty output.
Whole-process Callgrind Ir is 1,195,237 before and 1,055,383 after (-11.70%).
No cycles were measured. This small input is not the original survey run.

The default dataset's unrolled inner loop falls from 44 to 41 instructions.
Its two backedge VMOVAPS copies become two copies at row entry: a spare
register shares the disjoint header and next-round lifetimes. Other
assignments stay in place, including scratch results that prevented the
original copies from coalescing at their definition. Its shared address:

```asm
    leaq (%rsi,%r9), %r10
    vmovsd 15976(%r10), %xmm9
    ...
    vmovsd %xmm1, -32(%r10)
    ...
    vmovsd 15984(%r10), %xmm1
    ...
    vmovsd %xmm4, -24(%r10)
```

uses `(%rsi,%r9)` directly at each memory instruction, without the LEA.
The sources' physical registers remain unchanged to the last reader, so
folding extends no lifetime across a write. The same rule also folds the
shared row-base sum before the inner loop.

Reduced MIR/assembly guards cover the spare-register carry, with tied and
overlapping lifetimes excluded. A late-combine MIR test checks shared
addresses, an intervening source clobber, a write at the last reader, and a
non-address observer. Its runtime C oracle checks negative indices,
unaligned memory and wrapping integer data against complete output buffers.

## 2026-10-18: preserve rotating list values before their successor

Implementation: the commit adding this entry, following `4e5181cd`.
LLVM test-suite and host/tool versions are those of the hot-loop entry below.
Compile `Shootout/lists.c` with LLVM/clang 23.1.0 `-O3 -march=x86-64-v3
-DNDEBUG`, disabling Nix hardening; run the llpc executable with `10000`.
The source uses 100 nodes per list. Both runs print `100`.

Callgrind whole-process Ir changes from 69,163,692 to 65,223,714, a reduction
of 3,939,978 (5.70%). No cycle timing. The main comparison loops go from:

```asm
    movq 8(%rdi), %r10
    cmpq %rdx, %r10
    je exit
    movq %rdi, %r8
    movq %r10, %rdi
    jmp header
```

to:

```asm
    movq %rdi, %r8
    movq 8(%rdi), %rdi
    cmpq %rdx, %rdi
    jne header
```

One copy is moved before the load, the result copy disappears, and the empty
backedge lets layout remove an unconditional jump. This is a preservation
copy into a free register, not an independent vote for each join argument.
The reduced list-walk MIR and assembly guard the ordering; cold-backedge and
dying-input variants reject unprofitable or destructive early copies.

## 2026-10-18: hot-loop invariant residency

Implementation: the commit adding this entry, based on `4366789b`.
On vultr-1 (AMD EPYC Genoa), LLVM/clang 23.1.0 builds IR with `-O3
-march=x86-64-v3 -DNDEBUG -fomit-frame-pointer`, disabling Nix hardening.
Sources are llvm-test-suite `95569a773206d4ea96522bec400817478efa1511`.
Valgrind 3.27.1 Callgrind totals below include shared libraries. No cycles
were measured; these inputs and compiler differ from the October 17 survey.

| Probe | Before Ir | After Ir |
|---|---:|---:|
| netbench-url, search.c with llpc, native support, medium_inputs 100 | 1,269,535,089 | 1,022,247,874 |
| LU_factor, 64 factorizations of an 80-by-80 matrix, native checker | 30,931,747 | 30,762,787 |
| mafft L__align11 with llpc, native support, first six input sequences | 385,230,195 | 385,230,195 |

Netbench decreases 19.48%. Both runs print the same initialization and
completion messages. In its search loop, choosing an arbitrary surviving
register for the next position evicted the comparison length, despite a
free caller-saved register safe for that SSA lifetime. The pattern pointer,
read only by the slow bcmp call, also had a clobbered header register and
was spilled and restored on the fast path. The fast cycle falls from 14 to
11 instructions (llc uses 10); its former transfers included:

```asm
    movq %rdi, 16(%rsp)
    movq %r14, %r12
    movq (%rsp), %r14
    movq %rcx, %r10
    movq 16(%rsp), %rdi
```

Only the position transfers remain; the pointer reload is next to bcmp.
The reduced search MIR and assembly tests guard both mechanisms.

LU decreases 168,960 instructions (0.55%), with the same checked pivot
ranges and diagonal checksum `51600.549236616`. The vector update loop's
bound reload moves before the loop by admitting that hot memory live-in
over a dormant outer value. Its latch changes from:

```asm
    addq $16, %r12
    movq 176(%rsp), %r14
    cmpq %r12, %r14
    jne .LBB2_14
```

to `addq $16, %r12; cmpq %r12, %rsi; jne .LBB2_14`, with RSI filled at
entry. The reduced bound-residency MIR/assembly tests isolate that tradeoff.

An unrestricted version of dormant displacement raised the mafft probe to
386,122,363 Ir (+0.23%); its complex loop immediately lost newly admitted
registers. Limit this admission to one instruction block and split jump
backedges. The final version leaves the probe unchanged, including its
alignment output and hat2. Its remaining bound reload executes 4,772,978
times in L__align11; resolving the complex loop's pressure remains open.

## 2026-10-18: summed live-through join bundles

Implementation: the commit adding this entry, based on `f5f17843`.
Static comparison on vultr-1 using LLVM/clang 23.1.0 and
`cg_test.py --start-before=x86_allocate_registers --emit --check-regalloc
 test/x86/regalloc_loops/regalloc_loop_dormant_exchange.mi`.
No cycle timings or dynamic instruction measurements were taken.

For `@best_pair`, the two matching early-exit bundles together outweigh the
loop path's memory bundle. Allocation now selects the former as one complete
state. The allocated MIR has 12 MOV64mr operations instead of 28, 23 MOV64rm
in both versions, and 26 MOV64rr instead of 24; neither has XCHG. Loads move
from the shared return to the loop exit, and the frame becomes conditional
on entering the loop. Emitted instructions decrease from 130 to 126.

The first null-list early return executes 31 instructions before and 11
after, counting from function entry through RET. Previously it paid six
pushes, frame allocation, three pointer stores, three pointer reloads and
the matching epilogue. The shared return now needs only:

```asm
    movq %rax, (%rdx)
    movq %rsi, (%rcx)
    movq %rdi, (%r8)
    retq
```

The reduced `regalloc_join_bundle.mi` checks both directions: two matching
early exits can win together, while a heavier single edge keeps its bundle.
The policy groups stack-copy promises along with registers and never mixes
individual values from different bundles. This preserves the distinction
from the discarded per-value experiment under "Join admission" below.

## 2026-10-18: nsieve join follows the allocated loop header

Implementation: the commit adding this entry, based on `3d1d9953`.
On vultr-1 (AMD EPYC Genoa), LLVM/clang 23.1.0 assembles the output of
`cg_test.py test/inputs/nsieve.ll -o nsieve.s`. Valgrind 3.27.1 callgrind
runs the resulting executable with argument `10000000`; these are
whole-process Ir totals, including shared libraries, without cycle timings.
Both versions print `Primes up to 10000000: 664579`.

| Version | Ir |
|---|---:|
| `3d1d9953` | 260,476,694 |
| Join-header preference | 241,141,275 |

The reduction is 19,335,419 instructions (7.42%). The zero heuristic still
predicts the prime path likely. The allocator now keeps the join argument
in the header's R8 instead of the prime path's RBX. Before, the composite
path executes both copies on every outer iteration:

```asm
.LBB0_8:
    leal 1(%r8), %ebx
.LBB0_9:
    incq %rax
    movq %rbx, %r8
    cmpq %rsi, %rax
    je .LBB0_12
.LBB0_10:
    movq %r8, %rbx
    cmpl $0, (%rdi,%rax,4)
    je .LBB0_9
```

After, only the prime path copies the updated count to R8:

```asm
.LBB0_7:
    leal 1(%r8), %ebx
    movq %rbx, %r8
.LBB0_8:
    incq %rax
    cmpq %rsi, %rax
    je .LBB0_11
.LBB0_9:
    cmpl $0, (%rdi,%rax,4)
    je .LBB0_8
```

`regalloc_loop_join_header.mi` reduces this to a header, a conditional
increment reached through a nested loop, and their join. A call after the
outer loop makes the increment prefer a callee-saved register. A split
backedge still connects the join argument directly to its allocated header
argument. The assembly companion guards the final copy placement; the
original sieve executes under `--check-regalloc` for bounds 0, 1, 2, 3, 10,
100, 20000 and 10M.

This adds backedge-weighted preferences only among a block argument's free
incoming registers. A competing argument's incoming register cannot supply
such a hint; the high-pressure `@loop_exit_restore` capture stays unchanged.
The change retains join admission and the hottest-edge model
for live-through values (see "Join admission" below). In `@best_pair` of
`regalloc_loop_dormant_exchange.mi`, static MOV64rr count falls from 33 to
30 with no XCHG, while the 56 stores and 72 loads are unchanged. The first
branch-probability TODO bullet, summing agreeing live-through edge states,
therefore remains open; it requires a separate bundle decision to avoid the
per-value rotations already measured below.

## 2026-10-18: multi-exit latch branch direction

Implementation: the commit adding this entry, following `e1524b1e`.
`multi_exit_latch.ll` has three latches, one of which cannot fall through
to either successor after layout. Its `je exit; jmp header` now becomes
`jne header; jmp exit`, saving one instruction on that continuing path.
Static instruction count and block order are unchanged in this reproducer.

On vultr-1 (AMD EPYC Genoa), clang 23.1.0 `-O2` builds the independent C
checker with each assembly variant. Valgrind 3.27.1 callgrind collects only
`multi_exit`, using `--collect-atstart=no --toggle-collect=multi_exit`.
The checker runs all three homogeneous byte patterns plus a mixed pattern,
for every length from 1 through 1024. Before: 16,064,525 Ir; after:
15,372,177 Ir, a reduction of 692,348 (4.31%). Both versions pass the checker.
This measures the reproducer, not the full em3d benchmark.

## 2026-10-18: integer-to-FP conversion memory operands

Implementation: the commit adding this entry, following `4ae5206f`.
`fp_conversion_memory.ll` converts an unaligned integer array, adds a
floating bias and stores the results. For each i32/i64-to-float/double pair,
the AVX loop falls from seven to six instructions: the integer MOV folds
into VCVTSI2SS/SD. A single XMM register untouched by the loop supplies the
undefined upper lanes, with no loop zeroing. The existing register-form
clearance policy already found this register before the change; memory
forms now participate too. SSE2 loops fall from eight to seven instructions
and retain their destination clear. These are static loop-body counts,
including the conditional branch; no neural/mafft Ir measurements were run.

The execution checker compares all width pairs with C casts, using signed
extremes, pseudo-random values and unaligned buffers. Assembly guards retain
separate loads for volatile, shared and narrow inputs and for unsigned i32
conversion without a nonnegative proof.

## 2026-10-18: shared floating-point select conditions

Implementation: the commit adding this entry, following `f0a7b81e`.
The `shared_fp_select.ll` reproducer has three double selects and an integer
observer of one comparison, with input bits passed through integer registers.
Static counts, including the return, change from 23 instructions and three
CMOVs to 18 instructions with SSE4.1, or 16 with AVX; both have no CMOVs.
Baseline SSE2 uses 24 instructions, replacing the transfers with mask logic.
Placement shares the mask used by the two selects with independent arms.
Exact-minimum selection handles the third select. The reference checker
covers unordered inputs, infinities and both signed zeros for float/double.
The mafft benchmark is left for measurement on the benchmark host.

## 2026-10-18: packed and scalar bitreverse

Implementation: the commit adding this entry, based on `885a9674`.
A small `test/x86/vector/bitreverse.ll` reproducer compares the baseline
checkout, this change, and LLVM 23.1.0 `llc -O2`, all with
`+ssse3,+avx2,+gfni`. Static instruction counts include `ret` and
`vzeroupper`, exclude directives, and do not estimate executed benchmark Ir.

| Function | Baseline | GFNI | llc |
|---|---:|---:|---:|
| scalar i8 | 19 | 4 | 4 |
| scalar i32 | 21 | 5 | 5 |
| scalar i64 | 24 | 5 | 5 |
| v16i8 | 341 | 4 | 4 |
| v4i32 | 85 | 5 | 5 |
| v4i64 | 88 | 6 | 6 |

The reference-loop checker covers scalars i8 through i64 and every lane
shape of 128- and 256-bit vectors with baseline SSE2, SSSE3, SSSE3/AVX2,
GFNI without SSSE3, GFNI/AVX, and GFNI/SSSE3/AVX2. It checks every byte
and pseudo-random wider values. Full revertBits timing and instruction
measurements remain for the benchmark host.

## 2026-10-17: packed integer min/max and saturating truncation

**Change:** integer min/max selection, shuffle-tree reductions, and signed
saturating packs (`79aca7a`); baseline `a8ffea8`. The equivalent rebased
implementation is `5e3d48f2`; PAQ8p assembly is byte-identical between the
two checkouts. SSE2 and SSE4.1 integer min/max families now stay packed,
with AVX2 wide forms where available. A signed i32 clamp followed by i16
truncation becomes `packssdw`; concatenated YMM chunks use one two-input
pack and a `vpermq` to restore lane order.

Callgrind 3.26.0 ran with low priority on CPUs 4–15, using LLVM 21.1.8
and identical input IR for all configurations. The state and preserved
profiles are in `~/bench_state_codex_2_minmax`. Both programs passed the
suite's output checks. Counts below sum executable instructions from the
annotated disassembly, excluding libraries.

| Program | Before Ir | After Ir | Change | llc Ir |
|---|---:|---:|---:|---:|
| PAQ8p, retained parent profile | 124,301,097,897 | 62,773,905,425 | −49.50% | 43,836,149,398 |
| mpeg2/mpeg2dec | 39,300,051 | 36,740,610 | −6.51% | 20,606,661 |

PAQ8p runs as `paq8p -4 file1.in`. It forks a compression child and then
checks decompression in its parent. The harness at measurement time let
the parent overwrite the child's profile. Copies preserved before that
overwrite (`before-compression.callgrind`, `after-compression.callgrind`,
and `llc-compression.callgrind`) have executable-only Ir of
124,314,175,420, 62,786,982,948, and 43,833,984,427, respectively. The
parent-only table is therefore not an aggregate of the two processes.

The cycle check used CPU 0, four offsets and three repetitions per offset,
with the median at each offset averaged across offsets. Perf includes both
fork phases and libraries, unlike the executable-only Callgrind table.
Before used `a8ffea8`; after used `5e3d48f2` (the same PAQ8p assembly as
`79aca7a`). No other benchmark or test processes were running.

| PAQ8p counter | Before | After | llc |
|---|---:|---:|---:|
| Cycles | 109,397,686,238 | 61,254,650,509 | 47,441,456,545 |
| Instructions | 248,815,966,032 | 125,758,515,763 | 87,867,166,894 |
| Retired uop slots | 241,213,534,684 | 125,458,038,998 | 91,442,056,779 |
| Branch misses | 286,354,697 | 257,457,036 | 266,609,233 |

Cycles decrease by 44.01%, but **all three configurations have disturbed
warnings**: maximum sibling activity is 7.30% before, 6.95% after and 9.17%
for llc. Baseline offset 16 and after offset 48 are flagged. These are
qualified timing results, not a clean quiet-window set. The before/after
cycle ranges across offsets are 107.38–111.79G and 60.89–61.88G. The large
improvement persists across positions; precise percentages need a clean
rerun. The initial load-average warning was 1.7. Changes under 2–3% would
be noise. Raw samples and warnings are in `perf-final.json` and the
`work/run-8uwbtbhz` artifacts under the state directory. mpeg2 was checked
with Callgrind only.

`contextModel2` falls from 76,749,838,666 to 15,346,379,034 Ir; llc uses
11,554,660,098. Its hottest loop falls from 148 executed instructions to
27, against llc's 20. The scalar per-lane clamp branches disappear into
`vpackssdw` and `vpermq`. Of the seven remaining instructions per
iteration, six come from two wide loads, four half extractions and four
register-source `vpmovsxwd` instructions versus llc's four memory-source
`vpmovsxwd` instructions; the seventh reloads the loop limit. `Mixer::p`
still takes 17,507,307,802 Ir versus llc's 4,678,824,203, leaving the
multiply idiom and load folding to TODO item 5.

mpeg2's `Reference_IDCT` falls from 22,432,144 to 19,908,940 Ir, against
llc's 5,744,736. Its remaining scalar `floor` calls belong to TODO item 10.
The input IR SHA256 hashes are
`3ba011d44ec7d5ae5dffe455e3464c164c0bbe49094b18e8b49c80a4573c5edd`
(PAQ8p) and
`9b162bf23ce63102ab213be715cd4496ed1b6c9d7111520a2b6cb6df0c273503`
(mpeg2).

## 2026-10-17: AVX masked loads and stores

**Change:** masked loads and stores as `vmaskmov*` (`e33b58c`, with the
table fix `e23930b`), measured as `7e00d36` before the rebase onto the
gathers; baseline `8969cb8`, the legality hook alone. With AVX,
masked loads and stores of whole XMM or YMM registers of 32- or 64-bit lanes
stay calls instead of a branch and scalar access per lane.

Own-code callgrind Ir (the executable's own instructions, without shared
libraries) of the 34 programs that contain masked loads or stores, from the
same `clang -O3 -march=native` IR for all three configurations, with llc
21.1.8 as the reference. All configurations passed the suite's output
checks. Callgrind ran at low priority on CPUs 4–15, with one run per
program. The state is `~/llparse_bench_state/claude2`. valgrind cannot run
llc's GFNI and AVX-VNNI code in JM/lencod and MiBench/consumer-jpeg; neither
changes with this commit. Programs omitted from the table changed by less
than 0.01% or not at all: loop_unroll, chomp, lencod, Obsequi, smg2000,
AMGmk, bullet, neural, consumer-jpeg, timberwolfmc, unix-tbl, pairlocalalign
and cjpeg.

| Program | Before Ir | After Ir | Change | llc Ir |
|---|---:|---:|---:|---:|
| TSVC/ControlFlow-flt | 39,680,625,373 | 7,729,618,723 | −80.52% | 7,288,202,715 |
| TSVC/ControlFlow-dbl | 33,370,773,591 | 10,683,438,829 | −67.99% | 10,059,926,072 |
| Misc/ReedSolomon | 31,413,809,934 | 27,053,793,210 | −13.88% | 17,503,078,325 |
| TSVC/Expansion-flt | 8,461,558,750 | 5,333,242,905 | −36.97% | 4,175,474,796 |
| TSVC/Expansion-dbl | 9,514,570,944 | 7,151,695,105 | −24.83% | 5,900,893,059 |
| TSVC/InductionVariable-dbl | 14,904,567,193 | 12,920,767,193 | −13.31% | 11,397,107,675 |
| TSVC/InductionVariable-flt | 12,336,111,267 | 10,461,511,267 | −15.20% | 9,067,598,259 |
| DOE-ProxyApps-C++/HACCKernels | 3,208,653,063 | 1,543,136,254 | −51.91% | 1,325,325,739 |
| BenchmarkGame/fannkuch | 10,314,015,101 | 9,491,357,641 | −7.98% | 9,378,163,574 |
| DOE-ProxyApps-C++/CLAMR | 7,880,078,234 | 7,609,467,694 | −3.43% | 6,936,604,813 |
| TSVC/ControlLoops-flt | 4,032,420,240 | 3,779,863,520 | −6.26% | 3,571,751,964 |
| TSVC/ControlLoops-dbl | 5,182,876,783 | 4,999,200,063 | −3.54% | 4,721,504,714 |
| nbench | 5,526,873,845 | 5,400,619,008 | −2.28% | 5,113,527,970 |
| Rodinia/srad | 540,562,133 | 423,804,534 | −21.60% | 387,872,257 |
| Stanford/Puzzle | 442,654,554 | 386,691,054 | −12.64% | 374,390,054 |
| DOE-ProxyApps-C++/PENNANT | 2,421,383,365 | 2,396,169,285 | −1.04% | 2,168,045,067 |
| MiBench/consumer-lame | 773,821,330 | 759,048,612 | −1.91% | 588,754,609 |
| McCat/18-imp/imp | 369,945,128 | 363,626,941 | −1.71% | 384,508,736 |
| sgefa | 270,104,056 | 264,427,504 | −2.10% | 213,394,470 |
| MallocBench/espresso | 1,531,385,661 | 1,530,469,876 | −0.06% | 1,480,773,660 |
| Stanford/Queens | 78,616,059 | 78,606,056 | −0.01% | 74,041,271 |

The sum over all 34 programs is 356.6e9 before and 284.7e9 after (−71.9e9).
The functions behind the largest changes:

| Function | Before Ir | After Ir | llc Ir |
|---|---:|---:|---:|
| ControlFlow-flt `s2711` | 6,993,844,640 | 242,026,035 | 214,151,944 |
| ControlFlow-flt `s2712` | 6,231,170,240 | 279,216,735 | 251,342,641 |
| ControlFlow-flt `s271` | 5,496,544,640 | 242,026,035 | 214,151,944 |
| Expansion-flt `s253` | 3,303,180,201 | 174,864,356 | 166,552,683 |
| Expansion-dbl `s253` | 2,712,460,194 | 349,584,355 | 332,952,682 |
| InductionVariable-dbl `s124` | 2,639,203,835 | 655,403,835 | 546,220,042 |
| ReedSolomon `rsdec_204` | 21,021,207,984 | 17,840,099,637 | 14,713,271,464 |
| ReedSolomon `rsenc_204` | 10,049,082,753 | 8,870,177,877 | 2,455,820,603 |
| HACCKernels `GravityForceKernel4` | 999,314,111 | 438,554,502 | 384,493,314 |

ReedSolomon's remaining gap is its masked gathers.

A quiet-window perf check measured user-space cycles on P-core CPU 6 (its
SMT sibling, CPU 7, watched for other work), one code position, the median
of three runs. Every configuration passed the output checks. The sibling
was busy for at most 1% of a run, except HACCKernels before (3.1%) and with
llc (5.0%), and Expansion-flt after (2.8%). The cycles follow the Ir: the
masked moves cost no more than the instruction counts suggest, and
HACCKernels' branch misses drop from 9.37M to 183K.

| Program | Before cycles | After cycles | After ÷ before | llc cycles |
|---|---:|---:|---:|---:|
| TSVC/ControlFlow-flt | 9.94G | 2.63G | 0.26 | 2.62G |
| TSVC/ControlFlow-dbl | 9.55G | 3.86G | 0.40 | 3.83G |
| DOE-ProxyApps-C++/HACCKernels | 1.12G | 583M | 0.52 | 536M |
| TSVC/Expansion-flt | 2.91G | 2.51G | 0.86 | 2.24G |
| TSVC/Expansion-dbl | 4.46G | 4.12G | 0.92 | 3.86G |

## 2026-10-17: AVX2 gathers and per-lane address arithmetic

**Change:** gathers kept on CPUs with fast AVX2 gathers and selected as
`vgather*` (`cd7334e`), with the generic address rewrites and the qword
multiplication by a constant before it (`b34cc1f`, `6bef70d`); baseline
`8969cb8` (the code of `a8ffea8` and the legality hook, which changed no
output). `scripts/bench.py --callgrind -c base=llpc:... -c after=llpc:...
-c llc`, with `timed = false` lifted as in "where llc executes fewer
instructions" below. Ir of the executable's own code. llc's lencod stops
valgrind (GFNI); its row gives `perf stat` user-space instructions,
libraries included, for all three.

| Program | base | after | after ÷ base | llc |
|---|---:|---:|---:|---:|
| `Polybench/.../lu` | 119.08G | 50.57G | 0.42 | 54.49G |
| `Polybench/.../ludcmp` | 111.03G | 42.52G | 0.38 | 46.49G |
| `Polybench/.../cholesky` | 58.97G | 24.72G | 0.42 | 26.65G |
| `Polybench/.../syrk` | 8.99G | 2.85G | 0.32 | 3.20G |
| `Polybench/.../syr2k` | 15.17G | 6.14G | 0.40 | 8.64G |
| `Adobe-C++/loop_unroll` | 4.61G | 3.30G | 0.72 | 3.06G |
| `TSVC/LoopRerolling-flt` | 20.17G | 15.99G | 0.79 | 9.07G |
| `TSVC/LinearDependence-dbl` | 9.25G | 8.85G | 0.96 | 6.18G |
| `Misc/ReedSolomon` | 34.07G | 33.96G | 1.00 | 20.16G |
| `JM/lencod` (perf instructions) | 33.46G | 23.54G | 0.70 | 20.87G |

The five Polybench programs now execute fewer instructions than llc's
code: the gathers are llc's, and the index of a column walk steps by one
`vpaddq` where llc multiplies qwords in every iteration. ReedSolomon's
`rsenc_204` gathers under a variable mask, which is still expanded; its
`rsdec_204` has other gaps. No cycle counts yet: a gather is one
instruction of several micro-operations, so these ratios overstate the
gain in time.

## 2026-10-17: complete PAQ8p process instruction profiles

**Harness:** `7eeec6c` (process profiles), with backend
`79aca7aedfe1ed4d7c0dcaed1949552c44922874`. PAQ8p ran with the suite's
`-4 file1.in` input, `--callgrind -e ''`, at low priority on CPUs 4–15 in
`~/bench_state_codex3_harness_processes`. No cycle timing was performed.
The input IR, assembly, and linked `.text`/`.rodata` match codex_2's
preserved after-item-3 reference.

The old child profile included pre-fork instructions also counted by the
parent. The helper retains that prefix as a noncontributing snapshot;
all post-fork compression and parent decode work contributes exactly once.

| Executable-only component | Ir |
|---|---:|
| Preserved raw compression child, including inherited prefix | 62,786,982,948 |
| Inherited prefix, excluded from the aggregate | 802,131 |
| New compression child, after resetting inherited counters | 62,786,180,817 |
| Parent decode, matching the preserved parent | 62,773,905,425 |
| Combined executable-only work | 125,560,086,242 |

The manifest's global Ir is 125,755,463,946, including shared libraries and the
small profiling-helper cost. Assembly annotations and instruction-database
rows instead sum the executable-only total above. A single-process smoke
program has exactly 224,963 Ir with either the baseline or new collector;
it retains its raw profile format. Cache reuse was also verified across
configuration names with identical inputs and environment.

## 2026-10-17: shared search masks and the remaining profile gaps

**Change:** shared-mask promotion (`f8edb85`); baseline `a8ffea8`.
`_lane_bound_masks()` now excludes a mask only if every reader is lane
bound. A cold `cttz.elts` expansion no longer scalarizes the packed compare
and mask bitcast in `s332`'s hot search loop. The lane-only case keeps its
scalar compares and selects.

The two llvm-test-suite programs used identical input IR before and after,
`clang -O3 -march=native` and the suite's settings (80000 iterations), with
llc 21.1.8 as the reference. All configurations passed the suite's output
checks. Callgrind ran at low priority on CPUs 4–15; no perf timing was taken
with concurrent work. The state is `~/bench_state_codex3_cttz`.

| Program | Before Ir | After Ir | Change | llc Ir |
|---|---:|---:|---:|---:|
| TSVC/Searching-flt | 21,255,991,963 | 6,536,951,957 | −69.25% | 4,289,338,150 |
| TSVC/Searching-dbl | 27,770,513,423 | 15,610,913,432 | −43.79% | 9,848,354,749 |

The quiet-window perf check used four offsets and three repetitions per
offset, taking each offset's median and then their mean. Float ran on
P-core CPU 4 and double on P-core CPU 6, with no callgrind or test jobs
running. Before and after used the same core for each program.

| Program | Before cycles | After cycles | Change |
|---|---:|---:|---:|
| TSVC/Searching-flt | 6,190,770,181 | 1,403,151,724 | −77.33% |
| TSVC/Searching-dbl | 7,439,694,027 | 3,438,750,099 | −53.78% |

The final samples had no disturbed warning: sibling activity was
1.19%/2.44% before/after for float and 1.00%/1.06% for double. Two initial
CPU-6 after-float attempts were flagged at 9.5% and 48% and discarded;
both float configurations were then measured on CPU 4, with the harness
pinned to E-cores. Offset spreads were about 1% before/2% after for float,
and under 1% before/2% after for double. Changes below 2–3% would be noise.

Exclusive `s332` Ir falls from 19,843,920,039 to 5,124,880,033 for float,
and from 23,042,800,031 to 10,883,200,032 for double. The hot loops fall
from 62 to 16 instructions and from 36 to 17, respectively; llc uses 9 in
each. The remaining packing uses two 128-bit sign-bit extractions, rather
than one YMM extraction. This change does not introduce a direct
`movmsk`/`cttz` expansion for the cold first-set-lane calculation.

### Follow-up of the original profiles

Read-only inspection of the original `330b077` profiles in
`~/llparse_bench_state/claude2/work/run-beywi_7f` resolves the programs left
unexamined in the inventory below. These counts describe that original
backend, not additional changes in the shared-mask patch.

| Program / function | llpc own Ir | llc own Ir | Evidence / remaining work |
|---|---:|---:|---|
| Expansion-dbl / `s253` | 2,712,460,194 | 332,952,682 | Scalar masked loads/stores and FMA versus `vmaskmovpd` and packed FMA |
| Expansion-dbl / `s254` | 1,398,216,035 | 832,404,123 | XMM extract/unpack/insert versus `vperm2f128` and `vshufpd` |
| InductionVariable-dbl / `s124` | 2,639,203,835 | 546,220,042 | Mask-bit extraction and per-lane branches versus `vmaskmovpd` and `vblendvpd` |
| InductionVariable-dbl / `s128` | 3,057,710,035 | 2,002,328,444 | Cross-half shuffles and high-half stores; llc uses `vperm2f128`, packed unpack and `vmovhpd` |
| JM/lencod / `SetupFastFullPelSearch` | 14,476,073,644 | unavailable | Scalar table gathers and spilled indices/results; reference `27_me_fullfast.s` uses `vpgatherdd` |
| JM/lencod / `computeBiPredSAD1` | 4,783,789,609 | unavailable | Scalar table loads and repacking versus `vpgatherdd` in `25_me_distortion.s` |
| SmallPT / `radiance` | 18,830,633,205 | 14,391,723,360 | Hot `sqrt` library calls and register spills versus guarded hardware square roots |

The lencod reference has no completed callgrind profile because Valgrind
cannot execute some of its GFNI/VNNI instructions; the assembly comparison
does not establish an exact per-function instruction delta. The TSVC and
lencod findings fall under the existing masked-memory, gather and shuffle
items.

SmallPT's `radiance` executes 4,909,135,798 instructions mentioning RSP with
llpc, versus 1,815,535,929 with llc. Around `sqrt`, llpc saves live registers
and calls `sqrt@PLT`; llc tests the input and executes `vsqrtsd`, with the
library call on a cold negative/unordered-input path that never executes
in this profile. The IR contains both `sqrt` calls and `llvm.sqrt.f64`;
only the latter currently selects the hardware instruction directly. An
errno-preserving guarded libcall expansion before ABI materialization is a
separate optimization. Other spill, FMA and predicate choices also differ;
the entire function's instruction gap is not attributed to square roots
without measuring such a change.

## 2026-10-17: where llc executes fewer instructions

Backend: `330b077017f71ec24ad1f53b4382a79aba6b008a` (the code of `5a1318a`).
Every program of `scripts/benchmarks.toml`, 335 after dropping the checked
defaults of timed variants and the skipped entries, with `timed = false`
lifted: `scripts/bench.py --callgrind -c llpc -c llc`, the same IR, inputs
and arguments for both. The ratios are llpc ÷ llc of callgrind's Ir in the
executable's own code (the `.callgrind.asm`), without the shared libraries.
valgrind 3.26 stops on llc's GFNI (`vgf2p8affineqb`) and AVX-VNNI
(`vpdpwssd`) in nine programs; for those, marked "(perf)", the ratio is that
of `perf stat` user-space instructions, libraries included. `.text` is the
sum of the program's object files. A `*` marks the 98 programs first listed
in the inventory above.

Geometric means of the Ir ratio: 1.108 over all 335 programs, 1.244 over
the newly listed ones and 1.057 over the others; of `.text`, 1.202 and
1.299. llpc executes at least 2% fewer instructions than llc in 62
programs, within 2% in 84 and at least 2% more in 189. The extra
instructions add up to 5.3e11; the 30 programs below by ratio and the
seven after them hold 4.7e11 of them.

A gather counts as one instruction under callgrind but executes as
several micro-operations, and so do the masked moves: where the cause is a
scalarized gather, the Ir ratio overstates the gap in cycles. The causes
come from comparing the hottest blocks of both executables and the IR;
they are first diagnoses.

| Program | Ir ratio | Extra Ir, 10⁹ | `.text` ratio | Suspected cause |
|---|---:|---:|---:|---|
| `TSVC/ControlFlow-flt` * | 5.44 | +32.39 | 1.32 | masked loads/stores scalarized |
| `TSVC/Searching-flt` * | 4.96 | +16.97 | 1.12 | hot `<8 x i1>` mask unrolled for a cold `cttz.elts` |
| `Misc/revertBits` * | 4.41 (perf) | +1.28 | 5.22 | `bitreverse` lane by lane, no GFNI |
| `TSVC/ControlFlow-dbl` * | 3.32 | +23.31 | 1.15 | masked loads/stores scalarized |
| `PAQ8p/paq8p` * | 2.84 | +80.46 | 1.25 | `smin`/`smax` lane by lane, no `packssdw` clamp; no `pmaddwd` |
| `TSVC/Searching-dbl` * | 2.82 | +17.92 | 1.10 | hot `<4 x i1>` mask unrolled for a cold `cttz.elts` |
| `Polybench/linear-algebra/blas/syrk/syrk` | 2.81 | +5.79 | 1.42 | gathers scalarized, lane addresses |
| `DOE-ProxyApps-C++/HACCKernels` * | 2.42 | +1.88 | 1.54 | masked load scalarized; no FMA contraction |
| `mediabench/gsm/toast` * | 2.39 (perf) | +0.09 | 2.18 | no `pmuldq` narrowing or `pmovsx` loads; XMM only |
| `Polybench/linear-algebra/solvers/ludcmp/ludcmp` | 2.39 | +64.54 | 1.17 | gathers scalarized, lane addresses |
| `MiBench/telecomm-gsm` * | 2.37 (perf) | +0.68 | 2.18 | no `pmuldq` narrowing or `pmovsx` loads; XMM only |
| `TSVC/LoopRerolling-flt` * | 2.22 | +11.10 | 1.13 | gathers scalarized; interleaving shuffles |
| `Polybench/linear-algebra/solvers/cholesky/cholesky` | 2.21 | +32.32 | 1.26 | gathers scalarized, lane addresses |
| `Polybench/linear-algebra/solvers/lu/lu` | 2.19 | +64.58 | 1.19 | gathers scalarized, lane addresses |
| `TSVC/Expansion-flt` * | 2.03 | +4.29 | 1.14 | masked loads/stores; YMM cross-half shuffles |
| `BenchmarkGame/puzzle` | 1.91 | +0.31 | 1.04 | `trunc(add C)` not narrowed; 256-bit truncation |
| `mediabench/mpeg2/mpeg2dec/mpeg2decode` * | 1.91 | +0.02 | 1.63 | IDCT lane by lane (i16 conversion, `floor` calls) |
| `Misc/ReedSolomon` * | 1.79 | +13.91 | 2.99 | masked memory and gathers scalarized, vector GEPs |
| `Polybench/linear-algebra/blas/syr2k/syr2k` | 1.76 | +6.53 | 1.25 | gathers scalarized, lane addresses |
| `TSVC/Expansion-dbl` * | 1.61 | +3.61 | 1.11 | not examined |
| `JM/lencod` * | 1.60 (perf) | +12.59 | 1.37 | not examined |
| `Trimaran/netbench-url` | 1.60 | +4.45 | 1.25 | loop bound spilled in the loop, header reload |
| `Shootout-C++/matrix` | 1.60 (perf) | +1.92 | 1.67 | `vpmulld` load not folded |
| `FreeBench/neural` * | 1.55 | +0.14 | 1.78 | `cvtsi2ss` load not folded, zeroing in the loop |
| `Adobe-C++/loop_unroll` * | 1.51 | +1.55 | 1.44 | gathers scalarized; deinterleaving shuffles |
| `TSVC/LinearDependence-dbl` * | 1.50 | +3.08 | 1.11 | YMM cross-half shuffles; gathers |
| `Rodinia/srad` * | 1.39 | +0.15 | 1.25 | masked store scalarized |
| `Shootout/matrix` | 1.37 | +3.13 | 1.26 | loads not folded into `vpinsrd`, `vpmulld` |
| `TSVC/InductionVariable-flt` * | 1.36 | +3.27 | 1.12 | masked memory (s124); cross-half shuffles |
| `MiBench/automotive-basicmath` | 1.34 | +0.01 | 1.24 | 98% of its Ir in libm |

Larger absolute gaps outside the top 30 by ratio:

| Program | Ir ratio | Extra Ir, 10⁹ | `.text` ratio | Suspected cause |
|---|---:|---:|---:|---|
| `SciMark2-C/scimark2` | 1.12 | +21.72 | 1.23 | FMA ties the live operand; remainder-loop overhead |
| `mafft/pairlocalalign` | 1.17 | +12.02 | 1.33 | FP select through GPR `cmov`; `cvtsi2ss` |
| `ASC_Sequoia/AMGmk` * | 1.22 | +8.31 | 1.42 | FMA ties the live operand; remainder-loop overhead |
| `SmallPT/smallpt` | 1.30 | +4.48 | 1.38 | not examined |
| `Polybench/stencils/seidel-2d/seidel-2d` | 1.07 | +4.06 | 1.16 | loop-carried copies; shared address not folded |
| `Olden/em3d` | 1.20 | +3.51 | 1.11 | multi-exit loop: `je` exit + `jmp` back edge |
| `TSVC/InductionVariable-dbl` * | 1.31 | +3.51 | 1.10 | not examined |

The causes by the extra Ir of the functions they explain, as estimated
from the hot blocks (they overlap a little):

| Cause | Extra Ir | Programs |
|---|---:|---|
| Gathers expanded lane by lane, with each lane computing its own address | 1.9e11 | lu, ludcmp, cholesky, syrk, syr2k, TSVC s351/s1115, ReedSolomon, loop_unroll |
| Masked loads and stores expanded into a branch per lane | 6e10 | TSVC ControlFlow, Expansion s253, s124, HACCKernels, ReedSolomon, srad |
| Element-wise `smin`/`smax` lane by lane; clamp and truncate not matched to `packssdw` | 6.4e10 | PAQ8p `contextModel2` |
| Mask kept `<N x i1>` for a cold `cttz.elts` reader, unrolling the hot compare | 3.4e10 | TSVC Searching s332 |
| Multiply idioms: no `pmaddwd`, no `pmuldq` narrowing, loads not folded into `vpmulld`, `pinsrd`, `movd` | 1.6e10 | PAQ8p `Mixer::p`, gsm, Shootout matrix |
| Remainder-loop overhead: trip count `and` and `test` twice, exit value recomputed | 1.2e10 | SciMark2, AMGmk |
| FMA ties the operand that stays live (no 231 form, no commuting) | 1.1e10 | SciMark2, AMGmk, syrk |
| Shuffles across YMM halves and the lane-0 `vextracti128`/`vinserti128` | 1e10 | TSVC s116/s128/s254, PAQ8p, ReedSolomon, puzzle, loop_unroll |
| Hot-loop allocation: header reloads, invariants spilled in the loop | 7e9 | netbench-url, LU, mafft, AMGmk |
| FP select through GPR `cmov` when the compare has several users | 6e9 | mafft |
| Multi-exit loop branches: `je` exit and `jmp` back edge | 3.5e9 | em3d |
| `cvtsi2ss`/`cvtsi2sd`: no memory form, zeroing in the loop | 2.3e9 | neural, mafft |
| `bitreverse` without GFNI or `pshufb` nibble tables | 1.3e9 | revertBits |

## 2026-10-17: whole-program benchmark inventory

Backend: `330b077017f71ec24ad1f53b4382a79aba6b008a`.
Suite: `4eee8855ad0dcf5683cb11822314401ea7ea1617`.
Clang and llc 21.1.8, `-O3 -march=native`, i5-1340P, with the harness's
hardening exclusions. Correctness only: `scripts/bench.py --code-size all
--no-run -c llpc -c llc`, which compiles every translation unit, links the
program, runs it as the suite does and checks its output against the suite's
reference. The scope is that of the 2026-10-04 inventory: the 141 configured
SingleSource/Benchmarks programs and 199 MultiSource applications and
benchmarks, plus the two MultiSource UnitTests the suite configures here
(C++11/frame_layout, Float/rounding). SingleSource programs not in
`scripts/benchmarks.toml` ran with `suite_settings = true`.

Programs that build and pass with llpc, llc passing too:

| Inventory | SingleSource | MultiSource | UnitTests | Total of 340 |
|---|---:|---:|---:|---:|
| 2026-10-04, `d544e93` | 116 | 88 | - | 204 |
| 2026-10-14, `cf8525a` with harness fixes | 135 | 154 | 0 of 2 | 289 |
| 2026-10-17, `330b077` | 140 | 195 | 0 of 2 | 335 |

llc builds and passes all 342. No llpc build times out, crashes or prints
the wrong output: the seven programs left fail to compile. The 36 TSVC
programs, compile timeouts under the old screening limits, all pass.

| First error with llpc | Programs |
|---|---|
| `llvm.stackrestore` not selected | MultiSource/Benchmarks/7zip, DOE-ProxyApps-C/SimpleMOC |
| `indirectbr` not selected | SingleSource Misc/evalloop |
| Inline assembly not selected | MultiSource/Applications/minisat |
| Outgoing stack arguments in a function with dynamic allocas | MultiSource/Applications/oggenc |
| Alloca alignment above 16 bytes needs stack realignment | UnitTests/C++11/frame_layout |
| `strictfp` function attribute refused | UnitTests/Float/rounding |

The harness stops a program at its first failing unit. Compiled one by
one, the other units of 7zip and SimpleMOC all compile but one each
(7zip's `Alloc`, SimpleMOC's `tracks`), which stop at `llvm.stackrestore`
too.

`scripts/benchmarks.toml` gains 98 entries, from 244 to 342: nine
SingleSource programs (loop_unroll, fannkuch, partialsums, chomp,
ReedSolomon, revertBits, floyd-warshall, Puzzle, Queens), 53 MultiSource
programs, among them Bullet, JM, make_dparser, SPASS, ClamAV, football,
miniAMR, PAQ8p and tramp3d-v4, and the 36 TSVC programs. All are
`timed = false` until their runtimes and layout sensitivity are measured.
Every program that passes is listed now; the list's 147 SingleSource
entries are the 140 passing programs and the timed variants of seven of
them.

## 2026-10-16: unwind information and exception tables

doc/x86_unwind.md, steps 1-6 on claude_3 (step 6's commit). Measured on 80
files of the corpus whose IR has `unreachable` (`clang -O3 -march=native`,
the benchmark set's IR of 2026-10-09), each compiled by `cg_test.py` and by
`llc -O2 -relocation-model=pic` and assembled with llvm-mc; section sizes
in bytes, summed:

| Section | llpc | llc |
|---|---:|---:|
| `.text` | 295079 | 213953 |
| `.eh_frame` | 28560 | 30136 |
| `.gcc_except_table` | 3079 | 1896 |

Before step 6 our `.eh_frame` took 31152 bytes: rows naming the callee-saved
registers' own registers again after each pop, which llc does not write,
and which the red zone now spares. The exception tables are larger as they
cover stretches whose calls are all `nounwind` (TODO.md).

Keeping the caller's values on paths without a return (step 2, traps that
keep them) cost 181 of 62584 static instructions (0.29%) on the same files,
spills moving on paths into noreturn calls. All 240 programs of the
benchmark set pass with steps 1-3, and the unlisted programs that built
before still do; `Shootout-C++/EH/except` passes from step 4 on.

## 2026-10-14: LLVM's static branch probabilities

`dd8f7c2` against `26dd15d`, static only: neither run nor timed. Assembly
from `cg_test.py`, counting instructions, `(%rsp)` accesses other than
pushes and pops, jumps, conditional jumps, pushes and loop alignments.

| input | instructions | stack | jmp | jcc | push | aligned |
|---|---|---|---|---|---|---|
| ks_KS-2 | 1015 → 1011 | 52 → 51 | 59 → 58 | 107 | 11 → 9 | 49 → 48 |
| fannkuch | 165 → 168 | 19 → 20 | 6 → 7 | 16 | 6 | 9 → 10 |
| nsieve | 59 → 61 | 9 | 2 → 3 | 8 | 0 | 2 |
| heapsort | 164 → 163 | 6 | 9 | 18 | 3 | 12 |
| queens | 82 | 4 | 6 | 9 | 2 | 4 → 5 |
| binarytrees | 100 → 97 | 11 → 8 | 3 → 4 | 7 | 7 → 8 | 2 |

Per round, on the path the model predicts:

- ks FindMaxGpAndSwap, middle loop: 11 → 9 instructions, 4 → 2 register
  copies, one taken branch either way.
- nsieve's sieve loop: two more register copies per round (the count
  changes register at the join after the prime path, which the zero
  heuristic predicts as likely).
- binarytrees: `bottom_up_tree` pushes and pops rbx on every call, leaves
  included; `delete_tree`'s recursive path takes its entry branch.

doc/branch_probability.md, "Risks for a timing run", has what to measure.

## 2026-10-13: macro-fusion after loop rotation and alignment

`28c2556` against main `5832d30`, after rebasing the fusion scheduler onto
loop rotation/alignment, ks live-in exchange, and drop3 MOVZX and arithmetic
sharing. Both builds used immutable checkouts under
`/home/matze/bench_state_codex_2_macro_fusion`, the same LLVM 21.1.8 inputs,
and the i5-1340P's reserved CPU 0, with sibling 1 otherwise idle.

The command was `scripts/bench.py --cpu 0 --offsets 4 --all-offsets -r 3
--remeasure-perf -e cycles,instructions,uops_retired.slots,branch-misses`,
with `main=llpc:.../main-5832d30` and `fusion=llpc:.../fusion-28c2556`.
Compiler work was pinned to CPUs 4-15. All eight programs passed the reference
output checks. The four offsets are 0, 16, 32 and 48 bytes; each reported
counter is the mean of the four per-offset medians of three runs.

The first run flagged ks/main and both nsieve-bits results for sibling
activity above 5%. A cached-executable repeat interleaved main and fusion
at each offset for ks, drop3 and nsieve-bits, accepting three samples per
build/offset with at most 3% sibling activity. All 72 repeat samples passed
that limit without retries. The other programs' original samples were below
5% (sieve at most 3.5%; the others below 3%). The table uses the repeat for
those three programs and the original run for the other five.

| Program | Main cycles | Fusion cycles | Cycle change | Instruction change | Retired-slot change |
|---|---:|---:|---:|---:|---:|
| ks | 1,305.15M | 1,255.58M | -3.80% | +0.11% | -14.76% |
| drop3 | 394.64M | 391.74M | -0.74% | -1.10% | -2.67% |
| sieve | 5,339.74M | 5,349.73M | +0.19% | +0.02% | +0.03% |
| nsieve-bits | 1,172.37M | 1,173.35M | +0.08% | -0.03% | -0.03% |
| yacr2 | 1,198.33M | 1,198.15M | -0.02% | -0.15% | -0.19% |
| huffbench | 26,121.26M | 26,152.46M | +0.12% | 0.00% | 0.00% |
| lists | 10,136.13M | 10,202.36M | +0.65% | +0.12% | +0.12% |
| queens | 5,072.93M | 5,071.30M | -0.03% | -0.01% | -0.02% |

The initial ks cycle change was -3.28%, consistent with the clean repeat's
-3.80%. Its retired slots fall by 526.23M, while instructions stay nearly
unchanged and branch misses rise slightly (4.499M to 4.576M). The hottest
`FindMaxGpAndSwap` list walk changes from:

```asm
# main: comparison followed by pointer advance before the branch
.LBB3_40:
    testq %rbp, %rbp
    je .LBB3_43
.LBB3_41:
    cmpq %rcx, 8(%rbp)
    movq (%rbp), %rbp
    jne .LBB3_40
    vaddss %xmm3, %xmm4, %xmm3
    jmp .LBB3_40

# fusion: aligned, rotated loop; both flag/branch pairs are adjacent
.p2align 4
.LBB3_40:
    movq (%rbp), %rbp
    testq %rbp, %rbp
    je .LBB3_43
.LBB3_41:
    cmpq %rdi, 8(%rbp)
    jne .LBB3_40
    vaddss %xmm3, %xmm4, %xmm3
    jmp .LBB3_40
```

The main loop is aligned too; the excerpt omits its preceding directive.
Register names differ, but the list key and pointer play the same roles.
Frame size and static RSP accesses are unchanged. The pre-rotation cycle
regression in the following entry does not persist on this base. The gain
is much smaller than the retired-slot reduction, so fusion still does not
explain the whole original ks gap by itself.

Drop3 now has `movzbl 2(%rdi), %r9d; testl $1, %ecx; je`, replacing
`testl; movzbl; je`. It also avoids a loop-edge copy. Its 0.7-1.2% cycle
gain remains below the 2-3% noise threshold; the instruction and slot
reductions are the stronger evidence. Sieve and nsieve-bits have byte-identical
assembly in both builds. Huffbench and queens have small ordering changes
with nearly unchanged instruction and slot totals. Lists has a few more
static stack references (26 to 31), but its measured instruction increase
is 0.12% and its cycle change is noise-scale. There is
no measured regression above 2-3% in this eight-program comparison.

Artifacts: `perf-5832.json`, `repeat-5832-{raw,results}.json`, and
`repeat-nsieve-5832-{raw,results}.json` in the state directory above;
assembly and the original per-offset perf records are under
`work/run-upv75wuj`. The repeat scripts use the runner's `perf_stat()` on
those executables, without recompilation or relinking. These results measure
`28c2556`; subsequent documentation-only commits do not change that code.

## 2026-10-13: macro-fusion scheduling and the remaining list-loop layout gap

`9677f45` against `23200aa`, including the GOT-state change in both builds.
Both schedulers now keep CPU-supported flag/Jcc pairs adjacent when dependencies
and pressure allow it. Select lowering keeps the unconditional next-pointer
load behind the diamond, and edge-move hoisting preserves accepted pairs.
The expected retired-slot reduction is real, but it does not establish the
previous hypothesis that lost fusion explains the entire ks cycle gap.

The i5-1340P's CPU 0 and sibling 1 were reserved for this run; all other test
and compiler jobs had stopped. LLVM is 21.1.8. The suite inputs use
`-march=native`, with the same IR hashes as the earlier comparison:

- ks: `431c56e0af555c4e9e8d3160932ba4d55211ddff2af99984c1c9a49b76471104`
- drop3: `66e9f29f63970d23a8f6f62631f4fbd29dfa66128a1da4cae28fc76b59cac5cb`

`scripts/bench.py --cpu 0 --offsets 4 --all-offsets -r 3 --remeasure-perf`
measured user cycles, instructions, `uops_retired.slots` and branch misses.
Every build passed the reference-output check. The ordinary runner measured
ks at +9.1% cycles and drop3 at -1.8%. A repeat using the runner's `link()`,
`padded()` and `perf_stat()` helpers interleaved the three configurations at
each offset and retained three samples with at most 3% sibling activity.
The following are the means of the four per-offset medians from that repeat:

| Program / counter | Before | Fusion | llc | Fusion / before |
|---|---:|---:|---:|---:|
| ks cycles | 1,481,661,680 | 1,627,495,602 | 1,287,100,501 | 1.0984 |
| ks retired instructions | 4,337,718,680 | 4,338,019,924 | 4,402,632,845 | 1.0001 |
| ks retired slots | 3,495,203,899 | 2,966,075,586 | 3,030,944,853 | 0.8486 |
| ks branch misses | 6,842,323 | 6,776,253 | 5,471,887 | 0.9903 |
| drop3 cycles | 421,734,871 | 412,030,881 | 393,091,840 | 0.9770 |
| drop3 retired instructions | 1,932,045,626 | 1,905,280,968 | 1,892,711,615 | 0.9861 |
| drop3 retired slots | 1,520,346,292 | 1,470,388,528 | 1,470,525,148 | 0.9671 |
| drop3 branch misses | 1,667,573 | 1,614,872 | 1,544,143 | 0.9684 |

The ks regression repeats on a quiet core. Its slots fall by 529.1M, close
to the previously recorded 528.65M executions of the hottest comparison.
Its frame and whole-program static stack-access count are unchanged. The
hot loop now has `cmpq %r15, 8(%rax); jne`, with the next-pointer load after
the optional addition. Drop3 has `movzbl 2(%rdi), %r9d; testl $1, %ecx; je`.
Its 1.8-2.3% cycle reduction is noise-scale; only the slot and instruction
reductions are a firm conclusion. The ks fusion build spans 1.511-1.927G
cycles across offsets, so a single favorable offset would hide the regression.

An assembly-only experiment checks the layout hypothesis without changing
the backend. In `FindMaxGpAndSwap`, it rotates only `.LBB3_37`/`.LBB3_39`:
the next-pointer load and `test; je exit` precede the comparison; the usual
`cmp; jne` jumps back to that load, and the sum arm ends in an explicit jump.
The preheader skips the load on the first iteration. This changes the usual
path from two taken branches per node to one. Aligning that load block to
16 bytes matches LLVM's shape and avoids executing padding on entry. Every
variant produced exactly the fusion build's reference output. Four offsets,
three clean interleaved samples each, gave:

| Assembly variant | Cycles | Retired instructions | Retired slots |
|---|---:|---:|---:|
| Fusion build, repeat | 1,601,605,057 | 4,333,977,017 | 2,963,350,041 |
| Align comparison header only | 1,655,117,154 | 4,613,861,783 | 3,373,110,949 |
| Rotate hot loop only | 1,521,354,609 | 4,474,709,671 | 3,137,333,600 |
| Rotate and align load block | 1,353,328,459 | 4,475,887,318 | 3,104,074,430 |

Rotation plus alignment saves 15.5% cycles despite executing more instructions
and slots. Alignment alone executes padding repeatedly and does not help.
This supports a loop-layout explanation for much of the remaining cost;
it does not isolate every frontend or dependency effect. No layout fix is
included in the scheduling change. `scheduler/block_layout.py`'s rotation
and alignment decisions are the next investigation, together with the still
excessive hot-loop spill traffic. Fusion scheduling should not be presented
as a ks speed improvement until that regression is addressed.

Artifacts are in `~/bench_state_codex_2_macro_fusion/`: `perf-quiet.json`,
`clean-perf-results.json`, `rotation-results.json`, the experiment scripts,
and the runner's `work/run-*` assembly and executables. Earlier disturbed
timing passes are excluded from these results.

## 2026-10-13: loop rotation by branch cost, and inner-loop alignment

`a2ad7f6`, `eade383`, `6301e0f` (rotation) and `840ad87` (alignment)
against `42008c8` (doc/block_layout.md, "Rotation" and "Loop alignment").
Rotation cuts every loop where the fewest branches are taken within it, so
that a loop whose body skips a rare arm takes one branch per iteration
instead of two; loops around a call of their own function keep the old
cut. The alignment change pads the headers of innermost loops entered by a
fall-through that they run at least eight times as often.

`scripts/bench.py --core p --offsets 4 -r 3`, CPU 7 of the i5-1340P, LLVM
21.1.8, in quiet windows the other agents kept free; every build passed its
reference check. ks, nsieve-bits, sieve, yacr2, queens and huffbench were
measured afresh (`--remeasure-perf`) in the last windows, the others reused
the measurements of identical executables from the first. ks, nsieve-bits
and yacr2 runs were flagged for up to 8% activity on the sibling thread;
their medians agreed between windows. Cycles, ratio to `42008c8`:

| Program | 42008c8 | rotation | + alignment | llc |
|---|---:|---:|---:|---:|
| Ptrdist/ks | 1.48G | 1.31G (0.89) | 1.31G (0.89) | 1.29G (0.87) |
| BenchmarkGame/nsieve-bits | 1.21G | 1.14G (0.95) | 1.14G (0.94) | 1.13G (0.94) |
| Shootout/sieve | 5.70G | 5.55G (0.97) | 5.33G (0.93) | 5.52G (0.97) |
| Ptrdist/yacr2 | 1.33G | 1.27G (0.96) | 1.26G (0.95) | 1.24G (0.93) |
| BitBench/drop3 | 421M | 400M (0.95) | 400M (0.95) | 396M (0.94) |
| McGill/queens | 5.07G | 5.07G (1.00) | 5.07G (1.00) | 5.49G (1.08) |
| Shootout/fib2 | 4.14G | 4.14G (1.00) | 4.14G (1.00) | 4.08G (0.98) |
| Shootout/heapsort | 6.10G | 6.03G (0.99) | 6.03G (0.99) | 6.31G (1.03) |
| CoyoteBench/huffbench | 25.7G | 26.0G (1.01) | 26.0G (1.01) | 27.1G (1.05) |
| Misc/richards_benchmark | 1.53G | 1.53G (1.00) | 1.53G (1.00) | 1.54G (1.01) |
| Shootout-C++/ackermann | 1.80G | 1.80G (1.00) | 1.80G (1.00) | 2.60G (1.45) |
| Shootout/methcall | 8.72G | 8.72G (1.00) | 8.72G (1.00) | 9.44G (1.08) |
| Shootout/lists | 10.0G | 9.92G (0.99) | 9.92G (0.99) | 9.87G (0.99) |

- Rotation executes more instructions where an arm now jumps back to the
  latch: ks +4% (4.33G to 4.51G), nsieve-bits +3%, lists +3%, heapsort
  +2%. ks's branch misses fall from 6.87M to 4.27M (llc 5.47M).
- Before `eade383` every loop was rotated: ackermann took 2.59G cycles
  (2.07G to 3.26G across positions) and queens 5.49G with 11% more branch
  misses, as with llc. Their loops call the function itself and run a few
  times per call, so the jump into the rotated loop and its taken exit
  cost more than the iterations save.
- Before `6301e0f` huffbench took 26.7G (+4%): compaction had pulled the
  encoding loop's latch away from the inner loop exit that falls into it.
- The alignment rule changes the code of sieve, ks (seven more aligned
  blocks), yacr2 and huffbench; only sieve moves, in three windows
  5.34G, 5.36G and 5.33G against rotation's 5.55G.
- IR SHA-256: ks `431c56e0...76471104`, nsieve-bits `3ec38b09...5926288c`,
  sieve `6272aa25...9339b1fd2e`, yacr2 `c67450ca...ce682443c`, drop3
  `66e9f29f...cac5cb`, queens `69bd3d84...04fb500c`, huffbench
  `d8f14fb3...af412d75`.

## 2026-10-13: shared pool loads, exact doubling, and undefined VEX lanes

The isolated series compares `0a24186` with the cumulative changes at
`e73d428`: retain shared independent loads during selection, rewrite
`fmul X, 2.0` to `fadd X, X`, and choose cold physical registers for unused
VEX source lanes. The integrated comparison uses `23200aa` and `4faa3ad`,
after rebasing onto the concurrent GOT changes. The latter assembly differs
from the isolated build only in Mandel's outer-loop register/spill setup;
flops-5's assembly is identical.

`scripts/bench.py --cpu 2 --offsets 4 --all-offsets -r 3 --remeasure-perf`,
with the harness and perf helper pinned to CPU 0, measured both programs on
the i5-1340P's P core 2 during a coordinated quiet window. All builds passed
the suite's output check. There was no disturbed-run warning; the maximum
sibling activity was 5%. Two earlier disturbed attempts are excluded.
Numbers below are billions of user-space cycles, the mean of four offset
medians.

| Isolated series | Baseline | Shared loads | Also doubling | Also VEX lanes |
|---|---:|---:|---:|---:|
| Misc-C++/mandel-text | 3.089546 | 3.036453 | 2.955032 | 2.954259 |
| Misc/flops-5 | 1.498381 | 1.498430 | 1.498627 | 1.502435 |

Mandel's combined change is -4.38%. The load-only difference is -1.72%,
below the usual 2-3% noise threshold; doubling reduces the load-only result
by a further 2.68%. The VEX-source difference on Mandel is negligible.

| Integrated series | Main 23200aa | Three changes | Difference |
|---|---:|---:|---:|
| Misc-C++/mandel-text | 3.088196 | 2.954609 | -4.33% |
| Misc/flops-5 | 1.498362 | 1.502811 | +0.30% |

Mandel's five escape-loop comparisons now read a register containing 4.0,
loaded before that loop, and its five multiplies by 2.0 become register
adds. flops-5's three conversion zeros disappear; each conversion takes
its unused lanes from invariant xmm4. However, removing the live zero also
changes allocation: the loop scale now spills inside the loop rather than
staying in a register. Its instruction count rises from 3.750531G to
3.802614G, about 52.08M extra instructions, with additional spill traffic
visible in the assembly. There is no measured flops-5 speedup: its cycle
difference is within noise, despite the eliminated zeros.

Artifacts: `~/bench_state_codex3_codegen/perf-quiet.json` and `.log`; the
JSON records the retained work directory, input hashes, and per-result
disturbance shares. The earlier `perf.json` and `perf-pinned.json` contain
the discarded disturbed measurements.

## 2026-10-13: GOT loads on the ARBITRARY state

`0464218` against `c7ac400` on `MultiSource/Benchmarks/Ptrdist/ks`, whose
`FindMaxGpAndSwap` reads nine globals through the GOT. Callgrind counts,
exact; the cycles of this run were disturbed by other work on the machine
and are left out.

| | c7ac400 | 0464218 | llc |
|---|---|---|---|
| static `(%rsp)` accesses, whole program | 196 | 138 | 34 |
| Ir | 4.33G | 4.33G | 4.40G |
| dynamic stack accesses in `FindMaxGpAndSwap` | 108.7M | 108.6M | 0.56M |

The GOT addresses now load in front of the loops that use them instead of
at the entry, but the hot middle loop keeps its two spills and one reload
per iteration (35M each): the function never uses rbp, r12 or r13, whose
callers' values stay in their registers through the loop, while llc pushes
all six callee-saved registers and keeps the loop's pointers in them.

## 2026-10-13: frame-sharing audit and directly accessed allocas

Static compilation measurements on `947833c`, compared with the direct-access
promotion in `f0508e4`. No generated program was executed for
these measurements. The SQLite input is the cached llvm-test-suite
`MultiSource/Applications/sqlite3` IR, with SHA-256
`76ab408f784fb3a305c551a7f2e4c7a082832348d761d09f649cf1e7bf2622d6`.
`cg_test.py --function sqlite3VdbeExec` uses the default pipeline. Capturing
just before `x86_reconstruct_stack_contents` and replaying through
`x86_layout_frame` holds allocation constant when comparing the access models
and `--no-stack-coloring`. LLVM 21.1.8 uses `llc -O2 -relocation-model=pic` on
the same input, including its target CPU and feature attributes.

| `sqlite3VdbeExec` | Coloring off | Existing coloring | Direct-access promotion | llc |
|---|---:|---:|---:|---:|
| Frame bytes including pushes, excluding return address | 1224 | 888 | 888 | 392 |
| Explicit stack subtraction | 1208 | 872 | 872 | 344 |
| Pushed register bytes | 16 | 16 | 16 | 48 |

The 66 ordinary SSA spill objects, totaling 536 bytes before sharing, occupy
26 distinct offsets with coloring rather than 66. The two pushed saves stay
separate. All 37 opaque allocas (602 bytes before alignment) have materialized
addresses, so the direct-access proof deliberately leaves them alone. The
new change does not reduce SQLite's frame. The remaining gap includes alloca
lifetime reuse; it is not missing spill liveness or offset sharing. The old
TODO's 1336/344 comparison was stale and did not use the same push accounting.

`test/x86/frame_layout/stack_coloring_alloca.ll` separates the implemented
improvement from that remaining work:

- `direct_locals`: two nonoverlapping 8-byte locals shrink from a 24-byte
  frame to 8 bytes; `--no-stack-coloring` restores 24 bytes. Stores and loads
  reuse offset zero only after the previous contents have been read.
- `overlapping_locals`: both values are stored before either is read, so
  distinct offsets and the 24-byte frame remain necessary.
- `marked_locals`: two address-taken 64-byte arrays have disjoint lifetime
  markers and calls that access each array. Our frame remains 136 bytes;
  llc uses 72 bytes and passes the same address to both calls. This isolates
  the lifetime-marker gap without relying on SQLite's other allocation and
  scheduling differences.

Local compilation artifacts are in `build/stack-coloring-audit/`.

## 2026-10-12: preserving loop-pointer addresses through instruction selection

Against main `b9ff4ee`, `25a54ad` adds a libfirm-style address-protection
prepass and follows loop-update transfers through join arguments in the
scheduler. `cfbca67` requires register uses to collectively cover every path
from the pointer sum's definition. `--no-x86-isel-am-protect` disables the
prepass for experiments.

The original Issue C remains on this main: `patternCompare` computes the
next pointer in a fresh register and copies it back 4,860,056 times. A load
on an unexecuted UTF-8 path folds the same increment into its address,
keeping the old pointer live. Preserving the computed pointer and ordering
the current-character load before its update lets allocation reuse the
pointer register; the update becomes an in-place increment. No interference
restriction in the allocator was relaxed. The second pointer copy remains.

Baseline comparison with LLVM 21.1.8: SQLite executes 14,981,426,681 Ir
versus LLVM's 15,177,350,299, but averages 4,523,463,547.5 cycles versus
4,274,970,067.25 (four offsets, median of three runs each, CPU 3).
`patternCompare` already uses fewer instructions than LLVM: 2,807,369,236
versus 2,884,119,296. SQLite's largest remaining positive function deltas
are `sqlite3VdbeExec` (+120,294,546 Ir), `sqlite3BtreeMoveto`
(+42,163,792), and `sqlite3BtreeInitPage` (+27,751,807). Frequent stack
traffic in the opcode dispatcher is a separate remaining opportunity.

The broad initial prepass (`25a54ad`) reduces `patternCompare` by
96,220,938 Ir (3.43%), but only saves 36,376,814 Ir over SQLite as a whole
(0.243%), and increases measured cycles by 1.89%. In particular,
`sqlite3BtreeDataFetch` needs the computed address only as an argument to a
conditional call. Protecting it globally pulls a LEA onto the hot path and
adds a saved register: three extra instructions per call, or 18,815,736 Ir.
The path-coverage refinement prevents this materialization. No static
cold-branch probability is needed.

Measurement commands use `-c main=llpc:/home/matze/dev/llparse` and
`-c wip=llpc:/home/matze/dev/llparse_codex_2`, `--callgrind -e ''` for exact
Ir, and `--offsets 4 -r 3 --cpu 3` for cycles. Inputs are the suite IR built
with `-march=native`. All reported runs check reference output. Explicit
`--check-regalloc` checks cover `patternCompare` and
`sqlite3BtreeDataFetch`, as well as the new LLVM module regressions.

With `cfbca67`, SQLite is 14,870,774,368 Ir against 14,981,426,681
on main, a reduction of 110,652,313 (0.739%). `patternCompare` is
2,690,505,804 Ir, down 116,863,432 (4.163%), with its explicit stack
access count unchanged. The previous increases in `sqlite3BtreeDataFetch`,
`sqlite3BtreeNext`, and `sqlite3VdbeExec` disappear. There are still smaller
function-level increases, mainly `likeFunc` (+7,653,000 Ir),
`sqlite3BtreeInsert` (+1,102,506), and `saveAllCursors` (+979,390).

The refined SQLite cycle measurement is 4,676,298,596.5 on main versus
4,716,952,221.5 on `cfbca67` (+0.869%). Offset medians span
4,630,887,115–4,719,689,460 on main and
4,658,043,487–4,837,839,117 on the candidate. The benchmark reports some
competing core activity (roughly 5–7% of sampled intervals); this result
is not evidence of a runtime improvement. Keep the structural rule and
its experimental toggle, with pressure and dependency costs recorded as
future work in `TODO.md`.

| Program | Main Ir | Candidate Ir | Main cycles | Candidate cycles |
|---|---:|---:|---:|---:|
| sqlite3 | 14,981,426,681 | 14,870,774,368 | 4,676,298,596.50 | 4,716,952,221.50 |
| salsa20 | 46,160,443,913 | 46,160,443,913 | 11,589,503,663.00 | 11,589,503,663.00 |
| drop3 | 1,925,321,481 | 1,925,321,481 | 423,318,466.00 | 423,318,466.00 |
| bigfib@th_75000 | 2,828,199,732 | 2,828,199,732 | 1,058,869,081.00 | 1,057,708,631.00 |
| huffbench | 76,909,339,183 | 76,909,339,169 | 25,430,223,988.00 | 25,516,660,150.75 |

Salsa20 and drop3 reuse identical cached timing results. Huffbench's assembly
is byte-for-byte identical; its 14-Ir difference is startup variation, and
the 0.34% cycle increase is timing variation. Bigfib's cycles decrease 0.11%
with unchanged Ir. These are small-set results, not a whole-suite claim.
Artifacts are under `~/llparse_bench_state/issue-c-refined/` and
`issue-c-refined-perf/`; JSON reports are `/tmp/issue-c-refined.json` and
`/tmp/issue-c-refined-perf.json`.

The five-program comparison passed reference-output checks. The queued
default-suite run was canceled before it started at the user's request to
finish the session; no default-suite regression claim is made. Lint passed,
and the full test run passed 6,585 tests with 51 skipped.

## 2026-10-11: vzeroupper on loop entries; folding compares with immediates

Against main `b707a4e` (the code of `444a561`), claude_2 at `fb06679`:
`ff77e28` reads the spilled operand of `cmp` and `test` against an
immediate from its slot (`testb $1, 24(%rsp)` in fhourstones), and
`fb06679` moves `vzeroupper` into a pass of its own that puts it on the
edges into a loop of calls that writes no YMM register
(doc/x86_vectors.md, "vzeroupper"). The IR is the suite's, built with
`-march=native`.

**Where `vzeroupper` ran.** Before the change, the difference in
Callgrind instructions against a build without any `vzeroupper` counts
its executions: salsa20 33.6M, enc-md5 8.0M, fhourstones3.1 6.6M,
enc-rc4 1.2M, and negligible elsewhere. salsa20's and enc-md5's sit
before calls in loops that write no YMM register, which the loop entry
placement covers; fhourstones' and enc-rc4's loops write YMM registers
themselves. Statically, the `vzeroupper`s inside loops went from 492 to
392 across the benchmark IR, in 17 programs.

**Timed set.** Exact Callgrind instruction counts, every one of the 67
timed programs that moved by more than 0.01% (geometric mean 0.99984;
static instructions over all 238 programs 0.99891):

| Program | main | change | ratio | static |
| --- | ---: | ---: | ---: | ---: |
| FreeBench/mason | 749,702,290 | 742,233,576 | 0.99004 | 679 -> 669 |
| Trimaran/enc-md5 | 6,936,806,198 | 6,928,801,712 | 0.99885 | 1,337 -> 1,335 |
| Misc/salsa20 | 46,194,067,821 | 46,160,447,852 | 0.99927 | 266 -> 264 |
| Rodinia/pathfinder | 2,578,170,338 | 2,576,970,350 | 0.99953 | 908 -> 892 |
| Olden/bisort | 1,259,362,125 | 1,258,837,824 | 0.99958 | 611 -> 612 |
| Applications/sqlite3 | 14,985,384,144 | 14,981,430,601 | 0.99974 | 150,877 -> 150,736 |
| Fhourstones-3.1 | 4,122,219,225 | 4,133,045,424 | 1.00263 | 1,752 -> 1,760 |

salsa20 and enc-md5 save exactly their `vzeroupper` executions and are
back within 13 instructions of their counts before YMM registers (the
entry below). The rest comes from the fold. fhourstones loses in `ab`:
the reload on a cold predecessor of a join had given the join's two
arguments a register, and with the fold they go to slots of their own,
which the join's two hot predecessors fill with slot-to-slot copies
(TODO.md, "Spilling under real pressure"). Giving such arguments a free
register instead brought fhourstones to 4,113M, below main, but goes
against a deliberate allocator rule and its unit test; it is left for
the allocator work.

**Cycles**, averaged over four positions, three runs each, CPU 7:

| Program | main | change | ratio | llc |
| --- | ---: | ---: | ---: | ---: |
| Misc/salsa20 | 11.664G | 11.608G | 0.9952 | 0.9907 |
| Trimaran/enc-md5 | 3.136G | 3.130G | 0.9982 | 1.2663 |
| Fhourstones-3.1 | 2.485G | 2.484G | 0.9997 | 0.9843 |
| Trimaran/enc-rc4 | 2.365G | 2.366G | 1.0003 | 1.0579 |
| FreeBench/mason | 219.1M | 219.9M | 1.0034 | 1.9701 |

salsa20 gets back the 0.5% it lost with YMM registers; fhourstones'
extra instructions do not show in its cycles, and mason's 1% fewer
instructions do not either (its runs spread by 1-2%).

## 2026-10-11: packed vector code: wide vectors, masks, division, YMM

Against main `2affbc4`, `444a561` (claude_2): vectors wider than 128 bits
split into pieces instead of going lane by lane, `<N x i1>` masks become
packed compares and blends, vector division by a constant multiplies, and
with AVX2 graphs of lane-wise operations use YMM registers
(doc/x86_vectors.md). The IR is the suite's, built with `-march=native`
for this machine (AVX2, FMA).

**Inventory.** On main, 598 functions of the benchmark IR had a vector
graph on the scalar fallback. The leading reasons, by the excess Ir over
llc of the functions they kept scalar (from profiles where there were
any): shuffles and inserts of 256-bit vectors (splats, mostly), lane-wise
intrinsics and arithmetic on 256-bit vectors, vector GEPs and masked
gathers, and `uitofp` of 256-bit vectors; by count, adds, inserts and
shuffles of 256-bit vectors, mask extracts and `<N x i1>` compares. After
splitting and masks (at `4476d67`), 8,966 of 41,584 vector operations were
still in scalar graphs, in 227 functions: mask extracts, inserts building
wide vectors lane by lane, vector GEPs, masked gathers, `urem` and
per-lane shifts, most of which the later commits pack. Of the 32,723
operations in graphs with 256-bit vectors, 22,237 get YMM pieces at
`935943a` (5,661 at `66435e5`, the first YMM commit).

**Timed set.** Exact Callgrind instruction counts of the whole program,
every one of the 67 timed programs that moved by more than 0.01%
(geometric mean 0.99949):

| Program | main | change | ratio | static |
| --- | ---: | ---: | ---: | ---: |
| Trimaran/enc-rc4 | 4,116,839,218 | 4,041,238,770 | 0.98164 | 1,525 -> 562 |
| Applications/sqlite3 | 15,103,589,148 | 14,985,384,158 | 0.99217 | 159,537 -> 150,877 |
| Rodinia/pathfinder | 2,590,170,216 | 2,578,170,338 | 0.99537 | 1,034 -> 908 |
| VersaBench/ecbdes | 11,499,286,342 | 11,467,286,158 | 0.99722 | 1,717 -> 1,707 |
| Prolangs-C++/life | 5,243,766,236 | 5,229,326,236 | 0.99725 | 605 -> 604 |
| Ptrdist/yacr2 | 4,223,167,770 | 4,219,036,064 | 0.99902 | 10,468 -> 9,823 |
| Olden/bisort | 1,259,886,412 | 1,259,362,111 | 0.99958 | 611 -> 611 |
| McCat/17-bintr | 143,891,520 | 143,845,506 | 0.99968 | 407 -> 404 |
| Misc-C++/bigfib th 75000 | 2,828,578,562 | 2,828,207,043 | 0.99987 | 2,219 -> 2,193 |
| Misc/salsa20 | 46,160,447,880 | 46,194,067,821 | 1.00073 | 274 -> 266 |
| Trimaran/enc-md5 | 6,928,801,725 | 6,936,806,198 | 1.00116 | 1,359 -> 1,337 |
| Fhourstones-3.1 | 4,112,194,675 | 4,122,219,225 | 1.00244 | 1,789 -> 1,752 |

The three that execute more run a `vzeroupper` before calls that follow
YMM code: fhourstones' recursive `ab` 6.6 million times, where llc's `ab`
has the same `vzeroupper` in front of the same call. sqlite3 executes
fewer instructions than llc's build (15,177,354,241); averaged over four
positions, three runs each, it takes 4.554G cycles to main's 4.535G (1.004,
within the spread of 1%; llc 4.266G). sqlite3HexToBlob
went from 1,716 instructions with 224 `cmov` to 561 without (llc 376),
and sqlite3 from 1,200 `cmov` to 912 (llc 847).

**Vector programs.** Programs the timed set checks but does not time,
whose loops are vectorized, timed here with Callgrind:

| Program | main | change | ratio | llc | change / llc | static main / change / llc |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Applications/sgefa | 1,488,443,021 | 278,419,816 | 0.187 | 221,097,187 | 1.259 | 10,278 / 7,330 / 5,998 |
| Polybench/gemm | 10,289,459,816 | 2,671,735,249 | 0.260 | 2,320,386,857 | 1.151 | 1,572 / 928 / 794 |
| Misc/matmul_f64_4x4 | 7,650,265,969 | 3,100,265,969 | 0.405 | 2,400,265,980 | 1.292 | 232 / 141 / 137 |
| Stanford/Oscar | 9,507,161 | 5,256,821 | 0.553 | 4,645,171 | 1.132 | 4,848 / 2,253 / 1,803 |
| Misc/oourafft | 33,186,365,097 | 28,108,063,933 | 0.847 | 22,225,606,723 | 1.265 | 9,016 / 7,873 / 5,138 |
| ASC_Sequoia/CrystalMk | 26,138,260,217 | 25,430,260,231 | 0.973 | 22,564,260,262 | 1.127 | 1,605 / 1,488 / 1,319 |
| DOE-ProxyApps-C/XSBench | 11,375,193,707 | 11,093,053,147 | 0.975 | 10,784,457,675 | 1.029 | 3,773 / 3,230 / 2,879 |
| Misc/himenobmtxpa | 1,574,710,504 | 1,563,201,313 | 0.993 | 1,516,206,213 | 1.031 | 3,732 / 1,620 / 1,455 |

**Code size.** Over the 238 programs that build, 1,054,890 instructions
became 827,970 (0.785); 121 programs shrank by more than 1%, most of all
Stanford/IntMM (2,345 -> 839), enc-rc4, Shootout/ary3, BitBench/uuencode
(2,758 -> 1,082), the Adobe-C++ simple_types programs (105,943 -> 45,846
for constant folding; llc 41,353) and Misc/himenobmtxpa. Misc/ffbench grew
by 3% (639 -> 659), from YMM conversions and `vzeroupper`.

Found on the way and fixed: branches on a `trunc` to i1 tested the whole
byte (main has this bug), which gave McCat/imp and sgefa wrong results once
mask lanes came from `movmsk` bits; and the allocator could not evict a
128-bit value for a 256-bit one, so mafft did not build.

## 2026-10-09: tail duplication of return blocks

Against main `1ea7d6c`, `1b31588`: small blocks that return are copied into
the predecessors that jump to them, joins of values before register
allocation (up to 3 instructions, no calls) and anything of up to 2
instructions with its epilogue after it (doc/tail_duplication.md).

Exact Callgrind instruction counts of the whole program, every timed
program that moved by more than 0.01% (67 timed; geometric mean 0.99844;
no program executes more than 3,134 instructions more):

| Program | main | change | ratio | static |
| --- | ---: | ---: | ---: | ---: |
| FreeBench/mason | 770,689,393 | 749,702,295 | 0.97277 | 551 -> 679 |
| BenchmarkGame/recursive | 3,800,629,904 | 3,715,863,098 | 0.97770 | 166 -> 170 |
| Applications/sqlite3 | 15,286,004,005 | 15,103,589,203 | 0.98807 | 156,407 -> 159,537 |
| Misc/richards_benchmark | 3,948,816,150 | 3,906,246,689 | 0.98922 | 710 -> 716 |
| Olden/bisort | 1,273,512,782 | 1,259,886,376 | 0.98930 | 594 -> 611 |
| Olden/treeadd | 1,141,138,037 | 1,132,749,430 | 0.99265 | 98 -> 102 |
| Fhourstones-3.1 | 4,137,990,896 | 4,112,194,697 | 0.99377 | 1,764 -> 1,789 |
| DOE-ProxyApps-C/Pathfinder | 11,546,121,610 | 11,474,808,379 | 0.99382 | 7,126 -> 7,306 |
| Olden/voronoi | 1,065,587,144 | 1,065,128,390 | 0.99957 | 2,530 -> 2,541 |
| McCat/17-bintr | 143,936,509 | 143,891,517 | 0.99969 | 395 -> 407 |
| Prolangs-C++/life | 5,245,164,919 | 5,243,766,186 | 0.99973 | 598 -> 605 |

Static instructions over all programs: 1,045,663 -> 1,054,889 (+0.88%);
unconditional jumps 27,344 -> 23,579.

In sqlite3, by function: `sqlite3MemCompare` -34.3M, `sqlite3GetVarint`
126.1M -> 103.9M (llc: 103,927,944, now the same count), `ParseCellPtr`
-22.1M, `sqlite3VdbeSerialGet` -17.3M (its jump table cases each ended in
`jmp` to a lone `ret`), `patternCompare` -13.1M, `VdbeMemDynamicify`
-9.3M; the largest increase is `getToken` +0.5M.

Cycles, averaged over four positions, three runs each:

| Program | main | change | llc |
| --- | ---: | ---: | ---: |
| Applications/sqlite3 | 4.79G | 4.65G (0.97) | 4.39G (0.92) |
| FreeBench/mason | 231M | 218M (0.94) | 427M (1.85) |
| BenchmarkGame/recursive | 1.63G | 1.39G (0.85) | 1.73G (1.06) |
| Misc/richards_benchmark | 1.53G | 1.51G (0.99) | 1.54G (1.01) |
| CoyoteBench/huffbench | 25.9G | 25.8G (1.00) | 27.1G (1.05) |
| Misc/salsa20 | 11.6G | 11.6G (1.00) | 11.5G (1.00) |
| BitBench/drop3 | 422M | 421M (1.00) | 394M (0.93) |
| Misc-C++/bigfib th 75000 | 1.06G | 1.06G (1.00) | 1.06G (1.00) |

How much to copy in a function with calls, where each copy gets an
epilogue, was measured on sqlite3 (Callgrind ratio to main `9fe9c2e`,
static instruction growth):

| Variant | Ir | static |
| --- | ---: | ---: |
| after allocation only | 0.99703 | +634 |
| before allocation only | 0.98819 | +2,868 |
| both (chosen) | 0.98815 | +3,119 |
| late limit 4 | 0.98810 | +3,689 |
| at most 4 copies with calls | 0.99180 | +1,209 |
| no early copies with calls | 0.99509 | +683 |
| hot predecessors (>= 0.1 per call) only | 0.99000 | +833 |
| all predecessors hot (>= 0.1) or none | 0.99227 | +1,072 |
| same, >= 0.02 | 0.99162 | +1,589 |

Copying into the hot predecessors only cost mason 0.57% (`md`'s leftover
join reloaded its spilled return constant); all-or-none at 0.1 saved suite
size (+0.41% static, geometric mean 0.99892) but less time. sqlite3's
cycles were 0.98 / 0.97 / 0.97 of main at 0.1 / 0.02 / no threshold, so
the default copies everywhere.

## 2026-10-09: split shared branch conditions and fold dying self-tests

Implementation `f1663df` with the profitability refinement `e3ef906`, against
main `9fe9c2e`. The branch splitter accepts dominating comparisons without
LLVM CodeGenPrepare's preparatory clones and excludes MIR-only state readers
from dependency costs. Spilled `TEST x,x` inputs can become a memory comparison
with zero when the value dies at the test.

Compared with `scripts/bench.py -c main=llpc:/home/matze/dev/llparse
-c wip=llpc:/home/matze/dev/llparse_codex_2 sqlite3 huffbench salsa20 drop3
bigfib@th_75000`: exact counts used `--callgrind -e ""`; perf used
`--offsets 4 --all-offsets -r 3 --cpu 3`. All five programs therefore use
four positions for timing. Tcl was added to PATH for SQLite's generated
inputs. Use `bigfib@th_75000` explicitly: the short `bigfib` alias selects
only the untimed correctness case.

| Program | Main Ir | Wip Ir | Ir change | Main cycles | Wip cycles | Cycle change |
|---|---:|---:|---:|---:|---:|---:|
| sqlite3 | 15,340,434,193 | 15,286,000,008 | -0.355% | 4,723,085,070.75 | 4,680,837,577.00 | -0.894% |
| huffbench | 76,909,342,489 | 76,909,342,489 | unchanged | 25,955,011,627.50 | 25,893,304,673.75 | -0.238% |
| salsa20 | 46,160,443,923 | 46,160,443,923 | unchanged | 11,585,035,870.75 | 11,585,035,870.75 | unchanged |
| drop3 | 1,925,321,481 | 1,925,321,481 | unchanged | 423,498,439.75 | 423,498,439.75 | unchanged |
| bigfib@th_75000 | 2,828,651,475 | 2,828,651,475 | unchanged | 1,050,885,357.50 | 1,050,885,357.50 | unchanged |

SQLite removes 54,434,185 instructions overall. Its cycle reduction is
modest relative to the offset spread: main spans 4.649-4.793G cycles and
wip 4.624-4.784G. Huffbench's small timing difference is noise for identical
code; salsa20, drop3, and bigfib reuse identical executable measurements.

`patternCompare` itself executes 2,820,460,843 instructions instead of
2,849,136,906: 28,676,063 fewer (-1.006%). The shared escaped-character
comparison no longer needs a `setne` boolean, and its hot OR branch becomes
two direct conditional branches. The early spilled-byte reload remains: it
was allocated at a block boundary, outside the local folding opportunity.
The final assembly is identical to main for huffbench, salsa20, drop3, and
bigfib, so timing differences for those programs do not reflect code changes.
Huffbench's complete executable disassembly was also compared and is identical;
linker temporary-object names can differ without changing executable code.

The initial `f1663df` allowed repeated-input folding while the value was still
live on an outgoing edge. Huffbench slowed by 2.163% on CPU 3 and 2.468% on
CPU 7, both with four offsets and three repetitions. The fold merely moved
needed reloads into successors and changed residency and spill-slot sharing.
`e3ef906` limits repeated-input folding to dying values, restoring huffbench's
original code while preserving the branch-splitting improvement.

The wider assembly scan found useful splits in siod's `eql` and `vload`,
which also passed allocation checking. Some apparent misses are other LLVM
optimizations: aha's `divide`, for example, keeps its condition combined but
uses arithmetic and OR instead of materialized comparison booleans.

Validation: 6,585 tests passed, 14 skipped; lint passed. Both SQLite translation
units passed full `--check-regalloc` runs on the final implementation. All
five benchmarks passed output checks. Reports are under
`~/llparse_bench_state/reports/branch_conditions_final_2026-10-09_{ir,perf}.json`;
assembly and annotated profiles are under `branch-final/{main,wip}/` in the
same state directory. Initial measurements are retained as
`branch_conditions_2026-10-09_{ir,perf,bigfib,huffcheck}.json`.

## 2026-10-09: division by even constants, exact divisions, signed powers of two

Against main `25d1d05`, `286ae42`, which pre-shifts the dividend of an even
divisor whose magic number would need 65 bits, multiplies exact divisions
by the inverse, biases signed divisions by `2^k` with a `cmov` and reads the
sign bit of a signed quotient before its last shift. Misc-C++/bigfib spends
75-80% of its time in the BigInt addition loop, which divides every limb sum
by 10^9 and takes the remainder: the loop now has `shr $9; mulx; shr $11`
where it had `mov; add $1; sbb $0; mulx; shr $29`, the sequence llc emits.

Averaged over four positions, three runs each:

| Program | main cycles | change | llc | main instructions | change | llc |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Misc-C++/bigfib th 75000 | 1.12G | 0.94 | 0.94 | 1.28G | 0.95 | 0.95 |
| CoyoteBench/huffbench | 25.8G | 1.00 | 1.05 | 76.9G | 1.00 | 0.96 |

Exact Callgrind instruction counts of the whole program, for every one of
the 67 timed programs whose count moved (geometric mean 0.99967; the other
51 are unchanged):

| Program | main | change | ratio |
| --- | ---: | ---: | ---: |
| Misc-C++/bigfib th 75000 | 2,894,147,385 | 2,828,655,027 | 0.97737 |
| MultiSource/Applications/sqlite3 | 15,343,551,275 | 15,340,437,891 | 0.99980 |
| CoyoteBench/huffbench | 76,919,346,103 | 76,909,346,089 | 0.99987 |
| DOE-ProxyApps-C/Pathfinder | 11,546,725,171 | 11,546,354,431 | 0.99997 |
| Ptrdist/yacr2 | 4,223,492,906 | 4,223,483,672 | 1.00000 |
| Olden/bisort | 1,272,463,973 | 1,273,512,561 | 1.00082 |

llc's bigfib executes 2,828,768,444. Eight more programs move by fewer
than 100 instructions. Olden/bisort executes the same instructions in its
own code; the `shrq $63` that takes the sign of a 64-bit product (as llc's
does) is a byte longer than the `shrl $31` it replaces, and RandTree now
runs through two alignment NOPs 524,287 times each.

## 2026-10-09: register preferences for if-hammock joins

Implementation `5190335`, against main `526941a`. Ordinary small acyclic
if-hammock joins seed soft argument homes from their first allocated incoming
path, including an empty bypass whose head is already allocated. Later
non-tied definitions and dying tied chains can use that home under the usual
availability checks. In BitBench/drop3, all six repeated updating LEAs now
write the running buffer's register. Removing their edge copies exposes the
triangles to the existing block-layout policy, which keeps the arms inline
and branches over them. No block-layout code change was needed.

Compared with `scripts/bench.py -c main=llpc:/home/matze/dev/llparse
-c wip=llpc:/home/matze/dev/llparse_codex_2 drop3 sqlite3 huffbench salsa20`:
Callgrind used `--callgrind -e ""`; perf used `--offsets 4 -r 3` on CPU 7.
Tcl was added to PATH for SQLite's generated inputs. Drop3 was also measured
with `--all-offsets --cpu 3`; the table uses that final four-position run.
Salsa20 is not marked layout-sensitive and uses one position; its executable
is identical, so both configurations reuse the same cached measurement.

| Program | Main Ir | Wip Ir | Ir change | Main cycles | Wip cycles | Cycle change |
|---|---:|---:|---:|---:|---:|---:|
| drop3 | 2,043,715,372 | 1,925,321,478 | -5.793% | 449,634,262.5 | 422,558,707.25 | -6.022% |
| sqlite3 | 15,362,724,345 | 15,343,547,562 | -0.125% | 4,815,538,125.5 | 4,783,302,908.5 | -0.669% |
| huffbench | 76,919,343,293 | 76,919,343,279 | -14 instructions | 25,836,737,856 | 25,841,764,526.25 | +0.019% |
| salsa20 | 46,160,443,901 | 46,160,443,901 | unchanged | 11,598,850,560 | 11,598,850,560 | unchanged |

Huffbench's cycle difference is negligible against its roughly 5% spread
across positions. Drop3's first CPU-7 result was -5.97%; a fresh CPU-7 repeat
was -5.49%. Both flagged activity on the sibling hardware thread during the
baseline. The final CPU-3 run produced no disturbance warning and confirms
the improvement; its position range is 396.29M-485.42M baseline versus
397.47M-448.70M with the change. These are shared-host measurements, not a
claim that every individual code position improves.

Static drop3 counts fall from 327 to 307 instructions and from seven to one
unconditional jump. SQLite falls from 156,924 to 156,723 instructions and
from 7,140 to 7,101 jumps. Huffbench removes one static move; salsa20's
assembly is unchanged. All benchmark outputs matched. `--check-regalloc`
passed for all of drop3 and both complete SQLite translation units: 626
engine functions and 17 shell functions, including all 81 changed engine
functions and three changed shell functions. The full suite passed with
6,558 tests and 14 skips; lint passed.

Reports are under `~/llparse_bench_state/reports/`:
`join_preferences_ir_2026-10-09.json` combines the successful initial
three-program counts with the SQLite retry; it records the source reports.
The initial SQLite setup failed without Tcl, and the redundant huffbench
recount in the retry was intentionally stopped after its original pair had
completed. No partial counts are used. Cycle reports are
`join_preferences_perf_2026-10-09.json`,
`join_preferences_drop3_cpu7_repeat_2026-10-09.json`, and
`join_preferences_drop3_cpu3_2026-10-09.json`.

## 2026-10-09: scratch registers for edge cycles and tied-result hints

Against main `be1dd0e`, following the salsa20 regression exposed by load
folding in `917a6c4`. Two changes were measured independently and together:

- `9de0218` (scratch): a deferred reload destination can hold an edge-cycle
  temporary until the reload executes. Salsa20 already had a free RAX after
  moving its previous contents to R15; excluding pending reload destinations
  incorrectly rejected it. The six-register cycle now uses seven moves rather
  than five `xchgq` instructions with a long dependency chain, without an extra spill/reload.
- `96d76c9` (both): propagate an assigned header register backwards through
  dying tied operands before allocating their definitions. The earlier rotate
  can honor the preference that otherwise becomes visible only at the final
  XOR. Removes three further back-edge copies in salsa20. A small rotate/XOR
  reproducer loses both of its back-edge copies. This is a local preference,
  not global recoloring: salsa20 still has a permutation, resolved with moves.

Exact Callgrind instruction counts, including the complete program:

| Program | main | scratch | both |
| --- | ---: | ---: | ---: |
| Misc/salsa20 | 46,463,023,608 | 47,068,183,050 | 46,160,443,887 |
| MultiSource/Applications/sqlite3 | 15,369,049,567 | 15,369,049,567 | 15,362,724,328 |

Both changes together reduce salsa20 Ir by 0.65% and sqlite3 by 0.041%.
The scratch-only change deliberately increases salsa20's instruction count:
register moves replace exchanges with more expensive execution dependencies.
SQLite's extra reductions come from copies in `sqlite3BtreeMoveto`,
`fillInCell`, `exprAnalyze`, and `exprTableUsage`.

Huffbench, drop3, and nsieve-bits have byte-identical assembly for all three
variants. Main/scratch Callgrind counts are respectively 76,919,343,302,
2,043,715,414, and 2,528,357,870; the hint variant also measured identical
counts for drop3 and nsieve-bits. The current drop3/nsieve-bits shuffles use
moves rather than exchanges: their remaining register-home disagreements
span several blocks and are not fixed by the local tied-operand preference.

Native cycles are averages of per-offset medians, four offsets and three
repetitions. The final confirmations were not flagged for sibling activity:

| Program | CPU | main cycles | both cycles | ratio |
| --- | ---: | ---: | ---: | ---: |
| Misc/salsa20 | 3 | 13,620,168,432.5 | 11,609,312,824.5 | 0.85236 |
| sqlite3 | 4 | 4,815,009,182 | 4,813,770,694.75 | 0.99974 |

Salsa20 uses 14.76% fewer cycles; sqlite3 is a wash. The factored salsa20
run on CPU 3 measured 13.665G / 11.664G / 11.653G / 11.593G cycles for
main / scratch / both / llc. Thus removing the exchange chain accounts for
nearly all of the runtime gain; the additional copies removed by hints
reduce Ir without a distinguishable extra timing improvement.

The initial CPU-3 guard run measured sqlite3 at 4.858G / 4.846G / 4.844G
cycles and huffbench at 25.902G / 25.898G / 25.723G, main / scratch / both.
Some samples were flagged for 5-7% sibling activity. A second sqlite3 run
on CPU 3 measured 4.897G / 4.903G for main / both and was also flagged;
the unflagged CPU-4 confirmation above resolves this as a wash. Huffbench's
assembly and linked `.text` are identical for all variants, and its small
timing differences are within the offset spread. Do not interpret these
as a huffbench speedup.

All measured programs passed their reference-output checks. Lint and the full
existing suite passed for both code changes (6,548 passed, 14 skipped), and the
new `cg.regalloc_tied_edge_hint.t` passed separately with `--check-regalloc`.
Salsa20, huffbench, drop3, nsieve-bits, and the changed sqlite3 functions were
also compiled with the allocation value-flow checker.

Artifacts in `/home/matze/dev/llparse_codex_2/build/salsa-research/`:
`scratch-ir.json`, `hints-ir.json`, `sqlite-ir.json`, `salsa-perf.json`,
`guards-perf.json`, `salsa-confirm.json`, `sqlite-confirm.json`,
`sqlite-core4.json`, `sqlite-static-diff.txt`, and
`NOTES.md`. The JSON files record commands, IR hashes, counters, and spreads.
The first two reports contain failed sqlite3 setup rows from missing Tcl;
`sqlite-ir.json` is the successful comparison with Tcl on PATH. Instruction
counts used `scripts/bench.py --callgrind -e ""`; native runs used `--cpu 3
--offsets 4 -r 3` (also `--all-offsets` for salsa20), with `--cpu 4` for the
final sqlite3 confirmation. The private native state
was `build/salsa-research/perf-state`; background instruction-count jobs were
excluded from CPU 3 and its SMT sibling.

Annotated salsa20 assembly, before/after, is at
`~/llparse_bench_state/salsa-hints/{main,hints}/Misc_salsa20/Misc_salsa20.callgrind.asm`.
SQLite annotations are at
`~/llparse_bench_state/salsa-sqlite/{main,scratch,hints}/MultiSource_Applications_sqlite3/0_sqlite3.callgrind.asm`.

## 2026-10-09: compare and left-operand load folding, 256-byte memsets

On `claude_2_isel` (`c889c85`, `40a852d`) against main `7ba9823`, Callgrind
instruction counts on the MultiSource set of the earlier entries (sqlite3,
Adobe simple_types_constant_folding, siod, spiff, bison, bc). The two
changes come from comparing main with `llc -O2` on sqlite3: llc executes
144M more ALU instructions with a memory operand and 163M fewer plain
loads, and inlines every constant memset up to 508 bytes. Each change was
measured on its own against the same main run (folding `9219821`, memset
`285b8c5`, each main plus that one commit) and both together (`c78e55e`):

| Program | main Ir | folding | memset | both |
| --- | ---: | ---: | ---: | ---: |
| MultiSource/Applications/sqlite3 | 15,511,222,408 | -13,112 | -13,452,627 (-0.09%) | -13,465,853 (-0.09%) |
| Adobe-C++/simple_types_constant_folding | 3,298,067,349 | -18,248,014 (-0.55%) | 0 | -18,248,014 (-0.55%) |
| MultiSource/Applications/siod | 12,845,310,426 | 0 | +1,017 | -13 |
| MultiSource/Applications/spiff | 10,878,729,000 | -24 | -1,711 | -1,665 |
| MultiSource/Benchmarks/Prolangs-C/bison/mybison | 7,191,235 | +2,565 (+0.04%) | +26 | +2,565 (+0.04%) |
| MultiSource/Benchmarks/Ptrdist/bc | 2,328,946,721 | -750,183 (-0.03%) | +1,046,453 (+0.04%) | +296,284 (+0.01%) |

Folding -19.0M in total, memset -12.4M, both -0.07%: the Adobe gain is
the folding (its comparisons with `setcc`), the sqlite3 gain the memset
limit, and they do not interact. bc's +1.0M under the memset limit is all
in `get_array_num` (libc's memset is unchanged there); folding takes
0.75M off `execute`. On sqlite3 libc's `__memset_avx2_unaligned_erms` executes
31.6M instructions against 49.9M (67 of 457 memset calls are inlined, 13
of 210 memcpy calls), `sqlite3_malloc` -3.1M, while `sqlite3VdbeMemGrow`
+3.2M, `sqlite3VdbeExec` +2.6M and `sqlite3BtreeCursor` +2.0M. Statically
sqlite3 grows by 325 instructions from the inlined stores and gains only
44 sites of an ALU instruction with a memory operand (819 to 863): the two
shapes -- a comparison whose `setcc` consumes the flags, and `add`, `and`,
`or`, `xor` with the load on the left -- are the ones a probe set showed,
but they are not where the bulk of llc's folded loads come from. The
remaining difference against llc there is open.

## 2026-10-09: loop-entry residency against main, factored and measured broadly

On `claude_2_regalloc_v3` from `eabd188` (the "base" below), main `7ba9823`;
the candidate measured below is `d5e6f39`, the fourth commit of the branch.
Callgrind instruction counts; the whole-program MultiSource set is the six
programs of the earlier entries' `ext.toml` (sqlite3, Adobe
simple_types_constant_folding, siod, spiff, bison, bc), built and
reference-checked by `scripts/bench.py`, each variant from its own worktree
so that nothing is compiled from a checkout being edited.

### Where the base stands

The selected SQLite result of the preceding entry does not carry over. The
base against main: sqlite3 -0.11%, Adobe -4.48%, siod +4.54%, spiff +1.82%,
bison -0.06%, bc +0.96%; total +1.42%. Statically sqlite3 has 4% more
instructions and 17% more `(%rsp)` accesses, siod 5% and 82%. By instruction
category siod executes 373M more register moves and 162M more pushes and
pops; spiff 139M more stack loads, 125M more stores and 106M more moves;
sqlite3 157M more stack stores.

Per function, attributed to IR blocks through the emitted block order
(`build/regalloc-research/tools/realblocks.py`; the totals match
`callgrind_annotate` exactly):

- siod `leval` +336M: at its loop header all six incoming callee-saved
  values are turned out because the loop's peak pressure, on a cold path,
  exhausts the entry budget; RBP is pushed and popped on every call
  (+160M) and never used. Another +154M are copies at joins whose live-in
  registers come from the hottest *estimated* edge while the real hot path
  arrives elsewhere.
- siod `envlookup` +314M: the inner loop's argument takes the register of
  its incoming value, which stays live, so three values rotate on every
  entry and two move back on every exit.
- spiff `G_do_miller` +417M (+28%): the inner loop, entered 22M times for
  about three rounds each (the static estimate is ten), restores three
  memory-resident values into registers at its entry, turning out outer
  values that are needed only after it, and reverses that at its exit:
  thirteen instructions per entry. Main leaves them in memory and folds
  the reads. spiff `X_com` -136M is shrink-wrapping: only RBX is pushed,
  R12 and R13 are stored on the path that needs them.
- sqlite3 `sqlite3VdbeExec` +63M: stack stores +41M, register moves +26M,
  jumps +21M (edge blocks with moves are not forwarded), against 20M
  fewer ALU instructions and 10M fewer stack loads, spread over many
  opcode cases. `sqlite3MemCompare` +19M, `sqlite3VdbeMemDynamicify`,
  `sqlite3RunParser` +9%: values in caller-saved registers are stored
  before and reloaded after every call, since preservation only uses free
  registers; main's removed prepass gave such values a flexible copy that
  allocation placed in a callee-saved register once.

Under the allocator's own cost model (block-frequency-weighted stores,
reloads and copies it inserts, `tools/measure.py`) the base's VdbeExec
costs 37 weighted transfers against main's 47 -- 20% less -- while
executing 1.4% more instructions. The static estimates behind the model
(every switch case equally likely, a loop exit probability of 0.1) are
what mislead it; main's structurally conservative rules measure better.
The model remains the allocator's only guide, so this is a limitation to
design around, not a constant to tune: the measured counts below are
kept apart from the estimates throughout.

### Join admission

Replacing the incoming-memory-majority test for PHIs at joins by a
frequency cost comparison (reloads on edges lacking a register against
stores on register-only edges plus the reload at the use) gives nothing
on VdbeExec: 4,459,769,979 with the plain comparison (+12.7M) and exactly
the base's 4,447,109,719 with a factor of two. Choosing each live-in's
register at a join by frequency-weighted votes over all edges instead of
taking the hottest edge's state creates three-register rotations on edges
(independent per-value choices form permutation cycles; leval 1400 to
1428 static instructions) and was dropped. libfirm has no mechanism
against a reload at a join followed by a spill at the next header either;
its edge reloads do not even set the value's `spilled` flag. LLVM decides
once per edge bundle by a frequency min-cut and charges a transparent
block for any register-memory switch inside it.

### Loop entries, factored

The rules, each a commit of its own so they can be measured apart:

- S1: a live-through value that arrives in a register keeps one if any is
  free, without the peak-pressure budget (`_place_loop_live_in`).
- S2b: live-through values that arrive in a register are placed before
  the arguments and before values restored from memory.
- S3: such a value keeps the register it arrives in unless that is
  clobbered in the loop or claimed by a loop value's per-round use
  (`_loop_entry_claims`); if it cannot, it takes no other resident value's
  register and goes to memory instead; an argument that must turn out a
  dormant value turns out the holder of its own incoming register first.
- S5: the push threshold back to main's half-frequency rule (3dcf1b9).
- S7: `_keep_unused_loop_values_in_memory` keeps the register of a value
  evicted only on paths rarer than the loop's entry.
- S6, diagnostic: main's prepass `_split_fixed_clobbered_values` ported.

Whole-program MultiSource totals against main (sqlite3 / siod / spiff in
brackets):

| Variant | Total | sqlite3 | siod | spiff | bc |
| --- | ---: | ---: | ---: | ---: | ---: |
| base | +1.42% | -0.11% | +4.54% | +1.82% | +0.96% |
| S1 | +1.20% | +0.31% | +1.69% | +3.66% | +1.03% |
| S5 | +1.70% | +0.09% | +5.25% | +1.82% | +0.98% |
| S2b | +0.48% | -0.16% | +1.48% | +1.66% | +0.72% |
| S1+S2b | -0.12% | +0.33% | +0.28% | -0.13% | +0.74% |
| S2b+S3 | +0.44% | -0.22% | +1.48% | +1.66% | +0.41% |
| S1+S2b+S3 | -0.29% | +0.03% | +0.28% | -0.33% | +0.43% |
| S1+S2b+S3+S5 | -0.07% | +0.25% | +0.82% | -0.34% | +0.42% |
| S1+S5+S2b+S3+S6 | +1.02% | +0.87% | +1.69% | +2.14% | +0.82% |
| S6 alone | +2.03% | +0.85% | +4.81% | +2.57% | +1.21% |
| S1+S2b+S3+S7 | -1.39% | +0.04% | -3.55% | -0.33% | +0.43% |
| candidate (S1+S2b+S3 refined+S7) | -1.70% | -0.84% | -3.60% | -0.34% | +0.58% |

The rules interact: S1 alone moves leval's stores from the loop entry into
prologue pushes and loses X_com's shrink-wrapping (+198M); with S2b the
kept values are no longer displaced by restores and both siod and spiff
recover. S5 trades X_com (+137M) for RunParser and is left out. S6 wins
statically on every preservation reproducer (VdbeMemDynamicify 58
instructions against main's 57) and loses dynamically everywhere
(RecordCompare +50M, VdbeMemDynamicify +9M): proactive movement before a
conflict is not the answer either; it stays a diagnostic. Preserving at
the clobber by evicting a dormant occupant (main's half-frequency rule,
E4) copies the value back at the next join on the interpreter's latch
(VdbeExec +62M), and letting joins adopt the surviving register (E4b)
makes that worse (+75M).

`sqlite3VdbeExec` through the substitution harness (the function compiled
alone and substituted into the saved program, as the preceding entries did):

| Variant | VdbeExec Ir | vs main |
| --- | ---: | ---: |
| main | 4,383,840,107 | |
| base | 4,447,109,719 | +1.44% |
| S1 | 4,455,749,199 | +1.64% |
| S2b | 4,467,736,178 | +1.91% |
| S1+S2b+S3 | 4,464,114,842 | +1.83% |
| S1+S2b+S3+S7 | 4,464,246,858 | +1.83% |
| candidate | 4,397,643,206 | +0.31% |
| S6 alone | 4,466,861,780 | +1.89% |
| join cost rule, factor 1 / 2 | 4,459,769,979 / 4,447,109,713 | +1.73% / +1.44% |

The candidate's refinement of S3 -- a resident value never takes another
resident value's register, and an argument turns out the holder of its own
incoming register first -- is what recovers VdbeExec: the earlier S3
rotated the serial-type loop's counter out of its register. Against main
the candidate's sqlite3 is 15,380,783,298 against 15,511,222,437
instructions: RecordCompare -45M, VdbeMemGrow -20M, PagerAcquire -16M,
ValueText -15M, BtreeNext -12M; MemCompare +19M and VdbeExec +14M remain.
siod's leval is -314M and envlookup -80M against main; bc's `execute`, an
interpreter loop like VdbeExec, is +40M (+12.7%) and the largest remaining
loss on this set.

Static counts of the extracted reproducers (main / base / candidate):
G_do_miller 236 / 272 / 242, envlookup 92 / 102 / 90, leval 1354 / 1457 /
1421, RunParser 284 / 359 / 345, sqlite3GenerateRowIndexDelete 130 / 138 /
132, RecordCompare 475 / 554 / 531; MemCompare 148 / 149 / 149 and
VdbeMemDynamicify 57 / 65 / 65 are untouched, their mechanism (preservation
across calls) being open.

The candidate's MultiSource set exactly, against main: sqlite3
15,511,222,408 to 15,380,783,387 (-0.84%), Adobe 3,298,067,349 to
3,148,095,338 (-4.55%), siod 12,845,310,426 to 12,382,001,450 (-3.61%),
spiff 10,878,729,000 to 10,841,888,772 (-0.34%), bison 7,191,235 to
7,177,529 (-0.19%), bc 2,328,946,721 to 2,342,433,402 (+0.58%); total
44,869,467,139 to 44,102,379,878 (-1.71%).

Default set (`scripts/benchmarks.toml`, 42 programs run under Callgrind)
against main, exactly: 374,876,827,912 main, 375,755,514,257 base
(+0.23%), 375,451,818,462 candidate (+0.15%) in total; geometric mean of
the per-program ratios 1.0049 for the base and 1.0018 for the candidate.
Neither aggregate stands in for the other: the MultiSource programs gain,
the small ones do not. The candidate is more than 0.5% worse on `Misc/pi`
(1.0513, as the base), `Shootout/lists` (1.0289; base 1.0311), `Misc/mandel`
(1.0103; base 1.0310), `BenchmarkGame/n-body` (1.0068; base 1.0000) and
`Adobe-C++/functionobjects` (1.0058; base 1.0182), and better on
`BenchmarkGame/recursive` (0.9725), `McGill/queens` (1.0000; base 1.0551),
`Shootout-C++/lists` (0.9973) and the two heapsorts (1.0027; base 1.0126).
It was 1.04 on `Misc-C++/bigfib` before the fourth commit, which the base
was not: its BigInt constructor's loop counter was placed in RDX, which a
`mulx` in the loop reads as a fixed operand, and moved out and back on
every round (+130M). `_loop_entry_clobbers()` filtered the lookahead's
clobbers by the loop's operation clobbers alone and so dropped
fixed-register reads and writes; counting them puts the counter in RDI and
the loop back to 17 instructions, 233 for the function against main's 238
(bigfib 0.9996 now; `test/x86/regalloc_loops/regalloc_loop_fixed_read.ll` is the shape).
Static instructions over the set: 343,750 main, 337,409 base, 334,463
candidate; `(%rsp)` accesses 88,559, 92,347, 93,686.

The remaining losses, attributed to IR blocks with real counts:

- `Misc/pi` +40.0M, inherited from the base: one register move more in
  the `main` loop body and one on its back edge, 20M rounds. The count,
  updated by `sbb`, is read once after the loop by `printf` in RSI and
  again after that call. The loop entry places the count's argument in
  RSI -- the hint votes 2.0 and the survival test only counts clobbers
  inside the loop (`_loop_entry_clobbers()`) -- while the definition of
  its next value refuses RSI for that same call's clobber and takes RBX,
  so the tied `sbb` copies into RBX and the back edge copies back. Main
  kept both in R15. Across the fifteen commits since main the loop's
  count went 66 (main, `d89b928`), 67 (`e076bda`), 69 (`90c5009` to
  `d946b03`), 67 (`7f6b8c3` to `75c043d`), 68 (`a84c90c`, the filter, to
  the base).
- `Shootout/lists` +621M, inherited: +297M in each of the two list-walk
  latches of `test_lists` (300M rounds each). The latch loads the next
  node into the register of the header's `prev` argument, whose incoming
  value `cur` is still live in the register the next node is headed for,
  so the back edge is a swap of three moves instead of a shift of two.
  The fallback register is simply the first free one; which it is wanders
  across the series (12 moves main to `d89b928`, 13 to `75c043d`, 12 at
  `a84c90c` and `9156493`, 14 from `e58a8ba` on).
- `bc` `execute` +40.4M (+12.7%), the candidate against main: an
  interpreter dispatch like VdbeExec. The dispatch header stores a value
  every round (+5.4M) that main kept in R15 throughout, the switch block
  stores another (+5.4M), the hot case reloads the first (+5.4M), and its
  join into the back edge moves three registers where main moved one
  (+10.8M); the rest are cases whose code moved into their edge blocks.
  The same mechanism as VdbeExec's residue: the hot case is one of
  ninety estimated equally likely, and the header's registers follow the
  others' votes.
- `BenchmarkGame/n-body` +25M, the candidate against the base: `advance`
  reloads the loop bound after its inner loop on every outer round
  (+25M) and rematerializes a zero on a new edge block (+10M), against
  three moves fewer per middle-loop round (-15M) and two per inner
  round (-10M). The inner loop's own values take the registers and the
  dormant outer value, needed only at the exit join, goes to memory:
  the admission side of the residency tradeoff below.

### Two more loop-register rules

The pi and lists mechanisms are not inherited from the loop-entry rules
above but from the definition-time register choice, and are fixed in the
two commits after the candidate (`8a4e3b2`, `85a3b7b`):

- S9 `_loop_local_clobbers()`: a result defined inside a loop, or the
  operand a tied result takes over, keeps its preferred register when
  that register is only clobbered after the loop. The loop entry judges
  survival the same way, so both sides now agree; the value is preserved
  once at the exit instead of copied every round. pi's loop is back to
  main's 66 instructions and the function at 81 against main's 82 (no
  callee-saved register at all: the count is stored once before the
  call). `test/x86/regalloc_loops/cg.regalloc_loop_restore.t`'s two `sum` loops shed the same
  two moves per round. `test/x86/regalloc_loops/regalloc_loop_count_call.ll` is the shape.
- S8 `_free_beside_arguments()`: when a result that feeds a block argument
  cannot have that argument's register and no dying operand's register is
  reused, the free register it takes is not another argument's of that
  block. lists' latches are back to two moves; `test_lists` 703 static
  instructions against main's 712. `test/x86/regalloc/regalloc_list_walk.ll` is the
  shape. A preference among free registers only.

Measured apart (main / cand2 / s9 = S9 / s89 = S9+S8). MultiSource:
total 44,869,467,139 / 44,102,379,878 / 44,103,694,872 / 44,103,695,828
(0.9829 for all three); s89 against the candidate: sqlite3 +4.65M
(patternCompare +2.73M, VdbeMakeReady +2.21M), spiff -2.97M
(F_floatmul), bc -0.36M, bison and siod within 3K, Adobe unchanged. Default
set: total 374,876,827,912 / 375,451,818,462 / 375,252,111,400 (1.0010) /
374,339,756,544 (0.9986); geometric mean of the ratios 1.0018 / 1.0003 /
0.9975. S9 changes two programs there: pi 820,236,549 to 780,236,563
(1.0000 against main) and Misc/flops 10,760,849,351 to 10,603,567,318
(0.9854; an edge block of two moves gone from a loop run 31M times and
one move fewer in three loop bodies). S8 changes three: lists
20,646,231,201 to 20,052,231,187 (0.9993) and both heapsorts by -159M
(0.9592: the sift loop's body, run 168M times, loses the one move of a
back-edge swap). What remains above main on the default set with s89:
mandel 1.0103, n-body 1.0068, functionobjects 1.0055, nsieve-bits 1.0027;
below: recursive 0.9725, heapsort 0.9591, flops 0.9854, C++ lists 0.9973.

Where S9 loses, in sqlite3: patternCompare's bb10 (2.7M executions) gains
a `movq %rbx, %r8` in front of a branch, because the loop header now
expects the loaded byte in R8 -- a caller-saved register the loop itself
does not clobber -- while at the definition R8 is taken and the load
lands in RBX; before, header and definition agreed on RBX.
VdbeMakeReady's copy of a value moves from a block run on every path
(2.45M) onto one edge (2.33M), whose block then needs a jump. The
preferred caller-saved register not being free at the definition is the
shape: a copy on an edge instead of none.

### A loop's unused value reloaded on its exit branch

The default set's heapsort (+10M against main with the candidate, both
versions) led to a placement flaw that is older than this branch: the
pass that drops a loop's register obligations for a value the loop never
reads (`_keep_unused_loop_values_in_memory`) left the value's register in
the entry state of the one block that reads it after the loop, so edge
reconciliation restored it on the exit edge -- and an edge from a
conditional branch into a block with no other predecessor has no edge
block, so the reload sat in front of the branch, inside the loop: the
array length for the final `printf`, reloaded on each of the sort loop's
8M rounds and on the way out of each inner loop (four reloads of the
slot, one needed). The reading block now reloads at its top when it has
one predecessor and a sibling edge of the branch does not want the value
in a register (`_restore_at_entry()`, the eleventh commit, `f31bf9c`);
heapsort's `main` has one reload of the slot and 221 instructions
against 223. `test/x86/regalloc_loops/regalloc_loop_exit_restore.ll` is the shape, and
`cg.regalloc_boundary_values.t` moves the same reload behind its loop's
back-edge branch.

Measured on top of S9+S8 (main / s89 / s10 = `f31bf9c`). MultiSource:
total 44,869,467,139 / 44,103,695,828 / 44,023,204,380 (0.9829 to
0.9811): siod 12,381,999,209 to 12,302,158,369, all of it `envlookup`
(-79.8M, the same shape at its loop exits), sqlite3 -0.65M (VdbeExec
-0.55M), bison -62, the other three identical. Default set: total
374,339,756,544 to 374,303,756,534 (0.9986 to 0.9985 against main),
geometric mean 0.9975 to 0.9972; exactly three programs change: n-body
2,235,233,062 to 2,215,233,048 (0.9977 against main, from 1.0068: the
loop bound reloaded after its inner loop on every outer round, above, is
the same flaw) and both heapsorts by -8.0M (0.9570). With the three
definition-time and placement rules together, both sets are below main:
the MultiSource set by 1.89%, the default set by 0.15% in total and 0.28%
in the geometric mean; above main remain mandel 1.0103, functionobjects
1.0055, nsieve-bits 1.0027 and bc 1.0056.

### Claims on registers the loop clobbers, and arguments without preferences

mandel's remaining 1% (25M) was the inner loop's entry: the resident
coordinates left XMM0 and XMM1 for the arguments' hints -- their next
values go to `hypot` in those registers every round -- which the call
then clobbers, so the arguments could not keep them anyway. Three steps,
each measured apart (main / previous / this; MultiSource then default
set):

- S11 (`01aba6b`): a loop value makes no claim on a register the loop
  clobbers, and a carried value lends its argument no hint for one it
  cannot keep to the back edge. MultiSource 44,023,204,380 to
  44,021,608,803 (sqlite3 -1.62M); default set 374,303,756,534 to
  374,303,751,247. Neutral: the entry copy mandel saves comes back as a
  copy in the body, since the zero the loop carries for its comparisons
  now takes XMM1 -- the first free register -- and the next coordinate
  is computed elsewhere and copied into `hypot`'s argument register.
- S12 (`c7aa99c`): an argument with no preference of its own leaves the
  registers other loop values want every round, even the one it arrives
  in. Default set 374,276,249,696 (0.9984, geometric mean 0.9969): mandel
  -25.0M (2,421,276,085, exactly main), lists -3.0M, stepanov +0.5M.
  MultiSource 44,042,327,268 (0.9811 to 0.9816): spiff +22.2M, all in
  G_do_miller, which passes loop-carried values to a comparison in RDI,
  RSI and RDX each round -- served from their callee-saved homes every
  round whatever enters in those registers -- and paid a move on each of
  its 22M inner-loop entries for freeing them; bc -4.5M (`execute`
  -6.0M), sqlite3 +1.9M (BtreeMoveto).
- S12b (`79caa22`): only what the next values' definitions want counts,
  not an entering value's own use. MultiSource 44,022,745,468 (0.9811):
  spiff back to S11's 10,838,948,562, bc 2,343,218,215 (+1.14M against
  S11: `execute` keeps one of the moves S12 removed), sqlite3 -3K.
  Default set 374,275,752,062 (0.9984, geometric mean 0.9969): mandel
  and lists as with S12, stepanov back.

With everything (`79caa22`) against main `7ba9823`: MultiSource
44,869,467,139 to 44,022,745,468 (-1.89%; sqlite3 0.9917, Adobe 0.9545,
siod 0.9577, spiff 0.9963, bison 0.9975, bc 1.0061); default set
374,876,827,912 to 374,275,752,062 (-0.16%, geometric mean 0.9969; above
main only functionobjects 1.0055 and nsieve-bits 1.0027; below: both
heapsorts 0.9569, recursive 0.9725, flops 0.9854, C++ lists 0.9973,
n-body 0.9977; mandel, pi and lists at main's count or within 0.1%).

### What still separates main from llc on sqlite3

Main executes 2.20% more instructions than `llc -O2` on sqlite3
(15,511,222,502 against 15,177,354,113); sqlite3VdbeExec is +5.8%
(4,383,850,031 against 4,143,937,153). By mnemonic, over the whole
program (main minus llc): memory moves +649M (stack loads +236M, stack
stores +206M, other loads +107M), `lea` +308M, `jmp` +113M, `xor` +94M,
`sub` +76M, `mov $imm` +81M, `setcc` +34M; against that pushes and pops
-515M, ALU operations with a memory operand -144M (`add mem,reg` 0.95M
against 89.6M: llc folds a load into its single ALU use far more often),
`inc` -173M, `movzbl` -60M. In VdbeExec the same: memory moves +301M,
`lea` +108M, ALU with memory -73M, `jmp` +29M.

So, apart from register allocation, the gap is made of: address and load
folding (main computes an address with `lea` or loads into a register
where llc uses the addressing mode or a memory operand; net about +330M);
block layout (llc tail-duplicates small return blocks -- sqlite3GetVarint
returns from each early exit in place where main jumps to shared exits with
copies for their arguments: 78 against 87 instructions, 8 against 15
jumps, +21% dynamically); constant materialization and `setcc`; and
memset: llc inlines constant-size memsets up to 508 bytes as vector stores
(only the 568- and 1008-byte calls remain), where `lower_memory_intrinsics`
stops at `max_bytes = 64` and calls libc for 34 sites of 119 bytes alone,
`__memset_avx2_unaligned_erms` executing 50M against 23M instructions. The
callee-saved registers themselves are roughly a wash by count on main
(spills +442M against pushes and pops -515M); llc's working values stay in
registers across calls, main's are stored and reloaded around them
(sqlite3BtreeInitPage 204 against 160 instructions with 19 stack accesses
and no pushes). Pricing a pass-through callee-saved value at LLVM's 30% of a
spill (E8, `CSR_COST_SCALE` in `_spill_restore_cost()`) on top of the
candidate leaves VdbeExec unchanged and the MultiSource total at -1.61%
against the candidate's -1.70%: sqlite3 -0.95% (patternCompare -26M,
VdbeMakeReady +14M), bc +0.19%, but spiff +0.26%, X_com +63M losing its
shrink-wrapping once more. It stays an experiment (branch
`claude_2_regalloc_e8`); the callee-saved question needs the placement of
the saves settled first. The folding, layout and memset items are outside
the allocator and are taken up on `claude_2_isel` (next entry).

Open: preservation across calls for values in caller-saved registers; the
join inheritance copies on the real hot path (leval's bb8); the nested
lookup reproducer (`test/x86/regalloc/regalloc_nested_lookup.ll`) where the inner
loop's carried invariant still takes the outer record's register and both
the base and the candidate pay three transfers per entry and exit where
main pays one.

Artifacts: `build/regalloc-research/` in the worktree holds the tools, the
extracted functions with their assemblies, the VdbeExec harness outputs per
variant and the notes; the variant worktrees were under the session's
scratchpad.

## 2026-10-08: isolate rare-use rejection and guard inherited joins

This investigation separates `_lost_before_use()` from the other entry-policy
changes. The controls are `e58a8ba` (the earlier policy), `647c40c`
(inheritance without rare-use rejection), and `2d132ed` (the experimental
libfirm-style joins with PHI-transfer next-use counting). No main checkout was
modified. These are Callgrind instruction counts, not native runtime timings.

For the single-function experiments, compile the same extracted
`sqlite3VdbeExec.ll` with `--check-regalloc`, substitute only that function
and its jump table into the saved `e58a8ba` SQLite assembly, link with the
same shell assembly, verify the suite's reference output, and profile. Every
variant passed both checks. Other compiled functions stay unchanged, so the
function counts below isolate allocator changes in VdbeExec.

| VdbeExec policy | Function Ir |
| --- | ---: |
| Main `7ba9823` (earlier profile) | 4,383,850,031 |
| Earlier policy `e58a8ba` | 4,765,433,153 |
| Inheritance, no rare-use rejection (`647c40c`) | 5,109,455,094 |
| Inheritance + rejection at ordinary entries only | 4,763,072,755 |
| Inheritance + rejection at headers only | 5,301,378,781 |
| Inheritance + rejection at ordinary entries and headers | 4,445,856,347 |
| Inheritance + rejection of PHIs only, including headers | 4,453,805,083 |
| Inheritance + header rejection and ordinary live-in rejection, no ordinary PHI rejection | 5,130,741,091 |
| Inheritance + rejection at joins and headers, preserving single-predecessor live-ins | 4,447,109,719 |
| Inheritance + header rejection and memory-majority check at ordinary PHIs only | 4,453,805,083 |
| Inheritance + header rejection and clobber check at ordinary PHIs only | 4,808,352,096 |
| Libfirm-style joins + header rejection only | 5,644,869,812 |
| Libfirm-style joins + rejection at joins and headers | 4,710,984,379 |

The ordinary-entry-only toggle recovers nearly all of the inheritance
regression. Header rejection alone makes inheritance worse; headers and
subsequent joins must agree about which values should stay in memory.
The two checks are complementary, not independent additive savings.

The trace exposes the mechanism. At dispatch join `bb20`, four rarely read
PHIs (`v.147` through `v.150`) are promoted into registers despite lacking a
register copy on four to seven of the eight incoming edges. Their estimated
read frequencies are only 0.5--3% of the join frequency. At latch `bb911`,
`v.132` is resident on only one of 162 incoming predecessors, yet selects a
register and creates incoming reload obligations. The latch then feeds a
header that can put the value straight back in memory. These are distinct
original PHI identities, so retaining one original SSA value is not enough
to express the desired memory residency across the cycle.

In the inheritance trace, the original four header pointers remain in
registers through common dispatch preparation and consume scarce registers.
The immediate header reload/store pairs disappear, but stores and copies
move elsewhere. Restoring the PHI admission check addresses the main loss
without discarding ordinary live-ins on single-predecessor edges.

The PHI-only variant reaches exactly the same function count when ordinary
PHI rejection uses only the incoming-memory-majority condition. Using only
the possible-clobber condition at ordinary PHI joins is substantially worse.
Thus the memory-availability check, rather than speculative early eviction
on a straight-line edge, explains the main benefit in this example. This
component experiment leaves the header check intact and does not reject
ordinary live-ins.

The final implementation uses the inheritance policy with rejection at joins
and headers, explicitly excluding every single-predecessor boundary. It
replaces the regressed libfirm-style candidate selection; those checkpoints
remain in history. Both instruction-level eviction and loop pressure
calculation are unchanged. New cases cover a hot header read followed by a
rare clobbered read (the body must inherit), a rare header PHI (demote), and
partly resident join PHIs with and without intervening clobbers, contrasted
with an immediate join read.

Whole-program checks rebuild all SQLite functions, Huffbench, and Ackermann
from the same saved IR and run `--check-regalloc` plus reference-output
checks. The independent old-policy fix changes only the header exception in
`e58a8ba`'s `_entry_state`: apply `_lost_before_use()` to original header PHIs
as well as ordinary PHIs. Huffbench and Ackermann are byte-identical to that
base. The final code measured is `0118a66`; this report is amended into it.
The main reference remains `7ba9823`.

| Program | Main Ir | Isolated old-policy header fix Ir | Final guarded inheritance Ir | Final versus main |
| --- | ---: | ---: | ---: | ---: |
| MultiSource/Applications/sqlite3 | 15,511,218,242 | 15,441,992,039 | 15,494,187,927 | -0.110% |
| CoyoteBench/huffbench | 76,919,342,703 | 76,619,354,998 | 76,619,354,639 | -0.390% |
| Shootout/ackermann@12 | 5,725,473,691 | 5,725,473,677 | 5,725,474,140 | +0.000% |

The isolated header fix reduces SQLite by **2.013%** against `e58a8ba` and
**0.446%** against main. The final guarded inheritance policy reduces it by
**4.144%** against inheritance-only (`647c40c`), **7.550%** against the
preceding libfirm/PHI-use checkpoint (`2d132ed`), and **0.110%** against main.
It is still **0.338% more instructions** than the isolated header fix on the
older policy; do not confuse improving inheritance with beating that simpler
alternative. Huffbench is about 0.390% below main and Ackermann is effectively
unchanged. Sub-thousand-Ir differences across Huffbench/Ackermann variants
are negligible next to their billion-instruction runs; the independently
profiled variants also differ in library/startup work.

In the final full-program build, `sqlite3VdbeExec` executes **4,447,119,843 Ir**:
**-662,335,251 (-12.963%)** against inheritance-only, but still **+1.443%**
against main. It accounts for almost all of the whole-program recovery.
`sqlite3Parser` contributes another 6,039,440 fewer instructions relative to
inheritance-only. Use these full-program counts for the final policy;
the earlier substituted-function prototypes are separate measurements.

The full tests reported 6,522 passes and four expected assembly-output
changes. Those four goldens were regenerated by execution, reviewed, and
passed the 99-case focused recheck, including the expanded allocator cases.
Lint passed. `scripts/bench.py` additionally rebuilt and reference-checked
main and `0118a66` for Huffbench and Ackermann using `--no-run`. The broader
benchmark suite and native runtime remain unmeasured for this checkpoint;
the change has not been integrated or sent to the coordinator.

Artifacts, relative to the worktree:

- `build/regalloc-insights/lost-independent/`: individual experiment
  directories contain exact allocator source snapshots, compiled function
  assembly, reference-checked hybrid programs, `result.json`, Callgrind
  profiles and extracted `sqlite3VdbeExec.asm` files. `trace-inherit/` and
  `trace-header/` contain per-entry original-identity residency traces.
- `build/regalloc-insights/lost-header-full/`: whole-program isolated
  old-policy header fix; exact source snapshots are saved with its assembly.
- `build/regalloc-insights/inherit-lost-full/`: whole-program variant which
  also rejects live-ins at single-predecessor entries. SQLite executes
  15,487,898,796 Ir; this is a diagnostic, not the final policy.
- `build/regalloc-insights/inherit-guarded-full/`: final whole-program
  measurements, `function-counts.json`, `function-deltas.txt`, and extracted
  `sqlite3VdbeExec.asm`. Complete annotated assembly is under
  `old-header/MultiSource_Applications_sqlite3/0_sqlite3.callgrind.asm`;
  `old-header` here is a reused driver label, not the older-policy variant.

## 2026-10-08: libfirm residency selection at ordinary joins

Code measured: `72fe9c1` without PHI-edge next uses and `b12f529` with them;
this report is amended into the latter code commit. Both are based on
`647c40c`. They select ordinary-join candidates using libfirm's
`bespillbelady.c` availability and next-use policy, while retaining our
integrated physical-register assignment. Loop headers and single-predecessor
blocks keep their preceding policy. This remains an experimental branch
checkpoint, **not ready for integration**.

The two variants differ only in the next-use distance used for ordinary-join
selection: the first follows PHIs to real instruction reads; the second takes
the earlier of an instruction read and a PHI transfer, matching libfirm's
`beuses.c`. This is not a change to all next-use consumers: loop-header
selection and local eviction keep their existing rules.

Setup: the same saved optimized IR, suite inputs, reference outputs, and
Callgrind instruction-count method as the preceding entry. Both variants
compiled with `--check-regalloc` and passed reference-output checks. Main is
`7ba9823`; its counts and the preceding inheritance-only branch counts are
reused from earlier measurements. `scripts/bench.py` additionally rebuilt
and reference-checked main and both variants for Huffbench and Ackermann
using `--no-run`. These are generated-code instruction counts, not compiler
or native runtime timings.

| Program | Without PHI uses Ir | With PHI uses Ir | With versus without |
| --- | ---: | ---: | ---: |
| MultiSource/Applications/sqlite3 | 16,587,590,043 | 16,759,473,754 | +1.036% |
| CoyoteBench/huffbench | 76,619,356,220 | 76,619,357,096 | +0.000% |
| Shootout/ackermann@12 | 5,725,473,671 | 5,725,473,671 | +0.000% |

Huffbench and Ackermann have byte-identical assembly between variants.
Huffbench's compiled functions have identical dynamic counts too; its 876-Ir
whole-process difference is in library/startup code, including 840 Ir in
`memset`. Treat both programs as unchanged.

SQLite without PHI uses is **+2.620%** versus the preceding inheritance-only
policy (`647c40c`); with PHI uses it is **+3.683%**. Against main, they are
**+6.939%** and **+8.047%**, respectively. Matching libfirm's residency policy
has not repaired the branch's regression, and counting PHI transfers makes
this selected case worse. No full-suite benchmark was launched after these
selected regressions. No native runtime claim is made.

| SQLite function | Without PHI uses Ir | With PHI uses Ir | Difference |
| --- | ---: | ---: | ---: |
| sqlite3VdbeExec | 5,391,094,599 | 5,579,488,839 | +188,394,240 (+3.495%) |
| sqlite3BtreeParseCellPtr | 812,089,506 | 794,381,812 | -17,707,694 (-2.181%) |
| sqlite3BtreeMoveto | 575,787,300 | 579,365,593 | +3,578,293 (+0.621%) |
| sqlite3RunParser | 63,921,473 | 61,271,825 | -2,649,648 (-4.145%) |
| lookupName | 24,714,713 | 22,810,574 | -1,904,139 (-7.704%) |

`sqlite3VdbeExec` accounts for more than the whole-program increase from PHI
uses; improvements elsewhere offset part of it. Its inheritance-only count
was 5,109,455,094, and main's was 4,383,850,031. The next investigation should
therefore explain which join admissions or register choices introduce its
extra transfers, rather than assuming that the PHI-distance change is a win.

Artifacts, relative to the worktree:

- Without PHI uses: `build/regalloc-insights/libfirm-joins/`.
- With PHI uses: `build/regalloc-insights/libfirm-phi-joins/`.
- Each contains `results.json`, `function-counts.json`, and an extracted
  `sqlite3VdbeExec.asm`. Complete annotated assembly is
  `firm/MultiSource_Applications_sqlite3/0_sqlite3.callgrind.asm` within each.
- The latter contains `comparison.txt` and `compare.py` for the direct
  comparison. The production-code difference is
  `git diff 72fe9c1 b12f529 -- regalloc/regalloc.py`.

## 2026-10-08: inherit residency at ordinary block entries

Code measured: `41358b3`, on top of `e58a8ba`; this report is amended into
that code commit. The policy preserves ordinary incoming registers until an
instruction requires a change. PHIs choose available incoming locations;
values spilled on every predecessor stay in memory. Future-use hints no
longer move or evict values at ordinary entries. Loop-header selection is
unchanged. This is an experimental branch checkpoint, **not ready for
integration**: the selected SQLite benchmark regresses.

Setup: the same saved optimized IR, suite inputs, reference outputs, and
Callgrind instruction-count method as the preceding entry. All three programs
were rebuilt with `--check-regalloc` and passed reference-output checks.
`main` is `7ba9823`; the preceding branch is `e58a8ba`. The main counts are
reused from the preceding measurement. `scripts/bench.py` additionally rebuilt
and reference-checked main and `41358b3` for Huffbench and Ackermann using
`--no-run`. These are generated-code instruction counts, not compiler or
native runtime timings.

| Program | Previous branch Ir | Inherited-entry Ir | Versus previous | Versus main |
| --- | ---: | ---: | ---: | ---: |
| MultiSource/Applications/sqlite3 | 15,759,295,802 | 16,164,102,573 | +2.569% | +4.209% |
| CoyoteBench/huffbench | 76,619,354,998 | 76,619,354,996 | -0.000% | -0.390% |
| Shootout/ackermann@12 | 5,725,473,677 | 5,725,473,685 | +0.000% | -0.000% |

Huffbench and Ackermann are effectively unchanged. Ackermann's recursive
function is byte-identical; its caller changes preservation placement.
SQLite adds 404,806,771 instructions. The full benchmark suite was not run
because this selected benchmark already shows a regression.

### SQLite function investigation

`sqlite3VdbeExec` accounts for 344,021,941 of the extra instructions:
4,765,433,153 becomes 5,109,455,094 (+7.219%). Other notable changes include
`sqlite3VdbeRecordCompare` +30,694,942, `sqlite3MemCompare` +18,967,394,
`sqlite3VdbeMemGrow` -14,878,413, and `balance_nonroot` -7,742,673.

Before this change, four loop-header pointer PHIs were reloaded on the
backedge and immediately stored back to their slots at the header. The
header admitted them as loop-used values, bypassing its zero dormant-value
budget (GPR peak 92, 15 registers). At the first body block, the
`_lost_before_use` heuristic discarded all four despite there being no
immediate register demand; entry selection left six GPRs free. This mismatch
cost 317,217,224 executed loads/stores.

Two isolated diagnostics on `e58a8ba` replaced only `sqlite3VdbeExec` in the
complete program. Both passed `--check-regalloc` and SQLite's reference check:

| VdbeExec policy | Function Ir |
| --- | ---: |
| Main `7ba9823` | 4,383,850,031 |
| Previous branch `e58a8ba` | 4,765,433,153 |
| Apply `_lost_before_use` at loop headers as well | 4,448,205,747 |
| Disable `_lost_before_use` throughout the function | 5,438,010,271 |
| Inherit ordinary entries (`41358b3`) | 5,109,455,094 |

The committed policy removes the immediate header round trips, but retaining
values and reconciling the resulting join states causes more transfers
elsewhere. Annotated assembly counts show 219,524,312 additional
register-to-register copies (`mov` and vector move forms) and 130,069,245
additional mov-family instructions addressing RSP. This is not a performance
win, and blanket removal of the old heuristic alone was worse still.

The related libfirm inspection points to a separate join-policy experiment:
its spiller considers all values resident on any known predecessor, rejecting
those resident nowhere. Mixed-availability values used within the current
loop compete by next-use distance; selected values are reloaded on only the
missing edges. It does not choose a hottest-predecessor live-in model or use
frequency-weighted register votes at this spilling stage. Physical coloring
happens later, so its residency policy is not a direct register-assignment
algorithm.

Artifacts, relative to this checkout:

- `build/regalloc-insights/inherited-entries/`: measured assemblies,
  `results.json`, `function-counts.json`, `function-deltas.txt`,
  `sqlite3VdbeExec.asm`, and `reference-checks.json`.
- `build/regalloc-insights/vdbeexec/`: header-policy diagnostic, allocator
  traces (`entry.trace`, `pressure.trace`), and annotated function assembly.
- `build/regalloc-insights/vdbeexec/no-early-drop/`: blanket-removal
  diagnostic and its annotated function assembly.

## 2026-10-08: loop-entry refinements and partial policy reverts

Starting point: `ff0c596` (compiler code from `90c9541`), compared with the
same main `7ba9823` and saved input IR as the preceding SQLite investigations.
Kept patches are `a84c90c` (loop-local survival), `9156493` (do not fill spare
loop registers with dormant values), and `37fa0e1` (preservation without
occupied-register eviction, before amending this report). These are successive
patches: the first alone regresses Huffbench and needs the second refinement.
No change has been integrated into main.

### Initial experiment matrix

All configurations below include loop-local survival (`a84c90c`). The
additional variants use diagnostic monkeypatches, compile the entire program
with `--check-regalloc`, and pass the suite reference-output check before
Callgrind. No function-body substitution is used in this matrix.

| Configuration | SQLite Ir | Change vs starting branch | Huffbench Ir | Change vs starting branch |
|---|---:|---:|---:|---:|
| Starting branch | 16,051,850,624 | -- | 77,106,855,756 | -- |
| Loop-local survival | 15,891,438,147 | -0.999% | 78,306,857,193 | +1.556% |
| Plus first-predecessor join inheritance | 15,982,604,687 | -0.431% | 78,306,857,193 | +1.556% |
| Plus no occupied-register preservation eviction | 15,707,255,453 | -2.147% | 78,306,857,314 | +1.556% |
| Plus an absolute preservation-eviction cost cap | 15,805,040,850 | -1.538% | 78,306,857,194 | +1.556% |

Ackermann@12 is assembly-identical to the starting branch in all variants
(5,725,473,677 Ir; the count is reused after exact assembly comparison).
The cost-cap variant retains the existing distance bound, but additionally
requires the victim's estimated eviction cost to fit the threatened value's
spill/restore cost minus one preservation copy. It avoids treating a distant
next use as sufficient evidence of profitability. The cap helps SQLite, but
less than disabling this preservation-eviction policy entirely.

Reverting join inheritance improves selected individual functions but makes
SQLite 91.17M instructions worse than loop-local survival alone. Keep the
higher-frequency predecessor policy for now; neither predecessor order nor
static frequency is a universally good proxy for reconciliation cost.

### Follow-up: do not fill registers for dormant values

Huffbench's regression was four extra instructions on 300M entries to an
inner loop: move its outer counter away and back, and materialize constants
for values unused by the inner loop. Spare capacity was being filled with
values having no incoming register, forcing other dormant values to move.
These loops have no need for those newly loaded or recreated values.

A diagnostic protecting dormant pending registers against other dormant
values reduced the regression but did not remove it. The smaller kept patch
instead declines to place a dormant live-through value when no allocated
predecessor has it in a register. Existing resident values can still stay,
subject to pressure; memory copies and rematerialization recipes remain
available for the actual later use. Active loop values are unaffected.
Quick hardware-instruction measurements guided this refinement; the final
numbers below are fresh full-program Callgrind measurements.

| Configuration | SQLite Ir | Huffbench Ir | Ackermann@12 Ir |
|---|---:|---:|---:|
| Main | 15,511,218,242 | 76,919,342,703 | 5,725,473,691 |
| Starting branch | 16,051,850,624 | 77,106,855,756 | 5,725,473,677 |
| Both loop refinements (`9156493`) | 15,871,978,561 | 76,619,350,677 | unchanged |
| Plus preservation partial revert (`37fa0e1`) | 15,759,295,802 | 76,619,354,998 | unchanged |

The final configuration reduces SQLite Ir by 1.823% and Huffbench by 0.632%
versus the starting branch. Against main, SQLite remains +1.599%, Huffbench
is -0.390%, and Ackermann is unchanged. The preservation partial revert saves
another 112,682,759 SQLite instructions after the two loop refinements, with
essentially unchanged Huffbench cost. Preservation still copies into free
registers; ordinary allocation can still evict when an instruction needs a
register. Only eviction performed to enable a preservation copy is removed.

This is a measured tradeoff, not a general dominance result. In particular:

- Skipping dormant entry fills adds 52.04M SQLite instructions relative to
  loop-local survival plus the preservation revert alone, while recovering
  Huffbench's regression. sqlite3VdbeExec contributes +46.17M and
  patternCompare +33.90M; other functions offset some of that increase.
- The four-call `visit` regression test shows an opportunity lost by disabling
  preservation eviction: its pointer is reloaded for successive calls instead
  of being kept in a borrowed callee-saved register. The final sequence adds
  three instructions. Distance alone had admitted many unprofitable cases,
  but a better profitability model could retain this profitable case.
- Compared with main, sqlite3VdbeExec still adds 381,583,122 instructions
  (+8.704%), exceeding SQLite's entire net regression because other functions
  improve. This remains the clearest follow-up target. allocateSpace still
  regresses by 3,556,556 (+14.487%); the known join-state issue is not fixed.

### SQLite runtime

Measured main, the starting branch, and final saved assembly with the same
interleaved driver as the preceding timing experiment: four offsets
(0/16/32/48 bytes), six runs each, every permutation of configuration order,
72 timed executions in total, pinned to performance CPU 7. Each of the twelve
linked executables passes the reference-output check. There was no competing
compilation or Callgrind run during timing; maximum observed sibling activity
was 2.29%. Values average the four per-offset medians.

| Build | Elapsed seconds | User cycles |
|---|---:|---:|
| Main | 1.2781 | 4,785,776,407 |
| Starting branch | 1.3004 | 4,863,184,107 |
| Final patches | 1.2806 | 4,787,378,328 |

Final versus starting branch: -1.52% elapsed time and -1.56% cycles. Final
versus main: +0.20% elapsed and +0.03% cycles, effectively a wash in this
measurement. The extra 1.60% instructions versus main are therefore not a
comparable runtime regression on this input. This is a selected-program
result, not a whole-suite quality assessment; integration remains on hold.

### Validation and artifacts

Each patch ran lint and the full test suite, followed by targeted reruns of
regenerated assembly expectations. The final full run had 6,509 passing tests,
14 skips, and ten intended assembly-output differences; after regenerating
those, all 66 affected tests and allocation/SSA unit tests passed. The new
post-loop hazard tests fail without their filter, and the memory-only dormant
value test fails without the entry-fill restriction. Actual patch output
matches the measured diagnostic assembly for Huffbench, Ackermann, and three
extracted SQLite functions. An additional `scripts/bench.py` comparison of
main and the final checkout passes both Huffbench and Ackermann reference
checks (`--no-run`); SQLite is checked in every full-program matrix build.

Reproduction/artifacts under `build/regalloc-insights/`:

- `policy-experiments/`: first matrix (`a84c90c` compiler plus diagnostic
  overrides), `run.py`, `run_floor.py`, `compile.py`, exact assembly, profiles,
  per-program JSON, and `results.json` / `cost-floor-results.json`.
- `policy-refined/`: second matrix (`9156493` plus the no-eviction override),
  `run.py`, `compile.py`, `results.json`, and `function-counts.json`. The
  `functions/` subdirectory contains main/before/after annotated excerpts.
- `policy-runtime/`: `measure.py`, assembly hashes and all 72 raw samples in
  `samples.json`, with the per-position medians in `summary.json`.

The matrix drivers use `scripts/bench.py` for benchmark definitions, linking,
reference checks, Callgrind collection, and disassembly annotation. They reuse
IR from the earlier benchmark state and apply overrides in separate compiler
processes. Reproduce a matrix at its stated base commit: the later production
partial revert naturally makes the no-eviction override redundant. The final
reference-check command is:

```bash
PATH=/nix/store/biz055ybc5x1vxar1dqlrjsw7w9axgc2-tcl-8.6.16/bin:$PATH \
.venv/bin/python scripts/bench.py CoyoteBench/huffbench Shootout/ackermann@12 \
  -c main=llpc:/home/matze/dev/llparse \
  -c wip=llpc:/home/matze/dev/llparse_codex_2 \
  --state build/shrink-wrap/bench-sqlite --work-name policy-followups \
  --no-run -j 4 \
  --json build/regalloc-insights/policy-refined/reference-checks.json
```

## 2026-10-08: isolate remaining SQLite register-allocation regressions

Analysed current `75c043d` (same compiler code as `90c9541`) against main
`7ba9823`. Reused the pending-loop-locations Callgrind profiles and extracted
individual functions from the exact SQLite input IR with `llvm-extract`.
Diagnostic compiles use `--check-regalloc`; no production allocator code
changed. The experiments distinguish branch-wide effects from the latest
soft-reservation tweak, which did not change most functions below.

For a dynamic check, replaced only four function bodies in the saved current
SQLite assembly, giving each replacement unique local labels. The remaining
functions and shell translation unit are unchanged. The resulting executable
passes the suite reference-output check. One fresh Callgrind run measures
exclusive instructions, including unchanged controls:

| Function | Main Ir | Current Ir | Diagnostic Ir | Diagnostic change |
|---|---:|---:|---:|---:|
| reparentPage | 96,027,204 | 113,226,820 | 97,276,784 | -15,950,036 |
| allocateSpace | 24,550,679 | 28,825,569 | 26,272,655 | -2,552,914 |
| sqlite3BtreeKeySize | 9,451,769 | 10,486,164 | 9,451,769 | -1,034,395 |
| findTerm | 14,720,976 | 15,496,019 | 16,086,063 | +590,044 |
| countFinalize (unchanged control) | 114,268 | 119,468 | 119,468 | 0 |
| sqlite3ExprListDelete (unchanged control) | 4,978,458 | 5,148,900 | 5,148,900 | 0 |

The first four rows use different diagnostic policies as described below;
this is not a benchmark of one proposed general allocator change. Whole-run
Ir is 16,032,903,276 versus current's 16,051,850,624. No runtime claim follows
from this instruction-count experiment.

**Loop-exit clobbers influence loop-entry locations: reparentPage.**
The first search loop (`bb6`, `bb7`, and its split backedge) has no calls.
Nevertheless, three values move from RDI/RSI/RDX into R15/R14/R12 before
entering it, displacing the incoming callee-save values into other registers
and subsequently memory. The flow summary's clobber masks include calls
beyond loop exits; the loop-exit distance penalty does not discount these
boolean masks. Survival ranks ahead of incoming locations, so one-time
post-loop needs override otherwise usable loop registers. The diagnostic
intersects the avoid mask passed to `_loop_entry_register` with that loop's
clobber mask. It removes 92.73% of the function's regression. All three loops
in this function lack calls. This supports distinguishing in-loop hazards
from later hazards; it does not justify removing survival preferences in
loops containing calls, nor prove this mask alone is the best general fix.

**A join inherits the wrong path's spill state: allocateSpace.**
At `bb17`, estimated incoming weights are 0.157738 from the slow `bb16` path
and 0.032738 from the direct `bb10_bb17` edge. The allocator inherits the slow
path's register locations and memory requirements. In the profile the direct
edge executes 372,926 times, while the selected slow edge never executes.
The direct path consequently stores incoming R13/RBP and the saved R12 value,
shuffles pointer registers, and then restores the callee-save values at the
join. Selecting the first allocated predecessor instead puts reconciliation
on the unused slow path and saves 2.55M instructions. Remaining costs include
loop-entry register choices. The same first-edge experiment worsens findTerm
by 590,044 instructions, so predecessor order is not a general solution.
A useful next experiment would cost reconciliation per value and distinguish
required memory availability from an incidental cached stack copy.

**Preserving into an occupied register can add copies without removing memory
traffic: sqlite3BtreeKeySize.** Main stores two pointers around
sqlite3BtreeParseCellPtr and reloads them. Current instead saves incoming RBX
and R14, moves the pointers into those registers, copies them back after the
call, and restores RBX/R14. It retains four memory accesses and adds five
copies, one of which first gets the RSI pointer out of an argument register.
The call executes 206,879 times: five extra instructions account exactly for
1,034,395 extra Ir. Suppressing only the occupied-register eviction in
`_try_preserve` restores the main count. This repeats the DataSize pattern;
next-use distance alone does not capture the total save/copy/restore cost.
The experiment does not change the previously deferred eviction policy.

**Delayed preservation can miss local coalescing: countFinalize.** Main has
`mov rdi,rbx; lea 16(rbx),rdi; call`. Current has
`lea 16(rdi),rax; mov rdi,rbx; mov rax,rdi; call`. Waiting until the call's
fixed-register conflict leaves RDI occupied when allocating the LEA result.
One extra copy on each of 5,200 calls explains the complete regression.
This points to a narrow local opportunity to move an already-needed
preservation copy before the LEA, without reinstating the removed global
fixed-value splitting prepass. That local rewrite has not been implemented.

**The stricter push threshold has a small cost here: sqlite3ExprListDelete.**
Historical profiles locate its entire 170,442-instruction regression in the
push-threshold change, not the latest loop tie-breaker. Saving R15 locally
replaces its entry push/exit pop with a stack store/reload, but stack alignment
still requires `sub rsp,8` / `add rsp,8`. Thus the function retains the same
number of frame-adjustment instructions and adds two instructions on each of
85,221 non-null calls. Every such call enters the loop in this workload.
This is a concrete cost of the conservative threshold on this input; the
threshold change still improved SQLite overall in the earlier measurement.

Artifacts are in `build/regalloc-insights/more-regressions/`: each function
has `.main.asm`, `.wip.asm`, and `.diagnostic.asm` annotated excerpts, plus
extracted IR and diagnostic compiler outputs. `compile_diagnostic.py` holds
the monkeypatches; `profile_diagnostics.py` builds/checks/profiles the four-body
hybrid; `summarize.py` produces `function-counts.json` and the annotations.
Full diagnostic assembly is `hybrid.callgrind.asm`; the allocation traces are
`reparentPage.trace.txt` and `allocateSpace.trace.txt`. Production integration
remains on hold.

## 2026-10-08: avoid displacing pending loop-entry values on register ties

Measured `90c9541` (before amending this report) against main `7ba9823`.
The change adds soft reservations for the incoming register units of active
loop-entry values still awaiting assignment. Survival, use hints, and the
current value's incoming preference take precedence; otherwise the allocator
prefers a register that does not force another pending value to move.
Dormant values needed only after the loop do not reserve their registers.

SQLite's previous work-branch baseline is `73748c6` (`3dcf1b9` after the
report amendment). Huffbench and Ackermann use the previous measurement of
`93c8408` (`7f6b8c3` after amendment): their assembly was unchanged by the
intervening push/pop fix. An extracted huffbench compile with the old register
choice confirmed the same assembly as that measured baseline.

```bash
PATH=/nix/store/biz055ybc5x1vxar1dqlrjsw7w9axgc2-tcl-8.6.16/bin:$PATH \
.venv/bin/python scripts/bench.py \
  MultiSource/Applications/sqlite3 CoyoteBench/huffbench Shootout/ackermann@12 \
  -c main=llpc:/home/matze/dev/llparse \
  -c wip=llpc:/home/matze/dev/llparse_codex_2 \
  --state build/shrink-wrap/bench-sqlite --work-name pending-loop-locations \
  --callgrind -e '' --offsets 1 -j 4 \
  --json build/regalloc-insights/pending-loop-locations.json \
  --html build/regalloc-insights/pending-loop-locations.html
```

All three programs pass reference-output checks in both configurations, with
input IR hashes matching their previous measurements. These are Callgrind Ir
counts, not timing results.

| Benchmark | Main Ir | Before Ir | After Ir | vs before | vs main |
|---|---:|---:|---:|---:|---:|
| MultiSource/Applications/sqlite3 | 15,511,218,242 | 16,057,334,892 | 16,051,850,624 | -0.034% | +3.485% |
| CoyoteBench/huffbench | 76,919,342,703 | 77,106,856,553 | 77,106,855,756 | unchanged | +0.244% |
| Shootout/ackermann@12 | 5,725,473,691 | 5,725,473,677 | 5,725,473,677 | unchanged | unchanged |

SQLite's net gain is 5,484,268 instructions. sqlite3VdbeExec saves 6,330,143
and sqlite3VdbeRecordCompare saves 5,067,371; patternCompare adds 10,114,870.
The remaining branch-wide regression against main keeps integration and the
full-suite benchmark on hold.

The motivating sqlite3GenerateRowIndexDelete remains at 4,701,444 exclusive
instructions, versus main's 3,960,522. Its preheader still has seven register
copies: preserving all incoming locations is impossible with the current
survival preferences and value ordering. The soft reservations change the
chosen registers but leave the common skip-path stores and backedge reloads.
This tweak therefore does not solve that function's join-reconciliation issue.

Smaller regression tests show the intended effect: regalloc_swap removes two
entry XCHGs, regalloc_fixed_copy removes three copies, and lsr_nested_base
removes two copies while retaining a loop counter in its register. Focused
allocation tests cover both PHI/live-through orders and verify that stronger
fixed-use hints still win. The no-hint cases fail without the new tie-breaker.

Reports are `build/regalloc-insights/pending-loop-locations.{json,html}`;
function counts are in `pending-loop-locations-function-counts.json` beside
them. Full annotated assembly is under the matching work directory in
`build/shrink-wrap/bench-sqlite/`. Before/after excerpts for the motivating
function and the largest SQLite changes are in
`build/regalloc-insights/pending-loop-locations-functions/`.

### SQLite runtime follow-up

Measured the saved assembly for main `7ba9823`, previous `3dcf1b9`
(assembly measured as `73748c6`), and current `2aef2b0` (assembly measured
as `90c9541`). Reused the exact two translation units from the Callgrind
comparisons above, linked fresh at 0, 16, 32, and 48 bytes of code padding.
All twelve executables pass the suite's reference-output check.

Used `scripts/bench.py`'s linking, input, reference-checking, and perf-parsing
helpers, with an ad-hoc driver that interleaves configurations. Six runs per
position visit every permutation of the three configurations once, giving
72 timed executions. Each run uses `perf stat` pinned to performance CPU 7;
cycles, instructions, and branch misses count user space, `duration_time`
measures elapsed time. The table averages the four per-position medians.
Maximum sibling-thread activity was 2.24%, below the driver's 5% warning
threshold. No compilation ran during timing.

| Build | Elapsed seconds | Cycles | Instructions | Branch misses |
|---|---:|---:|---:|---:|
| Main | 1.2808 | 4,792,198,986 | 15,509,392,498 | 16,984,387 |
| Previous | 1.2961 | 4,845,894,105 | 16,055,394,943 | 16,975,805 |
| Current | 1.3017 | 4,869,923,178 | 16,049,910,647 | 17,200,052 |

Current is 1.64% slower in elapsed time and uses 1.62% more cycles than
main, compared with 3.49% more retired instructions. Thus the instruction
regression overstates the observed runtime penalty, but these measurements
do not show a speedup. Against the previous checkpoint, current takes 0.44%
more time and 0.50% more cycles despite 0.034% fewer instructions. That small
difference needs caution: code position matters, and current/main elapsed
ratios range from 0.994 to 1.037 across the four positions. This experiment
does not isolate the cost of copies versus spills/reloads from other code
changes or layout effects. Integration remains on hold.

The reproducible local driver, assembly hashes, all raw samples, and the
summary are under `build/regalloc-insights/sqlite-runtime/` as `measure.py`,
`samples.json`, and `summary.json`. Run with
`.venv/bin/python build/regalloc-insights/sqlite-runtime/measure.py`.

## 2026-10-08: require equal frequency for callee-save push conversion

Measured `73748c6` (before amending this report) against main `7ba9823`,
and compared with `93c8408` (`7f6b8c3` after its report amendment). The only
backend change raises the push-conversion threshold from half the frame-setup
frequency to the full frequency. Allocation, eviction, and join policies are
unchanged. This retains ordinary stores/reloads for conditional callee saves.

```bash
PATH=/nix/store/biz055ybc5x1vxar1dqlrjsw7w9axgc2-tcl-8.6.16/bin:$PATH \
.venv/bin/python scripts/bench.py MultiSource/Applications/sqlite3 \
  -c main=llpc:/home/matze/dev/llparse \
  -c wip=llpc:/home/matze/dev/llparse_codex_2 \
  --state build/shrink-wrap/bench-sqlite --work-name push-threshold-one \
  --callgrind -e '' --offsets 1 -j 4 \
  --json build/regalloc-insights/push-threshold-one.json \
  --html build/regalloc-insights/push-threshold-one.html
```

Both builds pass the reference-output check; the input IR hash matches the
previous run. SQLite's Callgrind Ir falls from 16,087,046,139 to 16,057,334,892:
29,711,247 fewer instructions (-0.185%). Main needs 15,511,218,206, so the
remaining work-branch regression is 3.52%. These are instruction counts,
not timing measurements; the fresh main count differs by only 50 instructions
from the previous run.

| Function | Before Ir | After Ir | Main Ir |
|---|---:|---:|---:|
| sqlite3BtreeDataFetch | 150,525,888 | 137,982,064 | 137,982,064 |
| sqlite3VdbeMemGrow | 77,597,232 | 71,786,824 | 76,214,399 |
| sqlite3GenerateRowIndexDelete | 4,709,508 | 4,701,444 | 3,960,522 |
| sqlite3BtreeDataSize | 231,785,744 | 231,785,744 | 200,551,184 |

DataFetch's R14 spill and reload already bracketed the call after allocation.
Push conversion broadened that save to the frame's region. Keeping it local
removes exactly two instructions on each of 6,271,912 no-call visits, accounting
for all 12,543,824 instructions saved. The eviction decision is unchanged.
Other gains include sqlite3PutVarint (-5,299,756) and clearCell (-2,041,824).
The largest increases are sqlite3RunParser (+511,344), sqlite3WhereBegin
(+393,506), and dropCell (+238,392); the stricter heuristic is not a universal
improvement. The large sqlite3VdbeExec count is unchanged.

The next small regression to inspect is sqlite3GenerateRowIndexDelete:
138 instruction lines in emitted assembly and 18.71% more exclusive Ir than
main. Its latch join inherits a memory-backed state from an estimated hotter
call-side predecessor. Four stores execute on the skip edge (75,000 visits),
and three reloads execute on the backedge (50,002 visits). The skip path is
75% of measured loop visits, despite its lower estimated edge frequency.
The earlier first-predecessor diagnostic removes this skip-path traffic while
retaining the loop-entry cutoff. This provides a focused join-reconciliation
case without changing the preservation heuristic.

Reports are `build/regalloc-insights/push-threshold-one.{json,html}`;
per-function counts are in `push-threshold-one-function-counts.json` beside
them. Full annotated assembly is under
`build/shrink-wrap/bench-sqlite/push-threshold-one/{main,wip}/MultiSource_Applications_sqlite3/`.
Explicit `.before.asm` and `.after.asm` excerpts are saved in
`build/regalloc-insights/push-threshold-one-functions/`. The allocator trace
and MIR for the next case are `small-regressions/RowIndexDelete.join-choices.txt`
and `small-regressions/RowIndexDelete.regalloc.mi` under that insights directory.
The full-suite benchmark and integration remain on hold while the work branch
still regresses against main.

## 2026-10-07: shared loop-entry ranking and a dormant-value pressure cap

Measured `93c8408` (before amending this report) against main `7ba9823`,
with the earlier `7239e14` measurement (`f12ad09` after its report amendment)
as the previous work-branch checkpoint. This includes the shared PHI/live-in
ordering and frequent incoming-edge preference from `d946b03`. Loop-entry
values below the loop-exit next-use penalty bypass the pressure cap; values
needed later must fit the budget remaining after earlier selections.
Equal-distance register preferences are reevaluated after each assignment.

The first checkpoint, `d946b03`, was not usable: SQLite failed compilation
because deferred spilling tried to store a removed, demoted argument, and
Ackermann gained 31.25% instructions from equal-distance register shuffles.
Incoming transfers now mark demoted arguments as already defined in memory,
and dynamic tie-breaking fixes the shuffles. A hard pressure cap for all
entry values also gave SQLite's dispatch header no GPR budget because its
whole-loop peak was 92; the final cutoff avoids applying that cap to values
used inside the loop.

All three programs pass reference-output checks in both configurations.
These are Callgrind instruction counts, not cycle or elapsed-time results.
IR hashes match the previous measurement. The extracted dispatcher also
passes `--check-regalloc`.

```bash
PATH=/nix/store/biz055ybc5x1vxar1dqlrjsw7w9axgc2-tcl-8.6.16/bin:$PATH \
.venv/bin/python scripts/bench.py \
  MultiSource/Applications/sqlite3 CoyoteBench/huffbench Shootout/ackermann@12 \
  -c main=llpc:/home/matze/dev/llparse \
  -c wip=llpc:/home/matze/dev/llparse_codex_2 \
  --state build/shrink-wrap/bench-sqlite --work-name shared-loop-entry-refined \
  --callgrind -e '' --offsets 1 -j 4 \
  --json build/regalloc-insights/shared-loop-entry-refined.json \
  --html build/regalloc-insights/shared-loop-entry-refined.html
```

| Benchmark | Main Ir | Previous WIP Ir | New Ir | vs previous | vs main |
|---|---:|---:|---:|---:|---:|
| MultiSource/Applications/sqlite3 | 15,511,218,256 | 16,301,166,203 | 16,087,046,139 | -1.31% | +3.71% |
| CoyoteBench/huffbench | 76,919,342,717 | 78,006,856,734 | 77,106,856,553 | -1.15% | +0.24% |
| Shootout/ackermann@12 | 5,725,473,691 | 5,725,473,677 | 5,725,473,677 | unchanged | unchanged |

SQLite improves despite growing from 149,397 to 151,782 instruction lines
in the emitted assembly (before assembler alignment padding).
Aggregating recursive Callgrind contexts, `sqlite3VdbeExec` drops from
5,099,345,071 to 4,831,655,828 exclusive instructions (-5.25%), though main
still needs only 4,383,850,031. `balance_nonroot` improves by 54,500,401.
The smaller `columnType` example drops from 458,980 to 396,496 (-13.61%);
main needs 365,152. Its assembly shrinks from 220 to 200 instructions, with
fewer callee-save register shuffles. `sqlite3SelectDelete` remains at 524,956
and the original cursor target at 37,895,752. Ackermann's assembly is identical
to the previous checkpoint.

The remaining losses include `sqlite3VdbeRecordCompare` (+45,109,435 versus
the previous checkpoint), `patternCompare` (+28,265,350), and
`sqlite3VdbeMemGrow` (+21,166,582). The last is a compact follow-up example:
its body shrinks from 145 to 141 static instructions, but its exclusive count
rises from 56,430,650 to 77,597,232 (+37.51%; main: 76,214,399). Two pushes
and a stack adjustment move from the slow path to function entry, with
matching teardown on the fast return. An ad-hoc compile of the extracted
function, overriding only ordinary join inheritance to use the first
allocated predecessor again, restores the slow-path frame setup while
retaining the new loop policy. This isolates that loss to the frequent-edge
join choice; it is not evidence against the loop-exit cutoff itself.

The selected quality gate still fails against main. Integration and the
full-suite benchmark remain on hold. Artifacts are
`build/regalloc-insights/shared-loop-entry-refined.{json,html}`, the matching
work directory under `build/shrink-wrap/bench-sqlite/`, and
`build/regalloc-insights/shared-loop-entry-refined-function-counts.json`.
The extracted `sqlite3VdbeMemGrow.ll` and its ordinary/first-edge assembly
are saved beside the earlier small-function examples.

## 2026-10-07: evicting a surviving register at a preservation conflict

Measured implementation `7239e14` (before amending this report) against main
`7ba9823`, and compared it with the previous work-branch measurement of
`771b848` (the same code as `90c5009`). The change lets reactive preservation
spill a farther-used occupant of a surviving register. It compares one
store/restore estimate per next-use distance and charges for the copy;
it does not assume that each later use requires another reload.

All three programs pass their reference-output checks in both configurations.
Their IR hashes match the earlier measurement. These are Callgrind `Ir`
counts, not cycle or wall-time measurements. The fresh baseline counts differ
from the previous run by fewer than 1,300 instructions per program;
its emitted assembly is unchanged for these three programs.

```bash
PATH=/nix/store/biz055ybc5x1vxar1dqlrjsw7w9axgc2-tcl-8.6.16/bin:$PATH \
.venv/bin/python scripts/bench.py \
  MultiSource/Applications/sqlite3 CoyoteBench/huffbench Shootout/ackermann@12 \
  -c main=llpc:/home/matze/dev/llparse \
  -c wip=llpc:/home/matze/dev/llparse_codex_2 \
  --state build/shrink-wrap/bench-sqlite --work-name preservation-eviction \
  --callgrind -e '' --offsets 1 -j 4 \
  --json build/regalloc-insights/preservation-eviction.json \
  --html build/regalloc-insights/preservation-eviction.html
```

| Benchmark | Fresh main Ir | Previous WIP Ir | New Ir | vs previous | vs main |
|---|---:|---:|---:|---:|---:|
| SQLite | 15,511,218,256 | 16,201,841,427 | 16,301,166,203 | +0.61% | +5.09% |
| CoyoteBench/huffbench | 76,919,342,730 | 78,306,856,143 | 78,006,856,734 | -0.38% | +1.41% |
| Shootout/ackermann@12 | 5,725,473,691 | 5,725,474,510 | 5,725,473,677 | unchanged | unchanged |

The small motivating function, `sqlite3SelectDelete`, improves from 571,819
to 524,956 exclusive instructions (-8.20%). Main needs 519,749, leaving a
1.00% regression rather than the previous 10.02%. These function counts
aggregate Callgrind's recursive contexts. Its emitted body drops from 40 to
31 instructions, versus main's 30, and replaces ten stack accesses with
keeping the pointer in RBX. The reduced null-check-and-four-calls case in
`test/x86/regalloc/regalloc_preserve_eviction.ll` drops from 18 to 15 instructions on the
non-null path; main needs 14. The remaining extra move comes from handling
the conflict reactively after the first load.

The largest new SQLite loss is `sqlite3BtreeDataSize`: 200,551,184 becomes
231,785,744 exclusive instructions. Its hot `sqlite3BtreeParseCellPtr` call
sequence runs 6,246,912 times and gains five instructions, accounting for the
entire 31,234,560 increase. Previously it spilled two working pointers and
reloaded them after the call. Now it saves incoming RBX and R14, copies the
pointers into those registers, copies them back afterward, and restores the
incoming values. It still performs the same four memory accesses, plus
register copies. One pointer also gets an intermediate copy before the call.
Amortizing eviction cost over next-use distance admits a choice whose actual
save/copy/restore work is higher. Distance should not by itself justify that
extra work; this remains an experimental policy, not an integration candidate.

Other new increases include `sqlite3BtreeMoveto` (+14,517,304) and
`sqlite3BtreeDataFetch` (+12,543,824). `columnType` remains at 458,980 and the
original cursor target remains at 37,895,752 exclusive instructions. Thus
fixing the small preservation example does not resolve the separate join and
loop-entry regressions. The full-suite gate still fails, and integration and
the full suite remain on hold.

Artifacts are `build/regalloc-insights/preservation-eviction.{json,html}` and
`build/shrink-wrap/bench-sqlite/preservation-eviction/{main,wip}`. Extracted
`sqlite3BtreeDataSize` IR, old/new assembly, and annotated profiles are in
`build/regalloc-insights/`; `preservation-function-counts.json` records the
per-function comparison with recursive contexts aggregated.

## 2026-10-07: SSA representatives and PHI-first loop entries

Measured implementation `771b848` (before amending this report) against main
`7ba9823`. This includes cross-block SSA representative propagation from
`d89b928`, the loop-entry policy in `e076bda`, and the copy-domain and
live-through selection refinements in `771b848`. It measures their combined
effect; it does not isolate the loop policy from the boundary changes.

Both configurations compile identical IR and all nine programs pass their
reference-output checks. The comparison uses Callgrind `Ir`, with
`--callgrind -e '' --offsets 1 -j 4`; there are no cycle or wall-time claims
while other work is running. Main remained at `7ba9823` throughout.

```bash
PATH=/nix/store/biz055ybc5x1vxar1dqlrjsw7w9axgc2-tcl-8.6.16/bin:$PATH \
uv run python scripts/bench.py \
  MultiSource/Applications/sqlite3 Olden/treeadd Shootout/fib2 \
  Shootout/sieve BitBench/drop3 CoyoteBench/huffbench \
  Shootout/ackermann@12 BenchmarkGame/n-body Misc-C++/stepanov_v1p2 \
  -c main=llpc:/home/matze/dev/llparse \
  -c wip=llpc:/home/matze/dev/llparse_codex_2 \
  --state build/shrink-wrap/bench-sqlite --work-name loop-policy-refined \
  --callgrind -e '' --offsets 1 -j 4 \
  --json build/shrink-wrap/loop-policy-refined.json \
  --html build/shrink-wrap/loop-policy-refined.html
```

| Benchmark | Main Ir | Changed Ir | Change |
|---|---:|---:|---:|
| SQLite | 15,511,219,047 | 16,201,841,427 | +4.45% |
| Olden/treeadd | 1,145,328,787 | 1,141,134,533 | -0.37% |
| Shootout/fib2 | 9,693,456,309 | 9,693,456,309 | +0.00% |
| Shootout/sieve | 19,071,507,092 | 19,073,037,109 | +0.01% |
| BitBench/drop3 | 2,095,214,302 | 2,095,214,302 | +0.00% |
| CoyoteBench/huffbench | 76,919,343,970 | 78,306,856,143 | +1.80% |
| Shootout/ackermann@12 | 5,725,474,510 | 5,725,474,510 | +0.00% |
| BenchmarkGame/n-body | 2,220,229,810 | 2,220,229,815 | +0.00% |
| Misc-C++/stepanov_v1p2 | 24,718,822,780 | 24,738,572,721 | +0.08% |

The selected set fails the quality gate: SQLite regresses by 4.45% and
huffbench by 1.80%. The full suite was therefore not started, and these
changes are held on the work branch rather than sent for integration.

SQLite's largest increase is `sqlite3VdbeExec`: exclusive Ir rises from
4,383,840,107 to 5,095,413,052, an increase of 711,572,945 (+16.23%). Annotated
assembly shows much more move and stack traffic around its dispatch loop;
executed RSP-relative memory instructions, excluding LEA and NOP, rise from
approximately 723 million to 1,168 million. This is an instruction-count
classification, not a hardware memory-access counter. `balance_nonroot` adds
another 61,023,029 instructions. Other functions improve, notably
`sqlite3VdbeRecordCompare` (-92,095,132), which partly offsets the increase.
The original fast-path target, `sqlite3VdbeCursorMoveto`, stays at 37,895,752
exclusive instructions in both configurations.

The next investigation is the dispatch loop's selected values and edge
transfers under pressure, including whether strict PHI priority retains
rarely used arguments at the expense of frequently read live-through values.
The profile identifies where the regression occurs; it does not yet prove
which selection decision causes it.

An earlier checkpoint, `e076bda`, increased `Shootout/ackermann@12` from
5,725,474,524 to 8,945,815,538 instructions (+56.25%). Its fixed-register
values did not see clobbers of other registers they could move into, and
equally urgent values could consume another value's useful register.
Refining those choices and omitting cheap constants whose uses already need
copies removes that regression: Ackermann now has the same instruction
count and the same 38 static instructions as main. An earlier SQLite build
of `d89b928` also exposed duplicate sibling-edge reload definitions;
`e076bda` fixes that verifier failure by sharing their actual representative.

Artifacts are in `build/shrink-wrap/loop-policy-refined.{json,html}` and
`build/shrink-wrap/bench-sqlite/loop-policy-refined/{main,wip}` in this
worktree. The latter contains each assembly file and its Callgrind profile
and annotated disassembly. The initial selection run is recorded in
`build/shrink-wrap/loop-policy-picked.{json,html}`, and its timed Ackermann
check in `build/regalloc-boundaries/ack-loop-entry.json`.

## 2026-10-07: preservation copies below frame-free prefixes

Measured `2da58c2` (the implementation before amending this report) against
main `d48af04`, using separate worktree configurations and Callgrind `Ir`.
Both checkouts compile the same IR. Runs use `--callgrind -e '' --offsets 1`;
no cycle claims are made while other agents are active. Artifacts are under
`build/shrink-wrap/bench{,-sqlite}/final` in the `llparse_codex_2` worktree.

The driver command is `uv run python scripts/bench.py <benchmarks>
-c main=llpc:/home/matze/dev/llparse
-c wip=llpc:/home/matze/dev/llparse_codex_2 --callgrind -e '' --offsets 1`,
with a local `--state` and `--json`. SQLite's generated inputs require Tcl;
its successful run adds the installed Tcl `bin` directory to `PATH`.

| Benchmark | Main Ir | Changed Ir | Change |
|---|---:|---:|---:|
| SQLite | 15,610,934,325 | 15,511,219,089 | -0.64% |
| Olden/treeadd | 1,170,494,626 | 1,145,328,787 | -2.15% |
| Shootout/fib2 | 9,693,456,326 | 9,693,456,326 | unchanged |
| Shootout/sieve | 19,071,507,109 | 19,071,507,123 | +14 (library variation) |
| BitBench/drop3 | 2,095,214,280 | 2,095,214,280 | unchanged |

All five benchmarks pass their reference-output checks. SQLite's static
instruction count grows from 151,225 to 151,664, while stack accesses fall
from 25,600 to 25,404. Treeadd falls from 98 to 97 static instructions and
from five to two stack accesses.

`sqlite3VdbeCursorMoveto` executes only its fast path in this workload, for
9,473,938 calls. Its fast path falls from nine instructions to four: XOR,
CMP, branch, RET. Its exclusive Ir falls from 85,265,442 to 37,895,752,
saving exactly 47,369,690 instructions. `sqlite3BtreeParseCellPtr` also
improves, from 843,341,440 to 800,393,013 Ir. Some allocation tradeoffs remain:
`sqlite3VdbeRecordCompare` adds 5,228,164 Ir and `moveToChild` adds 5,180,295;
SQLite's net reduction is 99,715,236 Ir. Treeadd's net reduction is
25,165,839 Ir; `TreeAdd` itself saves 20,971,520, and `TreeAlloc` accounts
for nearly all of the remainder.

The sieve assembly is byte-identical and the annotated executable
instruction totals agree. The fourteen-instruction difference is outside
the executable, in runtime/library code.

The final change retains the original frequency threshold for which fixed
values qualify for preservation; only copy placement changes. An initial
variant also priced eligibility at the delayed copy block. That enabled new
rare-clobber cases and regressed `sqlite3BtreeDataFetch` and `patternCompare`;
retaining the original threshold restores their baseline assembly.

The cursor reproducer previously copied the incoming pointer from RDI to RBX
at entry. Saving the caller's RBX there and reloading it at the shared return
made those blocks frame users, pinning both the push and the local stack
allocation. Delaying the flexible copy until the slow block moves its spill
and reload to that region; existing frame shrink-wrapping then suffices.

A scan of the suite's annotated assembly also found the same entry-copy
shape in Olden/treeadd's `TreeAdd`. In SQLite, `sqlite3_malloc` now rejects
nonpositive sizes before setting up a frame. Remaining hot entry pushes have
other constraints: `sqlite3PagerUnref` loads a new value into RBX before its
first branch; `sqlite3VdbeMemDynamicify` has argument uses after paths rejoin.
These need more general lifetime splitting/placement than one flexible copy.

The slow-path `movl` plus `testl` is a separate missed fold: two generic
comparisons initially use the loaded value, preventing single-use load
folding. Later flag sharing merges them into one TEST, without revisiting
memory folding. This change leaves that opportunity alone. The zero return
value still materializes before the entry comparison, which has the same
fast-path instruction count as materializing it on the return edge.

## 2026-10-07: widened conditions, recomputed zeros

On `claude_2` (`452752a` to `4b04093`) against main `dd4e4e1`, static counts
and callgrind instruction counts. Widening `setcc` results before
allocation (`452752a`) left sqlite3 91 instructions and the default set 31
instructions larger: the allocator copied the zero to the register of the
tied result. Recomputing values as cheap as a move instead of copying them
turns that around:

- **Default set**: 343717 instructions against 344703 (-986), smaller in 106
  of 132 programs and larger in none; 11 fewer stack accesses. Callgrind
  total unchanged; `Shootout/fib2` and `Shootout-C++/fibo` 0.97.
- **MultiSource** (instructions, main to now; callgrind ratio):

  | program | main | now | Ir |
  |---|---|---|---|
  | sqlite3 | 151974 | 151225 | 0.99 |
  | Adobe simple_types_constant_folding | 110233 | 109962 | 1.00 |
  | siod | 35303 | 35172 | 1.00 |
  | spiff | 6217 | 6196 | 1.00 |
  | bison | 28059 | 27942 | 1.00 |
  | bc | 17426 | 17388 | 1.00 |

- Widening also results read in other blocks came out within one
  instruction on the default set and 10 instructions larger on these six,
  so `widen_setcc()` keeps to results read in their own block.

## 2026-10-07: needless sign and zero extensions

On `claude_2` against main `8cb015b`: narrow signed division by its own
magic number, extensions taking their loads (`extend_loads`) and folding
into each other, and small switches compared cluster by cluster on a
zero-extended selector. Callgrind instruction counts (main / branch / llc):
siod 13.1G / 12.8G (0.98) / 13.1G, bc 2.35G / 2.33G (0.99) / 2.29G, spiff
11.0G / 10.9G / 10.9G, bison 7.21M / 7.20M / 7.12M, sqlite3 15.8G both
(llc 15.2G), simple_types_constant_folding 3.31G / 3.30G (llc's AVX code
does not run under valgrind).

Static sign/zero extensions (`movs*`, `movslq` / `movz*`; main / branch /
llc): sqlite3 2316/4261, 2171/4349, 2447/3079; simple_types 1561/4241,
1118/4229, 609/159; siod 390/493, 129/726, 146/422; spiff 202/84, 189/84,
105/73; bison 981/1190, 975/1173, 681/413; bc 567/1056, 551/1052,
435/215. siod's selectors now zero-extend as they load. Outside vectorized
functions, which the scalar vector fallback expands lane by lane, the
programs' extension counts are about llc's; the remaining excess of
simple_types, bison and bc is in such functions.

## 2026-10-06: conditional block layout and shared address displacements

Baseline `efd7c8a` versus this commit's code. Keep ordinary triangle arms
inline, choose simple-diamond order without moving the sibling jump onto the
likely arm, and compact loops while preserving their selected fall-through
exit. Shared local integer offsets can fold into addresses, and allocated
zero moves can hoist before a local flags definition to become XOR.

Callgrind whole-process instruction counts, with native output checked against
the baseline. Inputs are the coordinating session's cached LLVM IR from
`~/llparse_bench_state/ll_files/ir`, copied into this worktree's
`build/layout-address/inputs`. Drop3 uses the suite's `input-file`; Ackermann
uses argument `12`; sieve, nsieve-bits and Richards use their defaults.
For huffbench, change the driver's buffer-size/count literals from 10,000,000
to 100,000 in the cached IR, leaving the compression/decompression functions
unchanged. No cycle timings were collected while other agents were active.

| Benchmark | Baseline instructions | This change | Change |
|---|---:|---:|---:|
| BitBench/drop3 | 2,138,268,466 | 2,095,214,266 | -2.01% |
| Shootout/sieve | 19,679,767,061 | 19,071,507,083 | -3.09% |
| BenchmarkGame/nsieve-bits | 2,521,479,782 | 2,521,479,782 | unchanged |
| Shootout/ackermann, 12 | 5,725,474,469 | 5,725,474,475 | unchanged |
| Misc/richards_benchmark | 4,034,928,613 | 4,034,928,627 | unchanged |
| CoyoteBench/huffbench, smaller buffer | 777,187,893 | 776,059,472 | -0.15% |

The tiny Ackermann/Richards differences are outside their repeated hot paths.
Drop3's static unconditional jumps fall from 21 to 14; its entry now zeroes
EAX with XOR before the compare. Sieve emits `cmpb $0, 1(%rax,%rcx)` before
the separate increment needed by other uses, and also folds the next offset.
Its static instruction count stays 77: the shared index computations execute
on fewer paths. Instruction counts do not establish the cycle-time effect of
the changed branch directions and code positions.

Reproducer, with those local input copies:

```sh
uv run python scripts/bench.py \
  build/layout-address/inputs/drop3.ll:input-file \
  build/layout-address/inputs/sieve.ll \
  build/layout-address/inputs/nsieve-bits.ll \
  build/layout-address/inputs/ackermann.ll:12 \
  build/layout-address/inputs/richards.ll \
  build/layout-address/inputs/huffbench-small.ll \
  -c main=llpc:/home/matze/dev/llparse \
  -c wip=llpc:/home/matze/dev/llparse_codex_2 \
  --state build/layout-address/state --callgrind -e '' --offsets 1 -j 2 \
  --json build/layout-address/comparison-final.json
```

## 2026-10-06: demanded low bits of products, result extensions, tail calls

On `claude_2` against main `efd7c8a`, callgrind instruction counts:
McCat/12-IOtest 1.05G, branch 1.04G (0.99), llc 973M; the default set
375G on both (every program 1.00). In iotest's `initarray` the loop goes
from 50 to 40 instructions (llc 35); llc also shares the quotients of
`(i+1..4) % 255` with that of `i % 255` through SCEV in LSR. `array()`
loads with `movzbl`. The fix for `tail call` arguments adds the two
`movsbl` the signext arguments of iotest's `add`/`min`/`max` calls need.
Most of iotest's remaining gap is `stepaddB`, `stepmaxB` and `stepminB`
(80.5M instructions each against 69.8M), which keep their argument in a
stack slot across the calls where llc uses a callee-saved register.

## 2026-10-06: group parallel tests by file

Baseline `94ebdaf`; this commit sets pytest's default distribution to `loadfile`.
The previous `load` scheduler spread tests from one module over several workers,
each rebuilding its module-scoped compiled libraries. File grouping keeps those
fixtures on one worker without removing test cases or changing compiler code.

Measured all 5,596 tests in `ir/tests test/unit`, with Python 3.14 and 16 workers
on the i5-1340P. Four sequential runs used `load`, `loadfile`, `loadfile`, `load`;
each ran `uv run pytest -q -n auto --dist=MODE ir/tests test/unit`, plus a temporary
plugin counting module-fixture setups. Wall time includes process startup and
collection; CPU time sums user and system time across the process tree.

| Scheduler | Wall seconds, two runs | CPU seconds, two runs |
|---|---:|---:|
| `load` | 60.56, 58.79 | 554.70, 564.98 |
| `loadfile` | 48.85, 46.43 | 425.26, 423.18 |

Mean wall time falls from 59.67 to 47.64 seconds (20.2%); CPU time falls 24.2%.
In the first pair, module-fixture setups fall from 74 to 39: min/max library
builds drop from eight to one, and division-library builds from eleven to two
(one per compiler parameter). Machine load from another checkout's test run
varied, so these are approximate developer-workflow timings, not isolated
compiler benchmarks. The reduced fixture count confirms the avoided work.

All four unit runs pass, as does the full suite with the new default: 6,090
passed, 14 skipped. The driver, profiling plugin, per-worker fixture records,
and logs are in `build/test-scheduling-bench/`, with totals in `results.json`.
The longest remaining unit cases exercise compiler command-line subprocesses;
file grouping does not eliminate their startup and compilation costs.

## 2026-10-06: unified SSA value compilation time

Baseline `905e640`, unified `Value` / `ValueProducer` implementation in this commit.
This measures compiler execution only: parsing LLVM IR through assembly emission
with the usual per-pass verification, writing assembly to `/dev/null`.

An ad-hoc driver calls `cg_test._main()` in separate persistent Python 3.14
processes for the two checkouts. Imports are outside the timed interval; each
call reparses the input. Both processes use the same virtual environment and
generated tables, `PYTHONHASHSEED=0`, and CPU 10 (an efficiency core without an
SMT sibling on the i5-1340P). Each input gets two warmups per version, then nine
alternating before/after pairs. Full GC runs before, outside each timed sample.
The unit/prysk suite had finished before measurement started. These are warm
compiler timings, not cold process-startup measurements.

CPU seconds, medians of nine samples; negative changes mean faster:

| Input | Before (s) | After (s) | Change | Paired change range |
|---|---:|---:|---:|---:|
| nsieve | 0.1951 | 0.1945 | -0.33% | -2.38% to +2.33% |
| Richards | 1.4251 | 1.4319 | +0.48% | -0.49% to +1.08% |
| huffbench | 2.9466 | 2.9307 | -0.54% | -1.96% to +0.64% |
| stepanov_vector | 26.0647 | 26.1350 | +0.27% | +0.09% to +0.52% |
| AES | 4.9489 | 4.9786 | +0.60% | -0.22% to +0.97% |

The result is a wash, with no observed compiler-performance regression on
these workloads. All five median changes are within 0.6%, and wall-time
changes agree closely.

The input files are `test/inputs/nsieve.ll` and cached llvm-test-suite IR for Richards,
huffbench, Adobe-C++ stepanov_vector, and MiBench security-rijndael's `aes.c`.
`build/value-producer-bench/results.json` records every CPU/wall-time and peak-RSS
sample, input paths and SHA-256 hashes. The driver, worker, environment details,
and this table generator are in the same directory. The baseline was a detached
worktree of `905e640`, with `.venv`, `x86/gen`, and `asm2mir/gen` linked to this
checkout; the driver's `BASE` path identifies where to recreate it.

Object sizes from `sys.getsizeof()` are unchanged for arguments/results (64
bytes each) and operations (72 bytes). A block grows from 80 to 88 bytes for
its opcode field. These shallow sizes exclude referenced containers. Peak RSS
includes imports and allocator high-water marks and varies between processes;
it does not establish a memory saving from unifying the value classes.

## 2026-10-05: widened condition results and call-crossing phi copies

Baseline main `9702c49`, combined code `51f9ae4`, on `llparse_codex_2`.
`173691e` replaces suitable SETCC/MOVZX pairs with a register zero before
its flag producer and a low-byte SETCC into that register. `ff7bf0a` avoids
renaming through a coalesced copy. `51f9ae4` uses cross-phi call-clobber
preferences for instruction results, as already done for block arguments.
Richards' packet pointer loads directly into R15, removing its RDI-to-R15
edge copy without changing its stack accesses or saved-register set.

```sh
.venv/bin/python scripts/bench.py Misc/richards_benchmark \
  MultiSource/Applications/sqlite3 Misc/salsa20 \
  MultiSource/Benchmarks/BitBench/drop3 BenchmarkGame/nsieve-bits Shootout/sieve \
  -c main=llpc:/home/matze/dev/llparse \
  -c wip=llpc:/home/matze/dev/llparse_codex_2 \
  --cpu 1 --offsets 4 --remeasure-perf \
  --work-name codex2-setcc-copy \
  --json build/setcc-quality/final-results.json
```

All six reference-output checks passed. The median of three repetitions at
each position, averaged over four positions for layout-sensitive programs
(and one for salsa20), gave these ratios to main:

| Program | Cycles | Instructions | Static instructions, main → combined |
|---|---:|---:|---:|
| Richards | 0.995 | 0.995 | 716 → 715 |
| sqlite3 | 1.003 | 0.987 | 155,047 → 154,098 |
| salsa20 | 1.001 | 1.000 | 298 → 297 |
| drop3 | 1.002 | 1.001 | 368 → 368 |
| nsieve-bits | 1.003 | 0.999 | 188 → 188 |
| sieve | 1.004 | 1.000 | 77 → 77 |

These do not establish a performance-core cycle improvement. Richards' main
sample, both nsieve samples, and sieve's combined sample were flagged for
sibling activity; the last reached 68%. SQLite's unflagged code-position
spreads were about 1% for main and 2% for the combined version. Salsa20's hot
routine, and the drop3/nsieve/sieve loops, do not change. Salsa20 loses a setup
copy. The setcc-only run (`173691e`, `codex2-setcc`, same programs and CPU)
was also essentially flat: Richards 0.997 and SQLite 1.011 cycles/main, with
unchanged static instruction totals. XOR replaces MOVZX one-for-one.

Across SQLite, adjacent SETCC/MOVZX pairs fall from 610 to 89. In
`sqlite3VdbeExec`, they fall from 30 to 8; its static instructions fall from
5,340 to 5,260 and literal `(%rsp)` accesses from 774 to 752. The allocator
preference does trade spills in other functions: whole-program `(%rsp)`
accesses rise from 25,251 to 25,592, while unconditional jumps fall from
8,256 to 8,217. Richards stays at 60 stack accesses and salsa20 at 29.

A supplemental Richards measurement reused the already checked binaries in
`codex2-setcc-copy`, calling `scripts/bench.py`'s `perf_stat()` directly so
another session could keep using the shared benchmark runner. CPU 10 is an
efficiency core with no SMT sibling. Main and combined alternated at each of
0/16/32/48-byte offsets, with the median of five repetitions at each offset:

| Richards, CPU 10 | Main | Combined | Combined/main |
|---|---:|---:|---:|
| Cycles | 1.702G | 1.637G | 0.962 |
| Instructions | 4.060G | 4.035G | 0.994 |
| Branch misses | 8.570M | 8.621M | 1.006 |

This is a 3.8% cycle reduction on that efficiency core, not evidence for the
same gain on a performance core. Reproduction script and raw samples are
`build/setcc-quality/remeasure-richards.py` and `richards-cpu10.json` alongside
`final-results.json`; the six-program assembly is under
`~/llparse_bench_state/codex2-setcc-copy/{main,wip}/`.

## 2026-10-05: early constant CSE exposes Richards bit tests

Baseline main `d52f422`, code `bd4f07c`, on `llparse_codex_2`. The generic
constant CSE pass shares scalar constants and global references before switch
lowering. Richards' cases 0 and 1 previously passed separate definitions of
the same null pointer to a block argument, making the planner count four
transfers. Sharing those definitions exposes three destinations: `schedule()`
now uses a range check and two bit tests with masks 244 and 3. The switch
planner itself is unchanged. Generic MIR operations in `schedule()` fall
from 96 to 87 after constant CSE.

```sh
.venv/bin/python scripts/bench.py Misc/richards_benchmark \
  -c main=llpc:/home/matze/dev/llparse \
  -c wip=llpc:/home/matze/dev/llparse_codex_2 \
  --cpu 1 --offsets 4 -r 5 --remeasure-perf \
  --work-name codex2-constant-cse-cpu1 \
  --json build/switch-quality/results-cpu1.json
```

The output check passed. These are means across four code positions, using
the median of five runs at each position:

| Richards counter | main | CSE | CSE/main |
|---|---:|---:|---:|
| cycles | 1.599G | 1.521G | 0.951 |
| instructions | 4.157G | 4.062G | 0.977 |
| branch misses | 7.625M | 7.125M | 0.934 |

Static whole-program counts are 715 to 716 instructions, with 31 jumps and
60 rsp-relative accesses unchanged. The CPU 1 run stayed below the tool's
sibling-activity warning threshold (maximum 4.5% activity); the machine still
had other work. An initial CPU 7 run with three repetitions at each of four
positions also measured 0.95 cycles, but was flagged for sibling activity up
to 7%. Its results are in `build/switch-quality/results.json`.

The remaining `schedule()` differences include `setne` followed by `movzbl`
(the selector's boolean widening), and a packet-pointer copy into a saved
register for the path through tracing calls. These are separate selection
and allocation opportunities; this change only adds early constant CSE.

## 2026-10-05: remaining cmovs: dependent groups, bounds by 0 or 1

On `claude_2` against main `ccef35b`, 4 positions, CPU 7: sqlite3,
functionobjects and richards 1.00 in cycles and instructions. cmov counts
(main / branch / llc): sqlite3 1235 / 1217 / 878, bigfib 13 / 9 / 9. The
remaining sqlite3 gap is vector code: `sqlite3HexToBlob` (224 against 0),
`sqlite3ValueFromExpr` (65) and the vectorized bitmask loop of
`sqlite3WhereBegin` (20), whose vector selects are scalarized. Apart from
those, llc's tail merging accounts for one in richards' `idlefn`, and two
groups of `balance_nonroot`'s minimum search stay just under the
conversion threshold of our latency approximation.

## 2026-10-05: selects of two constants

Baseline main `9f42183`, change `88524e1` (isel/constant_selects.py, x86
adc/sbb with a constant base, `neg`) on `claude_2`, averaged over 4
positions on CPU 7. On the default set every program stays within noise of
main (1.00) except Dhrystone/dry 0.98 and Shootout-C++/heapsort 0.99;
sqlite3, functionobjects and richards 1.00. sqlite3's cmovs go from 1410 to
1235 (llc 878): its constant selects are not hot. Of the remaining gap, 354
cmovs are the vectorized loops of `sqlite3HexToBlob` and
`sqlite3ValueFromExpr`, whose `<32 x i1>` selects vector legalization
scalarizes; llc keeps them as vector code. bigfib keeps 13 (llc 9): its
extra ones are `max`/`min` of variables, not of constants.

## 2026-10-05: cmov conversion

Baseline main `9702c49`, change `e05d18e` (x86/cmov_conversion.py) on
`claude_2`, averaged over 4 positions on CPU 7, against main and llc:

| program | main | branch | llc |
|---|---|---|---|
| Adobe-C++/functionobjects cycles | 8.84G | 0.99 | 0.96 |
| sqlite3 cycles | 4.86G | 1.01 | 0.88 |
| Misc/richards_benchmark cycles | 1.52G | 1.00 | 1.01 |

Static cmov counts (main / branch / llc): functionobjects 26 / 3 / 3,
sqlite3 1418 / 1410 / 878, bigfib 13 / 13 / 9, richards 14 / 14 / 13. The
pass reaches llc's count where llc's own conversion is the difference
(functionobjects' heap sifts), but sqlite3's and bigfib's extra cmovs are
outside innermost loops: about 600 of sqlite3's select a constant just
materialized, against about 245 of llc's, which selection of constant
selects would address, not conversion.

## 2026-10-04: constant folding, masked shifts, LEA forms of shl/or/mul

Baseline main `593907f`, final code `0466a17`, on `claude_2`. The changes are
`f087397` (immediate stores for memcpy from constant globals), `c8901d6`
(folding casts of constants), `cd7ea80` (masked right shifts into address
scales and 32-bit shifts), `fea0a16` (`shl` by 1-3 as LEA), `4b339a6`
(`or disjoint` as `add`), `cb4bdd7` (no register-less LEA) and `f47529e`
(multiplications split into 3/5/9 and shifts). Averaged over positions,
CPU 7, against main and llc:

| program | main | branch | llc |
|---|---|---|---|
| Shootout/heapsort cycles | 7.21G | 0.96 | 0.93 |
| Shootout-C++/heapsort cycles | 7.16G | 0.92 | 0.83 |
| heapsort instructions (both) | 4.08G | 0.91 | 0.92 |
| VersaBench/ecbdes cycles | 5.03G | 0.91 | 0.94 |
| VersaBench/ecbdes instructions | 12.4G | 0.94 | 0.94 |
| BenchmarkGame/nsieve-bits cycles | 1.22G | 0.99 | 0.92 |
| BitBench/drop3 cycles | 432M | 0.98 | 0.91 |
| sqlite3, salsa20, PathFinder, richards, functionobjects | | 1.00-1.01 | |

ecbdes gains from the masked shifts: DES's S-box indices `(x >> 2) & 63`
scaled by 8 become `x & 252` scaled by 2, and `(x >> 26) & 63` one `shrl`.
heapsort gains from `lea (%r,%r)` for `2 * i` and `lea 1(...)` for its
`or disjoint` sibling index. sqlite3 went from 7906 `imul` to 734 (llc:
522) without a measurable change in cycles. strcat, timed nowhere, stores
"hello\n" as two immediates like llc.

`or disjoint` alone, against the same branch with it reverted, with 8
positions and 5 runs each: heapsort 0.98 and 0.97, nsieve-bits 0.97, drop3
1.00 cycles. drop3 executes 3% more instructions with it: the untied LEAs
change register choices, and the allocator then fails to coalesce some
`add $3` (`leal 3(%rsi), %eax; movq %rax, %rsi`).

## 2026-10-04: edge copies and call-crossing register values

Baseline `1345507`, final code `0e7be6b`, on `llparse_codex_2`. The changes
are `f892142` (scratch registers before swaps), `529e1b0` (call-survival
preferences through phi edges), and `0e7be6b` (flexible copies of fixed values
that cross clobbers and block boundaries, plus removal of whole-register
self-copies). These use the default allocator.

The final comparison ran:

```sh
.venv/bin/python scripts/bench.py \
  Shootout/heapsort Shootout-C++/heapsort Shootout/strcat@30000000 \
  BenchmarkGame/nsieve-bits Misc-C++/stepanov_v1p2 \
  Misc-C++/bigfib@th_75000 Shootout-C++/lists \
  -c main=llpc:/home/matze/dev/llparse \
  -c wip=llpc:/home/matze/dev/llparse_codex_2 \
  --cpu 3 --offsets 4 --work-name codex2-copy-cpu3 \
  --json build/copy-quality/results.json
```

All fourteen program/configuration pairs passed their output checks. The
artifacts are in `~/llparse_bench_state/codex2-copy-cpu3/`; the checkout's
`build/copy-quality/bench.log` and `results.json` retain the final report.
Three repetitions per offset, with four offsets for layout-sensitive cases.

| Program | Static instructions, main → branch | Explicit rsp accesses, main → branch |
|---|---:|---:|
| Shootout/heapsort | 228 → 232 | 0 → 0 |
| Shootout-C++/heapsort | 228 → 232 | 0 → 0 |
| Shootout/strcat@30000000 | 101 → 96 | 14 → 10 |
| BenchmarkGame/nsieve-bits | 205 → 202 | 2 → 0 |
| Misc-C++/stepanov_v1p2 | 1300 → 1229 | 251 → 100 |
| Misc-C++/bigfib@th_75000 | 2280 → 2245 | 507 → 415 |
| Shootout-C++/lists | 345 → 343 | 87 → 87 |

Heapsort's inner register permutation uses three ordinary moves in place of
`xchg`, allowing hardware move elimination. Retired instructions rise about
8%. The isolated scratch-register change `f892142`, measured with one offset
and three repetitions on CPU 7, reduced cycles from 6.76G to 6.37G for C and
6.81G to 6.35G for C++ (ratios 0.94 and 0.93). This is a single-position
result, not a robust final speedup claim.

Later four-offset measurements were inconsistent. CPU 5 reported final-code
precursor ratios 1.07 for C heapsort and 0.93 for C++; the final CPU 3 run
reported 0.81 and 0.93, with sibling-thread interference on both C
configurations and the C++ baseline. Seven of the fourteen final results
were flagged for interference, up to an entire run, while another checkout
was running tests. These cycle ratios should not be used to claim a gain.
Other final cycle ratios were about 0.99–1.01. A quiet-machine rerun is still
needed to establish the runtime effect of the complete series.

Strcat's repeated caller-to-callee-saved transfers disappear: the loop values
start in surviving registers. Retired instructions fall from about 1.12G to
968M (ratio 0.87), though libc dominates its runtime. Nsieve-bits keeps the
malloc result across memset without an explicit stack store/reload. Stepanov
keeps incoming pointers across its clock calls rather than spilling and
reloading them. Its explicit rsp accesses fall 60%; bigfib's fall 18%.
Those static improvements do not establish proportional runtime gains.

Lists' stack-access count is unchanged in the final version. The final
fixed-value split excludes rare clobbers to avoid unconditional preservation
costs; an earlier unrestricted version had slightly fewer static accesses
in lists and bigfib. Conditional callee-save slots remain intentional, and
these changes do not solve every local pressure spill or invoke-result
lifetime.

Validation: `bash scripts/lint.sh` passed, and
`bash scripts/test.sh --dist=worksteal` passed with 5,977 tests and 14 skips.
The changed assembly expectations were regenerated with prysk and reviewed.

## 2026-10-04: 27 former vector fmuladd blockers added to the benchmark list

The original inventory measured `d544e93`, before the element-wise intrinsic
scalarization in `ef87a94` and masked-memory/reduction support in `7572608`.
Its 31 first failures on vector `llvm.fmuladd` do not describe current main.
The follow-up from `llparse_claude_2` checked all 31 with this harness,
`--no-run --core any`, llpc and llc, and `suite_settings` for SingleSource.
On `012662c`, 25 already build and pass the suite reference; on `3741922`,
27 pass, with llc passing all 31. This configuration update uses that
agent's reported whole-program results.

The additional two passes require scalar fallback when a split value reaches
an operation without a piece form (`mafft`, `73ee35f`) and retaining the pointer
base at the strength-reduction splitting depth limit (`McCat/05-eks`,
`3741922`). Main contains the equivalent fixes as `1bef656` and `8411f8e`.
The latter was exposed by the enclosing-loop row addresses in eks; it is not
an fmuladd lowering fix.

`scripts/benchmarks.toml` gains all 27 missing passing programs: 12 SingleSource
and 15 MultiSource. They are `timed = false`; all 12 SingleSource entries use
`suite_settings = true`. The four remaining programs stay excluded:

| Program | Remaining blocker |
|---|---|
| DOE-ProxyApps-C/SimpleMOC | `llvm.stackrestore` |
| DOE-ProxyApps-C/miniGMG | scalar `llvm.is.fpclass.f64` |
| FreeBench/pifft | `llvm.scmp` |
| DOE-ProxyApps-C++/PENNANT | undefined `InputFile` symbol at link |

The follow-up results recorded all 31 programs and both backend revisions.
The original full inventory remains a snapshot of its measured revision; this
partial recheck does not establish the current status of its other failures or
unresolved timeouts.


## 2026-10-04: the fmuladd inventory's 31 programs on `3741922`

codex_3's inventory of programs outside `scripts/benchmarks.toml` (built on
`d544e93`) lists 31 whose first blocker was "Cannot scalarize vector call
llvm.fmuladd.*". `d544e93` predates `ef87a94`, which scalarizes those
calls per lane, so on `012662c` (main) 25 of them already build and match
their reference output. `73ee35f` adds a scalar fallback for split values
reaching other operations (mafft), and `3741922` fixes a strength
reduction miscompile that McCat/05-eks then exposed.

Checked with codex_3's `scripts/bench.py --no-run --core any` and a set
file listing the 31 (`suite_settings` for the SingleSource ones, as the
inventory used), `-c llpc:<checkout> -c llc`; llc passes all 31.

| | `012662c` | `3741922` |
|---|---:|---:|
| build and match the reference | 25 | 27 |

- Now passing as well: McCat/05-eks (strength reduction lost the row
  pointer of an address recurring in three enclosing loops: wrong output)
  and mafft/pairlocalalign ("Cannot legalize vector operation I_FPTrunc").
- Still blocked, by other gaps: DOE-ProxyApps-C/SimpleMOC
  (`llvm.stackrestore`), DOE-ProxyApps-C/miniGMG (scalar
  `llvm.is.fpclass.f64`), FreeBench/pifft (`llvm.scmp`), and
  DOE-ProxyApps-C++/PENNANT, which builds but fails to link (an undefined
  `InputFile` symbol).
- The 120 programs of `scripts/benchmarks.toml` keep their instruction
  counts under callgrind against `012662c` (total -99, noise); sqlite3's
  setup needs `tclsh`, which this machine lacks, for both builds.

## 2026-10-04: booleans read only as bytes (PathFinder)

Implementation: `e363713` on `98828a7` (doc/x86_isel.md, "Booleans read as
bytes"). A comparison whose readers look at its low byte alone needs no
`movzx` after its `setcc`; and/or/xor of such booleans are byte operations,
and a branch or select on one reuses its flags.

`scripts/bench.py --code-size all --callgrind -e '' -r 1` over the 120
programs and variants of `scripts/benchmarks.toml`, against a clean
checkout of `98828a7`. All match their reference output but sqlite3, whose
setup needs `tclsh`, which this machine lacks, for both builds.
PathFinder's IR SHA-256, as bench.py records it:
`a3a5c58cfeee6cb99acbe21474c717a35488e0dd370ea9711d03adbc97e4552e`; llc
from a separate run of `-c llpc -c llc` on the same IR.

| | `98828a7` | this change | llc |
|---|---:|---:|---:|
| `DOE-ProxyApps-C/Pathfinder/PathFinder` | 12,778,204,801 | 12,350,251,331 | 11,757,484,775 |
| `Fhourstones-3.1/fhourstones3.1` | 4,196,752,869 | 4,176,469,624 | |
| `Rodinia/pathfinder` | 2,638,469,854 | 2,638,669,864 | |
| all 119 | 472,523,022,901 | 472,074,989,698 | |

- PathFinder: -427,953,470 (-3.3%), 42% of the gap to llc.
  `findNextLabel`, called 97.6M times, returns early unless four pointers
  are set: its entry is now four `test`/`setne` and three `andb`, the
  branch reading the last one's flags, where each byte was extended, the
  three `and`s were 32-bit and a `testb` followed.
- fhourstones: -20,283,245; not examined in detail.
- Rodinia/pathfinder: +200,010 (+0.008%). Its kernel's vectorizer check,
  an `or` of two comparisons, is now byte logic, and the code around it
  is scheduled and assigned registers differently. Rodinia/backprop runs
  3,486 more. 100 programs are unchanged.

## 2026-10-04: retain pointer bases when bounding recurrence splitting

Implementation: `53d3e8d`, based on `8ec9914`. Rebuilding the inventory's
saved IR with `--check-regalloc` reproduced both SIGSEGVs: `matmult` in
VersaBench/bmm read from address zero, and `Maze3` in Ptrdist/yacr2 compared
a byte through the small offset `0x8d4` instead of the `horzPlane` allocation.

Both originate in `Registers._split_recurrence()` at its depth-three cutoff.
The method returned the unexpanded `Rec`, which contains only integer terms,
while its caller cleared the separately represented pointer base. The chosen
formula therefore lost `@a` in bmm and the loaded `horzPlane` pointer in yacr2.
The cutoff now returns that base as an explicit addend alongside the intact
integer recurrence. The depth bound and strength reduction remain enabled.

A four-level nested-loop reproducer passes with llc on its original IR but
SIGSEGVs with llc on the old strength-reduced IR, isolating the bug before
machine instruction selection. The new semantic reconstruction and native
runtime tests also fail on the original `8ec9914` checkout. They cover
argument, global and loaded bases, nonzero offsets, and nests above and below
the cutoff; runtime compilation enables register-allocation checking.

The saved inputs come from llvm-test-suite `4eee8855ad0dcf5683cb11822314401ea7ea1617`,
clang/llc 21.1.8, `clang -O3 -DNDEBUG -w -fomit-frame-pointer -march=native`
with hardening disabled. All seven yacr2 translation units and bmm were
rebuilt with `cg_test.py --check-regalloc`; fresh llc builds use `-O2
-relocation-model=pic`. Both backends pass the suite's official checks:

| Program / arguments | Before | Fixed llpc and llc |
|---|---|---|
| `MultiSource/Benchmarks/Ptrdist/yacr2 input2.in` | SIGSEGV | exit 0; `HashProgramOutput.sh` then `fpcmp-target` pass |
| `MultiSource/Benchmarks/VersaBench/bmm 1024 64` | SIGSEGV | exit 0; `fpcmp-target` passes |

yacr2's output hash is `7566cf9576352abefb6ef02a5da26058`; bmm prints
`final sum = 2455048192.000000`. A fresh source build through
`scripts/bench.py MultiSource/Benchmarks/Ptrdist/yacr2
MultiSource/Benchmarks/VersaBench/bmm -c llpc -c llc --no-run --core any
--state /tmp/llparse-codex2-runtime-bench` also passes all four official
checks. Its eight IR files are byte-identical to the inventory inputs. Benchmark IR hashes:
yacr2 `c67450caf48e6744baaed50d0d04bb858e760839c38518e822ab791ce682443c`;
bmm `c859f4486659483865407036b6d5e37c033c334a76aa6026b9f385c7c8b208e2`.

Validation: `bash scripts/lint.sh && bash scripts/test.sh`: **5,952 passed,
13 skipped**. The 24 new regression cases and the existing strength-reduction
and recurrence tests pass (63 focused cases total). No expected-output changes
were needed. There are no remaining blockers for these two runtime failures.

The inventory agent owns `scripts/benchmarks.toml`; these entries are ready
to add alongside its pending inventory update (neither exists in this checkout):

```toml
[[benchmark]]
path = "MultiSource/Benchmarks/Ptrdist/yacr2"
code_size = "medium"

[[benchmark]]
path = "MultiSource/Benchmarks/VersaBench/bmm"
code_size = "medium"
```

Local reproduction artifacts, GDB traces, per-TU SHA-256 hashes, checked
assembly and official-check results are in `/tmp/llparse-codex2-crashes/`.
The compact original and corrupted IR are `nested.ll` and `nested-bad.ll`;
`nested-driver.c` checks the values written. Saved inventory IR remains under
`/tmp/llparse-benchmark-inventory/programs/`. A copy of the compact evidence
and the final harness JSON is under `build/benchmarks/runtime-crashes/`
(not committed).

## 2026-10-04: prefer the accumulator over a constant-pool binary operand

Implementation: `b120526`, based on `98828a7`. Tracing all four `Proc0`
adds at `x86.isel.x86_select_instructions` showed that both the ordered
`Array2Glob+3320` load and the independent constant-pool load of `1.0`
passed `_match_load_address_operand()`. The accumulator had no intervening
barrier or dependency cycle. The selector simply tried the right-hand
constant first. This was not the FMA consumer-hoisting problem.

Scalar floating-point and packed binary selection now share a preference
for an ordered load over an independent load when either operand can be
folded into a commutative operation. Existing legality checks, including
state dependencies, single use, volatility and SSE alignment, are unchanged;
noncommutative operations retain their operand order. CSE and placement can
then share the constant and move its register load outside the loop.

Focused measurement: `python3 scripts/bench.py Dhrystone/fldry
-c before=llpc:/tmp/fldry-baseline-98828a7 -c after=llpc -c llc
--callgrind -r 1 --state /tmp/fldry-bench-state --work-name focused-after`.
Same `clang -O3 -march=native` IR for all three, llc `-O2`, CPU 7, one code
position. All pass the reference check. IR SHA-256:
`6815c52201cf261b140358c50fd7ab1cec7f51493e68d4913167ab81edc9c98e`.

| | llpc before | llpc after | llc |
|---|---:|---:|---:|
| Whole-program Callgrind Ir | 1,350,228,269 | 1,250,228,224 | 1,250,228,280 |
| Executable exclusive Ir | 1,350,000,108 | 1,250,000,108 | 1,250,000,105 |
| `Proc0` exclusive Ir | 1,350,000,052 | 1,250,000,052 | 1,250,000,049 |
| Static instructions / jumps / rsp references | 211 / 3 / 2 | 208 / 3 / 2 | 197 / 3 / 0 |

`Proc0` loses exactly 100,000,000 instructions: each of its four updates,
executed 25,000,000 times, becomes `vaddsd Array2Glob+3320(%rip), ...`
plus the store. One constant load in the preheader replaces one padding
NOP. Whole-program Ir falls 7.41%; the extra 45-instruction difference is
outside the executable. The hot-loop instruction gap to llc is closed.
Single perf samples were approximately 804M / 806M / 802M cycles, with
other work on the machine and llc flagged for sibling-thread activity.
These measurements establish an instruction-count reduction, not a cycle
speedup.

The default sweep uses the same three configurations with
`--callgrind -e '' --work-name default-after`, writing JSON and HTML.
All **72 programs pass for all three configurations**: 42 are profiled
and 30 receive reference-output checks without profiling. The 72 IR hashes
match the baseline run; assembly is byte-identical in 69 programs. Besides fldry, `CoyoteBench/almabench`
only swaps a two-instruction load/add sequence, while `Misc/flops` gains
four `vmovaps` copies around its final printing calls (each executes once;
static instructions 1,827 to 1,831). No other assembly changes.

Across the 42 profiled programs, **40 have identical executable Ir**;
fldry saves exactly 100,000,000 instructions. The remaining program is
`Misc/flops`, discussed below. Excluding it, executable totals are
334,741,627,366 before and 334,641,627,366 after. Small whole-process Ir
differences (at most 37 instructions) also occur in five programs with
identical executable counts and assembly; those differences are outside
the executable.

`Misc/flops` chooses its initial calibration-loop count using
`gettimeofday()` (`while (sa < TLimit)`, with `TLimit = 1.0` in the suite
source). Its measured totals vary even though that loop's assembly is
unchanged. The observed Ir decrease there is not attributed to this fix;
the four cold copies above are a small regression. The reference-only
almabench receives an output check but no dynamic instruction claim.

Validation: `bash scripts/lint.sh && bash scripts/test.sh`: **5,928 passed,
13 skipped**. The 71 new cases cover scalar/packed and SSE/AVX selection,
noncommutative ordering, shared/volatile/barrier rejection, vector alignment,
state threading, repeated updates and native scalar arithmetic execution.
The loop regression fails on the baseline. No expected-output updates
were needed.

Local artifacts (not committed):
`build/benchmarks/2026-10-04-fldry-{focused,default}.{json,html}` and
`build/benchmarks/fldry-analysis/` contain reports and the selector trace.
Raw profiles and annotated assembly are under
`/tmp/fldry-bench-state/{focused-after,default-after}/{before,after,llc}/`.

## 2026-10-04: constants added to GEP indices go into the displacement (life)

Implementation: `14962a0` on `cd37a22` (doc/isel.md, "GEP preparation").
A constant added to a GEP index joins the GEP's constant offset where the
add has `nsw` or the index already has the address width, as LLVM's
SeparateConstOffsetFromGEP does, and address matching puts it in the
displacement.

`scripts/bench.py --code-size all --callgrind -e '' -r 1` over the 120
programs and variants of `scripts/benchmarks.toml`, against a clean
checkout of `cd37a22`. All match their reference output but sqlite3, whose
setup needs `tclsh`, which this machine lacks, for both builds.
Prolangs-C++/life's IR SHA-256, as bench.py records it:
`c6764966e85849be8e650ada5fac464be5d347f216f7d1e1cfef413d2aed26f3`; llc
from a separate run of `-c llpc -c llc` on the same IR.

| | `cd37a22` | this change | llc |
|---|---:|---:|---:|
| `MultiSource/Benchmarks/Prolangs-C++/life` | 5,462,302,191 | 5,115,742,191 | 4,967,051,377 |
| all 119 | 473,451,614,728 | 473,105,054,742 | |

- life: -346,560,000 (-6.3%), 70% of the gap to llc. `living::sums`
  reads the eight neighbours `grid[row + dr][col + dc]` of a cell, 14.4M
  times: an index with a constant took a load, a `dec` or `inc` and a
  `movslq`, now one `movslq` from memory, the constant going into a
  displacement such as -328. Among the remaining differences, the same
  function keeps its three parameters in stack slots across its eight
  indirect calls, reloading them for each neighbour, where llc keeps them
  in callee-saved registers.
- No other program changes its instruction count.

## 2026-10-04: keep loop-alignment padding off frequent fallthroughs

Implementation: `2803e77`, based on `cd37a22`. Tracing the real
`FindMaxGpAndSwap` MIR at `scheduler.block_layout.layout_blocks` showed
that the alignment heuristic already used edge frequencies, not edge
counts. Its relative test nevertheless admitted hot nested-loop entries:
`bb9 -> bb12` had estimated fallthrough frequency 15.125 and target
frequency 166.375 visits per function entry; `bb12 -> bb14` had 83.1875
and 915.0625 respectively. Both fallthroughs were below the 20% threshold,
although each repeated many times per call. The fix also requires at most
one estimated fallthrough visit per function entry. One-time loop entries
and jump-only entries remain eligible; block order is unchanged.

Focused measurement: `python3 scripts/bench.py
MultiSource/Benchmarks/Ptrdist/ks -c llpc -c llc --callgrind -r 1`,
`clang -O3 -march=native`, llc `-O2`, one code position, CPU 7. Before uses
a clean detached `cd37a22` snapshot with `-c before=llpc:PATH` and
`--state /tmp/ks-bench-state --work-name before`; after uses the committed
fix with `--state /tmp/ks-focused-state --work-name after`. Both revisions
and llc pass the reference check. Input IR SHA-256 is identical:
`431c56e0af555c4e9e8d3160932ba4d55211ddff2af99984c1c9a49b76471104`.

| | llpc before | llpc after | llc |
|---|---:|---:|---:|
| Whole-program Callgrind Ir | 4,785,509,130 | 4,439,233,250 | 4,396,834,246 |
| `FindMaxGpAndSwap` exclusive Ir | 4,776,977,184 | 4,430,871,732 | 4,388,380,803 |
| Executed NOPs in `FindMaxGpAndSwap` | 346,118,952 | 13,500 | 0 |
| Static instructions / jumps / rsp references | 1,526 / 55 / 142 | 1,526 / 55 / 142 | 1,311 / 62 / 34 |

Whole-program Ir falls by exactly 346,275,880 instructions (7.24%),
closing 89.09% of the gap; llpc remains 0.96% above llc. The executable
instruction counts give the same delta. The hot bucket-loop padding
(two NOPs executed 137,446,368 times each) disappears, as does the
padding on the surrounding loop entry. The remaining 13,500 NOP visits
in this function are at ordinary outer-loop entries. Static counts do
not include assembler-generated padding. Assembly differs only by
removed `.p2align` directives. Single perf samples were not averaged over
code positions and shared the machine with other work, so these results
establish an instruction-count reduction, not a cycle-speed improvement.

A follow-up timing run used `--offsets 4 --all-offsets -r 3
--remeasure-perf` with the same three configurations. Mean cycles were
1,352,969,475 before, 1,224,540,296 after, and 1,294,341,135 for llc.
All three configurations were flagged for sibling-thread activity (up to
7% of a run), and code-position spread was substantial, so this is
suggestive rather than a reliable cycle-speed result.

The full sweep used `scripts/bench.py --code-size all --callgrind -e ''
-j 8 -c before=llpc:/tmp/ks-baseline-cd37a22 -c after=llpc -c llc
--state /tmp/ks-bench-state --work-name full-after`. Tcl 8.6.16 from the
Nix store was added to PATH for SQLite's generated input. All **120
programs pass for all three configurations**, including SQLite; 65 are
profiled and 55 receive reference-output checks without profiling. The
119 IR hashes available from the earlier sweep match; the final sweep
compiles identical IR for all configurations, including SQLite.

Across the 65 profiled programs, annotated executable instruction counts
fall in **23**, stay identical in **42**, and increase in **none**. All
deltas equal the change in executed NOPs (including `xchg %ax,%ax`
padding), saving 582,144,760 executable instructions in total. Assembly
is byte-identical in 80 of 120 programs; the other 40 differ only by
removed alignment directives. Static instruction, jump and rsp-reference
counts remain identical for all 120.

Largest additional whole-program Ir reductions in the full sweep:

| Benchmark | Before | After |
|---|---:|---:|
| `Shootout/sieve` | 20,187,726,984 | 20,044,926,984 |
| `BenchmarkGame/n-body` | 2,250,229,679 | 2,215,229,679 |
| `Adobe-C++/functionobjects` | 8,218,649,985 | 8,196,597,918 |
| `MultiSource/Benchmarks/Olden/bisort` | 1,279,816,922 | 1,266,562,235 |
| `MultiSource/Benchmarks/BitBench/five11` | 9,751,407,675 | 9,739,057,661 |

Whole-program counters, which include shared libraries, fall in 24
programs, stay equal in 36, and rise slightly in five: `Misc/flops`
(+577), `FreeBench/mason`, `McCat/12-IOtest/iotest`, and
`MiBench/telecomm-CRC32` (+14 each), and `VersaBench/ecbdes` (+28).
The latter four have identical executable instruction counts; flops
executes 27 fewer instructions. These small increases are library
variation. Likewise, full-sweep ks is 4,785,509,130 -> 4,439,233,264,
14 instructions above the focused after measurement, with exactly the
same 346,275,880 executable-instruction saving.

The ignored local report and raw data are
`build/benchmarks/2026-10-04-alignment-full.html` and the adjacent `.json`.
They identify both compiler commits and contain all 360 results; the HTML
shows Callgrind Ir and static counts, not timing. Focused data are
`/tmp/ks-before.json`, `/tmp/ks-after.json`, and `/tmp/ks-timing.json`.

## 2026-10-04: store comparison results with SETcc memory destinations

Implementation: `6208346`, based on `fd0146a`. The real methcall MIR
contained `SETCCr -> MOVZX32rr8 -> MOV8mr`: selection materializes the
comparison as a full-register boolean, and combine previously kept that
extension even though the store reads only a byte. The new byte-store
combine bypasses register extensions for that use, preserving them for
wider users, and folds a same-block, single-use SETCCr into SETCCm with
the original store address and memory-state dependencies.

`python3 scripts/bench.py Shootout/methcall -c llpc -c llc --callgrind -r 1`,
`clang -O3 -march=native`, llc `-O2`, one code position, CPU 7. Before is a
clean detached `fd0146a` snapshot selected as `llpc=llpc:PATH`; measurements
use a private cache at `/tmp/methcall-bench-state`. Input IR SHA-256:
`798c5c57562b2229d0c630b4718fda8b99aa22f2031fc84bf89df9ab44a2fdf7`.

Both compilers and both llpc revisions pass the reference-output check;
the input IR hashes match.

| | llpc before | llpc after | llc |
|---|---:|---:|---:|
| Whole-program Callgrind Ir | 15,333,561,096 | 14,000,227,778 | 14,000,227,779 |
| `toggle_activate` exclusive Ir | 3,000,000,000 | 2,000,000,000 | 2,000,000,000 |
| `nth_toggle_activate` exclusive Ir | 4,333,333,330 | 3,999,999,998 | 3,999,999,998 |
| Static instructions | 133 | 129 | 128 |
| Static jumps / rsp references | 3 / 6 | 3 / 6 | 0 / 0 |

This reduces whole-program Ir by 8.70%, matching llc to within one
instruction. The executable instruction counts save exactly 1,333,333,332;
the whole-program delta is 14 instructions smaller because of library
variation. Single perf samples were disturbed by concurrent activity and
were not averaged over code positions, so no cycle improvement is claimed.

`toggle_activate` runs 500M times and drops from six to four instructions
per call, saving exactly 1B instructions. `nth_toggle_activate` uses the
same byte toggle 166,666,666 times and saves another 333,333,332 instructions.
The generated toggle is `cmpb $0, (p); sete (p)` followed by returning the
pointer. Multiple byte stores of one boolean retain SETCCr but no longer
need MOVZX; a wider value user still keeps its extension.

The default sweep used `scripts/bench.py --callgrind -e ''`, selecting the
clean baseline with `-c base=llpc:PATH` and the fix with `-c after=llpc`.
All 72 programs pass before and after, with identical input IR hashes.
Of 42 profiled programs, methcall saves exactly 1,333,333,332 instructions
(15,333,561,155 -> 14,000,227,823 in this run); the other 41 retain exactly
the same whole-program Ir. The small absolute difference from the focused
run is library variation. There are no instruction-count regressions.

Assembly is byte-identical for 70 of 72 programs. `Shootout/objinst`, the
other changed program, contains the same toggle methods and drops from
184 to 180 static instructions; its one jump and 26 rsp references stay
the same. It passes its reference check and is one of the 30 default
entries that are checked without profiling. Its IR SHA-256 is
`5a7d99446301e5ac7326ed914fd25981b9110f5cca03e74caf025c218901ea0d`.

## 2026-10-03: adc/sbb for float comparisons; ties copy only for hot uses (Misc/pi)

Implementation: `778d1b0` on `5eaa737`; `f4f57e6` loosened its tie rule
and `5a8b7aa` reverts that, so the code measured is `778d1b0`'s. A
comparison of floats or doubles whose outcome the carry of `ucomis` alone
says (`oge`, `ole`, `ult`, `ugt`) feeds `adc`/`sbb` like an unsigned
integer comparison (doc/x86_isel.md, "Carry arithmetic"), and a tied result
no longer copies itself into a register a rarer use wants
(doc/regalloc.md, "Tied operands and commutation").

`scripts/bench.py --code-size all --callgrind -e '' -r 1` over the 120
programs and variants of `scripts/benchmarks.toml`, against a clean
checkout of `5eaa737`. All match their reference output but sqlite3, whose
setup needs `tclsh`, which this machine lacks, for both builds.
`Misc/pi`'s IR SHA-256:
`d6fe28e58569f6cbdd71376949ba2ce7fee0cef76e4c3f082e039cfcb5048d2a`; llc
from a separate run of `-c llpc -c llc` on the same IR.

| | `5eaa737` | this change | llc |
|---|---:|---:|---:|
| `Misc/pi` | 840,236,422 | 780,236,435 | 760,236,438 |
| `Misc/salsa20` | 48,850,044,866 | 48,480,225,280 | |
| `VersaBench/ecbdes` | 12,440,286,076 | 12,376,286,062 | |
| all 119 | 475,278,765,960 | 474,784,948,082 | |

- pi: -59,999,987 (-7.1%), three quarters of the gap to llc. Its loop
  counts `x <= 1.0` twice per round: `vucomiss` and `sbb $-1, %r15` where
  it had `setae`, `movzbl` and `add`. With the tie rule alone, the count
  went into RSI, where `printf` reads it once after the loop, and back on
  every round. The last 20,000,000 are a `vmovaps` on the back edge: with
  `sbb` taking the flags at once, the pressure scheduler computes the
  float the loop carries earlier, while XMM0 still holds a temporary, so
  it lands in another register (TODO.md).
- salsa20 (-369,819,586) and ecbdes (-64,000,014) gain from the tie rule;
  their code was not examined in detail. `f4f57e6` copied for any use
  running at least half as often, which kept pi's gain and lost these two.
- The one increase, Misc/flops +1,674, is below a millionth of its count.

## 2026-10-03: a loop carrying a call's result takes its register (ackermann)

Implementation: the commit adding this entry, on `209c4f1`, with the code in
`c867fb7` (doc/regalloc.md, "Choosing locations"; doc/block_layout.md). A
loop header's argument hears the register the back edge's value is defined
in, and `hoist_edge_moves()` drops a move another successor repeats.

`scripts/bench.py --code-size all --callgrind -e '' -r 1` over the 120
programs and variants of `scripts/benchmarks.toml`, against a clean
checkout of `209c4f1`. All match their reference output but sqlite3, whose
setup needs `tclsh`, which this machine lacks, for both builds.
`Shootout/ackermann@12`'s IR SHA-256:
`5c4809efb40301607dd9f76139394c2ff6ebd91984149dd89ae22dc4d7576cee`; llc
from a separate run of `-c llpc -c llc` on the same IR.

| | `209c4f1` | this change | llc |
|---|---:|---:|---:|
| `Shootout/ackermann@12` | 6,441,108,967 | 5,725,477,629 | 6,083,260,545 |
| `Shootout-C++/ackermann` | 6,443,878,117 | 5,728,246,765 | |
| `BenchmarkGame/recursive` | 4,026,309,799 | 3,847,451,087 | |
| `Misc/richards_benchmark` | 4,179,709,226 | 4,155,062,657 | |
| `Shootout/heapsort` | 3,777,524,308 | 3,765,524,324 | |
| all 119 | 476,993,918,592 | 475,333,765,896 | |

- ackermann: -715,631,338 (-11.1%), from 6% behind llc to 6% ahead.
  `Ack`'s inner loop carries the recursive call's result as its next `y`.
  It lived in RSI, where the parameter arrives, so every call was followed
  by `mov %rax, %rsi`; and with RAX free in the loop header, the rare
  `y == 0` edge's `mov $1, %eax` was hoisted in front of the branch and ran
  on every call too. Now `y` is in RAX: 7 instructions per round, llc 8.
- recursive (-178,858,712), richards (-24,646,569) and both heapsorts
  (-11,999,984) gain as well; their code was not examined in detail.
- The one increase, `DOE-ProxyApps-C/Pathfinder` +26,822, is below a
  millionth of its count. 93 programs are unchanged.

## 2026-10-03: hoist pure FMAs to fold loads before intervening stores

Implementation: `a9d6367`, based on `209c4f1`. In n-body's `advance`, the
scalar velocity load has one use and no dependency cycle, but a packed
velocity store precedes the scalar FMA in the unscheduled operation list.
That store triggered the conservative load-fold barrier; the packed FMA
appears before the store and already folded. Scalar and packed FMAs may now
move their pure computation to the original load's state position, with
the same-block, direct-single-use and dependency checks retained. The
memory read still precedes the store even if their addresses alias.

`python3 scripts/bench.py BenchmarkGame/n-body -c llpc -c llc --callgrind
-r 1`, `clang -O3 -march=native`, llc `-O2`, one code position, CPU 7.
Both versions and llc pass the reference-output check. The IR is identical,
SHA-256 `d5ec5db6e6c9d6642687407286a7a6f42f5fb8aa7f1c143fb0343041e335f79b`.

| | llpc before | llpc after | llc after |
|---|---:|---:|---:|
| Whole-program Callgrind Ir | 2,305,229,687 | 2,255,229,715 | 2,140,229,697 |
| `advance` exclusive Ir | 2,275,000,000 | 2,225,000,000 | 2,110,000,000 |
| Static instructions | 784 | 781 | 754 |
| Static jumps / rsp references | 6 / 51 | 6 / 51 | 8 / 65 |

Three `vmovsd` loads become `vfnmadd213sd` memory operands, executing 20M,
20M and 10M times. This saves exactly 50M instructions in `advance`, or
2.17% for the whole program. It explains part of the original 165M gap:
115M instructions remain in `advance`, leaving llpc about 5.37% above llc
overall. The after measurements use a private copy of the immutable cache
under `/tmp/fma-bench-state` to avoid another session's shared-store lock.
Whole-program totals include a few instructions of startup/library variation
(llc before: 2,140,229,705); the function counts give the exact codegen delta.
The single perf samples include concurrent-core activity, so they do not
establish a cycle improvement.

The default sweep used `scripts/bench.py --callgrind -e ''`: a clean
detached `209c4f1` snapshot selected with `-c base=llpc:PATH -c llc`, then
`-c after=llpc` at `a9d6367`. All 72 programs pass before and after, and
all input IR hashes match. Of 42 profiled programs, n-body improves as
above, 36 retain exactly the same whole-program Ir, and the other five
differ by only 5–425 library instructions with byte-identical assembly
and unchanged executable-function counts. No instruction-count regression
was observed. The 30 remaining programs are reference-check-only entries
in the default set.

Generated assembly is byte-identical for 70 of 72 programs. Besides
n-body, `CoyoteBench/almabench` improves from 1,294 to 1,287 static
instructions and from 563 to 557 rsp references (one jump in both).
Hoisting its FMA also reduces the stack frame from 880 to 848 bytes.
Its reference check passes; the default set does not profile it because
it spends most of its time in libm. Its IR SHA-256 is
`04f77ca94ca7ff9d8d7dacbe81c995b7f98742a136c2aa8d1030be5f7228d1c7`.

## 2026-10-03: scalarized vector intrinsics, masked memory, regrouping bitcasts

Implementation: `d510fa9` (element-wise intrinsic calls per lane),
`f6801e5` (masked loads and stores, min/max reductions) and `04e021b`
(bitcasts that change the lane count), on `b38710f`. Fifteen llvm-test-suite
programs outside `scripts/benchmarks.toml`, picked from an inventory of
programs llpc could not compile, failed at `b38710f` with "Cannot scalarize
vector call" (`llvm.fmuladd`, `llvm.smax`/`umax`, `llvm.bitreverse`,
`llvm.masked.load`/`store`), a min/max reduction, or a lane-count-changing
bitcast. Fourteen now build and produce their reference output; d's
`make_dparser` stops at `llvm.ucmp`, an intrinsic of its own.

`scripts/bench.py <program> -c llpc -c llc --callgrind -r 1`, `clang -O3
-march=native`, instructions under callgrind. llc's revertBits uses GFNI
(`vgf2p8affineqb`), which valgrind cannot run, so its row is user-space
instructions from `perf stat` instead.

| | llpc | llc | ratio | IR SHA-256 |
|---|---:|---:|---:|---|
| `BenchmarkGame/fannkuch` | 10,624,744,788 | 9,378,589,019 | 1.13 | `9aa76e7fb0bd` |
| `McGill/chomp` | 2,332,064,759 | 2,062,355,238 | 1.13 | `425e9bc0c55d` |
| `Misc/matmul_f64_4x4` | 7,650,265,487 | 2,400,265,482 | 3.19 | `ee784db2453a` |
| `Misc/revertBits` (perf) | 1,766,430,055 | 375,944,497 | 4.70 | `e642f36a656b` |
| `MultiSource/Applications/d/make_dparser` | build: `llvm.ucmp` | 151,409,895 | | `be649205fb70` |
| `MultiSource/Benchmarks/ASC_Sequoia/AMGmk` | 52,942,891,129 | 41,937,858,773 | 1.26 | `d4fac5770aa3` |
| `MultiSource/Benchmarks/ASC_Sequoia/CrystalMk` | 25,682,259,785 | 22,564,259,801 | 1.14 | `0e9b0e23947e` |
| `MultiSource/Benchmarks/DOE-ProxyApps-C/RSBench/rsbench` | 1,666,729,689 | 1,586,207,102 | 1.05 | `349777505bc6` |
| `MultiSource/Benchmarks/DOE-ProxyApps-C/XSBench` | 11,476,432,579 | 10,784,457,234 | 1.06 | `03efa94ad8b5` |
| `MultiSource/Benchmarks/FreeBench/analyzer` | 214,153,007 | 208,616,122 | 1.03 | `f68feb99da5f` |
| `MultiSource/Benchmarks/FreeBench/neural` | 339,061,373 | 267,885,133 | 1.27 | `3cd5bc37ad9f` |
| `MultiSource/Benchmarks/MiBench/automotive-susan` | 384,812,192 | 242,475,752 | 1.59 | `8364e297dd58` |
| `MultiSource/Benchmarks/MiBench/security-blowfish` | 1,210,288 | 1,209,880 | 1.00 | `85bc3971b70e` |
| `Stanford/Oscar` | 10,241,247 | 4,644,811 | 2.20 | `1e298de597d1` |
| `Stanford/Queens` | 81,722,274 | 74,332,470 | 1.10 | `58950f90903e` |

These are the first numbers, with no before. The 256-bit AVX code clang
writes for `-march=native` scalarizes entirely, as the x86 policy does for
any vector operation it has no 128-bit form for: matmul_f64_4x4's 4x4 FMA
kernel and revertBits' bit reversal, packed in llc, are lane by lane here.
The masked accesses of vectorized loop remainders branch per lane.

The programs of `scripts/benchmarks.toml` do not change: with
`--code-size all --no-run`, all 119 besides sqlite3 build, pass their output
check and keep their static instruction counts against a clean `b38710f`;
sqlite3's two units, compiled directly, give the same assembly.

## 2026-10-04: whole-program benchmark inventory

Backend: `d544e93f139e638bbd9464029223c1917e9bd0b5`. Suite:
`4eee8855ad0dcf5683cb11822314401ea7ea1617`. Clang and llc 21.1.8,
`-O3 -march=native`, i5-1340P, with the harness's hardening exclusions.
These are correctness checks, with no performance measurements.

The inventory covers all 141 configured SingleSource/Benchmarks programs and
199 MultiSource applications and benchmarks. External suites and UnitTests
are excluded, as are the PolyBench utility/template sources and the
architecture-specific aarch64 source that CMake does not select here.
Every translation unit is compiled, the complete program is linked, and its
output is checked against the suite reference with llpc and llc. SingleSource
programs needing CMake flags, floating-point tolerances, or output hashing
were rechecked with the suite settings. The two PolyBench reference runs
that exceeded 120 seconds under concurrent load passed on retry within that
limit. Runtime data was prepared in writable temporary directories.

| Result with llpc | SingleSource | MultiSource | Total |
|---|---:|---:|---:|
| Builds and passes the reference, with llc passing too | 116 | 88 | 204 |
| Compilation or linking fails | 25 | 71 | 96 |
| Compilation times out, unresolved | 0 | 36 | 36 |
| Builds, but crashes while llc passes | 0 | 2 | 2 |
| Setup or frontend compilation fails | 0 | 2 | 2 |
| Total | 141 | 199 | 340 |

The full inventory recorded each path, the input mode, both compiler results,
whether the configuration already contained it, and the failure diagnostic.
`raw` uses the existing
SingleSource defaults; `suite` and `suite_settings` read CMake and lit.
`BUILD` includes assembly and link failures; `WRONG` includes a failing
exit status; `TIMEOUT` is not evidence that an operation is unsupported.

The list gains **89 programs: 48 SingleSource and 41 MultiSource**. All are
`timed = false` until runtime and layout sensitivity are measured. Thirty
SingleSource additions opt into `suite_settings = true`, which reads the
suite's flags, run command, tolerance and output hashing. This includes 23
PolyBench programs, `Large/fasta`, `ray`, `sphereflake`, and `FloatMM`.
The harness now creates lit's `Output` directory before executing configured
programs: this makes `sim` pass and removes the unrelated missing-output-file
failures from the JM control runs.

SQLite remains configured, but this shell lacks `tclsh` for its generated
input. 7zip fails in clang before backend compilation. The ALAC LLVM control
runs have a binary-output comparison failure (decode) and a UTF-8 diagnostic
decoding failure (encode); their llpc runs also fail vector legalization.

The 36 TSVC programs are unresolved compile timeouts: eight reached the
600-second per-unit inventory limit, and the other 28 reached a 90-second
screening limit. The normal harness allows 1800 seconds. Their llc runs all
pass. Direct parsing of ControlFlow-dbl's 2.4 MB `tsc.ll` takes about three
seconds; a 30-second cProfile sample reaches the large `init` function and
shows substantial strength-reduction and MIR-verification work. Profile that
function further before assigning the long-running phase or claiming these
programs cannot compile.

Priorities suggested by the first observed blockers (fixing one may expose
another):

1. **Correctness:** `Ptrdist/yacr2` and `VersaBench/bmm` segfault with llpc,
   while llc passes. All their translation units also compile successfully
   with `--check-regalloc`; the value-flow checker does not catch these
   crashes. Reduce the failing inputs/functions and investigate emitted
   memory accesses, frame layout, and lowering semantics.
2. **Vector intrinsics:** vector `fmuladd` is the first blocker for 31
   programs; masked loads/stores for 12; integer min/max for 13. Extend the
   scalar fallback, respecting inactive lanes for masked memory operations.
   Other small groups need vector `fabs`, `floor`, `bitreverse`, `bswap`,
   lane-changing casts and masked gathers. PolyBench gemm/syrk/syr2k/durbin,
   fannkuch, chomp, and several proxy applications are concrete inputs.
3. **Global aliases:** five C++ programs compile to assembly but fail linking:
   `hbd`, `hexxagon`, `lambda-0.1.3`, `HPCCG`, and Prolangs-C++ `city`.
   Constructor/destructor aliases occur in their IR; `x86_emit_globals`
   currently emits only `GlobalVariable` objects. For example, hbd calls
   the C1 constructor alias while only its C2 implementation is emitted.
4. **Small intrinsic and ABI gaps:** `llvm.ucmp.i32.i32` blocks SPASS and
   MallocBench/gs; `llvm.modf.f64` blocks lua; `llvm.is.fpclass.f64` blocks
   tramp3d-v4. Two-lane vector returns block partialsums, Bullet and
   Olden/health. The three exception benchmarks stop at `llvm.eh.typeid.for`.
5. **Flag recovery:** oggenc, CLAMR and miniAMR reject rematerializing
   `VUCOMISDrm` flags across a clobber. Extend recovery while preserving the
   original load's state ordering. Prolangs-C/agrep also needs an iterative
   traversal where the failure log currently ends in `RecursionError`.
6. **Compile time and harness coverage:** investigate the TSVC `init` case,
   supply Tcl for SQLite, and make binary fpcmp diagnostics decodable.
   Isolate frontend failures per program in `prepare_ir` so a future broad
   `bench.py` run can continue past 7zip rather than aborting the entire set.

To run the expanded configured set without timing:

```sh
uv run python scripts/bench.py --code-size all --no-run --core any \
  --state /tmp/llparse-bench-check --json /tmp/llparse-bench-check.json
```

## 2026-10-02: a chain's own counter is free, not a dedicated register (Shootout/lists)

Implementation: the commit adding this entry, based on `645c921`.
`_generate_chain()` found its chain's source by re-inspecting its head
instruction's operands after ordinary fixups were rewritten, which could
already have replaced the one operand it was looking for; it now resolves
and caches `Chain.source` while the head is still unrewritten. Separately,
`_rate_register()` priced a profitable chain's own counter as a fresh
register needing setup, even though generating the chain materializes it
regardless; a new `chain_registers` set lets `_generate_truncates()` offer a
formula that reuses it and `_rate_register()` rate it as free.

`Shootout/lists` builds a 100-node list with a loop LLVM unrolled by 5,
storing each node's sequence number (`0..99`) alongside pointer fields
computed from a separate byte-offset counter. Before this fix, the byte
sequence got a *third* loop-carried register (a dedicated `i32` counter
stepping in lockstep with the existing `i64` chain counter) instead of
reusing it directly, costing one extra `mov`/`add` pair every iteration.
`scripts/bench.py Shootout/lists Shootout-C++/lists Shootout-C++/lists1
--callgrind`, output checked against the reference:

| | `Shootout/lists` | `Shootout-C++/lists` |
|---|---:|---:|
| `645c921` | 20,127,229,438 | 21,846,409,599 |
| this change | 20,067,229,438 | 21,846,409,599 |
| llc | 19,614,229,453 | 21,816,378,287 |

-60,000,000 instructions on `Shootout/lists` (its llpc/llc ratio improves
from 1.026 to 1.023); `Shootout-C++/lists` is unchanged, a different loop
shape that does not hit this pattern.

The full sweep (`scripts/bench.py --code-size all --callgrind`, all 65 timed
programs `ok`) totals 498,106,763,728 instructions against `645c921`'s
498,912,713,601 (-805,949,873; the enc-md5 fix already in `645c921` and this
change's Shootout/lists both count). One regression: `MultiSource/Benchmarks
/Rodinia/backprop` rises from 1,357,361,568 to 1,387,374,870 (+30,013,302,
its llpc/llc ratio from 1.017 to 1.039). Making the previously-silent chain
generation actually run exposes a second, nested loop where
`_profitable_chain()` finds hoisting an address computation worthwhile by
its own loop's cost alone, blind to that address then threading through as
an extra dependency of the much hotter innermost loop nested inside it;
`doc/strength_reduction.md` already notes our tie-breakers do not always
match LLVM's own. Every other benchmark is unchanged except the two
`backprop`/`Shootout` entries above and the untouched enc-md5/sqlite3/
Olden/flops/huffbench/stepanov moves of at most a few hundred instructions,
noise from unrelated tie-breaking. See `TODO.md` for the nested-loop gap
this exposes.

## 2026-10-02: exact-width narrow arithmetic memory folds (RC4)

Implementation: the commit adding this entry, following divisor-fold commit
`eea0138`; both changes are compared against `1bf910a` in the full sweep.
Native byte/word ADD/SUB/AND/OR/XOR forms can now fold a load of that exact
width, including the left source of commutative operations. The RC4 input
already contains `add i8` with the load on the left; no analysis of demanded
bits through genuinely wide arithmetic is needed for this case.

Measured `MultiSource/Benchmarks/Trimaran/enc-rc4` with
`scripts/bench.py ... --callgrind -e ''`, one layout, no perf timing,
`clang -O3 -march=native` input and `llc -O2` reference. All output checks
report `ok`; the before/after IR SHA-256 is
`f0c1c0be1a7a6100bc02172f244810448271c996878ea70b755c2c14b61a4728`.

| Measurement | `1bf910a` | Narrow folds | `llc -O2` |
|---|---:|---:|---:|
| Callgrind `Ir` | 4,502,035,549 | 4,118,035,549 | 3,953,835,043 |
| Static instructions | 1,526 | 1,516 | 495 |
| Static jumps | 16 | 16 | 5 |
| Static RSP accesses | 426 | 426 | 54 |

The hot key-scheduling loop now emits `addb 1(%r15,%rdi), %cl` followed
by `movzbl %cl, %edi`. The saved load/register arithmetic instructions reduce
whole-program `Ir` by exactly 384,000,000 (8.53%). The remaining gap to llc
is 164,200,506 instructions (4.15%). These are instruction counts, not cycle
measurements; partial-register performance is not measured by Callgrind.

Raw results: `/tmp/narrow-fold-before.json`, `/tmp/narrow-fold-after.json`;
the corresponding build directories retain assembly and Callgrind profiles.
Both RC4 and primes also pass `--check-regalloc`, producing byte-identical
assembly to the measured builds.

The full comparison uses an archived `1bf910a` checkout for `before` and
both fixes for `after`:

```sh
scripts/bench.py --code-size all \
  -c before=llpc:/tmp/memory-fold-baseline-1bf910a -c after=llpc -c llc \
  --callgrind -e '' --build /tmp/memory-fold-sweep \
  --json /tmp/memory-fold-sweep.json
```

All 120 programs report `ok` in all three configurations (360 output checks).
The 65 timed programs have all 195 Callgrind profiles; the remaining 55 are
output checks only. Input hashes for RC4 and primes match the focused runs.

| Full-sweep measurement | `1bf910a` | Both fixes | `llc -O2` |
|---|---:|---:|---:|
| Total Callgrind `Ir` (65 programs) | 498,912,611,425 | 498,478,166,451 | 480,824,388,581 |
| Static instructions (120 programs) | 239,091 | 239,002 | 195,438 |
| Static jumps | 11,322 | 11,321 | 7,529 |
| Static RSP accesses | 39,099 | 39,099 | 16,579 |

The raw total falls by 434,444,974 instructions (0.087%). Only three programs
change by more than 1,000 dynamic instructions, all reductions:

| Program | Before `Ir` | After `Ir` | `llc -O2` `Ir` |
|---|---:|---:|---:|
| `Trimaran/enc-rc4` | 4,502,035,563 | 4,118,035,549 | 3,953,835,057 |
| `Prolangs-C++/primes` | 798,907,740 | 752,583,665 | 706,330,875 |
| `Applications/sqlite3` | 16,114,482,617 | 16,110,360,781 | 15,177,350,700 |

SQLite saves 4,121,836 instructions (0.026%) and 77 static instructions with
both fixes. Only five assembly files change: these three, `McGill/exptree`
(an output check only, 1,210 to 1,209 static instructions), and
`MiBench/telecomm-CRC32` (unchanged static counts and essentially unchanged
`Ir`: 693,377,979 to 693,377,965; llc 640,157,568).

Raw whole-process counts include startup differences between executable paths:
for example, unchanged `Misc/flops-1` has identical assembly and `main` counts,
but 14 fewer instructions in the loader's `strcspn` with the `after` path.
These tiny differences are not backend improvements.

## 2026-10-02: fold native division's memory divisor (primes)

Implementation: the commit adding this entry, based on `1bf910a`.
32/64-bit signed and unsigned division/remainder now fold an eligible divisor
load while contracting state dependencies and retaining sibling reads. Narrow
operands still extend to the native divide width.

Measured `MultiSource/Benchmarks/Prolangs-C++/primes` with
`scripts/bench.py ... --callgrind -e ''`, one layout, no perf timing,
`clang -O3 -march=native` input and `llc -O2` reference. All output checks
report `ok`; the before/after IR SHA-256 is
`6b6e1fe443dc45ca01124a5aba681b545f4822fe23f85619f470278fddf076cf`.

| Measurement | `1bf910a` | Divisor fold | `llc -O2` |
|---|---:|---:|---:|
| Callgrind `Ir` | 798,907,740 | 752,583,665 | 706,330,834 |
| Static instructions | 77 | 76 | 78 |
| Static jumps | 1 | 1 | 0 |
| Static RSP accesses | 15 | 15 | 4 |

The separate divisor load in `filter::out()` becomes `idivl 16(%r15)`.
Dynamic instructions fall by 46,324,075 (5.80%); the result remains 6.55%
above llc. These are instruction counts, not cycle measurements.

Raw results: `/tmp/narrow-fold-before.json`, `/tmp/divisor-fold-after.json`;
the corresponding build directories retain assembly and Callgrind profiles.

## 2026-10-01: fold loads across sibling reads (DES)

Implementation: the commit adding this entry, based on `bc86236`. The x86 matcher
can cross ordinary reads with the same input state. Core selection reads
explicit MIR states directly; a preceding-effect index is used only to bound
patterns. Stores, calls, serial reads and unknown effects remain barriers.

`MultiSource/Benchmarks/VersaBench/ecbdes`, using `scripts/bench.py -c llpc
--callgrind -e ''`, one layout and no perf timing, before and after on the
same IR (SHA-256
`cb3f4871247cc285fa159af7925fffddc1053920a2b2745bf2dc8072e56016dd`):

| Measurement | `bc86236` | With sibling-load folding |
|---|---:|---:|
| Callgrind `Ir` | 13,976,284,424 | 12,440,282,826 |
| Static instructions | 1,814 | 1,716 |
| Static jumps | 14 | 14 |
| Static RSP accesses | 112 | 112 |

Both output checks report `ok`. Dynamic instructions fall by 1,536,001,598
(10.99%). The S-box reads already share an input state in generic MIR; the
former preceding-effect requirement prevented folding the earlier loads in
each XOR reduction. In `des_encrypt`, static XORs with memory operands rise
from 20 to 68. It also passes `--check-regalloc`; the state-plan cleanup leaves
its assembly byte-identical to the load-folding change alone.

Raw results: `/tmp/load-fold-baseline.json`, `/tmp/load-fold-after.json`;
builds and Callgrind profiles are in `/tmp/load-fold-baseline` and
`/tmp/load-fold-after`.

The full sweep (`scripts/bench.py --code-size all -c llpc --callgrind -e ''
--build /tmp/load-fold-full --json /tmp/load-fold-full.json`) reports `ok`
for all 120 programs selected by this checkout. Its 65 timed programs have
Callgrind profiles, totaling 498,912,611,767 instructions; the remaining 55
are output checks only. DES reproduces the count above exactly. This sweep
checks the changed compiler; the direct before/after measurement is DES.

## 2026-10-02: loop room only where an enclosing loop reads the constant

Implementation: the commit adding this entry, on `3b7b67c`, which kept
constants through loops by pressure alone (entry below). The values a loop
header keeps anyway now take their share of the room first, and a constant
qualifies only where an enclosing loop reads it in place and nothing may
clobber its register before that read (doc/regalloc.md, "Values a loop
does not read").

`scripts/bench.py --code-size all --callgrind -e '' -r 1` over the 120
programs and variants of `scripts/benchmarks.toml`, all matching their
reference output, against a clean checkout of `a397968`:

| | `3b7b67c` | this change |
|---|---:|---:|
| `CoyoteBench/huffbench` | -1,499,995,454 | -1,499,999,984 |
| `MultiSource/Benchmarks/Ptrdist/ft` | -18,139,439 | -61 |
| `MultiSource/Applications/sqlite3` | -597,441 | -6,160,894 |
| `BenchmarkGame/nsieve-bits` | +40,959,989 | -14 |
| `Shootout-C++/lists` | +29,988,073 | 0 |
| `BenchmarkGame/n-body` | +5,000,014 | 0 |
| `MultiSource/Benchmarks/llubenchmark/llu` | +1,319,950 | 0 |
| `MultiSource/Benchmarks/Trimaran/enc-rc4` | +1,199,995 | 0 |
| `MultiSource/Benchmarks/Olden/em3d` | +1,019,320 | -47 |
| total | -1,446,037,799 | -1,506,196,926 |

All other differences are below a thousand instructions. nsieve-bits and
n-body lost to `3b7b67c`'s room going to a constant after values kept
anyway had filled it, lists to a constant kept for one store after a short
loop, llu to a zero vector a call clobbered later anyway. ft's gain was of
the lists kind, and goes with it (TODO.md).

## 2026-10-02: loop room for values a loop does not read (huffbench)

Implementation: the commit adding this entry, on `a397968`. A loop header
keeps a constant the loop does not read in its register where the loop's
pressure leaves room for it (doc/regalloc.md, "Values a loop does not
read"), instead of dropping it.

`CoyoteBench/huffbench`, `scripts/bench.py --callgrind -e '' -r 1`, input
IR as in the entry below, output matching the reference:
78,536,860,628 instructions at `a397968`, 77,036,865,188 with this change
(-1,499,995,440, -1.9%; llc 73,839,324,704). The outer bit loop of
`compdecomp` resets its mask to 128 in a `cmov`; the inner loop that
searches the code table left the constant's register alone but its header
dropped it, and the outer loop rebuilt it with a `mov` 1.5G times. With the
entry below, huffbench is at 81,536,860,628 → 77,036,865,188 since
`63756af`. Static instructions go from 949 to 954.

## 2026-10-02: adc/sbb for comparison outcomes, free extensions (huffbench, CRC32)

Implementation: the commit adding this entry, on `63756af`. Adding an
unsigned comparison's outcome to a value is `adc`/`sbb` on its carry
(doc/x86_isel.md, "Carry arithmetic"), and an extension nobody reads above
its source's width costs nothing (`_demanded_low_bits()`).

`scripts/bench.py --callgrind -r 1`, `clang -O3 -march=native`, all builds
matching the reference output. Input IR SHA-256: huffbench
`d8f14fb3423d03e0e82e4bce47615ab4fbcba30005219bd6f57281fdaf412d75`, CRC32
`fe84cef54403c6e5f4e9105c94faba6e05d637184b5074fe367caa14ef77dc0a`.

| | `63756af` | this change | llc |
|---|---:|---:|---:|
| `CoyoteBench/huffbench` | 81,536,860,628 | 78,536,860,628 | 73,839,324,704 |
| `MiBench/telecomm-CRC32` | 693,381,134 | 666,770,943 | 640,160,751 |

- huffbench: -3,000,000,000 (-3.7%). The bit loop of `compdecomp` advances
  its input pointer by `zext(bit < 2)`, 1.5G times: `adc $0` in place of
  `setb`, `movzbl` and `add`, two instructions per round.
- CRC32: -26,610,191 (-3.8%), half the gap to llc. `crc32file`'s table
  index `(crc ^ zext(c)) & 255` loses its `mov %eax, %eax`, one instruction
  per input byte.

Over all 120 programs and variants (`--code-size all`, same options) the
change saves 3,077,620,034 instructions. Besides the two above,
`BitBench/drop3` loses 51,498,460 (-2.4%, seven `movzwl`) and `sqlite3`
9,508,493. `BenchmarkGame/n-body` gains 10,000,000 (+0.44%): an extension
of the body count, read only by two masks, now forwards the parameter
itself, whose longer life costs `advance` a reload per call outside its
loops. Requiring the source to have no other user would have kept n-body
as it was but lost drop3's gain.

## 2026-10-01: byte compositions with wider leaves (enc-md5)

Implementation: the commit adding this entry, on `bc86236`. The byte
combine accepted only i8 leaves; it now takes zero-extended i16 and i32
loads as leaves that cover several bytes. `md5_process` reads each of its
16 input words as clang left them: an i16 load of the low two bytes and
two single bytes, shifted and or-ed into an i64. Each is now one `movl`.

`MultiSource/Benchmarks/Trimaran/enc-md5`, `clang -O3 -march=native`, measured
with `scripts/bench.py --callgrind -e ''` against a clean checkout of
`bc86236`. All builds match the reference output. Input IR SHA-256:
`5d821cfdb3d5452aa6f90f87b7286a0a9d355d2161edca8ffeb394c2678027d7`.

| | instructions | static instructions |
|---|---:|---:|
| `bc86236` | 8,224,726,862 | 1,533 |
| this change | 7,448,768,558 | 1,436 |
| llc | 7,072,687,573 | 1,328 |

-775,958,304 instructions (-9.4%), closing two thirds of the gap to llc.
Of the rest, immediate moves stand out: 74 `mov $imm` in the assembly
against llc's 11, unchanged by this. The other 64 programs counted with
`--code-size all` compile to the same number of static instructions; their
counts move by at most 837 instructions (`Misc/flops`), most by under 40.

## 2026-10-01: byte/word memory updates with comparison flags (SQLite)

Implementation: the commit adding this entry, on `875e886`.
Selection now permits comparisons to consume flags from native 8/16-bit
memory ADD/SUB/AND/OR/XOR operations. The scheduler can unfold those updates
into an exact-width load, register operation and store when flags must be
restored across a clobber or block boundary.

`MultiSource/Applications/sqlite3`, `clang -O3 -march=native`, measured with
`scripts/bench.py --callgrind -e '' -c llpc`. The JSON reports `status: ok`:
output matches the suite reference. Input IR SHA-256:
`e6d2e6dec621121e2b3576aafff706ff5c7e826302ac8a42a69053240a50d104`.
The baseline is the recorded `875e886` run from the preceding swap entry;
its retained Callgrind profile also supplies the function-level baseline.

| | `875e886` | Narrow memory flags | Change |
|---|---:|---:|---:|
| Whole-program instructions | 16,152,488,368 | 16,133,487,719 | -19,000,649 (-0.12%) |
| `sqlite3PagerUnref` | 110,459,413 | 91,460,221 | -18,999,192 (-17.2%) |

The reference-count update in `sqlite3PagerUnref` is now
`addw $65535, 62(%rdi)` followed immediately by its conditional branch,
removing the separate load, register decrement, store and word test.
The new executable has 158,424 instructions, 8,443 unconditional jumps and
28,765 rsp-relative accesses. These are instruction counts, not a timing
comparison. No memory INC/DEC peephole was added in this measurement.

Local artifacts: `build/bench/narrow-rmw.json` and
`build/bench/narrow-rmw/` (assembly, executable, Callgrind profile,
baseline/new disassembly and `function-counts.json`).

## 2026-10-01: swap before a scratch register to break a cycle (SQLite)

Implementation: the commit adding this entry, on `d900aa4`. `reconcile_edge()`
broke a cycle of register-to-register edge moves by copying one value through
a free register first, falling back to the target's `xchg` hook only when no
register was free. A swap costs one instruction and ties up no register, so
it is never worse and often cheaper (a two-value cycle: one `xchg` against a
copy plus the move it then unblocks); the order now tries it first.
`sqlite3GetVarint` decodes a 1-9 byte varint with one shared return block, and
every multi-byte exit needed its (value, length) pair in the opposite
registers from how the decode computed them -- a cycle resolved with 3 moves
through `%rdx` at every exit, collapsing to one `xchgq %rax,%rcx`.
`MultiSource/Applications/sqlite3`, output checked against the reference,
instructions counted exactly with `scripts/bench.py --callgrind`:

| | instructions |
|---|---|
| `d900aa4` | 16,167,235,134 |
| this change | 16,152,488,368 |

-14,746,766 instructions (-0.09%); static instruction count drops by 202.

## 2026-10-01: widen signed byte composition before the final extend (SQLite)

Implementation: the commit adding this entry, on `7c0c1dc`. A generic MIR
rewrite recognizes `sqlite3VdbeSerialGet`'s N<4-byte signed big-endian
decode (sign-extend the top byte, zero-extend the rest, shift and or,
sign-extend the i32 result to i64) and builds it directly at i64, dropping
the intermediate extend. `MultiSource/Applications/sqlite3`, output checked
against the reference, instructions counted exactly with `scripts/bench.py
--callgrind`:

| | instructions |
|---|---|
| `7c0c1dc` | 16,224,288,665 |
| this change | 16,207,262,416 |
| llc | 15,177,352,177 |

`sqlite3VdbeSerialGet`'s 2-byte case drops from 6 to 5 instructions per
decode, the 3-byte case from 8 to 7; both now start from a folded
sign-extending byte load (`movsbq`), matching llc.

## 2026-10-01: generic byte-access combining and MOVBE (SQLite)

Implementation: the commit adding this entry, based on `7c0c1dc`; baseline
is a clean archive of `7c0c1dc`, separate from ongoing work in the main
checkout.
Generic MIR combines exact native/reversed byte compositions before
legalization; x86 selects MOVBE when enabled, with BSWAP/ROL fallbacks.

`MultiSource/Applications/sqlite3`, `clang -O3 -march=native`, identical input
IR for baseline, modified backend and llc (SHA-256
`e6d2e6dec621121e2b3576aafff706ff5c7e826302ac8a42a69053240a50d104`).
All three builds match the reference output. `scripts/bench.py --callgrind
-e ''` counts instructions; no timing comparison was made. The build path
must be absolute when comparing checkouts. After the initial run exposed
that path requirement, the modified/llc measurement reused the already
built assembly through the same harness, rather than recompiling it.

| | Baseline | Byte combine | Change |
|---|---:|---:|---:|
| Whole-program instructions | 16,224,287,194 | 16,184,259,876 | -40,027,318 (-0.25%) |
| `reparentChildPages` | 47,912,657 | 34,965,518 | -12,947,139 (-27.0%) |
| `sqlite3BtreeInitPage` | 288,738,781 | 273,729,232 | -15,009,549 |
| `moveToLeftmost` | 14,782,433 | 11,189,795 | -3,592,638 |
| `dropCell` | 100,051,299 | 97,767,124 | -2,284,175 |
| `insertCell` | 73,979,834 | 72,252,862 | -1,726,972 |
| `allocateSpace` | 29,263,937 | 27,974,368 | -1,289,569 |
| `balance_nonroot` | 329,322,223 | 328,272,189 | -1,050,034 |

The linked executable has 118 MOVBE instructions (baseline zero, llc 126),
counting the exact opcode rather than also matching CMOVBE. The hot four-byte
read in `reparentChildPages` is now one `movbel`. The totals for
`sqlite3VdbeSerialGet` and `fillInCell` are unchanged; this does not address
the former's sign-extension issue or the dispatch-loop allocation gap.
The original aggregate gap across functions containing MOVBE was not a
prediction that this optimization would remove all of that gap.

Local artifacts: `build/bench/movbe-baseline.json`, `build/bench/movbe.json`,
and `build/bench/movbe/` (assembly, executables, Callgrind profiles,
disassembly and `function-counts.json`).

## 2026-09-30: hottest next use, stores at each eviction point (SQLite)

Implementation: the commit adding this entry, on `2548bfb`. The lookahead
weighs a next use by the hottest path, and a value evicted at several points
may be stored at each. `MultiSource/Applications/sqlite3`, output checked
against the reference, instructions counted exactly with `scripts/bench.py
--callgrind`:

| | instructions |
|---|---|
| `2548bfb` | 16.258G |
| hottest next use only | 16.263G |
| this change | 16.224G |
| llc | 15.177G |

`sqlite3VdbeExec` keeps `db` in `%rbx` through its dispatch loop and no
longer stores `pOp` on every dispatch.

## 2026-09-30: rarely used loop values enter in memory (SQLite)

Implementation: the commit adding this entry, on `511ca6c`. Inside a loop, a
value whose next use runs less than a quarter as often as its block, and
whose register a clobber would take first or which arrives in memory anyway,
starts the block in memory. `MultiSource/Applications/sqlite3`, output
checked against the reference, instructions counted exactly with
`scripts/bench.py --callgrind`:

| | instructions | static instructions | static `(%rsp)` accesses |
|---|---|---|---|
| `511ca6c` | 16.92G | 160,182 | 29,175 |
| this change | 16.26G | 159,272 | 28,542 |
| llc | 15.18G | 124,682 | 11,787 |

`sqlite3VdbeExec` alone: 1420 -> 864 static stack accesses, 6222 -> 5482
instructions. Its dispatch loop no longer stores four loop-carried values at
the top of every round and permutes them back on the back edge.

## 2026-09-30: dead code after register allocation (SQLite)

Implementation: the commit adding this entry, on `22581f6`. The allocator
ends with the generic mark-and-sweep of `mir/dead_code.py`, which removes
the block arguments its SSA repair left unread and what only fed them.
`MultiSource/Applications/sqlite3`, output checked against the reference,
instructions counted exactly with `scripts/bench.py --callgrind`:

| | instructions | static instructions | static `(%rsp)` accesses |
|---|---|---|---|
| `22581f6` | 17.32G | 163,237 | 30,410 |
| dead block arguments only | 17.00G | 161,997 | 30,381 |
| this change | 16.92G | 160,182 | 29,175 |
| llc | 15.18G | 124,682 | 11,787 |

`patternCompare`'s LIKE loop no longer recreates `0xfffd` and
`&sqlite3UtfTrans1` on its back edge for header arguments it never reads.

## 2026-09-30: branches and selects on an and/or (SQLite)

Implementation: the commit adding this entry, on `43f29d7` (generic MIR
instruction selection) and `8a05bfd`. Selects on an and/or become chains of
selects, and branches on one split into a branch per part where LLVM's x86
lowering would. `MultiSource/Applications/sqlite3`, output checked against
the reference, instructions counted exactly with `scripts/bench.py
--callgrind`:

| | instructions |
|---|---|
| `43f29d7` | 17.67G |
| this change | 17.32G |
| llc | 15.18G |

The same change on LLVM IR, before the generic MIR rewrite, measured 17.75G
-> 17.40G.

## 2026-09-29: Spill-slot coloring

Implementation: `ea5bb9d`. Compare the default with `--no-stack-coloring` on
this same revision; both reconstruct contents SSA and select callee-save
pushes identically. Only frame offset sharing is disabled in the baseline.

Recompiled both cached LLVM IR translation units of
`MultiSource/Applications/sqlite3` through `cg_test.py`, linked the resulting
assembly with `cc -no-pie ... -lm`, and ran the suite's generated SQL commands
using `-init sqlite3rc :memory:`. Both binaries exit successfully and match
`sqlite3.reference_output` using the suite's `fpcmp-target -r 1.0e-9`, including
the harness's appended `exit 0` line.

| `sqlite3VdbeExec` | Coloring off | Coloring on |
|---|---:|---:|
| Frame bytes, including callee-save pushes | 1,704 | 1,432 |
| Explicit `sub rsp` bytes | 1,656 | 1,384 |
| Callee-save pushes | 6 | 6 |
| Function machine-code bytes (`nm -S`) | 35,955 | 35,955 |

The frame saves 272 bytes (16.0%). This is a static footprint measurement;
no runtime speedup is claimed. Allocas still have separate offsets. These
numbers describe this branch's current selection/allocation, not a comparison
with the independently advancing main branch or llc.

Inputs were read from the cached `build/bench/ir/`
`MultiSource_Applications_sqlite3` directory of the main worktree, without
modifying it. SHA-256:

- `0_sqlite3.ll`: `76ab408f784fb3a305c551a7f2e4c7a082832348d761d09f649cf1e7bf2622d6`
- `1_shell.ll`: `da8ef550916063301f1c865e5650fd35282841b955aff40341a2b9f01b614fd8`

Local artifacts (not checked in) are under `build/stack-coloring/`: the
`sqlite-colored` and `sqlite-uncolored` binaries and their assembly, plus
`sqlite-run/` with copied inputs, both outputs, and comparison logs. An earlier
cached scheduled MIR also provided an isolated frame-layout check through
`measure.py`; the table above uses the complete fresh compilations.

## 2026-09-29: Demand-driven physical-register exit liveness

Implementation: `2fb6cdc`. `RegisterLivenessQuery` now supplies precise EFLAGS
exit seeds to late combine, retaining summaries and live/dead entry proofs
across block queries. The former implementation used one conservative
function-wide cross-block-use check.

Liveness-only wall times on CPython 3.14.2, shared machine, unpinned; no
whole-compiler or generated-code speedup is inferred. Parsing and allocation
are excluded. Nine trials rotate algorithm order; each trial averages 30
Richards runs or three SQLite runs. Each demand run constructs fresh query
objects, then reuses them across its block queries. Medians in milliseconds:

| Input | Full sparse SSA sets + EFLAGS filtering | Query all exits | Old conservative check, relevant functions | Query only exits needed by late combine |
|---|---:|---:|---:|---:|
| Richards, 15 functions | 0.803 | 0.561 | 0.202 | 0.086 |
| SQLite `sqlite3VdbeExec` | 12.454 | 10.076 | 3.639 | 2.828 |

Richards has 159 blocks and 788 allocated operations; SQLite has 1,396 blocks
and 7,781 operations. Late combine needs EFLAGS queries in only 16 and 312
blocks, respectively, identified by its coalesced-LEA and zero-move matchers
outside the timed region. The conservative baseline runs only for functions
with such candidates. The full-set and all-exit columns cover all functions
and blocks and illustrate the additional cost of eager coverage.

Every queried exit agrees with projecting the full sparse SSA live-out sets
onto EFLAGS. These inputs have no cross-block live flags; the all-exit runs
cache 144 and 1,395 dead entry facts, respectively. Positive witness reuse and
precision improvements with cross-block flags are covered by synthetic CFG
and late-combine regression tests, not these timing inputs. In particular,
the precise all-exit analysis is more expensive than the old conservative
check; limiting queries to actual candidates makes it cheaper here.

Local reproduction artifacts (not checked in):

- `build/sparse-liveness/benchmark_register_queries.py`; run with
  `PYTHONPATH=$PWD .venv/bin/python`.
- `build/sparse-liveness/register-query-benchmark.log` contains raw medians.
- Richards: `build/richards-regalloc/allocated.mi`, SHA-256
  `fbfdf5affd15ef3d87cd1aa40d2a00af0c6261545cd3079b332985416f883cc2`.
- SQLite: `build/sparse-liveness/sqlite-allocated.mi`, SHA-256
  `0a3193d66b0e38b4d1966a8b92a765786b6bf09582004bd92471978991b513c9`.
  Produced by allocating the scheduled SQLite snapshot documented below.

## 2026-09-29: SSA liveness construction and direct queries

Implementation: `7f64c98`, following sparse set construction in `2db74ea`.
The dense baseline is `regalloc/liveness.py` from `c027da8`; the nested sparse
helper is from `2db74ea`. The current version moves that helper to module scope
and adds `SSALivenessQuery` without replacing the block-set API.

These are liveness-only wall times on CPython 3.14.2, on a shared machine
without CPU pinning. MIR parsing is outside the measurements. Nine trials
rotate the order of dense, nested sparse and module-scope sparse versions;
each Richards sample averages 30 runs over all 15 functions, while each
SQLite sample analyzes `sqlite3VdbeExec` once. Medians, in milliseconds:

| Scheduled MIR | Blocks / operations | Dense | Sparse, nested | Sparse, module scope |
|---|---:|---:|---:|---:|
| Richards, 15 functions | 159 / 649 | 0.997 | 0.603 | 0.588 |
| SQLite `sqlite3VdbeExec` | 1396 / 4754 | 30.081 | 29.477 | 29.866 |

Every live-in/out set agrees with the dense baseline. Sparse construction
helps Richards here; SQLite is effectively tied. Moving the helper out of its
closure has no consistent advantage in these samples. Earlier measurements
immediately after compiling SQLite, with other work running, showed slower
sparse construction; these reparsed-MIR measurements do not establish a
whole-compiler speedup or a universal sparse-analysis advantage.

For direct queries, nine trials construct a fresh query object and then ask
the same 1,000 distinct-value pairs chosen by `random.Random(0)`. Query time
excludes construction. Every answer agrees with a dense reverse instruction
walk that includes definition writes and simultaneous definitions:

| Function | CFG preprocessing (ms) | 1,000 interference queries (ms) |
|---|---:|---:|
| Richards `main` | 0.021 | 4.104 |
| SQLite `sqlite3VdbeExec` | 3.806 | 5.901 |

The query API remains valid across instruction/use changes with a fixed CFG;
these timings use an unchanged graph and are not an allocator workload.

Artifacts are in `build/sparse-liveness/query-benchmark.log` and
`build/sparse-liveness/benchmark_queries.py`, run with:

```sh
PYTHONPATH=$PWD:$PWD/build/sparse-liveness \
  .venv/bin/python build/sparse-liveness/benchmark_queries.py
```

Input SHA-256 values:

- `build/richards-regalloc/scheduled.mi`:
  `5d7ba100e3c153e91bed1c72798c0356b820d2552e2c05bb58359371c5359d95`.
- `build/sparse-liveness/sqlite-scheduled.mi`:
  `eed242909727b56a290e79e812bd2aa4fe744f23102a0fd8ab04d549641020cc`.

## 2026-09-29: spill stores below early exits (SQLite)

Implementation: the commit adding this entry, on `ac775db`. A deferred spill
store may go to the top of a block below the definition that dominates all
points needing the slot. `MultiSource/Applications/sqlite3`, output checked
against the reference, instructions counted exactly with
`scripts/bench.py --callgrind`:

| | instructions |
|---|---|
| `ac775db` | 18.14G |
| this change | 17.75G |
| llc | 15.18G |

Functions that mostly return early (`sqlite3VdbeChangeEncoding`, 10.2M
calls; `applyNumericAffinity`; `sqlite3VdbeMemRelease`) no longer store
their arguments and callee-saved registers, and so no longer set up a frame,
before those exits. Cycles, one run on a machine not otherwise quiet: 5.03G
against llc's 4.34G.

## 2026-09-29: static allocas addressed directly (SQLite)

Implementation: the commit adding this entry, on `280d002`. Loads and
stores address a static alloca's slot as `N(%rsp)`, and a stack slot's LEA
moves and is rematerialized. `MultiSource/Applications/sqlite3`, output
checked against the reference, instructions counted exactly with
`scripts/bench.py --callgrind`:

| | instructions | static `(%rsp)` accesses |
|---|---|---|
| `280d002` | 18.80G | 31,569 |
| this change | 18.14G | 30,447 |
| llc | 15.18G | 11,787 |

`sqlite3VdbeExec` no longer computes and spills 34 alloca addresses at its
entry: 1440 stack accesses instead of 2006, 6286 instructions instead of
7071, a frame of 1336 bytes instead of 1640. Cycles, one undisturbed run on
a machine not otherwise quiet: 5.08G against llc's 4.33G.

## 2026-09-29: MultiSource/Applications/sqlite3

Implementation: `e8e8431`, following the switch-width correction in
`cfe3bd0`. LLVM test-suite revision
`4eee8855ad0dcf5683cb11822314401ea7ea1617`, with cached native-feature LLVM IR:

- `0_sqlite3.ll`: SHA-256
  `76ab408f784fb3a305c551a7f2e4c7a082832348d761d09f649cf1e7bf2622d6`.
- `1_shell.ll`: SHA-256
  `da8ef550916063301f1c865e5650fd35282841b955aff40341a2b9f01b614fd8`.

Both translation units compile through the full backend and link with
`cc sqlite3.s shell.s -lm`. The input uses SQLite's default `long double`;
no `LONGDOUBLE_TYPE=double` override or LLVM IR precision substitution is used.
Internal fp80 operations retain their full 80-bit representation.

Run the executable from a writable directory containing the suite's generated
`test1.sql` through `test15.sql`, `commands`, and `sqlite3rc`:

```sh
./sqlite3 -init sqlite3rc :memory: < commands > output.txt
printf 'exit %s\n' "$?" >> output.txt
fpcmp-target -r 1.0e-9 output.txt sqlite3.reference_output
```

The run exits zero, emits no stderr, and all 5,201 output lines (including
`exit 0`) match the suite reference byte for byte. They also match an executable
built from the same IR with Clang 21.1.8 `-O2`. Artifacts for this run are in
`llparse_codex_2/build/sqlite3`; the main checkout's cached inputs were read only.
No performance claim is made from this compilation and correctness check.

The compile blockers were scalar constant expressions, relative-pointer loads,
ctpop/saturating-subtraction intrinsics, unsupported local vector computations,
internal fp80 arithmetic, and a shrink-wrapping RSP SSA overlap. Execution then
exposed an independent switch bug: a cluster containing token values 92, 110
and 124 used BT32 for its low destination masks. Index 32 wrapped to bit zero,
so integer literals became SQL NULLs. Choosing the bit-test width from the whole
cluster range fixes the workload; a focused regression covers the aliasing.

## 2026-09-28: Select diamonds in Ptrdist/ks

Working tree based on `4cc593b`, with select-diamond preparation enabled
versus `cg_test.py --no-select-diamonds` on the same tree. Both use
`--scheduler=pressure` and the cached native-feature LLVM inputs. The first
translation unit has no eligible selects; the second lowers one accumulator
update in `CAiBj` and its inlined copy in `FindMaxGpAndSwap`. All build outputs
are local to `llparse_codex_2/build/select-diamonds`; cached inputs from the
main checkout were only read.

The cached `0_KS-1.ll` SHA-256 is
`3fb99259730d809c368c81e7eca8a30e1a1935a9ca45f484f2f7628ad92a351e`;
`1_KS-2.ll` is
`00fa345a33a5715a0973783793a23e00c180c348effeb3c7fdffaed908cfe8fa`.
Both prepared modules pass LLVM 21's verifier. Executables are linked with
`cc ... -lm` and run with the suite's `KL-4.in`. Every output, including the
exit status, agrees exactly with `ks.reference_output`.

These are medians of three interleaved runs per variant at one code position,
with `taskset -c 3 perf stat` counting `cpu_core/instructions/u`,
`cpu_core/cycles/u` and `cpu_core/branch-misses/u`. The LLVM comparison links
the cached llc assembly for both translation units. The machine was shared
and the full test suite was also running: cycle counts are indicative,
not an offset-averaged performance claim.

| Variant | Instructions | Cycles | Branch misses |
| --- | ---: | ---: | ---: |
| Select diamonds disabled | 6,898,504,191 | 2,090,181,922 | 1,081,474 |
| Select diamonds enabled | 4,748,914,513 | 1,292,466,674 | 8,473,582 |
| Cached llc | 4,396,483,205 | 1,279,039,240 | 6,028,339 |

Instructions fall 31.2%, cycles 38.2%. Branch misses increase, but the
unchanged accumulator path avoids the unconditional `vaddss`, two XMM-to-GPR
moves, a GPR CMOV and the GPR-to-XMM move. The hot loop becomes a memory
compare and branch around an out-of-line `vaddss`, followed by the linked-list
advance and loop test. The result stays in XMM. This is a targeted result;
profitability of the static heuristic across other workloads remains open.

## 2026-09-28: Compile time in tramp3d-v4 edge-move hoisting

Working tree based on `578064cecedda50b4311d2d01f998996dd3ae2bb`, with cached
block register transfers and worklist liveness in `scheduler/edge_moves.py`.
The input is the cached llvm-test-suite
`MultiSource/Benchmarks/tramp3d-v4` module, SHA-256
`4ed09a202ac784b796e7ec61f2ce7217496d14f2bb24c5c9335b048c8bfe2e5d`.
Measurements select `_ZN18CanonicalCenteringILi2EEC2Ev`, the
`CanonicalCentering<2>` constructor: 667 LLVM blocks and 4,858 instructions.
They use the verified `cg_function` pipeline with the `pressure` scheduler.
These are function compile times, not whole-program compile or execution times.

| Measurement | Original | Cached transfers |
| --- | ---: | ---: |
| Function CPU seconds | 52.95–59.84 | 9.06 |
| Edge-move pass CPU seconds, including verification | 44.30–50.99 | 0.48 |

Two unprofiled baseline observations and one after observation, on a shared
machine without CPU pinning; CPU time reduces contention effects but does not
remove clock-frequency variation. Imports (about 2.3 seconds) and parsing the
whole input (about 7 seconds) are outside these function times. No other
compile-time bottlenecks were changed.

A separate, incomplete baseline cProfile run stopped at its time budget while
still hoisting edges. It recorded 52 liveness solves and 28 million backward
instruction steps there. The pass previously scanned every instruction during
every fixed-point iteration, then repeated the analysis after each hoist.
The new solver propagates cached block summaries and only rescans the two
blocks affected by a hoist. Hoisting decisions are unchanged: the measured
constructor emits byte-identical assembly before and after.

Local reproduction artifacts are in `build/compile-time/`: `measure.py`, the
original pass source, JSONL pass timings, profiling data, before/after assembly,
and `manifest.json` with source and input hashes. The baseline comparison loads
the original pass into the same compiler process configuration; it does not
switch checkouts or modify `main`.

## 2026-09-27: Small memory intrinsic expansion, static call census

Working tree based on `8343f4e8abfd7ad11988f69a2789093960d96e9d`, with the
state DAG changes and the new preparation pass. This is an uncommitted
snapshot; compiler/input hashes and per-function assembly are recorded in
`build/small-memcpy-survey/` (before) and
`build/small-memory-vector-survey/` (after). The new x86 policy expands up to
64 bytes using 16-byte vector chunks where features and alignment permit,
scalar tails, and overlapping final accesses. No runtime timings were taken while
another agent was using the machine.

The census covers 141 cached clang `-O3 -DNDEBUG -w` SingleSource benchmark
inputs in `build/vector-next/suite/SingleSource/Benchmarks/`. It finds 181
memcpy sites, 104 of them constant lengths at most 64 bytes, in 14 inputs.
Compiling just the 65 functions containing these small copies through the
verified pipeline succeeds for 62 functions before and after. Those functions
contain 75 small copies: **emitted memcpy calls fall from 76 to 1**, with the
remaining call copying 287 bytes in fasta. This is function-level coverage,
not evidence that all containing programs compile and execute successfully.

| Input | Successfully compiled functions | memcpy calls before → after |
| --- | ---: | ---: |
| spirit.cpp | 49 | 49 → 0 |
| ray.cpp | 3 | 8 → 0 |
| oopack_v1p8.cpp | 1 | 5 → 0 |
| fbench.c | 1 | 4 → 0 |
| sphereflake.cpp | 1 | 2 → 0 |
| fasta.c | 1 | 2 → 1 |
| fftbench.cpp, stepanov_container.cpp, dry.c, fldry.c, strcat.c, spellcheck.cpp | 6 | 6 → 0 |

The eliminated copies include a 16-byte copy in fftbench's polynomial
multiplication loop, a 32-byte copy in deque sorting, and the 7-byte copy in
strcat's append loop. Some others only initialize data before benchmark
loops, such as fbench's four 32-byte copies. LLVM's `llc -O2` also inlines
the small copies in these successfully compiled functions. The same three
functions remain unsupported (fannkuch, smallpt, and one spirit function);
their errors are unchanged. This census does not measure the effect of
memmove or memset expansion.

## 2026-09-27: Parallel state DAGs, static comparison

Working tree based on `8343f4e8abfd7ad11988f69a2789093960d96e9d`, including
state planning, lazy joins and compound load folding. Exact compiler and input
SHA-256 hashes are in `build/state-dag-static/manifest.json`; all hashes were
unchanged at the end of the run. These are uncommitted sources, not the compiler
snapshot measured by the preceding scheduler entry.

Another agent was active on the machine, so this experiment measures static
quantities only. **No runtime or compile-time ranking is implied.** The new
`scripts/state_compare.py` reparses LLVM for each configuration and follows the
canonical verified pipeline through assembly emission. Costs use the existing
instruction/read/write heuristic; allocation frequencies are recomputed on each
resulting CFG, including allocator-created edge blocks. Weighted sums treat
each function as entered once, not as a whole program's execution mix.

Inputs are the same 58 previously supported native files (267 functions) from
`build/two-phase-static-preferences/ir/` used by the scheduler experiment, plus
the six saved scalar inputs (25 functions) from
`build/two-phase-pressure-witness/scalar/`. Every function runs with serial and
parallel state, both schedulers and both allocators: **2,336 configurations,
zero failures**. Earlier unsupported native inputs remain outside this corpus.
The complete test suite supplies separate execution coverage; the benchmark
programs themselves were not executed in this experiment.

### Native corpus

Potential parallelism: 115 of 267 functions contain 553 read groups, covering
1,510 load instructions; the largest group has 24 loads. These counts use the
prepared LLVM input and exclude dynamic-alloca blocks. They describe available
state parallelism, not independent addresses or simultaneous processor issue.

All 267 functions retain the same selected non-MOV read forms, read-modify-write
forms and memory-indirect calls in both modes: totals **734, 50 and 63**,
respectively. This confirms no losses in these form counts after dependency
contraction; it is not a census of every LLVM load folded or later CSE decision.

Every table below compares **serial → parallel state with the same scheduler
and allocator**. Dependency-only joins have zero instruction cost.

| Scheduler | Allocator | Static heuristic cost | Lower / equal / higher functions | Weighted cost change | Emitted instruction lines |
| --- | --- | ---: | ---: | ---: | ---: |
| current | current | 37582 → 37492 (−0.239%) | 19 / 239 / 9 | −0.582% | 24708 → 24651 |
| current | two-phase | 38826 → 38764 (−0.160%) | 16 / 247 / 4 | −0.035% | 25140 → 25097 |
| pressure | current | 37320 → 37269 (−0.137%) | 11 / 246 / 10 | −0.527% | 24533 → 24506 |
| pressure | two-phase | 37985 → 37940 (−0.118%) | 8 / 256 / 3 | −0.010% | 24665 → 24639 |

Emitted instruction lines exclude assembler alignment padding; they do not
measure byte size or dynamic instruction counts. Full unrounded costs,
per-function results and weighted lower/equal/higher counts are in the CSV and
summary artifacts.

| Scheduler | Allocator | Surviving spill reads | Surviving spill writes | Allocator-created copy operations |
| --- | --- | ---: | ---: | ---: |
| current | current | 2177 → 2151 | 1289 → 1282 | 2856 → 2831 |
| current | two-phase | 2942 → 2930 | 1288 → 1280 | 2702 → 2679 |
| pressure | current | 2160 → 2143 | 1279 → 1272 | 2807 → 2805 |
| pressure | two-phase | 2687 → 2675 | 1175 → 1167 | 2586 → 2580 |

No function increases spill-read or spill-write counts in this corpus. Counts
include callee-save spills and accesses to allocator-created frame objects;
original locals and ABI argument slots are excluded. Copies are newly created
MOV64rr/MOVAPSrr/VMOVAPSrr operations surviving allocation; later elimination
and retargeting of preexisting copies are outside that count.

Function pressure maxima never increase. With the current scheduler, GPR peaks
fall in four functions and an XMM peak falls by five in one function. With the
pressure scheduler, GPR maxima are unchanged and the same XMM decrease remains.
Allocation choice does not affect these pre-allocation results. Block-level
pressure is less uniformly improved: the sum of block GPR peaks rises in six
functions under current scheduling and in one under pressure scheduling.
Function maxima can therefore hide local regressions.

### Concentration and regressions

Most of the current allocator's weighted improvement is in
`CoyoteBench_almabench:main`: under either scheduler, cost goes
44528 → 41624, with eight fewer spill reads and eight fewer allocator-created
copies. It emits 371 → 355 instruction lines. A pass-by-pass comparison shows
the instruction/read-count reduction first appearing at allocation, rather
than selection, placement or scheduling. This single function accounts for
about 92% of the current/current net weighted saving; the aggregate is not
evidence of broad speedups.

Regressions remain despite nonincreasing function pressure. Examples:

- `Misc_fbench:main`, current allocator with either scheduler: one extra
  emitted instruction and weighted cost 3459.25 → 3519.75.
- `Misc_salsa20:salsa20`, pressure/current: three extra emitted instructions,
  weighted cost 1706 → 1737.
- `CoyoteBench_huffbench:compdecomp`, current/two-phase: weighted cost
  4162.365 → 4163.753 and one extra emitted instruction. Placement removes one
  pre-allocation operation, but allocation ends with two more operations and
  one more newly created copy; layout reduces the emitted difference to one.
- `McGill_misr:main`, pressure/current: one extra allocator-created copy,
  157 → 158 emitted instructions and weighted cost 335.9375 → 336.1875.

The first three inspected pairs (almabench, huffbench and misr) have saved
pass-by-pass counts and assembly in the artifact directory. All six emitted
function files assembled successfully with `cc -c`.

### Scalar witnesses and conclusion

The six scalar inputs contain 16 groups / 68 loads across seven of 25 functions,
with a maximum group size of 16. Under current scheduling, all 25 functions have
unchanged static/weighted costs, emitted instruction counts, spill accesses and
new-copy counts for both allocators. Under pressure scheduling, only
`spectral-norm:main` changes: one extra copy/instruction for each allocator,
weighted cost +0.5 (current) or +5.5 (two-phase). Spill accesses and function
pressure peaks remain unchanged. Memory-form counts are unchanged throughout.

Parallel state exposes useful freedom and preserves the measured memory forms,
but this pressure-oriented scheduling experiment yields small, concentrated
static gains with some copy regressions. It does not yet establish a runtime
benefit or justify a latency/throughput claim. Useful follow-ups are copy/affinity
costs in schedule selection and controlled runtime measurements when the machine
is available. No scheduler or allocator default was changed for this experiment.

Artifacts: `build/state-dag-static/` contains `results.csv`, `summary.json`,
`summary.txt`, compiler diagnostics, input lists, hashes, pass-by-pass diagnoses,
assembly/object files and the test log. Metric definitions live in
`analysis/README.md`. Reproduce from the repository root:

```sh
uv run python scripts/state_compare.py --strict $(cat build/state-dag-static/inputs.txt)
uv run python build/state-dag-static/summarize.py
```

## 2026-09-27: Experimental local pressure scheduling

Working tree based on `ce7b0af7fe30fc145e1a5462c60c07f5a065977f`.
Implementation and input SHA-256 hashes are recorded in
`build/pressure-scheduler-research/manifest.json`; this entry measures those
uncommitted sources. The experiment is selected with `--scheduler=pressure`.
The current scheduler remains the default.

Compared both scheduling modes on the 58 previously supported native inputs
from `build/two-phase-static-preferences/ir/`, containing 267 functions. Each
mode parses its input afresh, follows the canonical pipeline, verifies MIR
between passes and emits assembly. Both allocator comparisons completed with
zero failed functions. Ten previously unsupported invoke/unwind inputs are not
part of this native set; separate invoke tests use the current allocator.

Function-level GPR peaks decrease in 36 functions and XMM peaks in 14; neither
bank increases in any function. These are maxima including clobber/fixed-register
footprints, so calls can hide improvements elsewhere. The same pre-allocation
pressure results apply to both allocators.

| Post-allocation metric | Allocator | Better functions | Equal | Worse | Sum, current → pressure |
| --- | --- | ---: | ---: | ---: | ---: |
| Static heuristic cost | current | 49 | 207 | 11 | 38289 → 37883 |
| Frequency-weighted cost | current | 50 | 202 | 15 | 525169.229 → 519921.172 |
| Static heuristic cost | two-phase | 49 | 205 | 13 | 39528 → 38633 |
| Frequency-weighted cost | two-phase | 46 | 205 | 16 | 625437.719 → 624532.817 |

Costs are instruction/memory heuristic units, not instruction counts or cycles.
Weighted sums treat each function as entered once; they are not a program's
execution mix. The comparison computes frequencies on each post-allocation CFG,
including edge blocks introduced by the two-phase allocator. It does not reuse
the existing before-allocation cost snapshot across those CFG changes.

Also compared the six scalar witness inputs (25 functions) from the earlier
allocation investigation. Whole-file static costs are:

| Scalar input | Current allocator, old → new | Two-phase allocator, old → new |
| --- | ---: | ---: |
| Quicksort | 194 → 195 | 202 → 192 |
| FLOPS-8 | 238 → 214 | 267 → 224 |
| n-body | 322 → 318 | 306 → 305 |
| recursive | 294 → 294 | 331 → 324 |
| salsa20 | 366 → 363 | 488 → 474 |
| spectral-norm | 315 → 314 | 310 → 309 |

All 12 scalar experimental outputs (six inputs, two allocators) were assembled
with `cc -c`. Executable unit tests checked spilled GPR and XMM phi permutations
with both schedulers and both allocators. No benchmark programs were timed;
these results establish pressure/cost changes and compilation checks, not a
runtime ranking. The regressions despite nonincreasing pressure peaks support
keeping this mode experimental and evaluating copy/affinity costs next.

Artifacts: `build/pressure-scheduler-research/`, containing per-function CSVs,
logs, aggregate metrics, hashes and the scalar assembly/object files. Reproduce
CSV comparisons with `uv run python scripts/schedule_compare.py --strict
[--regalloc=two-phase] INPUTS...`.

## 2026-09-27: Restrict spilling to the failed register constraints

Implementation `d5f0586`, compared with `3ecb464` on the six saved scalar
inputs from the preceding investigation. Two-phase now restricts victims to
the deficient role set from register matching, and at instructions considers
only implicated live-through roles. This prevents integer spills caused by
XMM pressure and avoids spilling mandatory read-only call arguments.

| Whole program, instructions | Libfirm pref | Default | Two-phase before | After |
|---|---:|---:|---:|---:|
| spectral-norm | 200 | 229 | 253 | 221 |
| FLOPS-8 | 150 | 175 | 199 | 189 |
| recursive | 194 | 203 | 251 | 220 |
| salsa20 | 320 | 259 | 320 | 320 |
| Quicksort | 137 | 127 | 128 | 128 |
| n-body | 254 | 236 | 232 | 221 |

The FLOPS-8 steady-state loop falls from 50 to 45 instructions and from 13
to eight stack references. It retains 30 FP arithmetic operations and two
register copies. The integer counter now stays in a register. Libfirm still
has 39 instructions and three stack references, and default has 43 and four;
whole-value splitting and spilled argument transfers remain opportunities.

In `fibFP`, the six unrelated integer callee-save pairs disappear, as does
the spill/reload of a dying call argument. Instructions fall from 38 to 24,
stack references from 20 to six. `takFP` falls from 68 to 49 instructions and
50 to 31 stack references. Libfirm's corresponding functions have 25/four
and 39/13, respectively, but its `fibFP` also has a different recursive
transformation. These counts do not establish runtime rankings.

Spectral-norm's `eval_A_times_u` and `eval_At_times_u` each fall from 59 to
44 instructions and 34 to 19 stack references. Libfirm still has 39/12 and
default 49/20. Existing array-memory versus SSA differences remain as noted
in the preceding investigation.

All six new outputs passed MIR verification and assembly, with unchanged
input hashes and pre-allocation snapshots. Default/libfirm results are reused
from the preceding comparison; neither implementation changed. Also recompiled
the 58 previously supported native benchmark inputs with two-phase: all passed
MIR verification and assembly. The ten known unsupported invoke/unwind inputs
were excluded. No benchmark execution or timing was performed.

Artifacts: `build/two-phase-pressure-witness/`, including source hashes, scalar
and native command records, objects, assembly and extracted FLOPS-8 loops.

## 2026-09-27: Further libfirm spot checks and pressure-reduction diagnosis

Measured `426fbfd`. Added six controlled scalar comparisons, using the same
frontend controls and libfirm revisions as the earlier spot checks. All six
compiled, passed MIR verification and assembled with both of our allocators.
Their input hashes and pre-allocation snapshots agree between allocators.
No benchmarks were executed or timed. The comparisons below focus on libfirm
advantages; whole-function counts still include other backend differences.

| Whole program, instructions | Libfirm pref | Default | Two-phase |
|---|---:|---:|---:|
| spectral-norm | 200 | 229 | 253 |
| FLOPS-8 | 150 | 175 | 199 |
| recursive | 194 | 203 | 251 |
| salsa20 | 320 | 259 | 320 |
| Quicksort | 137 | 127 | 128 |
| n-body | 254 | 236 | 232 |

### FLOPS-8: pressure reduction spills the wrong register family

Unlike FLOPS-3, this loop exceeds available XMM registers. The steady-state
paths, including their reload/backedge blocks, contain:

| Per iteration | Libfirm pref | Default | Two-phase |
|---|---:|---:|---:|
| FP arithmetic | 30 | 30 | 30 |
| Register copies | 1 | 4 | 2 |
| Stack references | 3 | 4 | 13 |
| Total instructions | 39 | 43 | 50 |

Instrumenting the existing pressure reducer exposes an actionable defect.
At its first failing block boundary, the XMM subproblem has 18 values and is
infeasible, while the integer/other subproblem with seven values is feasible.
Nevertheless it first rematerializes an integer constant and spills all six
integer callee-save values. At round 23, a MULSDrr has 17 XMM roles and one
integer role; only the XMM matching fails, but the chosen victim is the integer
induction argument. Spilling it introduces stack traffic for the loop counter
without helping the XMM constraint. The selector ranks all live candidates by
next use without identifying which resource caused the failure.

The demoted counter and FP accumulator then use separate incoming/local
stack slots. Repeated loads and stores between these slots contribute to the
13 loop stack references. Libfirm keeps the counter and accumulator in
registers and reloads three invariant FP values on the backedge. Its different
instruction schedule also contributes to its lower copy count, so simply
changing spill victims does not establish that our loop will match it.

### FP recursion: unused callee-save spills and overly broad splitting

`takFP` has 39/47/68 instructions and 13/20/50 stack references for
libfirm/default/two-phase. Both frontends leave three recursive call sites
and a loop in this function. Two-phase saves and restores all six integer
callee-saved registers despite never using them in the body. The same twelve
unnecessary instructions occur in its `fibFP`.

Spill traces confirm that both functions first spill RBX, RBP and R12-R15 at
a call where an XMM live-through value has no legal register. These integer
spills cannot repair that empty domain. Later whole-value splitting also
spills short-lived FP arguments: `takFP` stores a newly computed call argument
at 176(%rsp) and immediately reloads it into XMM0. This motivates identifying
the failing matching roles, not just filtering candidates by register class.
`fibFP` is less suitable for total-count comparison because libfirm converts
one recursive branch to a loop while our LLVM input retains both calls.

### Spectral-norm: memory phi transfers and call-crossing values

Each of `eval_A_times_u` and `eval_At_times_u` has 39/49/59 instructions and
12/20/34 stack references. Two-phase repeatedly stores the FP sum to its
incoming slot, loads that slot, stores to its local slot, calls `eval_A`, and
reloads the local slot. Its loop index has a similar two-slot transfer at the
outer header. Correct memory-phi coalescing would remove these transfers
where source and destination lifetimes permit; cycles still need explicit
parallel-transfer handling.

Libfirm keeps six integer loop values in callee-saved registers and has no
stack access in the inner loop. It reloads the running FP sum directly from
the program's output array. Our frontend instead carries that sum as SSA
across the call, requiring preservation. That specific advantage is not
solely allocator quality and should not be attributed to Belady spilling.

Salsa20 also exposes repeated store/reload pairs and incoming/local phi slots:
its kernel has 58/48/108 stack references, even though register copies are
34/10/13. Quicksort and n-body offer weaker libfirm leads. N-body in particular
calls sqrt in libfirm but uses hardware square roots in our output, so its
totals are not an allocation comparison.

The first priority is a failure witness from constraint matching: restrict
victims to values that can relieve the failing resource/role set. Libfirm's
`bespillbelady.c` runs per register class, filters values through
`arch_irn_consider_in_reg_alloc`, and retains reloaded values in a working set.
Our followups are that resource filtering, local resident intervals instead
of per-use reloads, and safe coalescing of spilled block arguments.

Artifacts: `build/libfirm-more-spotchecks/`, including all commands, input
hashes, assembly, objects, extracted FLOPS-8 loops and pressure traces. The
diagnostic wrappers produce byte-identical assembly to the original runs;
no allocator implementation was changed for this investigation.

## 2026-09-27: Two-phase allocation rebased onto shared commutation improvements

Measured `f701989`, with the two-phase work rebased onto main `ff49c94`.
This includes main's `b755df8`: broader legal x86 operand commutation and
default-allocator preference for a dying tied input. The rebase needed no
conflict resolution or additional allocator changes.

Repeated the five controlled scalar libfirm spot checks below using exactly
the saved LLVM IR and libfirm assembly. Both of our allocators compiled,
verified and assembled all five inputs. These are static assembly counts;
no benchmark was executed or timed. Frontend controls, libfirm revisions and
counting rules are unchanged from the earlier spot checks.

The most directly comparable case is the FLOPS-3 loop:

| Per iteration | Libfirm pref | Default | Two-phase |
|---|---:|---:|---:|
| FP arithmetic | 17 | 17 | 17 |
| Register copies | 4 | 3 | 3 |
| Loop control | 3 | 2 | 2 |
| Total instructions | 24 | 22 | 22 |
| Stack references | 0 | 0 | 0 |

Both allocators needed 11 copies and 30 instructions immediately before the
rebase; two-phase had needed 19 copies and 38 instructions before its affinity
improvements. Commutation now keeps the Horner accumulator in its dying input's
register. The two-instruction advantage over libfirm consists of one fewer
copy and one fewer loop-control instruction; the latter is a separate backend
difference, not an allocator improvement.

| Whole program, instructions | Libfirm pref | Default | Two-phase |
|---|---:|---:|---:|
| sieve | 52 | 58 | 43 |
| nsieve-bits | 89 | 88 | 73 |
| fib2 | 34 | 38 | 36 |
| FLOPS-3 | 110 | 123 | 141 |
| Richards | 528 | 432 | 453 |

Whole-program counts still include middle-end and instruction-selection
differences and do not establish allocator rankings. In particular, FLOPS-3
has 2/12/29 stack references for libfirm/default/two-phase, despite the common
spill-free loop. Conservative pressure reduction and constants kept across
setup calls remain sources of excess memory traffic.

Richards `schedule` has 72/59/53 instructions and 12/8/2 stack references;
`handlerfn` has 37/34/34 instructions and no stack references. The scalar `fib`
function has 17/21/19 instructions, each with four stack references. Two-phase
has eliminated its register copies there, but unlike default it still saves
registers before testing the base case.

Artifacts: `build/libfirm-spotchecks-rebased/`, with command records, input IR,
assembly, objects, per-function analysis and extracted FLOPS-3 loop bodies.
An additional native FLOPS-3 compile verified and assembled with two-phase;
the shared commutation fixture also selects `vfmadd231ss` with two-phase.

## 2026-09-27: Two-phase affinity matching and deferred transfers

Implementation: `d42af3f`, compared with `b562f28`. Changes affect only the
experimental allocator: minimum-cost assignment, bounded frequency-weighted
affinity propagation, legal tied-input commutation, producer retargeting
before parallel-transfer serialization, and longer-cycle swap lowering.
Shared target/backend followups were handed off in `/tmp/improve.txt`.

Repeated the compile-only comparison on identical hashes for all 68 inputs.
Default costs and instruction counts match the preceding paired comparison.
Default compiled 68/68 and two-phase 58/68, retaining the same ten unsupported
invoke/unwind cases. Successful outputs passed MIR verification and assembly.
No benchmark was executed or timed. Costs retain the prior per-function-entry
frequency model and are not runtime predictions.

The initial sweep found one additional failure in Shootout/lists: a compare
commutation probe tried to invert an unsupported condition code. Restricting
probes to tied-result instructions fixed it; lists was recompiled successfully.
Other successful outputs were retained, since untied compare/test probes could
not improve the assignment objective and were never selected. The manifest
records this retry and both initial/final source hashes are preserved.

| Geometric mean two-phase/default | Before | After |
|---|---:|---:|
| Final unweighted cost | 1.156 (+15.6%) | 1.049 (+4.9%) |
| Final frequency-weighted cost | 1.180 (+18.0%) | 1.062 (+6.2%) |
| Assembly instructions | 1.185 (+18.5%) | 1.034 (+3.4%) |

Across the 58 pairs, two-phase now has lower unweighted cost than default in
23 programs, ties 2, and loses 33; weighted cost wins 18, ties 2, and loses 38.
Compared with the previous two-phase implementation, unweighted cost improves
in all 58 programs and weighted cost in 56. Weighted regressions remain in
Stanford/Quicksort (+1507.5 units, +4.6%) and Misc/mandel-2 (+54.4, +0.3%).

| Program | Unweighted default | Two-phase before | After | Weighted default | Two-phase before | After |
|---|---:|---:|---:|---:|---:|---:|
| Richards | 1195 | 1272 | 1194 | 874.8 | 950.5 | 887.5 |
| FLOPS | 2916 | 3650 | 3412 | 5128.6 | 6815.0 | 6338.8 |
| n-body | 1489 | 1676 | 1632 | 4781.9 | 4971.8 | 4825.1 |
| salsa20 | 439 | 614 | 582 | 2001.5 | 2703.0 | 2623.5 |
| exptree | 1654 | 1853 | 1636 | 3832.3 | 6162.9 | 4164.1 |
| fib2 | 51 | 59 | 49 | 76.0 | 106.5 | 81.0 |

Added copies/swaps fall from 5,874 to 2,662, versus default's 3,037, counting
MOV64rr/MOVAPSrr/VMOVAPSrr/XCHG64rr relative to pre-allocation MIR. Added stack
traffic is unchanged: two-phase still has 3,998 reads and 1,780 writes, versus
default's 2,617 and 1,445. Fewer copies therefore do not establish a universally
better allocation: the conservative pressure phase still adds more memory
traffic.

The controlled scalar FLOPS-3 loop from the libfirm spot checks now needs
11 copies instead of 19, matching default; its 17 arithmetic operations and
zero stack accesses are unchanged. Libfirm still needs only four copies.
Shared scalar-FP commutation support remains a separate task. In scalar fib,
the loop values now stay in callee-saved registers, the backedge swap is gone,
and ABI saves reload directly into their required registers.

Full comparison artifacts: `build/two-phase-static-preferences/`, including
`report.md`, `comparison.csv`, `manifest.json`, source hashes, assembly and
objects. Targeted scalar assembly is in
`build/libfirm-spotchecks/updated-{fib,flops}.s`.

## 2026-09-27: Libfirm preference-allocation spot checks

Our commit: `517a3ae` (allocator implementation `37c8dd0`). Cparser commit:
`81330da3ee9650c88a1afdc93de654b9dfd9fb78`; libfirm:
`114012d1d93427e63ba2f2ab51318e8a1b92f06c`. The requested binary was absent,
so `make -C ~/dev/firm -j8` built it without source changes. Its dirty version
suffix reflects the preexisting libfirm submodule revision change.

Compiled sieve, nsieve-bits, fib2, FLOPS-3, and Richards with
`-m64 -mregalloc=pref -mspill-algo=belady -fomit-frame-pointer`. Explicit
selection matters: cparser defaults to chordal allocation. All outputs were
assembled, with backend verification enabled; our outputs also passed MIR
verification after every pass. No benchmark was executed or timed.

The initial native O3 comparison exposed substantial middle-end differences:
LLVM unrolls nsieve's outer loop and uses unrolling/FMA in FLOPS-3, while
libfirm heavily inlines recursive fib. A second comparison used
`-O3 -march=x86-64 -fno-inline -fno-unroll-loops` in both compilers. Clang also
disabled vectorization and FP contraction; cparser disabled `ivopts` for
FLOPS-3 to avoid introducing a different floating-point recurrence.

The clearest comparison is FLOPS-3's scalar loop. All three perform the same
17 scalar FP arithmetic operations per iteration, with no stack accesses:

| Instructions per iteration | Libfirm pref | Default | Two-phase |
|---|---:|---:|---:|
| FP arithmetic | 17 | 17 | 17 |
| Register copies | 4 | 11 | 19 |
| Loop control | 3 | 2 | 2 |
| Total | 24 | 30 | 38 |

Libfirm keeps the Horner accumulator in one register. Our operand orientations
repeatedly tie the destination to a still-live coefficient or intermediate;
two-phase adds more moves to preserve the previous accumulator before copying
that live value. This is an operand-choice/assignment problem in a spill-free
loop. The target's commutation hook currently covers selected 32-bit integer
operations, not scalar FP; default invokes it only under a desired-register
condition, and two-phase does not invoke it. Improving this requires both
target legality support and allocator preference handling.

With inlining disabled, fib has 17/21/26 instructions for libfirm/default/
two-phase, respectively, and four stack references in each. Libfirm and
default keep loop values in callee-saved registers across recursive calls.
Two-phase moves them into RBX/RBP at each call and uses a backedge swap. Its
epilogue also reloads saved RBX/RBP into temporaries and copies them to their
ABI registers, whereas the others reload directly. These are concrete cases
for call-crossing affinities, fixed-use preferences, and deferred transfer
optimization. Default's extra instructions over libfirm also include a
base-case path that bypasses frame setup/saves, so static count alone misses
that benefit.

There is no universal libfirm advantage in these checks. Without inlining,
Richards handlerfn has 37/34/36 instructions and no stack accesses; schedule
has 72/59/55 instructions and 12/8/2 stack references. Nsieve-bits has 89/88/90
instructions and 12/23/6 stack references, but 24/18/35 register moves.
Stack references include ABI saves/restores and are not necessarily spills.
These are assembly counts, not the preceding MIR cost units or cycle estimates.

`build/libfirm-spotchecks/report.md` contains the full methodology, native and
controlled tables, and assembly examples. That directory preserves build and
compiler logs, command manifests, assembly/objects for all three compilers,
per-function counts, and extracted FLOPS loop bodies. `run.py`, `scalar.py`,
and `analyze.py` reproduce the comparisons and assembly counts. Remaining
middle-end differences prevent treating whole-program counts as an allocator
ranking; the spill-free FLOPS loop is the strongest isolated observation.

## 2026-09-27: Full static comparison after two-phase ordering changes

Compiler commit: `b562f28` (allocation-order implementation `37c8dd0`). Reran
both allocators over all 68 unique programs from the 72 enabled benchmark
entries, using the same methodology as the earlier `b0880f8` comparison below.
All input IR hashes match that run. Successful outputs passed MIR verification
after every pass and assembled; no benchmark was executed or timed.

Coverage is unchanged: default (`current`) compiles 68/68; two-phase compiles
58/68, with the same ten unsupported invoke/unwind cases. The paired comparison
therefore covers 58 programs and 267 functions. Default costs and assembly
counts for those pairs match the earlier run. No final frequency caps were
needed. Weighted costs still give every function one entry, not its actual
call frequency, and are not runtime predictions.

| Metric, geometric mean two-phase/default | Previous | Now |
|---|---:|---:|
| Final unweighted cost | 1.364 (+36.4%) | 1.156 (+15.6%) |
| Final frequency-weighted cost | 1.290 (+29.0%) | 1.180 (+18.0%) |
| Emitted assembly instruction count | 1.459 (+45.9%) | 1.185 (+18.5%) |

Two-phase wins on unweighted cost in 2/58 programs and on weighted cost in
4/58; all other pairs regress against default, with no ties. Weighted wins
are `BenchmarkGame/nsieve-bits` (-19.3%), `Adobe-C++/functionobjects` (-5.7%),
and both C and C++ Shootout heapsort (-2.2% each). The unweighted wins are
nsieve-bits (-10.6%) and Shootout/sieve (-7.9%); sieve still loses on weighted
cost.

| Program | Unweighted default | Two-phase | Change | Weighted default | Two-phase | Change |
|---|---:|---:|---:|---:|---:|---:|
| Misc/richards_benchmark | 1195 | 1272 | +6.4% | 874.8 | 950.5 | +8.7% |
| Misc/flops | 2916 | 3650 | +25.2% | 5128.6 | 6815.0 | +32.9% |
| BenchmarkGame/n-body | 1489 | 1676 | +12.6% | 4781.9 | 4971.8 | +4.0% |
| Misc/salsa20 | 439 | 614 | +39.9% | 2001.5 | 2703.0 | +35.0% |
| BenchmarkGame/nsieve-bits | 283 | 253 | -10.6% | 1819.8 | 1468.4 | -19.3% |

Across the paired programs, added copies/swaps (MOV64rr, MOVAPSrr, VMOVAPSrr,
XCHG64rr, relative to pre-allocation MIR) drop from 12,655 to 5,874 for
two-phase; default adds 3,037. Added symbolic stack traffic is unchanged for
each program, including frequency-weighted counts:

| Added post-allocation operations | Default | Two-phase |
|---|---:|---:|
| Stack reads | 2617 | 3998 |
| Stack writes | 1445 | 1780 |
| Frequency-weighted stack reads | 28383.6 | 82991.9 |
| Frequency-weighted stack writes | 10914.3 | 13466.3 |

This isolates a large assignment improvement while leaving the conservative
spill phase's extra memory traffic. Compared with its own previous version,
two-phase improves unweighted cost in 51 programs, ties 6, and regresses 1;
weighted cost improves in 49, ties 5, and regresses 4. The material weighted
regression is `McGill/exptree`: 4932.2 -> 6162.9 (+25.0%), despite unweighted
cost falling 2184 -> 1853. The other weighted regressions are small: C++ wc
(+3.1 units), fbench (+2.0), and Stanford Perm (+1.8). Ordering alone therefore
does not ensure a lower frequency-weighted cost.

Artifacts are preserved separately in `build/two-phase-static-b562f28/`:
`report.md` has every pair, `comparison.csv` the table, `functions.json`
per-function costs, and `manifest.json` input hashes and results. Assembly,
objects, and diagnostics are in the allocator subdirectories. `compare.py`
and `report.py` reproduce this run; `compare_previous.py` checks the old/new
inputs and paired default costs and writes the analysis captured in
`previous-comparison.txt`. Earlier artifacts remain in `build/two-phase-static/`.

## 2026-09-27: Two-phase allocation with weighted predecessor chains

Implementation: `37c8dd0`, compared with the storage-order baseline `b0880f8`
and the isolated RPO experiment described below. Recompiled the same saved
Richards IR, verified every pass, and assembled the result; no benchmark
execution or timing. Costs use the same model and frequency conventions as
the full comparison below.

| Richards metric | Current allocator | Two-phase storage order | Two-phase RPO | Two-phase weighted chains |
|---|---:|---:|---:|---:|
| Final unweighted cost | 1195 | 1731 | 1272 | 1272 |
| Final weighted cost | 874.772 | 1087.365 | 949.834 | 950.489 |
| Assembly instructions | 744 | 1295 | 836 | 836 |
| handlerfn register copies | 6 | 147 | 9 | 9 |
| handlerfn final weighted cost | 58.671875 | 88.984375 | 59.046875 | 59.046875 |

The intended libfirm chain heuristic retains the large improvement exposed
by RPO, but does not improve on RPO in this example. Its small weighted-cost
increase is confined to `schedule`: post-allocation opcode counts and weighted
counts match RPO, while final register-copy weighted cost rises by 0.655 after
the later passes. No claim of a runtime improvement is implied.

Artifacts: `build/two-phase-static/handlerfn/firm-order-richards.{json,s,o}`
and `firm-order.log`. The earlier baseline and RPO artifacts are preserved.
The full 68-program comparison was not repeated for this ordering change.

## 2026-09-27: Static comparison of current and two-phase allocation

Compiler commit: `b0880f8`. Both configurations use that commit, differing only
in `CGContext.regalloc` (`current` or `two-phase`). No benchmarks were executed
or timed; successful outputs were compiled through the complete pipeline,
verified after every pass, and assembled with clang.

The default `scripts/benchmarks.toml` has 72 enabled entries but 68 distinct
source/flag combinations. Runtime argument variants were deduplicated. Input
IR was generated once per combination with clang 21.1.8, `-O3 -march=native`,
the harness's suite flags, and hardening disabled. Both allocators consumed
identical SHA-256-checked IR and had matching pre-allocation cost snapshots.

**Coverage:** current compiled all 68 programs; two-phase compiled 58. Its ten
failures were the explicit unsupported invoke/unwind case: Misc-C++/bigfib and
Shootout-C++/{ary2, lists, lists1, moments, reversefile, sieve, spellcheck,
strcat, wordfreq}. Entire failed programs are excluded from paired statistics,
including functions compiled before reaching the unsupported invoke.

Costs use `X86CostModel`: one unit per ordinary instruction plus one for each
load/store trait. Final costs are measured after frame lowering, block layout,
and false-dependency breaking. Weighted costs use predicted block visits per
function entry; program totals give each function one entry, not its actual
call frequency. These are heuristic comparisons, not predicted cycles.
Frequencies are recomputed after CFG changes; no frequency caps were needed.

Across the **58 complete pairs (267 functions)**:

| Metric | Geometric mean two-phase/current | Median ratio |
|---|---:|---:|
| Final unweighted cost | 1.364 | 1.335 |
| Final frequency-weighted cost | 1.290 | 1.280 |
| Emitted assembly instruction count | 1.459 | 1.402 |

Both cost metrics increase in every whole-program pair. Some individual
functions improve: Richards' `schedule` has unweighted cost 112 -> 108, though
its weighted cost increases from 115.0 to 119.9 (+4.2%).

| Program | Unweighted current | Two-phase | Change | Weighted current | Two-phase | Change |
|---|---:|---:|---:|---:|---:|---:|
| Misc/richards_benchmark | 1195 | 1731 | +44.9% | 874.8 | 1087.4 | +24.3% |
| Misc/flops | 2916 | 3804 | +30.5% | 5128.6 | 6904.3 | +34.6% |
| Misc/flops-1 | 227 | 297 | +30.8% | 1157 | 1367 | +18.2% |
| Misc/flops-2 | 210 | 282 | +34.3% | 970 | 1209 | +24.6% |
| Misc/flops-3 | 195 | 258 | +32.3% | 675 | 734 | +8.7% |
| Misc/flops-4 | 226 | 309 | +36.7% | 726 | 929 | +28.0% |
| Misc/flops-5 | 290 | 369 | +27.2% | 1321 | 1539 | +16.5% |
| Misc/flops-6 | 287 | 366 | +27.5% | 1288 | 1516 | +17.7% |
| Misc/flops-7 | 172 | 218 | +26.7% | 642 | 688 | +7.2% |
| Misc/flops-8 | 285 | 383 | +34.4% | 1288 | 1653 | +28.3% |
| BenchmarkGame/n-body | 1489 | 1790 | +20.2% | 4781.9 | 5056.9 | +5.8% |
| Misc/salsa20 | 439 | 640 | +45.8% | 2001.5 | 2725.5 | +36.2% |

The immediate post-allocation snapshots help distinguish spilling from copying.
Counts below are additions relative to identical pre-allocation MIR. Copies
and swaps count MOV64rr, MOVAPSrr, VMOVAPSrr, and XCHG64rr; stack accesses are
operations with symbolic stack addresses, separated by load/store traits.

| Program | Added stack reads/writes current | Two-phase | Added copies/swaps current | Two-phase |
|---|---:|---:|---:|---:|
| Richards | 40 / 35 | 36 / 24 | 29 | 591 |
| FLOPS combined | 239 / 86 | 425 / 145 | 210 | 570 |
| n-body | 84 / 64 | 164 / 78 | 98 | 200 |
| salsa20 | 28 / 27 | 94 / 34 | 19 | 72 |

Richards therefore exposes a substantial assignment/affinity problem even
where pressure reduction saves stack traffic. Its helpers also grow without
spilling: `handlerfn` has weighted cost 58.7 -> 89.0 with zero stack accesses
in either allocation. Even hello-world gains a copy: current places the
string address directly in RDI, while two-phase creates it in RAX and copies
it to RDI before `puts`. This supports prioritizing fixed-use preferences,
tied-result affinities, and block-boundary coalescing alongside local spill
working sets. FLOPS and salsa20 additionally expose the conservative spill
phase's extra reloads. These observations are about this initial adaptation,
not evidence against libfirm's full allocator.

Artifacts in this worktree are under `build/two-phase-static/` (gitignored):
`report.md` contains every paired program, `comparison.csv` the numeric table,
`functions.json` the per-function differences, and `manifest.json` the input
hashes, outcomes, and snapshots. Each allocator directory holds assembly,
objects, JSON snapshots, and diagnostics. `compare.py` reruns the compile-only
sweep with four workers; `report.py` regenerates the tables. The comparison
hooks recompute frequencies explicitly, since the ordinary regalloc cost hook
assumes the allocator preserves the CFG and two-phase can split edges.

### Isolating the handlerfn regression

Richards' `handlerfn` was selected because neither allocator uses spill slots
there. The initial two-phase adaptation nevertheless adds 147 register copies,
versus six for current. Instrumenting parallel transfers attributes 123 of
those copies to edges and 24 to instruction constraints.

The assignment walk in `regalloc/preference.py:allocate_preferences()` visits
`function.blocks` in storage order. That order places the return block and
several consumers before their predecessors. `localize_live_ins()` has turned
live-through values into flexible block arguments, and unprocessed incoming
arguments have no assigned register. The predecessor-vote mechanism then has
no information. It assigns arbitrary registers to the six incoming callee-save
values as well as the actual computation's values. Edge reconciliation must
implement those arbitrary assignments and later undo them.

One particularly clear path adds fourteen copies around a single pointer
store: six callee-save values move into caller-save registers, the pointer
values move too, and the saved values then move back. There is neither a call
nor a pressure spill on that path. The overhead is an implementation mistake
in traversal/preference interaction, not inherent in separating spilling from
assignment. Libfirm's `beprefalloc.c` explicitly constructs an allocation order
that processes important predecessor chains first, using RPO-derived costs.

A controlled process-local experiment changed only the assignment loop from
storage order to reverse postorder. It did not reorder the function's block
list, change spilling, or change the compiler files. The same Richards IR was
compiled, verified, and assembled again:

| handlerfn metric | Current | Two-phase baseline | Two-phase RPO experiment |
|---|---:|---:|---:|
| Inserted register copies | 6 | 147 | 9 |
| Edge copies | not instrumented | 123 | 5 |
| Instruction-constraint copies | not instrumented | 24 | 4 |
| Final unweighted cost | 166 | 308 | 169 |
| Final weighted cost | 58.671875 | 88.984375 | 59.046875 |
| Stack loads/stores | 0 / 0 | 0 / 0 | 0 / 0 |

The remaining gap is only +1.8% unweighted and +0.6% weighted for this function.
Assembly still shows missed fixed-use affinities: the printf format address
lands in RCX then moves to RDI; on one printf path zero is formed in EDX then
moved to EAX; a conditional-move result also needs a return-register copy.
Those are reasons to add forward fixed-use/result preferences after fixing
the traversal order.

Applied to all functions of Richards in the same isolated experiment, RPO
reduces total unweighted cost from 1731 to 1272 (current: 1195), and weighted
cost from 1087.4 to 949.8 (current: 874.8). The smaller `schedule` discrepancy
is unchanged, so traversal alone does not address every remaining difference.

`build/two-phase-static/handlerfn/` contains before/after MIR, assembly,
`experiment.py`, per-phase snapshots, and copy attribution. The experiment
patches the allocation function in memory and leaves repository code alone.

## 2026-09-26: BMI2 shifts, rotates and unsigned high products

Baseline: `6380dd9`. Implementation: `d012963`.

A survey of LLVM's native assembly for the enabled benchmarks found three
useful groups: variable shifts in nsieve-bits, huffbench and exptree; constant
rotates in salsa20; and unsigned high products for constant division in
bigfib, heapsort and random. LLVM selected no BZHI, PDEP or PEXT in this set.

ISel now selects SHLX/SHRX/SARX, RORX and MULX64Hrr under the function's BMI2
feature. The first group removes the fixed RCX count and destination tie;
RORX also removes the destination tie and flag clobber. MULX64Hrr consumes
RDX but can place its high result in any general register, retaining no low
result and defining no flags. The generated opcode definitions already
modeled these constraints. The high-only MULX pseudo required an assembly
expansion, duplicating the destination as LLVM does.

The scope is variable scalar shifts, constant 32/64-bit rotates, and unsigned
64-bit high products in constant division/remainder. Immediate shifts,
variable rotates, signed high products, and overflow-producing multiplies
keep their existing forms. BZHI, PDEP/PEXT, direct BMI2 intrinsics, and more
general wide multiplication remain future work. Feature tests cover CPU
implications, explicit disablement, and BMI2 without AVX or BMI1. Execution
tests also exposed and fixed an existing i1..i4 shift-count bug: both legacy
and BMI2 instructions read five count bits, including previously unmasked
register garbage above the LLVM count width.

All 72 enabled benchmark entries build and pass their output checks with
the changes. The final full suite passes with 3,333 passed and 13 skipped;
lint is clean. Native shift tests cover all scalar widths through i64, and
constant-division tests run with and without BMI2, including signed cases
that retain their previous selection.

Static counts from the comparison builds:

| Program | Instructions before / after | Stack accesses before / after |
|---|---:|---:|
| nsieve-bits | 233 / 227 | 16 / 16 |
| huffbench | 1,001 / 1,000 | 91 / 91 |
| exptree | 1,202 / 1,198 | 125 / 124 |
| salsa20 | 312 / 312 | 55 / 55 |
| bigfib | 2,463 / 2,458 | 490 / 490 |
| Shootout/heapsort | 245 / 233 | 10 / 4 |
| Shootout-C++/heapsort | 245 / 233 | 10 / 4 |
| Shootout/random | 125 / 111 | 2 / 2 |

In salsa20 the 32 ROL instructions simply become RORX with the same source
and destination; there is no static instruction or spill reduction. In
heapsort, freeing the high multiply's result avoids keeping the array
pointer in a stack slot through the initialization loop.

Runtime timing is deferred to integration with `main`; the preliminary
run was stopped before it produced a complete report. Artifacts under
`build/bmi2/`: `check.json` records all 72 output checks,
`compare-check.json` and `mulx-check.json` record the static comparisons,
`full-test-final.log` and `lint.log` record validation, and `timing.log`
contains only the interrupted run's progress. `baseline/` preserves the
comparison checkout at `6380dd9`.

## 2026-09-26: non-negative FP conversions and 128-bit VEX selection

Baseline: `5c20eb2`. Conversion-only: `c395953`. Combined: `8e5a6da`.
The first change honors scalar `uitofp nneg` and known-zero sign bits. The
second selects VEX three-address forms under AVX and gives integer-to-FP
conversions an independent zero passthrough input. Its timing effect includes
both reduced copying and breaking the destination dependency of conversions.

All 72 enabled benchmark entries compile and match their reference outputs
with both changes. All nine FLOPS programs also match their references under
the baseline, conversion-only, combined, and llc configurations. The full
suite passes with 3,160 passed and 13 skipped; lint is clean.

These measurements use **CPU 15, an efficiency core**, one code position and
the median of three runs, with identical native-optimized input IR across all
four configurations. FLOPS entries are not marked layout-sensitive in the
benchmark list. The harness warned about a load average of 2.4 at startup;
no per-core disturbance was reported. These are not directly comparable to
the older performance-core measurements quoted in the investigation notes.

Cycles below are billions; the final column compares the combined changes
against the baseline.

| Program | Before | Conversion only | Combined | llc | Cycle change |
|---|---:|---:|---:|---:|---:|
| flops | 25.093 | 21.663 | 14.791 | 14.776 | -41.1% |
| flops-1 | 2.509 | 2.509 | 2.516 | 2.515 | +0.3% |
| flops-2 | 1.720 | 1.720 | 1.720 | 1.721 | +0.0% |
| flops-3 | 2.860 | 2.861 | 2.879 | 2.926 | +0.7% |
| flops-4 | 8.828 | 6.518 | 1.462 | 1.451 | -83.4% |
| flops-5 | 10.166 | 7.555 | 2.703 | 2.696 | -73.4% |
| flops-6 | 10.146 | 7.572 | 2.479 | 2.468 | -75.6% |
| flops-7 | 5.599 | 3.795 | 3.809 | 3.801 | -32.0% |
| flops-8 | 4.723 | 2.956 | 2.682 | 2.663 | -43.2% |

The summed cycles across these nine programs fall from 71.64 billion to
35.04 billion (51.1%); summed instructions fall from 72.01 billion to
51.82 billion (28.0%). All combined cycle counts are within about 2% of llc
on this core, although llc executes fewer instructions (42.52 billion total).
Small changes in flops-1/2/3 are effectively flat. In flops-7, VEX cuts
instructions further but adds no cycle benefit beyond the conversion change.

For flops-5/6/7/8, the number of static integer-to-FP instructions halves
from six to three. Flops-7 falls from 195 to 138 static instructions, and its
MOVAPS/VMOVAPS copy count falls from 25 to 3. Remaining differences include
copies required by the selected FMA form and register pressure from constants
and loop invariants; the cycle parity here does not establish parity on
other cores.

Artifacts under `build/flops/`: `timing.json` and `timing.log` hold all four
configurations; `check-final.json` records all 72 benchmark output checks;
`full-test.log`, `native-final.log`, and `lint.log` record verification.
Detached `baseline/` and `nneg/` worktrees preserve the two comparison commits.

## 2026-09-26: breaking false dependencies of partial register writes

Implementation: the commit after `5c20eb2`, against `5c20eb2`, `-r 3`, one
code position (none of these is layout-sensitive), pinned to CPU 1 while
another agent's benchmarks ran on CPUs 4 and 6; results flagged for a busy
sibling thread took up to 9% longer. Cycles:

| | before | after | llc |
|---|---|---|---|
| flops-1 | 1.42G | 1.42G | 1.33G |
| flops-2 | 1.11G | 1.11G | 1.10G |
| flops-3 | 1.42G | 1.42G | 1.43G |
| flops-4 | 6.68G | 1.11G | 1.09G |
| flops-5 | 7.37G | 1.82G | 1.45G |
| flops-6 | 7.35G | 1.74G | 1.38G |
| flops-7 | 4.49G | 1.52G | 1.27G |
| flops-8 | 3.89G | 1.85G | 1.46G |
| flops (all eight, CPU 7, busier) | 17.4G | 8.37G | 7.77G |
| spectral-norm | 1.37G | 641M | 643M |
| mandel | 1.14G | 702M | 719M |
| mandel-2, n-body, salsa20 | | unchanged | |

The kernels waited for the result of the previous step's FMA chain in the
register their `cvtsi2sd` wrote; now the steps overlap as in llc's code.

flops-5 and flops-6 had taken 2.8G and 2.7G in the morning: `e694051`
("Keep loop constants in registers and unused saved values in memory")
raised them to 7.4G and 7.7G (bisected over the day's commits at CPU 1),
by the look of it by placing the conversions' destinations in registers
of long chains. With the break they take 1.8G and 1.7G. What is left of
the gap to llc on flops-5 to -8 is the unsigned conversion that ignores
`nneg` and the two-operand SSE copies.

## 2026-09-26: account for sunk frequencies before CSE

Implementation: `a17cd1c`, compared against `69e27e1`. Placement declines CSE
when the predicted merged instruction frequency exceeds the sum of the two
separate placements. The frequency allowance is 1.0 for these measurements.

All 72 enabled benchmark entries compile and pass output checks in both
configurations, using identical input IR. Assembly changes for 33 entries.
In Richards, zero constants used only by error paths stay on those paths
instead of being shared above them. `schedule` itself is byte-for-byte
unchanged as assembly; the whole program has 744 static instructions instead
of 745, with the same 76 static stack accesses.

Timing uses CPU 15 (an efficiency core), four code offsets and three runs per
offset, averaging the position medians. The harness warned about a load
average of 2.0 at startup; no per-core disturbance was reported. The cycle
changes are effectively flat, well below the variation across positions.

| Program | Before cycles | After cycles | Cycle change | Instruction change |
|---|---:|---:|---:|---:|
| Richards | 1.6575 billion | 1.6564 billion | -0.1% | -0.8% |
| Queens, n=13 | 2.2071 billion | 2.2074 billion | +0.0% | -0.004% |

Stanford/Towers was also selected, but its configuration only checks output
and supplies no timing counters. Its static instruction count falls from
459 to 457; static stack accesses stay at 51.

Artifacts under `build/placement-cse/`: `check.json` contains the complete
before/after output checks and compilation times; `timing.json` and
`timing.log` contain the counters and timing setup. The detached `baseline/`
worktree preserves the measured starting commit.

## 2026-09-26: keep Richards' constants and saved values out of the loop

Implementation: `e694051`, compared against `343c1d4`. The allocator now
accounts for repeated loop-entry rematerialization, prefers evicting values
the loop never reads, and removes unused register obligations before emitting
edge transfers.

In Richards' `schedule`, the zero and the masks 3 and 244 are initialized once
in RBX, R14 and R15. The loop no longer reloads the caller's saved RBX/R15 or
stores RBX again on the skip path. These incoming values stay in memory until
exit. The tradeoff is a 40-byte frame instead of 24 bytes and three additional
save/restore pairs outside the loop. The function has 72 static instructions
instead of 74; total static stack accesses increase from 7 to 10, while the
loop itself has none.

All 72 enabled benchmark entries compile and pass output checks before and
after, using identical IR hashes. This includes the high-pressure `flops`
case that exposed removed block arguments during development. The full test
suite passes with 3,141 passed and 13 skipped. Native and MIR regressions cover
the reduced Richards shape, all switch paths, early exits, surviving constants,
saved registers, nested-loop pressure, and serialized SSA.

Timing below uses **CPU 15, an efficiency core**, with four code positions
(0, 16, 32, 48 bytes), three runs per position, and the mean of the position
medians. No sibling-thread disturbance was reported. An initial CPU 3 run
reported interference and is retained only as an artifact, not the basis of
these cycle comparisons.

| Program | Before cycles | After cycles | Cycle change | Instruction change |
|---|---:|---:|---:|---:|
| Richards | 1.788 billion | 1.652 billion | -7.6% | -12.7% |
| Queens, n=13 | 2.193 billion | 2.207 billion | +0.6% | -12.6% |
| Stanford/Towers | 33.38 million | 33.50 million | +0.4% | +0.02% |

Richards remains sensitive to code position: the after-build's position
medians range up to 8% from their mean. Queens and Towers show essentially
unchanged cycle counts in this run, despite the reduction in Queens'
instructions. Towers is a short-run regression check, using the suite's saved
IR as a local input to enable timing. `llc -O2` on the same Richards IR measured
1.543 billion cycles and 3.944 billion instructions: our after-build still uses
about 7.1% more cycles and 3.6% more instructions on this core.

Artifacts under `build/richards-regalloc/`:

- `check-all.json` contains the before checks and an intermediate after build;
  `check-final.json` contains all 72 successful final after checks. Their input
  IR hash maps match exactly. Assembly is in `bench-all/before/` and
  `bench-final/after/`.
- `timing-e.json` and `timing-e.log` contain the clean timing run, its command,
  hashes and per-position ranges. `timing.json` / `timing.log` contain the
  disturbed CPU 3 run.
- `full-final.log` and `lint-final.log` record the final verification.
- `baseline/` is a detached checkout of `343c1d4` using this worktree's
  generated target tables.

## 2026-09-26: preserve locally displaced values in free registers

Implementation: `f79c01e`, compared against its base `a279ac1`. Fixed-register
displacement and call clobbers can copy a block-local value into a free register
instead of spilling. A subsequent spill uses the first preservation point;
unused preservation chains are removed.

Ran all 34 enabled entries in `scripts/benchmarks.toml` through both checkouts
with `scripts/bench.py --no-run`. This option still executes each program and
checks its output. All 68 configurations pass. Both checkouts consume the same
IR, generated with the runner's default `-march=native`. Ten entries, covering
nine programs because wc has two input sizes, change assembly; the other 24
are byte-identical.

Static counts for the changed programs (these are not execution counts):

| Program | Instructions before → after | RSP accesses before → after |
|---|---:|---:|
| BenchmarkGame/recursive | 205 → 205 | 48 → 46 |
| Shootout-C++/ackermann | 84 → 84 | 10 → 8 |
| Shootout-C++/heapsort | 329 → 330 | 10 → 9 |
| Shootout/fib2 | 38 → 38 | 6 → 4 |
| Shootout/heapsort | 329 → 330 | 10 → 9 |
| Shootout/lists | 764 → 764 | 78 → 76 |
| Shootout/methcall | 143 → 145 | 22 → 20 |
| Shootout-C++/wc, both input sizes | 161 → 161 | 25 → 21 |
| Shootout/objinst | 189 → 191 | 28 → 26 |

Every changed entry has fewer stack accesses, although some require additional
register copies. The native regression fixture also shows a variable shift
preserving an incoming RCX value with a register copy and no frame. Its
preserve-then-spill case stores RCX before the shift-count assignment and retains
no unused preservation copies.

A timing run was abandoned when another benchmark run started on the same
machine and core. No runtime or compile-time speedup is claimed. Artifacts are
under `build/regalloc-preserve/`: `bench-check.json` records IR hashes, statuses
and static counts; `bench-check.log` contains the full table; `bench/before/`
and `bench/after/` contain assembly and executables. `baseline/` is a detached
checkout of `a279ac1` using this worktree's generated target tables.

## 2026-09-26: 37 more benchmarks, and which move with code position

At `a279ac1`. 110 of the 141 SingleSource programs now compile and pass the
suite's own checks. Of the 79 not yet in `scripts/benchmarks.toml`, those
that also pass `bench.py`'s exact check of the `-march=native` build with
both backends were added: 37 programs, the four with implicit `int` with the
suite's `-Wno-implicit-int`.

- Timed at the suite's size: functionobjects, spectral-norm, Dhrystone
  `dry` and `fldry` (about 0.8G cycles), McGill/queens, stepanov_v1p2,
  `flops` and `flops-1` to `-8`, mandel, mandel-2, richards_benchmark,
  Shootout-C++/methcall. bigfib is checked as the suite runs it and timed
  with `th 75000`.
- Checked only, most of their cycles in libm or libc: almabench (82% libm),
  fbench (70% libm), Shootout/hash (77% libc). mandel spends 59% in libm and
  is timed.
- Checked only, too short at a fixed size or reading input they are not
  given: exptree, misr, ary2, moments, reversefile, spellcheck, wordfreq,
  Stanford Bubblesort, Perm, Quicksort, RealMM, Towers and Treesort;
  objinst.cpp, which clang folds.
- Left out: Polybench (needs its `polybench.c` and headers); programs whose
  native IR has 256-bit vectors we do not select (stepanov_abstraction and
  _vector, lpbench, dt, ffbench, himenobmtxpa, matmul_f64_4x4, whetstone,
  ary, matrix, IntMM, Stanford/Queens); ray, sphereflake, FloatMM and
  Large/fasta, whose native output differs from the reference with llc too.

Cycles, CPU 7, averaged over four positions (median of three), relative to
ours; 23 of the 144 results ran while the core's other thread was busy, by
up to 16% of a run:

| | ours | llc | llc/ours |
|---|---|---|---|
| functionobjects | 8.46G | 8.46G | 1.00 |
| spectral-norm | 1.38G | 643M | 0.47 |
| dry | 762M | 669M | 0.88 |
| fldry | 805M | 804M | 1.00 |
| McGill/queens | 5.15G | 5.50G | 1.07 |
| bigfib `th 75000` | 1.12G | 1.05G | 0.94 |
| stepanov_v1p2 | 12.64G | 12.54G | 0.99 |
| flops | 17.28G | 7.75G | 0.45 |
| flops-1 | 1.42G | 1.33G | 0.93 |
| flops-2 | 1.10G | 1.10G | 1.00 |
| flops-3 | 1.43G | 1.43G | 1.00 |
| flops-4 | 7.24G | 1.10G | 0.15 |
| flops-5 | 2.87G | 1.46G | 0.51 |
| flops-6 | 2.74G | 1.39G | 0.51 |
| flops-7 | 4.52G | 1.27G | 0.28 |
| flops-8 | 2.24G | 1.46G | 0.65 |
| mandel | 1.12G | 719M | 0.64 |
| mandel-2 | 1.66G | 1.64G | 1.00 |
| richards_benchmark | 1.67G | 1.54G | 0.92 |
| Shootout-C++/methcall | 10.12G | 12.05G | 1.19 |

The `flops` kernels, spectral-norm and mandel are where llc is furthest
ahead; not analysed yet.

**Layout sensitivity.** Each entry's spread of cycles between its fastest
and slowest of the four positions, in this run, in the full run of the 29
programs earlier on 2026-09-26 and in a rerun of part of it, and for the
new programs in a run of their own (all at four positions, median of
three). They agree: the same entries move by 3%
to 25%, the others by less than 2% (up to 1.8% for stepanov_v1p2). Spread
in this run, ours / llc:

| | ours | llc |
|---|---|---|
| Shootout/sieve | 20.4% | 10.6% |
| Shootout/ackermann 12 | 18.3% | 20.2% |
| Shootout/fib2 | 16.9% | 23.9% |
| Shootout-C++/ackermann | 16.7% | 17.0% |
| Shootout-C++/methcall | 16.4% | 4.9% |
| Shootout-C++/fibo | 14.8% | 25.0% |
| BenchmarkGame/recursive | 12.6% | 18.2% |
| Shootout-C++/wc | 12.6% | 6.0% |
| Shootout/methcall | 10.4% | 24.6% |
| Shootout/heapsort | 7.7% | 5.5% |
| Shootout-C++/heapsort | 7.5% | 5.4% |
| richards_benchmark | 7.2% | 1.6% |
| nsieve-bits | 6.4% | 4.7% |
| McGill/queens | 5.2% | 6.4% |
| huffbench | 5.5% | 3.8% |
| Misc/pi | 3.5% | 3.1% |
| Shootout-C++/strcat 50M (skipped; earlier run) | 3.6% | 4.1% |

These are marked `layout_sensitive` in the toml, and `--offsets` applies to
them only (`--all-offsets` restores the old behaviour). For this run that
measures 40% fewer cycles: 935G instead of 1,562G.

## 2026-09-26: additional vector conversions and bitcasts

Implementation: `fc99784`, based on `5b557a7`. This adds conversions between
signed/unsigned i32 lanes and float/double lanes, float/double precision changes,
and 32/64-bit scalar/vector bitcasts, with baseline SSE2. Wide-vector legalization
was not changed.

Rebuilt all SingleSource benchmark objects and executables in the separate
`build/vector-next/suite` build using the setup below. Coverage remains **100 of
141** programs; all 100 built executables pass lit's reference-output checks.
The 59-module saved failing-IR corpus also has unchanged outcomes and first
errors: 29 compile and 30 still fail. These additions therefore expand operation
support without enabling another complete benchmark in this corpus yet.

The new LLVM IR execution fixtures also pass when compiled with clang. They
check unsigned rounding boundaries, signed conversion limits, truncation toward
zero, subnormals, signed zero, poison-lane isolation, lane order, and NaN payloads
in bitcasts. Artifacts for this run are under `build/vector-casts/`, including
`suite-build.log`, `suite-lit.log`, `suite-lit.json`, and `survey.json`.
No performance comparison was made; compilation and testing ran concurrently.

## 2026-09-26: more SSE2 vector coverage in SingleSource

Implementation: `8030c30` (integer-to-double conversion), `2a785f3` (pointer
vectors), and `27b5f80` (integer casts, shifts, multiplication, reductions, and
constant division/remainder), based on `d929a6f`.

The previous survey in `/tmp/vector_todo.md` reported 71 of 141 SingleSource
benchmark translation units compiling and passing lit at `d929a6f`. A fresh,
separate build for this worktree now compiles 100 of 141; all 100 built programs
pass the suite's reference-output checks. The other 41 fail compilation.
This is a coverage result, not a runtime speedup measurement. The baseline count
comes from that earlier survey; this run did not rebuild the baseline backend.

The 29 additions are:

- Polybench: correlation, covariance, gemm, gesummv, symm, syr2k, syrk, trmm,
  3mm, atax, bicg, doitgen, mvt, cholesky, durbin, gramschmidt, lu, ludcmp,
  trisolv, adi, fdtd-2d, heat-3d, jacobi-1d, jacobi-2d, and seidel-2d.
- Misc-C++/bigfib, Misc/whetstone, Shootout-C++/reversefile, and Stanford/IntMM.

The saved failing-IR corpus contains 59 modules. Compiling it after each feature
step exposed additional requirements hidden behind the first errors: conversion
alone enabled four modules, pointer vectors enabled two more, and the integer
operations enabled another 23. In particular, many Polybench initializers also
needed truncation, shifts, multiplication, or constant remainder. Hash and hash2
now get through pointer-vector selection but hit a scalar add/subtract width
limit. Scalar blockers were left for the separate work on them.

Setup and artifacts (local, ignored by Git):

- Suite source: `/home/matze/dev/llvm-test-suite`; build:
  `build/vector-next/suite`. CMake Release, clang/clang++ 21.1.8, no `-march`,
  `TEST_SUITE_SUBDIRS=SingleSource/Benchmarks`, code-size and compile-time
  collection disabled. `SingleSource/lit.local.cfg` was copied from the suite
  source into the build because configuring that subdirectory directly skips
  its parent's configuration of traditional output capture.
- `build/vector-next/compiler-launcher.py` sends benchmark sources through
  clang's optimized LLVM IR, this checkout's `cg_test.py`, and the assembler;
  suite tools use clang directly. Distribution hardening is disabled, matching
  `llpc`. Each object retains its `.o.ll` and `.o.s` beside it. Linking uses the
  suite's ordinary compiler driver and flags.
- Build: `NIX_HARDENING_ENABLE= ninja -C build/vector-next/suite -k 0 -j 4`.
  Lit: `uv run --with lit --with psutil python build/vector-next/run-lit.py`,
  which runs the 100 built tests with four workers and a 180-second per-test
  timeout. The `.test` files supply inputs, reference outputs, and tolerances.
- Results: `build/vector-next/suite-build.log`, `suite-lit.log`, `suite-lit.json`,
  and `final-survey.json`. Timings are not suitable for comparing performance:
  other compilation and testing ran concurrently, without CPU pinning.

## 2026-09-26: initial SSE2 vector support

Implementation: `a691ac0`, with numeric aggregate global emission in `da93dba`.
Measurements used their working tree based on `ebcab51`; the compiler-source
hashes are saved in `build/vector-survey/source-sha256.json`. This adds fixed XMM
vectors, limited wide memory legalization, and numeric aggregate global emission.
The previous implementation could not compile these vector inputs, so this is a
new coverage comparison against LLVM, not a runtime speedup over the old backend.

N-body and salsa20 now build and match the suite's reference outputs with native
clang IR. Both join the default set; all **34 entries pass correctness checks**.
N-body contains packed double arithmetic and square roots. Salsa20's vector use
is limited to initializing its state with wide constant stores; the hot loop is
still scalar. Spectral-norm reaches the existing dynamic-alloca limitation after
its vector stores are legalized. Matrix and Linpack still need more vector work.

Clang and llc 21.1.8, Python 3.14.2, `-march=native`, i5-1340P CPU 7. The timing
setup is four code offsets, median of three runs per offset, then mean across
offsets. An exploratory run overlapped test jobs and flagged up to 32% sibling
interference on n-body; those timings are discarded.

| Program | Static instructions: ours / llc | rsp-relative accesses: ours / llc |
| --- | ---: | ---: |
| BenchmarkGame/n-body | 1299 / 754 | 169 / 65 |
| Misc/salsa20 | 365 / 259 | 87 / 28 |

N-body emits genuine packed operations (including `mulpd`, `addpd`, `sqrtpd` and
`shufpd`). The remaining instruction/stack-access gap motivates better shuffle
selection, packed FMA and rematerialization; this first step establishes coverage.

A repeat after the test jobs finished still detected sibling activity throughout
n-body's runs, so no n-body cycle comparison is reported. Salsa20 was below the
harness's interference threshold (0.9% / 1.6% affected samples); its measured
cycles were 12.541G / 11.545G for ours / llc, about 8.6% more. Executed instructions
were 3.768G / 2.141G for n-body and 52.728G / 43.781G for salsa20. These are
comparisons against llc's code, not effects isolated to vector selection.

The subsequent per-function SSE/SSE2 feature guard changes no assembly for either
benchmark. It rejects missing ISA features, resolves CPU/attribute feature
implications, and checks direct selector callers as well as the normal driver.

Artifacts (ignored): full correctness results in
`build/vector-regression/results.json`; initial comparison and rejected timings
in `build/vector-timing/results.json`; repeated measurements in
`build/vector-timing-final/results.json`; post-guard correctness checks in
`build/vector-feature-check/results.json`.

## 2026-09-26: bounded demand placement, off versus on

Implementation: `8824716`. Measurements used its earlier working tree based on
`afa5d64`, before splitting was disabled by default. The same compiler ran
through two matching drivers: before adds `--no-demand-placement`, after
enables splitting (the default when measured).
Splitting was subsequently disabled by default because of the rematerialization
issue below; use `--demand-placement` to enable it now. This isolates the option;
it is not a comparison against a separate checkout of the old compiler.
The subsequent fast-forward to `1f30608` changed documentation only. Source
hashes confirm that no Python source changed during the run.

The full default set ran: 32 entries, 20 timed, all correctness checks passing
in both configurations. The three larger variants already marked `skipped`
in `scripts/benchmarks.toml` remained excluded. Shared IR from clang 21.1.8,
`-march=native`, Python 3.14.2, i5-1340P CPU 7, four code offsets, median of
three runs per offset and then mean over offsets. Builds were serial (`-j 1`).

There is no measurable runtime gain in this set. Thirty of the 32 assembly
outputs are byte-identical. Geometric-mean cycles across the 20 timed entries
change by **+0.024%**; summed cycles go from 108.405G to 108.424G (**+0.017%**).
Summed executed instructions are essentially unchanged, 253.215G to 253.213G.

Only these two outputs change:

| Entry | Cycles off → on | Executed instructions | Static instructions | `.text` bytes | rsp-relative accesses |
|---|---|---|---|---|---|
| Shootout/lists | 9.931G → 9.945G (+0.14%) | +0.078% | 764 → 776 | 3282 → 3330 | 78 → 81 |
| Shootout/strcat | check only | not timed | 109 → 118 | 693 → 742 | 20 → 24 |

Across all 32 entries, static instructions increase from 7337 to 7358,
unconditional jumps from 297 to 298, rsp-relative accesses from 823 to 830,
and `.text` from 39,772 to 39,869 bytes (+97, +0.24%). The stack frames in
`test_lists` and `strcat`'s `main` both grow from 56 to 72 bytes.

The code changes expose a profitability issue: SSA joins of equivalent
constant copies turn rematerializable operation results into block arguments.
The allocator does not recognize those arguments as rematerializable, so
constants stay live across calls and need more register preservation. Avoiding
some executions in placement's frequency model does not account for that
later cost. The follow-up is to preserve rematerialization recipes through
joins or price/reject plans that lose them; see `doc/placement.md`.

Eight configuration results across five unchanged entries had sibling-thread
interference above the harness's 5% threshold (at most 11%): nsieve-bits,
recursive, pi, the larger lists1, and the larger wc. Even identical assembly
had cycle ratios from -0.40% to +1.56%; these differences are not optimization
effects. Neither lists result was flagged, but its +0.14% remains too small
to claim a runtime regression from this run.

Total compilation wall time was 94.796 seconds off and 94.655 seconds on
(-0.15%). Each is the sum of one serial compile per entry, including Python
startup and all passes: this shows no detectable overhead here, not a precise
measurement of the placement pass alone.

Local artifacts are under
`build/bench/demand-placement-20260926-132019/`: `summary.md` has every entry,
`results.json` has the raw counters and spreads, `assembly.diff` has all code
changes, and the environment, source hashes, working-tree patch, untracked
sources and driver scripts record the setup.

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

`test/inputs/queens.ll`, N=13, averaged over positions (median of three), cycles:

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

`doc/placement.md`, `doc/scheduling.md`. `test/inputs/queens.ll`, 13 queens:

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
