"""What the carriers of narrow integers hold above their source bits, as
the target selects them, for instruction selection to leave out
extensions that would change nothing.

`carrier_extensions(function, produced)` returns the extension
(isel/extensions.py) each narrow integer carrier of `function` is known to
hold: what the target's instruction for an operation leaves in its
register (`produced`: a narrow load, a right shift, a constant as the
target materializes it), else what its type declares (`value_extension()`,
which assumes a constant's signed value), and what
`and`, `or`, `xor`, `select`, `zext` and `sext` make of those, in the
registers the target computes them in. `udiv` and `urem` of zero-extended
carriers are zero-extended, as their result never exceeds the dividend,
and so are `add`, `mul` and `shl` of such carriers where
`unsigned_upper_bound()` proves that the result does not wrap at the
source width: the carrier then holds the exact result. Block arguments meet what their
edges pass, solved from the top as `declare_argument_extensions()` does,
so that a loop's arguments may keep one.

Nothing is declared in a type: the answer holds for the function as it is
when asked, and only for a selection that computes each of these
operations by its formula on whole registers. A caller asks it right
before selection, when no generic rewrite runs any more. LLVM keeps the
same facts in ComputePHILiveOutRegInfo() and the known bits of its DAG.
"""

from __future__ import annotations

from collections.abc import Callable

from ir.ir import Block, BlockEdgeOperand, Operation, OpOperand, Value
from llvm_ir.types import IntegerType
from mir.mifunction import MIFunction

from . import generic_ops as ops
from .extensions import Extension, ExtensionKind
from .generic_analysis.bounds import unsigned_upper_bound
from .generic_ops import LegalizedScalarType, value_extension
from .legalize import ANY_EXTENSION, may_declare_extension, meet_extensions

_COMPUTED = frozenset(
    (ops.I_And, ops.I_Or, ops.I_Xor, ops.I_Select, ops.I_ZExt, ops.I_SExt)
)
# Exact on zero-extended carriers: a quotient or remainder never exceeds
# its dividend; a sum, product or left shift where its bound rules out
# wrapping at the source width.
_UNSIGNED = frozenset((ops.I_UDiv, ops.I_URem))
_BOUNDED = frozenset((ops.I_Add, ops.I_Mul, ops.I_Shl))


def _narrow(value: Value) -> int | None:
    """The source bits of a narrow integer carrier, else None."""
    typ = value.type
    if (
        isinstance(typ, LegalizedScalarType)
        and typ.register_constraint is None
        and isinstance(typ.source_type, IntegerType)
        and typ.source_type.bits < typ.carrier_bits
    ):
        return typ.source_type.bits
    return None


def _of(solved: dict[Value, Extension | None], value: Value) -> Extension | None:
    """The extension of an operand of source width, as solved so far."""
    if value in solved:
        return solved[value]
    return value_extension(value)


def _computed(
    solved: dict[Value, Extension | None],
    operation: Operation,
    bits: int,
    carrier: int,
) -> Extension | None:
    name = operation.name
    if name is ops.I_ZExt or name is ops.I_SExt:
        kind = ExtensionKind.ZERO if name is ops.I_ZExt else ExtensionKind.SIGN
        return Extension(kind, bits, carrier)
    data = [operand.value for operand in operation.operands]
    if name is ops.I_Select:
        data = data[-2:]
    elif name in _UNSIGNED:
        data = data[:2]  # not the state
    extensions = []
    for value in data:
        extension = _of(solved, value)
        if value.owner.name is ops.I_IConst:
            # Selection may take an operand constant as an immediate or a
            # form of its own (CSINV for -1) from its signed value, or
            # materialize it as the target does: count what both hold.
            extension = meet_extensions(extension, value_extension(value))
        if extension is not None and extension.source_bits not in (0, bits):
            extension = None
        extensions.append(extension)
    first, second = extensions
    if name in _UNSIGNED or name in _BOUNDED:
        if not all(_zero_to(e, carrier) for e in extensions):
            return None
        if (
            name in _BOUNDED
            and unsigned_upper_bound(operation.results[0]) >= (1 << bits) - 1
        ):
            # The bound is the type's full range where it proves nothing.
            return None
        return Extension(ExtensionKind.ZERO, bits, carrier)
    met = meet_extensions(first, second)
    if name is ops.I_And and met is None:
        # Zero above the source in either operand clears the result there.
        for extension in extensions:
            if extension is not None and extension.kind in (
                ExtensionKind.ZERO,
                ExtensionKind.BOTH,
            ):
                return Extension(ExtensionKind.ZERO, bits, extension.extent_bits)
    return met


def _zero_to(extension: Extension | None, carrier: int) -> bool:
    """Whether a carrier holds its source zero-extended over all of it."""
    return extension is not None and extension.covers(ExtensionKind.ZERO, carrier)


def carrier_extensions(
    function: MIFunction, produced: Callable[[Operation], Extension | None]
) -> dict[Value, Extension]:
    """The extension each narrow carrier holds where it is known (see the
    module docstring). `produced` says what the selected instruction
    of any other operation leaves above its source bits, or None."""
    exit_block = function.exit()
    candidates: list[Value] = []
    for block in function.blocks:
        if block is not exit_block:
            candidates.extend(a for a in block.arguments if may_declare_extension(a))
        for operation in block.operations:
            if operation.results and _narrow(operation.results[0]) is not None:
                candidates.append(operation.results[0])
    solved: dict[Value, Extension | None] = dict.fromkeys(candidates, ANY_EXTENSION)
    pending = list(reversed(candidates))
    while pending:
        value = pending.pop()
        bits = _narrow(value)
        assert bits is not None
        typ = value.type
        assert isinstance(typ, LegalizedScalarType)
        owner = value.owner
        held: Extension | None
        if isinstance(owner, Block):
            held = ANY_EXTENSION
            for edge in owner.ins:
                passed = _of(solved, edge.operands[value.number].value)
                if passed is not None and passed.source_bits not in (0, bits):
                    passed = None
                held = meet_extensions(held, passed)
        else:
            assert isinstance(owner, Operation)
            if owner.name in _COMPUTED:
                held = _computed(solved, owner, bits, typ.carrier_bits)
            else:
                held = None
                if owner.name in _UNSIGNED or owner.name in _BOUNDED:
                    held = _computed(solved, owner, bits, typ.carrier_bits)
                if held is None:
                    held = produced(owner)
            if held is None:
                # What the type promises still holds.
                held = value_extension(value)
        if held != solved[value]:
            solved[value] = held
            for use in value.uses:
                if isinstance(use, BlockEdgeOperand):
                    readers = [use.owner.dest.arguments[use.number]]
                elif isinstance(use, OpOperand):
                    readers = use.owner.results[:1]
                else:
                    continue
                pending.extend(r for r in readers if r in solved)
    result: dict[Value, Extension] = {}
    for value, extension in solved.items():
        if extension is None or extension is ANY_EXTENSION:
            continue
        bits = _narrow(value)
        assert bits is not None
        result[value] = Extension(extension.kind, bits, extension.extent_bits)
    return result
