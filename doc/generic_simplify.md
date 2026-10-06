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
  materializes (`materialize_constant()` defines it at the start of the
  entry block, as LLVM-to-MIR transfer does; placement moves it later), or
- `None`: nothing simplified, build the operation.

Places that construct generic operations can therefore ask first and skip
building an operation that would only be replaced again. No such place calls
it yet. `simplify_generic_mir()` applies the rules to every pure operation
of a function in place until nothing changes; it leaves what became dead for
dead code removal.

`SimplifyContext` carries what rules need beyond the operation: for now the
data layout, which constant folding needs for sizes and endianness.

## Rule table

`SIMPLIFY_RULES` maps an `OperationName` to the function simplifying it.
An operation name without an entry is never simplified; dispatch is one
dictionary lookup, so asking costs little for operations without rules.

A rule knows the operand layout of its operation kind and reads operands by
position rather than filtering them: a cast takes its source as operand 0
and no state, so the bitcast rule reads `operands[0]`, and of a matched
inner bitcast `operands[0]` too. Helpers such as `matchers.data_inputs()`
have to test every operand for being state and are avoided in rules.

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

`constant_value()` reads constants in every form generic MIR has: opaque
`I_Constant` payloads, `I_IntConstant` and `I_FloatConstant` after
legalization, and `I_UndefValue`/`I_PoisonValue`.

## Implemented rules

From `casts.md`, for `bitcast` only:

| Family | Rule |
|---|---|
| `cast.constant` | Folds a bitcast of an integer, floating-point or fixed vector constant to a constant of the result type, with the same bits. Vector lanes are laid out like memory: lane 0 is lowest on little endian and highest on big endian, including `i1` lanes. A zero vector result is `zeroinitializer`. Poison stays poison, undef stays undef. |
| `cast.identity` | `bitcast X : T to T` is `X`. |
| `cast.cancel` | `bitcast (bitcast X : T to U) to T` is `X`. |

Differences from LLVM: a vector constant with an undef or poison lane is not
folded, where LLVM reads such a lane as zero (both are refinements).
Pointer, byte-type and scalable vector constants are not folded.

## Checking against combinespec

`simplify_test.py` prints the simplified generic MIR of the functions in a
`.ll` file by default; `test/simplify.*.t` uses that mode. Checking against
combinespec is a separate mode that has to be asked for:

```bash
uv run python simplify_test.py --combinespec            # all examples
uv run python simplify_test.py --combinespec ~/dev/combinespec/examples/cast.*.ll
```

The checkout is `--combinespec-dir`, `$COMBINESPEC` or `~/dev/combinespec`.
Each example pairs an input `f` with the expected `f.simplified`. Both are
transferred to generic MIR, the input is simplified, dead code is removed
from both and all value names but those of function arguments are dropped;
a pair passes if both print alike. Only pairs whose input contains an
operation with a rule are checked unless `--all` is given, so the run
reports how far the implemented rules get without the noise of rules not
written yet. Such a pair can still fail on a rule of another operation
(`icmp.uitofp-sign.ll` contains bitcasts but needs icmp rules).
A mismatch of a pair marked `instsimplify-missing`, a fold LLVM does not
do either, is reported as MISSING instead of FAIL. Modules our parser
rejects (`addrspacecast nonnull`) report ERROR.

## What is left

- The remaining cast rules of `casts.md` (`zext`/`sext`/`trunc` folding and
  cancellation, `ext.trunc.nowrap`, pointer roundtrips with data layout
  widths, `ptrtoaddr.ptradd.roundtrip`), then the other specifications.
- Rules that need flags read them from `properties`; a helper that reads
  flags from the property forms (`LLVMSource`, `GeneratedSource`,
  `GenericAttributes`) without an operation is still to be written.
- Calling `simplify()` where generic operations are built, starting with
  `RewriteContext.emit()` in `isel/generic_rewrite.py`, and deciding where
  in the pipeline `simplify_generic_mir()` runs.
