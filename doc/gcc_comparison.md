# GCC backend comparison

This comparison looks for native instruction choices and register/frame
decisions that can improve our backend. The dated task-4 entry in
[benchmark_log.md](benchmark_log.md) holds tool versions, source identities,
run directories, exact counts and projected savings. Those projections price
edits to our existing instruction stream; they are not measured speedups and
must not be added where the edits interact.

## Method and boundaries

`bench.py -c gcc` builds the same source units, defines and include paths as
the clang frontend of llpc/llc. It does not give GCC LLVM IR. Equal sources,
normalized names and passing output checks are necessary evidence, but none
proves equal middle-end work. Compare function entry counts, calls, memory
operations and the actual hot paths before attributing a total difference.

`bench_diff.py --normalize-functions` optionally groups trailing
`.constprop.N`, `.isra.N`, `.part.N` and `.cold[.N]`, including chains. Cold
fragments add to their parent; clones add rather than replace it. Static
functions remain qualified by translation unit where necessary. Original
symbols remain in the cached assembly and instruction rows. Semantic suffixes
such as `_default` are not stripped: similarly named functions are not
automatically equivalent. Normalization changes reporting, not compilation.

Use the normalized dynamic report to find candidates, then inspect each
configuration's `.s`, `.dynamorio.asm` and `.instructions.csv`. Static counts
describe the affected sites; DynamoRIO counts weight those same sites. The
benchmark log separates padding-free object totals from executable instruction
summaries. A smaller function total alone is not a backend gain estimate.

Inlining, IPA, vectorization, unrolling and changes to loop induction or
rotation are excluded. The study covers sqlite3, small LLVM suite programs,
SPEC hmmer/libquantum and upstream zstd's file round-trip checker. The
zstd workload is described separately in the log; it is not the Silesia suite
used by earlier entries.

## Findings

### Reuse the comparison when a search loop exits

Huffbench `compdecomp` loads a candidate, increments the index, compares the
candidate with the decoded value and loops on `jb`. Our fallthrough block
immediately repeats the same CMP before `jne`. llc branches on the surviving
flags instead. No intervening instruction changes flags or either input.
This is the largest bounded flag-reuse opportunity in the sampled LLVM work.
GCC also repeats an equality comparison, although its additional precheck
changes the loop's incoming paths; it offers no win over llc here.

Trace the MIR at scheduling and late combining: reuse a dominating flags
definition across the exit edge, or prove equality flags on every incoming
edge before removing a later CMP. Preserve exception/state ordering and all
other condition-code consumers. This extends the existing huffbench decoder
comparison lead rather than changing loop rotation or the search algorithm.

Implemented by late comparison reuse in `x86/flags.py`: after allocation and
SETCC fixup, an exact register comparison can reuse surviving flags through a
unique-predecessor path. Joins, flag writes and clobbers stop the walk; memory
comparisons remain untouched. Scheduling and allocation retain their existing
flag-repair policy. The dated task-5 entry in `doc/benchmark_log.md` records
the acceptance measurements.

### Fold a doubled index into both candidate LEAs

The same decoder computes either `2*x+1` or `2*x+2`. GCC and llc each use two
scaled LEAs and a CMOV. Our allocated sequence first doubles a register with
ADD, then uses two unscaled displacement LEAs and a CMOV. Folding the shared
doubling into both LEAs removes an instruction while keeping the same
arithmetic and selection:

```asm
# llpc
addq    %rsi, %rsi
# ... load/test, which must keep its own position ...
leaq    2(%rsi), %r11
leaq    1(%rsi), %rsi
cmoveq  %rsi, %r11

# desired arithmetic shape, shared by GCC and llc
leaq    2(%rsi,%rsi), %r11
leaq    1(%rsi,%rsi), %rsi
cmoveq  %rsi, %r11
```

Both forms preserve integer wraparound. A late combine must prove that the
original source register remains valid through both readers, the doubled
value has no other uses, and ADD's flags are dead. Existing shared-LEA folding
targets memory operands; extend it deliberately to bounded LEA users rather
than indiscriminately duplicating address arithmetic. This is a shared backend
win, independent of GCC's different loop counter and precheck.

Implemented as a restricted extension of `_fold_shared_lea()`: exactly two
displacement-only 64-bit LEAs may absorb a pure shared doubling. The bounded
scan proves the original register survives until the final reader; all other
uses, narrowing and frame dependencies keep the producer. A flag-producing
ADD is outside the match. The task-5 log records measured acceptance results.

### Keep character results in the register their users need

sqlite3 `patternCompare` has the same calls, byte loads and hot character
iterations in all three builds. Our hot ASCII path loads into r8, copies to
eax before the signed-byte test, loads the translation-table result into r8,
and copies to eax again. Both GCC and llc load directly into eax and overwrite
it with the table result. This is a shared allocation/coalescing opportunity,
not a GCC-only selection idiom. The estimate removes only those two character
copies; it does not assume GCC's loop layout or pointer induction.

The source character must remain available on the non-ASCII path, and the
lookup result flows back through a loop argument. Inspect the fixed/tied
constraints and reconciliation decisions together. A special-case local
rename that overwrites another live value is not sufficient. Start with the
existing allocator coalescing lead in TODO.md and keep experiments default-off.

Done 2026-10-28: the character's join had no shared home because the
multibyte arm holds a loop, and its frequencies tied. Both ASCII arms now
load into the join's register, and the pointer no longer copies on the
back edge (doc/regalloc.md, "Choosing locations").

### Fold a shared byte load into its signed extension

Shootout `hash` has a byte load whose value feeds both a zero test and a signed
wide hash update. GCC uses a signed byte-to-64-bit memory load and tests its
low byte. Both LLVM-derived builds load with `movzbl`, then separately use
`movsbq` on the byte register for arithmetic:

```asm
# llpc/llc, across successive loop iterations
movzbl  (%rdx), %ecx
testb   %cl, %cl
# ... branch and hash arithmetic ...
movsbq  %cl, %rcx

# GCC's representation can serve both readers
movsbq  (%rcx), %rdx
testb   %dl, %dl
```

This is a GCC-specific backend lead. A shared extending load can expose the
wide signed value and its unchanged low byte without another memory read.
Selection currently handles the uses separately. Preserve the load's original
state/volatile ordering, retain the correct low-byte view and prove that the
wide result dominates every reader. Neither changing pointer induction nor
removing the separate hash-chain backedge jump is included in the estimate.

Tested and rejected in task 5. A bounded closed graph of byte loads and
full-register block arguments can carry the signed representation safely
when every other observer reads only its low byte. The trial retained each
exact-width load and all its state/content inputs, and passed checks of every
byte, volatile overwrites, unsigned views and a frozen poison incoming edge.
It helped the motivating hash loop, but the full-suite executed-byte count
rose; mafft and anagram outweighed the gains. Anagram traded extensions for
more register copies, while mafft changed pointer assignments and lengthened
hot memory encodings. The default keeps the split representation. A future version needs a cost model for the changed register
representation and downstream allocation, rather than a function-name guard.
The task-5 log retains the trial's compiler snapshot and per-function ledger;
`shared_byte_load.mi` and its companions retain the semantic regression cases.

### Materialize a dying multiply constant in the implicit accumulator

The steady path of hmmer `sre_random` uses signed high multiplication for
constant division. Our lowering copies the variable into RAX, materializes
the magic constant in RDX and multiplies. GCC materializes the constant in
RAX and uses the original variable register as the explicit operand:

```asm
# llpc
movq    %rcx, %rax
movabsq $magic, %rdx
imulq   %rdx

# GCC
movabsq $magic, %rax
imulq   %rcx
```

Full signed multiplication is commutative, including its high half. These
constants already need materialization at the use; changing which input is
implicit can remove a move without adding a constant load. llc keeps its
constants in other registers and still copies the variable into RAX, so this
particular opportunity is GCC-specific. Selection/rematerialization should
consider fixed-register pressure and other uses before choosing the order.
It is not a proposal to change constant-division arithmetic or introduce a
generic divrem operation.

Implemented by `_place_multiply_constant()` after allocation. It only retargets
an already local, single-use MOVABS that follows a single-use RAX copy; the
original variable register must survive the bounded interval. Shared/hoisted
constants, earlier MOVABS operations, variable overwrites and an original RAX
input are rejected. This guarantees no extra rematerialization or pressure
decision, keeps allocator experiments unchanged and preserves both product
halves and defined flags. The task-5 log holds measured acceptance results.

### Keep cold register demand out of a hot leaf's prologue

`sre_random` saves/restores r15 on every call because its initialization loop
uses r15. Nearly all calls bypass that loop. GCC and llc use caller-saved
registers for the initialization and need no save/restore on the steady path.
The estimate prices only our push/pop, independent of initialization-loop
unrolling. Reconciliation also leaves two copies on the steady-path entry;
these are a separate allocation lead, not evidence for changing loop shape.

Prefer caller-saved assignment for such a cold lifetime where feasible;
otherwise consider placing preservation on the paths that actually use the
register. Moving saves requires matching restores and correct unwind rows on
all exits. This is broader than a late peephole.

### Preserve a comparison through branch and boolean materialization

sqlite3 `sqlite3MemCompare` performs an integer comparison, branches on `jl`,
then performs the same comparison again before `setg`. The second comparison
is needed by our chosen sequence because a pre-zeroing XOR destroys flags:

```asm
cmpq    %rsi, %rdi
jl      negative
xorl    %eax, %eax
cmpq    %rsi, %rdi
setg    %al
```

GCC and llc use `setg` followed by a zero extension and retain the first
comparison. They can also fold one source load into that comparison. Our
cross-block flags handling and SETCC widening should price the rematerialized
CMP when choosing pre-zeroing. Preserving flags first can make the source
load single-use and unlock memory folding; the two estimates are dependent.

GCC calls this function less often after inlining, so its whole-function
reduction is excluded. The projection uses only the sites in our existing
stream. Our delayed frame setup already beats llc's unconditional prologue on
the common integer path; replacing the function with llc's sequence wholesale
would lose that advantage.

### Branch on conjunctions without materializing both booleans

In sqlite3 `likeFunc`, all builds execute the same hot pointer guard. llpc
uses two TEST/SETNE pairs, AND and a branch; llc adds a comparison of the
combined byte. GCC branches after each TEST. Crucially, GCC's optimized
GIMPLE still contains the two nonzero comparisons, their boolean AND and one
conditional branch: the short-circuit native sequence is made during backend
expansion, rather than being inherited from different frontend control flow.

For a branch-only AND/OR of cheap comparisons, consider an explicit CFG
lowering policy that avoids byte booleans. Use branch probabilities and the
additional branch cost, respect poison semantics, and preserve every effect's
original execution condition. The current log's projection covers the observed
all-true path only; it is not a cycle prediction or a general profitability
rule. Calling-convention specialization of `sqlite3ValueText.constprop` is
excluded from the estimate.

### Place vector cleanup on the paths that dirtied YMM

`likeFunc` writes YMM only while constructing cold error strings. GCC cleans
the upper halves on those error paths; llpc and llc put `vzeroupper` on the
shared return reached by the warm path too. This is a GCC-specific placement
lead for a join that mixes clean and dirty paths. Our current dataflow already
tracks possible dirtiness and can move cleanup onto loop entries; it does not
split this acyclic join by dirtiness.

Extend placement only with a liveness proof that no live YMM value is
destroyed, and price duplicate sites/edges against their execution frequency.
The warm-path saving can require more static cleanup sites. Keep the scalar
SSE/XMM work and the cold stores unchanged; this comparison does not ask the
vectorizer to generate different code.

### Plain base-only LEAs are copies: implemented

Shootout `hash` repeatedly rematerializes a stack-buffer address as
`lea (%rsp), %rdi`; GCC/llc keep its address in a register and use MOV for
the call argument. The register-retention choices are broader allocation
decisions, but a zero-displacement, base-only 64-bit LEA itself is exactly a
flag-preserving MOV. `x86/late_combine.py` now makes that replacement. RSP
addressing loses its unnecessary SIB byte, and an identity copy can disappear.
No allocation, scheduling or calling-convention decision changes.

Frame-ordering inputs are preserved on the MOV, including when its source
and destination registers agree. State-producing anchors, relocations,
indexed/scaled addresses and narrowing LEAs are excluded. Standalone
`identity_lea.mi` covers these cases and live
flags. Existing dynamic-stack and carry-chain captures check emitted MOVs,
including the unchanged unwind row after restoring RSP from RBP. The dated
log records actual before/after profiles; the other findings remain leads.

### Spare vector registers can retain integer constants

In zstd `ZSTD_compressBlock_doubleFast`, GCC puts two integer hash primes
into XMM registers outside the hot probe loop, then uses VMOVQ to recover
them into GPRs. Our code repeatedly uses MOVABS; llc also rematerializes the
observed prime. Both compilers see the same hash arithmetic and the hot
function has no calls. This is a GCC-specific register-bank choice, independent
of specialization or changing a hash algorithm.

The bounded opportunity is smaller encoded constant reads, rather than fewer
instructions. An experimental allocator policy would need to price setup,
cross-bank move latency, vector-register pressure and clobbers. Keep it
default-off and compare with ordinary rematerialization and stack spilling.
The log charges a possible setup separately and does not assign the whole
function difference to this choice.

GCC's apparent wins in `ZSTD_buildSequencesStatistics` and `ZSTD_splitBlock`
have different memory/call counts after inlining and are excluded. The
decompressor's `_default` name requires manual source matching; normalization
deliberately does not equate it with the unsuffixed LLVM symbol. XXH64's
destructive memory-multiply/constant-rematerialization pattern is visible
statically, but the file round-trip inputs do not execute those functions, so
they supply no new weighted budget for that older lead.

## Counterexamples and excluded totals

- `getToken` uses the same relative-offset jump-table dispatch in all three
  builds. Our LEA forms the biased index directly and the wide range check
  keeps it ready for indexing. GCC narrows the range check to a byte, then
  zero-extends the index; llc copies the index before subtracting the bias.
  Our index/table arithmetic needs fewer instructions, with the same encoded
  bytes at the observed registers; the surrounding register saves/setup are
  excluded. The sample does not justify replacing our switch policy.
- GCC's `patternCompare` carries a separate boolean through part of the hot
  character loop (`test; setne`, then `test` of that boolean), where our code
  and llc branch directly on the character. Its better character coalescing
  is useful evidence, but its whole loop is not a template to copy.
- GCC's `getToken` and several sqlite3 helpers have different calls and memory
  operations even when entry counts match. Specialization and inlining move
  work between functions. Clone normalization makes them visible, not equal.
- GCC extracts huffbench's test-data generation from `main` and keeps heap
  adjustment calls that LLVM inlines. Its specialized `compdecomp` also has
  different loop control. The decoder's local CMP/LEA opportunities above
  are kept separate from those changes. Spectral-norm moves matrix work into
  `main` and changes arithmetic/vector loops. Dhrystone keeps calls that LLVM
  inlines. Their function totals are not backend budgets.
- Queens uses an extra running pointer in GCC where the LLVM-derived code
  uses an indexed memory operand. All fold the comparisons into loads.
  Induction selection is outside this study, so that extra update is excluded.
- libquantum's largest gaps have different scalar/vector loops, including
  LLVM's masked operations. They do not establish a GCC instruction-selection
  win. The existing vector-legalization leads need their own fixed-IR evidence.
- Heapsort and fbench totals differ substantially and have not been isolated
  from loop control, inlining and floating-point contraction differences.
  No backend change is justified by those rankings alone.

## Next work

TODO.md ranks the actionable leads by the measured local opportunity and the
scope of the proof/implementation. Start with decoder comparison reuse and
shared LEA folding, then shared extending loads and implicit-accumulator
constant placement for bounded selection experiments. Character coalescing
needs broader allocation work. Branch conjunctions, cold cleanup and save
placement need CFG/liveness/cost work. None is enabled by this comparison. Reuse LLVM IR or
standalone MIR for new regression fixtures, retain mixed compiler runtime
checks, and measure both instruction count and code bytes before accepting a
broader rule.
