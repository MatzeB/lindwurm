# Generic MIR simplification

`isel/generic_simplify.py` is an instruction simplifier for generic MIR in
the sense of LLVM's InstructionSimplify: it finds operations whose result is
already available, as a constant or as an existing SSA value, and never
creates new operations. Rewrites that build operations belong to combining
(`isel/generic_rewrite.py`). The rules come from the specifications in
combinespec's `doc/combine/`, which are extracted from InstructionSimplify;
each rule function names the rule families it implements.

## Interface

```python
simplify(ctx, name, operands, result_type, properties) -> Value | Constant | None
```

The simplifier works on an operation that is about to be built, not on a
built one: it takes the operation name, the operands in the order the
operation would take them (state operands included), the MIR type of the
single data result, and the properties the operation would carry. The
result is

- an existing `Value` that the caller uses instead of building the
  operation,
- an LLVM `Constant` of the result's logical type, which the caller
  materializes with `materialize_constant()` (see below), or
- `None`: nothing simplified, build the operation.

Places that construct generic operations can therefore ask first and skip
building an operation that would only be replaced again. No such place calls
it yet. `simplify_generic_mir()` applies the rules to every pure operation
of a function in place until nothing changes; it leaves what became dead for
dead code removal.

`SimplifyContext` carries what rules need beyond the operation: the data
layout, which constant folding needs for sizes, pointer widths and
endianness; whether the function has `null_pointer_is_valid`
(`null_pointer_is_valid()` reads it from the LLVM function), which a rule
must not assume away; and once scalar operations are legalized the
`ScalarLegalizationPolicy` that did it.

## Constants

Generic MIR spells constants differently in different phases. LLVM-to-MIR
transfer defines `I_Constant` with an LLVM payload, and `I_UndefValue` and
`I_PoisonValue` without one. `legalize_scalar_types` then gives integers
and pointers carrier types (`LegalizedScalarType`), and
`legalize_scalar_operations` rewrites the definitions: integers and null
pointers become `I_IntConstant`, floats `I_FloatConstant` (x86 loads them
from the constant pool instead), undef and poison on carriers `ARBITRARY`.

Rules do not care: they read operands through `constant_value()`, which
returns an LLVM constant for every one of these forms (`ARBITRARY` reads as
undef, an `I_IntConstant` of a pointer type as null), and they return LLVM
constants. Only materialization depends on the phase. `materialize_constant()`
defines the constant at the start of the entry block, as LLVM-to-MIR
transfer does (placement moves it later), with the planned result type, so
legalized results get their carrier. Without a legalization policy in the
context that is the transfer's form. With one, the new definition goes
through the policy's legalizers (`legalize_operation()`), so it takes exactly
the form, including target overrides, that legalization gives every other
constant.

A separate result type that says "create this constant" is not needed: the
LLVM `Constant` already is one, as it can never be confused with an MIR
`Value`. Such a type would be worth it if rules had to describe constants
that LLVM constants cannot, or if allocating LLVM constants on hot paths
turned out to cost too much.

## Rule table

`SIMPLIFY_RULES` maps an `OperationName` to the function simplifying it.
An operation name without an entry is never simplified; dispatch is one
dictionary lookup, so asking costs little for operations without rules.

A rule knows the operand layout of its operation kind and reads operands by
position rather than filtering them: a cast takes its source as operand 0
and no state, so a cast rule reads `operands[0]`, and of a matched inner
cast `operands[0]` too. Helpers such as `matchers.data_inputs()` have to
test every operand for being state and are avoided in rules.

The casts other than bitcast share `_simplify_cast()`, which takes the
operation name; the table holds one small function per cast that passes it.
Flags come from `property_flags()`, which reads them from the properties
of the operation being built (`properties`) or from a matched operation,
whatever form they have (`LLVMSource`, `GeneratedSource`,
`GenericAttributes`).

### Order: constant folding first

A rule tries constant folding before its other patterns. Folding gives the
most precise answer -- a constant is better than any value -- and the other
patterns may otherwise return an operand that is itself a constant where a
fold of the whole operation was possible. When folding fails (an operand is
not a constant, or the fold is not implemented for it), the rule goes on
with the patterns that return existing values.

### Types

A rule sees the logical LLVM type of the result (`logical_type()`: the
`llvm_type` of an `LLVMValueType`, the `source_type` of a
`LegalizedScalarType`) and compares operand types logically. It may return
a value only of that type. `simplify()` additionally rejects a returned
value whose MIR type differs from the planned result type -- after scalar
legalization a different carrier, or a missing register constraint -- so a
replacement always has the root's exact type.


## Implemented rules

All of `casts.md`:

| Family | Rule |
|---|---|
| `cast.constant` | Folds a cast of a constant. A bitcast keeps the bits of an integer, floating-point or fixed vector constant; see below. Other casts fold as LLVM's `ConstantFoldCastInstruction`: poison stays poison; undef becomes zero for `zext`, `sext`, `uitofp` and `sitofp`, whose result is bounded, and stays undef otherwise; a null value (zero, +0.0, null pointer, `zeroinitializer`) becomes the null of the result, except through `addrspacecast`; vectors fold lane by lane. Integer casts wrap and extend; `[us]itofp` round to nearest even; `fpto[us]i` round toward zero and give poison out of range or for infinity and NaN; `fpext`/`fptrunc` convert exactly or round to nearest even, and keep a NaN's payload at its distance from the quiet bit while quieting it. |
| `cast.identity` | `bitcast`, `zext`, `sext`, `trunc X : T to T` is `X`; the equal-width extensions are not LLVM IR, but MIR may build them. |
| `cast.cancel` | `cast2 (cast1 X : T to U) to T` is `X` for the pairs in the table of `_CANCELLING`: bitcast/bitcast, zext or sext/trunc, fpext/fptrunc, addrspacecast/addrspacecast, ptrtoint/inttoptr if the integer is at least as wide as the pointer, inttoptr/ptrtoint if the pointer is at least as wide as the integer, inttoptr/ptrtoaddr if its address (index) width is. |
| `ext.trunc.nowrap` | `zext (trunc nuw X)` and `sext (trunc nsw X)` back to X's type are `X`. |
| `ptrtoaddr.ptradd.roundtrip` | `ptrtoaddr (ptradd P, (sub X, (ptrtoint or ptrtoaddr P)))` to the index type is `X`; the ptradd is an `I_PtrAdd` or a GEP over `i8` with one index. |
| `addrspacecast.nonnull.null` | `addrspacecast nonnull` of null in address space 0 is poison, unless the function has `null_pointer_is_valid`. |

A bitcast lays vector lanes out like memory: lane 0 is lowest on little
endian and highest on big endian, including `i1` lanes. A zero vector
result is `zeroinitializer`. Undefined lanes fold as in LLVM's constant
folder: lane by lane where result lanes have the same width or are
narrower; where lanes merge, all poison gives poison, all undefined undef,
and otherwise undefined lanes read as zero, as they do for a scalar result.

Not folded: pointer constants other than null, constant expressions, byte
types, `ppc_fp128`, scalable vectors, and bitcast vectors with undefined
lanes whose widths do not divide each other. Unlike LLVM, a constant cast
never becomes a constant expression -- LLVM folds `addrspacecast` of null
to `addrspacecast (ptr null to ptr addrspace(1))` -- because x86 selection
does not take constant expressions in code.

## Checking against combinespec

`simplify_test.py` prints the simplified generic MIR of the functions in a
`.ll` file by default; `test/simplify.bitcast.t` uses that mode. Checking against
combinespec is a separate mode that has to be asked for:

```bash
uv run python simplify_test.py --combinespec            # all examples
uv run python simplify_test.py --combinespec --spec casts  # doc/combine/casts.md
uv run python simplify_test.py --combinespec ~/dev/combinespec/examples/cast.*.ll
```

The checkout is `--combinespec-dir`, `$COMBINESPEC` or `~/dev/combinespec`.
Each example pairs an input `f` with the expected `f.simplified`. Both are
transferred to generic MIR and the input is simplified. Both sides then
share equal constants (`cse_constants`; the parser does not unique them),
lose their dead code and all value names but those of function arguments
and block labels; a pair passes if both print alike. Only pairs whose input contains an
operation with a rule are checked unless `--all` is given, so the run
reports how far the implemented rules get without the noise of rules not
written yet. Such a pair can still fail on a rule of another operation
(`icmp.uitofp-sign.ll` contains bitcasts but needs icmp rules).
A mismatch of a pair marked `instsimplify-missing`, a fold LLVM does not
do either, is reported as MISSING instead of FAIL. A pair where we differ
from LLVM on purpose is listed in `KNOWN_DIFFERENCES` of `simplify_test.py`
with the reason and reported as KNOWN. Modules our parser rejects report
ERROR. A function's `null_pointer_is_valid` comes from its LLVM attributes.

## What is left

- The other specifications of combinespec.
- Calling `simplify()` where generic operations are built, starting with
  `RewriteContext.emit()` in `isel/generic_rewrite.py`, and deciding where
  in the pipeline `simplify_generic_mir()` runs.
