# LLVM source discrepancies found during the Rust port

These entries describe source-derived behavior at LLVM revision
`096d061c1c2f91edef7186bd8b61067020f49898` in `~/dev/llvm-project`.
They have not been reproduced with a built LLVM executable in this environment.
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

**Rust coverage for both:** `tests/llvm_parameter_summary.rs`, particularly
`native_parameter_accesses_roundtrip_exact_modular_sets_and_linked_calls` and
`full_range_input_from_llvm_writer_preserves_full_semantics`.
