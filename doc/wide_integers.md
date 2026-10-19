# Wide integer legalization

`isel/wide_integers.py:lower_wide_integers()` runs after target expression
expansion and generic rewriting, before select lowering and ABI planning.
In particular, GEP preparation must first truncate wide indices to the pointer
index width, while constant wide indices still retain their constant payloads.
Its first supported width is i128, represented by two i64 words, low first.
The pass leaves scalar type and operation legalization to choose each word's
carrier and instruction width. Target selection must support the explicit
pairs that remain at control-flow and call boundaries.

## Representation and computations

`g.join_integers low, high` produces an i128 logical value.
`g.extract_integer [indices=(0)] value` takes its low i64 word and index 1
takes its high word. These are representation operations, with no machine
instruction of their own. Keeping the logical type at boundaries preserves
calling-convention classification and allows block arguments, including loop
backedges, to use the existing SSA graph. Selection gives each such argument
two machine arguments and expands its incoming edge values in the same order.
Extractions of joins fold after rewriting all producers, so the unscheduled
order need not put a producer before its consumer.

- Addition computes the low sum, compares it unsigned with an addend for
  carry, then adds that carry to the high sum. Subtraction uses an unsigned
  comparison of the low operands for borrow.
- Multiplication computes the low product and its unsigned high half
  (`g.umul_high`), then adds the low halves of the two cross products to
  the high result. The high-by-high product falls outside the result.
- Bitwise operations, selects and freezes operate on each word. Constants
  split by their bit patterns. Undef and poison may choose zero words.
- Comparisons test the high words first and use unsigned low-word ordering
  for ties. Signed predicates apply only to the high words.
- Shifts distinguish counts below 64 from counts of at least 64. Every
  generated scalar shift masks its count to 0..63. A separate zero-count
  select suppresses the cross-word contribution at zero; no shift by 64
  introduces poison into an otherwise defined operation. Arithmetic right
  shifts use the high word's sign for the vacated word. Counts outside the
  original 0..127 domain may produce any result.
- Integer extension fills the high word with zeros or the sign; truncation
  takes the low word. Pointer conversions use the low pointer-sized word.

Arithmetic flags that can only introduce poison are dropped. The result is
still correct for every defined source execution; flags on an original wide
operation must not be copied onto its word operations.

## Vector bitcasts

`lower_wide_integer_bitcasts()` runs before vector legalization. It bridges
i128 and a fixed vector of the same size through `<2 x i64>`: integer words
become the two lanes, or lane extraction supplies the words of a join. Lane
zero carries the low word on little-endian targets. The remaining bitcast
between vectors can keep its packed representation even when lane counts
differ; it must not be checked as a lane-wise conversion to narrower chunks.

Vector legalization handles unusual lane shapes, including `<1 x i128>` and
`<128 x i1>`, through its existing regrouping and scalarization rules. Floating
lanes are bit patterns, so NaN payloads and signed zeros survive unchanged.
Direct and nested constant-expression bitcasts at this boundary are exposed
by the same preparation. Big-endian layout is rejected explicitly.

## Memory

On little-endian targets, loads and stores access two eight-byte words at
byte offsets zero and eight. Each access keeps the original volatile flag
and the alignment justified at its offset. State passes serially through both
parts before reaching the original users, including unused loads. No extra
bytes are touched. Atomic accesses are rejected rather than becoming two
independently atomic accesses.

## Remaining work

The x86 expression expansion pass now lowers i128 division/remainder and
conversions to and from float/double to compiler runtime calls before this
pass. Their logical i128 arguments and results use the ordinary pair ABI;
see [x86 runtime lowering](x86_isel.md#wide-integers).

Other widths, conversions involving other floating-point formats,
wide switches, and wide intrinsics without an
earlier expansion still need rules. Aggregate members containing wide
integers need recursive boundary flattening. Arithmetic can be improved with
explicit carry operations and a shared full-product node if selection does
not recover those opportunities. Target ABI details are in
[the x86 selection document](x86_isel.md#wide-integers).
