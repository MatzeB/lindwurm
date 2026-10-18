"""Recognize packed multiply idioms before vector legalization splits them.

PMADDWD adds adjacent signed word products modulo i32, including the one
overflow case where all four inputs are -32768. Match the original shuffle
lanes before widening or splitting loses their common packed sources.
"""

from __future__ import annotations

from ir.ir import Value
from ir.mutate import invalidate_operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.rewrite import declare_function, emit_before, replace_pure
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.types import FunctionType, IntegerType, VectorType
from mir.mifunction import MIFunction
from x86.gen.features import X86Feature

PMADD_INTRINSICS = {
    "llvm.x86.sse2.pmadd.wd": 4,
    "llvm.x86.avx2.pmadd.wd": 8,
}


def _fits_dwords(value: Value, *, signed: bool) -> bool:
    """Every qword is an exact signed/unsigned extension of a dword."""
    operation = g.defining_op(value)
    if operation is None:
        return False
    if operation.name in (ops.I_SExt, ops.I_ZExt):
        source = g.value_type(operation.operands[0].value)
        if not isinstance(source, VectorType) or not isinstance(
            source.element_type, IntegerType
        ):
            return False
        width = source.element_type.bits
        return width <= 32 and (
            (operation.name is ops.I_SExt and signed)
            or (operation.name is ops.I_ZExt and (not signed or width < 32))
        )
    if operation.name is (ops.I_AShr if signed else ops.I_LShr):
        counts = g.payload(operation.operands[1].value)
        return isinstance(counts, ConstantVector) and all(
            isinstance(lane, ConstantInt) and 32 <= lane.value < 64
            for lane in counts.operands
        )
    return False


def qword_product_opcode(a: Value, b: Value, features: X86Feature) -> str | None:
    """Multiply bounded qword lanes with one widening dword multiply.

    The selected instruction reads each qword's low dword, interpreting it
    according to the proven extension. Full-width and mixed signed/unsigned
    factors retain the ordinary modulo-i64 sequence.
    """
    if (
        X86Feature.FeatureSSE41 in features
        and _fits_dwords(a, signed=True)
        and _fits_dwords(b, signed=True)
    ):
        return "PMULDQ"
    if _fits_dwords(a, signed=False) and _fits_dwords(b, signed=False):
        return "PMULUDQ"
    return None


def _word_lanes(value: Value, lanes: int) -> tuple[Value, int] | None:
    extend = g.defining_op(value)
    if extend is None or extend.name is not ops.I_SExt:
        return None
    shuffled = extend.operands[0].value
    if g.value_type(shuffled) != VectorType(IntegerType(16), lanes):
        return None
    shuffle = g.defining_op(shuffled)
    if shuffle is None or shuffle.name is not ops.I_ShuffleVector:
        return None
    source = shuffle.operands[0].value
    if g.value_type(source) != VectorType(IntegerType(16), 2 * lanes):
        return None
    mask = g.vector_mask(shuffled)
    for parity in (0, 1):
        if mask == tuple(2 * i + parity for i in range(lanes)):
            return source, parity
    return None


def _word_product(value: Value, lanes: int) -> tuple[Value, Value, int] | None:
    multiply = g.defining_op(value)
    if multiply is None or multiply.name is not ops.I_Mul:
        return None
    a, b = (_word_lanes(v, lanes) for v in g.data_inputs(multiply))
    if a is None or b is None or a[1] != b[1]:
        return None
    return a[0], b[0], a[1]


def _discard_dead_products(pending: list[Value]) -> None:
    """Remove covered pure nodes so they no longer keep load uses alive."""
    while pending:
        operation = g.defining_op(pending.pop())
        if (
            operation is None
            or operation.name not in (ops.I_Mul, ops.I_SExt, ops.I_ShuffleVector)
            or any(result.uses for result in operation.results)
        ):
            continue
        pending.extend(g.data_inputs(operation))
        invalidate_operation(operation)


def combine_word_products(function: MIFunction, features: X86Feature) -> bool:
    """Replace complementary even/odd signed word products with PMADDWD.

    Only whole XMM/YMM shapes are matched. Unsupported shapes and zero
    extensions retain their original arithmetic and legalization.
    """
    changed = False
    for block in function:
        for operation in tuple(block):
            if operation.name is not ops.I_Add:
                continue
            typ = g.value_type(operation.results[0])
            if (
                not isinstance(typ, VectorType)
                or typ.element_type != IntegerType(32)
                or typ.num_elements not in (4, 8)
                or (typ.num_elements == 8 and X86Feature.FeatureAVX2 not in features)
            ):
                continue
            products = g.data_inputs(operation)
            a, b = (_word_product(v, typ.num_elements) for v in products)
            if a is None or b is None or a[2] == b[2]:
                continue
            if not ((a[0] is b[0] and a[1] is b[1]) or (a[0] is b[1] and a[1] is b[0])):
                continue
            source_type = VectorType(IntegerType(16), 2 * typ.num_elements)
            function_type = FunctionType(typ, (source_type, source_type), False)
            name = (
                "llvm.x86.sse2.pmadd.wd"
                if typ.num_elements == 4
                else "llvm.x86.avx2.pmadd.wd"
            )
            target = declare_function(operation, name, function_type)
            replacement = emit_before(
                operation,
                ops.I_Call,
                typ,
                (target, a[0], a[1]),
                function_type=function_type,
                num_arguments=2,
                argument_attributes=(),
            )
            replace_pure(operation, replacement)
            _discard_dead_products(list(products))
            changed = True
    return changed
