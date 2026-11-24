# LLVM source discrepancies found during the Rust port

These entries describe source-derived behavior at LLVM revision
`096d061c1c2f91edef7186bd8b61067020f49898` in `~/dev/llvm-project`.
Unless an entry records an explicit executable/version reproduction, they have
not been reproduced with a built LLVM executable in this environment.
Source paths below are relative to that checkout. The Rust regressions exercise
our intended semantics and serialization; they do not constitute an LLVM runtime
comparison. The LLVM checkout has not been modified.

## LLVM-001: Full parameter offset ranges become empty when read back

**Affected:** `llvm/lib/AsmParser/LLParser.cpp::parseParamAccessOffset` and
`llvm/lib/IR/AsmWriter.cpp::AssemblyWriter::printFunctionSummary`'s `PrintRange`.

The writer emits the full 64-bit set as
`offset: [-9223372036854775808, 9223372036854775807]`, using the range's signed
minimum and maximum. The reader adds one to the inclusive upper endpoint at
width 64, making it equal to the lower endpoint. Its equal-endpoint rule selects
the empty set unless the lower endpoint satisfies `APInt::isMaxValue()`.
That method means all bits set, not the signed maximum; the signed-minimum lower
endpoint does not satisfy it. Thus the source path maps the writer's full set
to an empty set.

Rust accepts the writer's conventional signed full-domain spelling as full.
It emits `[-1, -2]` for full: incrementing the upper bound makes both endpoints
all ones, selecting LLVM's full-set sentinel. Empty emits `[0, -1]`. These
spellings preserve the native set and are accepted with the intended meaning by
the pinned reader's source rules.

## LLVM-002: Parameter range printing loses holes in signed-wrapping sets

**Affected:** the same writer's `PrintRange`.

`offset: [10, -11]` creates the modular half-open interval `[10, -10)`. It contains
signed extremes but excludes offsets -10 through 9. The writer emits its signed
minimum and maximum, replacing that set with the full signed bounding interval.
This loses the excluded offsets independently of LLVM-001.

Rust prints the actual modular endpoints rather than their signed hull. Analyses
can query either the exact set (`contains`, `cardinality`, `half_open_bounds`) or
its bounding interval (`signed_bounds`) explicitly.

**Rust coverage for both:** `tests/llvm5/llvm_parameter_summary.rs`, particularly
`native_parameter_accesses_roundtrip_exact_modular_sets_and_linked_calls` and
`full_range_input_from_llvm_writer_preserves_full_semantics`.

## LLVM-003: Empty summary collections emitted by the writer fail in the reader

**Affected:** `LLParser.cpp::parseArgs`,
`LLParser.cpp::parseTypeIdCompatibleVtableEntry`, and the corresponding
`AsmWriter.cpp::printArgs`/`printTypeIdCompatibleVtableSummary` methods.

The native argument-resolution map can contain an empty argument vector, and
the compatible-vtable map can contain an empty list. The writer loops over these
collections and emits `args: ()` or `summary: ()` when they are empty. The reader
instead uses a do-loop and attempts to parse a first integer or vtable record
before checking the closing parenthesis, rejecting the writer's output.

Rust retains these native states and accepts their explicit empty spellings.
This preserves roundtrips within Rust; the pinned LLVM reader still rejects
those spellings. This is another source-derived discrepancy, not an LLVM runtime
comparison.

**Rust coverage:** `tests/llvm6/llvm_type_summary.rs` tests native empty argument keys,
empty compatibility lists and verified print/reparse behavior.

## LLVM-004: Distributed alias printing emits an unreadable null aliasee

**Affected:** `AsmWriter.cpp::printAliasSummary` and
`LLParser.cpp::parseAliasSummary`/`parseGVReference`.

The writer explicitly handles distributed indexes without an aliasee summary by
emitting `aliasee: null`. The reader calls `parseGVReference`, which requires a
summary ID and does not recognize null. This is source-derived behavior at the
pinned revision, not an LLVM executable comparison.

Rust now stores alias targets as `Option<SummaryReference>` and accepts/prints
null for the omitted-target state. It retains normal ownership, kind and
same-module definition checks for present targets. The direct Rust reproducer
`/tmp/llparse_distributed_alias.ll` originally reported `expected summary
reference`; it now roundtrips. Native/source/checked-edit coverage is in
`tests/llvm2/llvm_global_summary.rs`'s distributed-alias tests. The pinned LLVM reader's
source discrepancy remains; no LLVM runtime comparison was performed.

## LLVM-005: Alias expressions skip an intermediate alias's linkage checks

**Affected:** `llvm/lib/IR/Verifier.cpp::visitAliaseeSubExpr`.

The function checks declaration/interposable linkage when its current constant
is a GlobalAlias. When traversing constant operands, however, its GlobalAlias
branch recurses directly into that alias's aliasee rather than visiting the alias
itself. This bypasses the intermediate alias's own linkage checks in expressions
such as:

```llvm
@g = global i8 0
@a = weak alias i8, ptr @g
@b = alias i8, ptr getelementptr (i8, ptr @a, i64 1)
```

LangRef's Aliases section says no alias in the expression may be weak; the
verifier's direct `@b = alias i8, ptr @a` path checks this explicitly, but the
constant-operand branch bypasses it. Rust traverses the intermediate alias and
rejects both forms. `tests/llvm1/llvm_alias_queries.rs` covers direct and GEP-mediated
interposable aliases. This is a source-derived discrepancy, not a reproduction
with a built LLVM verifier, and does not claim that the module can be lowered
successfully by LLVM's object writer.

## LLVM-006: LCSSA inserts illegal PHIs for swifterror storage

**Executable reproduction:** Nix LLVM 21.1.8 opt on macOS.
This is not an executable reproduction of the pinned source checkout revision.

On [swift_error_lcssa.ll](../tests/fixtures/swift_error_lcssa.ll), ordinary
verification succeeds, but `opt -passes=lcssa -S` inserts an exit pointer PHI
for the loop-local swifterror alloca and redirects the outside call through it.
The final verifier aborts: a swifterror alloca cannot be used by PHIs, and a
fixed swifterror call argument cannot originate from a PHI. The diagnostic
identifies both `%e` and the newly created `%e.lcssa`.

The pinned source's `llvm/lib/Transforms/Utils/LCSSA.cpp` builds exit PHIs for
escaping non-token results without a swifterror exclusion. Its verifier's
`verifySwiftErrorValue` and call-origin checks prohibit the resulting graph.
The executable observation above is limited to 21.1.8; the checkout has not
been rebuilt or modified to establish its current runtime behavior.

Reproduce with the checked-in fixture:

```sh
opt -passes=verify -disable-output tests/fixtures/swift_error_lcssa.ll
opt -passes=lcssa -S tests/fixtures/swift_error_lcssa.ll -o /tmp/swift-error-after.ll
```

The first command succeeds and the second fails verification after the pass.
Rust now declines this case before editing the loop, preserving valid input
and reporting unsupported LCSSA rather than claiming closure. The regression
is `lcssa_declines_escaping_swift_storage_before_editing_the_loop` in
[llvm_swift_error.rs](../tests/llvm6/llvm_swift_error.rs). Python's standalone helper
has the same issue, recorded as PY-007; cleanup may mask this particular PHI,
so no complete-pipeline miscompile is claimed.

Local evidence: `/tmp/llparse_swift_error_lcssa_reference.py` and
`/tmp/llparse_swift_error_lcssa_reference.log`, including separate verifier
checks of Python's before/after modules. Core dumps were disabled for the
LLVM pass invocation in this local probe.

## LLVM-007: inalloca provenance checks index the wrong variadic argument

**Executable reproduction:** Nix LLVM 21.1.8 opt on macOS.
The pinned checkout contains the same indexing expression, but has not been
rebuilt to establish its current runtime behavior.

CallBase::hasInAllocaArgument checks the last actual argument. Verifier.cpp's
visitCallBase then retrieves argument `FTy->getNumParams() - 1`, the last fixed
parameter, to check the backing alloca. These indices differ for variadic calls.

On [inalloca_variadic.ll](../tests/fixtures/inalloca_variadic.ll),
`opt -passes=verify -disable-output` incorrectly rejects the ordinary `%prefix`
allocation, although the marked last argument `%frame` is an inalloca alloca.
Conversely, replacing the prefix with a function argument and removing the
frame's allocation marker passes LLVM verification: it inspects the unknown
prefix rather than the invalid frame.

With no fixed parameters, the index underflows and LLVM 21.1.8 terminates with
SIGBUS (exit -10 from Python subprocess on this machine):

```llvm
declare void @take(...)
define void @f(ptr %p) {
  call void (...) @take(ptr inalloca(i8) %p)
  ret void
}
```

Core dumps were disabled for the local crash probe. Evidence:
`/tmp/llparse_inalloca_initial_reference.log` and
`/tmp/llparse_inalloca_variadic_reference.log`. Rust checks the actual marked
last argument and handles zero-fixed-parameter calls safely. Native regressions
cover marked/unmarked frames and unknown roots for these variadic forms.
The repeatable `scripts/compare_llvm_inalloca.py` matrix covers ordinary
provenance cases separately, avoiding the known LLVM crash.

## LLVM-008: Ignored assume bundles bypass later bundle validation

**Reproduced:** Nix LLVM 21.1.8 `opt -passes=verify -disable-output` on macOS.
**Affected source:** `Verifier.cpp`, the `Intrinsic::assume` case; its
`Kind == Attribute::None` branch exits the bundle loop for `ignore` and known
string attributes. The same branch is present in the pinned checkout.

This malformed assumption is rejected with an argument-count error:

```llvm
declare void @llvm.assume(i1)
define void @f() {
  call void @llvm.assume(i1 true) ["nonnull"()]
  ret void
}
```

Adding `"ignore"(),` before `"nonnull"()` makes verification succeed.
Using `"no-nans-fp-math"(),` as the prefix also succeeds. Moving `ignore` after
the malformed bundle restores the error. The first bundle should not remove
schema requirements from later bundles: the nonnull assumption still lacks its
required subject. LangRef describes each bundle's tag and arguments separately.

Evidence: `/tmp/llparse_assume_ignore_verifier_audit.json` records all four
sources, exit codes and diagnostics. The executable is
`/nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt`.
The [LLVM 21.1.8 verifier](https://github.com/llvm/llvm-project/blob/llvmorg-21.1.8/llvm/lib/IR/Verifier.cpp)
contains the loop exit.

**Rust status:** native assumption queries, setters and verification now validate
every bundle, including bundles following ignore/string attributes. Rust rejects
both malformed-prefix examples. Native regressions exercise rejection and repair;
`scripts/compare_llvm_assumptions.py` records the two LLVM acceptances as explicit
oracle exceptions rather than treating acceptance as proof of valid schemas.

## LLVM-009: Subprogram flag printing drops unknown high bits in mixed masks

**Reproduced:** Nix LLVM 21.1.8 `opt -passes=verify -S` on macOS.
A declaration with `spFlags: 4100` (LocalToUnit's bit 4 plus the unknown bit
4096) verifies but prints as `spFlags: DISPFlagLocalToUnit`, losing bit 4096.
An isolated `spFlags: 4096` verifies and prints unchanged. The full unsigned
32-bit mask prints as known flags plus 1024, retaining only the low twelve bits.

```llvm
!keep = !{!0}
!0 = !DISubprogram(spFlags: 4100)
```

This is a printing loss, not parser normalization. Two non-distinct subprogram
nodes with masks 4100 and 4 are *not* interchangeable for a module-flag Require
comparison: LLVM rejects the requirement. Using 4100 for both makes it pass.
This establishes that LLVM retains the extra bit in its native metadata before
printing. All four sources, outputs and diagnostics are recorded in
`/tmp/llparse_debug_flags_unknown_audit.json`.

In the pinned source, `DISubprogram::splitFlags` clears recognized flags with
`Flags &= ~Bit`; BitmaskEnum's complement masks its result to the enum's declared
range. That drops higher unknown bits when any recognized flag is cleared.
See [DebugInfoMetadata.cpp](https://github.com/llvm/llvm-project/blob/096d061c1c2f91edef7186bd8b61067020f49898/llvm/lib/IR/DebugInfoMetadata.cpp)
and [BitmaskEnum.h](https://github.com/llvm/llvm-project/blob/096d061c1c2f91edef7186bd8b61067020f49898/llvm/include/llvm/ADT/BitmaskEnum.h).

**Rust status:** the native effective-flags query retains all unsigned 32-bit
bits, and native parse/print/reparse preserves the numeric field. The comparison
script records mixed-mask and full-mask printing differences as explicit LLVM-009
exceptions; ordinary known-mask and isolated-unknown-mask comparisons must agree.
No change to Python llparse is made or inferred.
