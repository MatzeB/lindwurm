# LLVM literal constants

Each LLVM `Module` owns a `ConstantPool` in `module.constants`. Parsing and
LLVM transformations create literals through it. Equal keys return the same
`Value`; scalar comparisons in loop analysis can therefore use identity.
The table belongs to the module, so independently parsed modules do not
share values or use lists. `Value` equality remains identity equality.

The factory provides integer and byte constants normalized to their signed
width, floating-point constants keyed by their encoded bits, null, undef,
poison, aggregate zero, target/token none, and byte strings. Floating-point
keys distinguish signed zero and NaN payloads. Undef and poison have separate
keys even though poison's Python class inherits from undef's.

Aggregates, splats and constant expressions are pooled when all operands
already belong to the pool. Their keys include the result type, concrete
constant class, ordered operands and expression flags. GEP keys also include
the source element type, inbounds/no-wrap flags and inrange interval.
Constructors run only on a miss: constructing and then discarding a duplicate
aggregate would leave its operand-use records behind.

The pool preserves literal representation. An explicit zero vector and
`zeroinitializer`, or a byte string and an explicit array, remain separate
constants. The reader also preserves constant expressions instead of folding
them. This keeps printed LLVM IR independent of the allocation policy.

## What the parser normalizes

A `ConstantInt` holds the signed value of its width (`i8 255` is -1; `i1`
stays 0 or 1, as `br i1 true` and the printer read it). All ones is
therefore -1 in every width but `i1`, where it is 1: a test for all ones
asks `ConstantInt.is_all_ones()` or compares the bits under the width's
mask, never the value with -1, or `xor i1 %x, true` is no complement. A `ConstantFP` holds the encoding of its value in its own
type's format rather than a Python `float`. `zeroinitializer` of a scalar
becomes that scalar's zero (`ConstantInt` 0, `ConstantPointerNull`,
`ConstantFP` +0.0), so only aggregates yield `ConstantAggregateZero`.
`_parse_constant()` checks every constant against the type it is expected to
have, the way LLVM's `convertValIDToValue()` does.

## Uses and mutation

A canonical constant has one combined incoming-use list. Each actual user
operand registers its own `Use`, including repeated operands. Instruction
attributes, metadata attachments and other per-use information stay on the
user. Sharing a constant does not combine those properties. Metadata wrappers
keep their own identities while referring to the canonical literal.

Pooled contents are immutable. To change an integer, floating encoding,
aggregate or expression, request a new value and replace the relevant user
operands with the normal LLVM mutation helpers. Those helpers maintain the
combined use list. Pool ownership retains literals until the module dies;
the pool has no process-global cache.

Not every LLVM constant has immutable operands in this representation.
Resolving a forward global reference rewrites constant-expression and
aggregate operands. `strip_definition()` replaces a block address's block
with a `BlockLabel`. Such reference-bearing compounds are deliberately not
pooled. They retain the normal use lists needed for resolution and rewriting,
but structural equivalence does not imply identity for them. Named globals
and functions already get their identity from the module's symbol table.

Full reference-bearing uniquing needs rebuilding/rekeying constants when a
reference changes, merging newly equivalent constants, and updating their
constant users recursively. Adding those semantics just to make a cache key
survive mutation would expand the responsibility of LLVM's current mutators.
Keep that work separate from literal pooling.

Direct constructors remain useful for unattached test values and temporary
MIR builder payloads. They do not participate in module-local uniquing.
After `llvm2mir`, scalar constants have native MIR properties and MIR's own
constant CSE; their construction does not require a retained LLVM context.
Native integer and floating-point constants can reuse their MIR definitions,
consistent with generic scalar constant CSE. Other literal operands are
materialized per occurrence: shared LLVM value identity does not impose
early sharing on MIR's vector lowering or choose its use order. Identified
globals and SSA definitions retain their normal transfer cache. MIR's
explicit lowering and CSE passes own materialization sharing independently
of the LLVM allocation policy.
