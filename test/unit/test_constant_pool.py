from __future__ import annotations

from llvm_ir.constant_pool import ConstantPool
from llvm_ir.constants import ConstantExprOpcode, ConstantStruct, ConstantVector
from llvm_ir.module import Module
from llvm_ir.types import (
    IntegerType,
    PointerType,
    StructType,
    VectorType,
    typ_double,
    typ_float,
)
from llvm_ir.values import User, Value


def test_scalar_literals_are_module_local_and_normalized() -> None:
    a, b = Module("a").constants, Module("b").constants
    i8, i64 = IntegerType(8), IntegerType(64)
    assert a.integer(i8, 255) is a.integer(IntegerType(8), -1)
    assert a.integer(IntegerType(1), -1) is a.integer(IntegerType(1), 1)
    assert a.integer(i8, 1) is not a.integer(i64, 1)
    assert a.integer(i8, 1) is not b.integer(i8, 1)
    assert a.null(PointerType(0)) is a.null(PointerType(0))
    assert a.null(PointerType(0)) is not a.null(PointerType(1))
    assert a.undef(i64) is a.undef(i64)
    assert a.poison(i64) is a.poison(i64)
    assert a.undef(i64) is not a.poison(i64)


def test_floating_point_identity_uses_encoding_not_float_equality() -> None:
    pool = ConstantPool()
    assert pool.floating(typ_double, 0) is pool.floating(typ_double, 0)
    assert pool.floating(typ_double, 0) is not pool.floating(typ_double, 1 << 63)
    nan = 0x7FF8000000000001
    assert pool.floating(typ_double, nan) is pool.floating(typ_double, nan)
    assert pool.floating(typ_double, nan) is not pool.floating(typ_double, nan + 1)
    assert pool.floating(typ_float, 0) is not pool.floating(typ_double, 0)


def test_shared_compound_does_not_create_discarded_operand_uses() -> None:
    pool = ConstantPool()
    i32 = IntegerType(32)
    typ = VectorType(i32, 2)
    lane = pool.integer(i32, 3)
    first = pool.aggregate(ConstantVector, typ, [lane, lane])
    second = pool.aggregate(ConstantVector, typ, [lane, lane])
    assert first is second
    assert [(u.user, u.index) for u in lane.uses] == [(first, 0), (first, 1)]
    left = User(typ, [first])
    right = User(typ, [second, second])
    assert [(u.user, u.index) for u in first.uses] == [
        (left, 0),
        (right, 0),
        (right, 1),
    ]


def test_literal_spelling_and_expression_flags_remain_distinct() -> None:
    pool = ConstantPool()
    i32 = IntegerType(32)
    typ = VectorType(i32, 2)
    zero = pool.integer(i32, 0)
    vector = pool.aggregate(ConstantVector, typ, [zero, zero])
    assert vector is not pool.aggregate_zero(typ)
    assert pool.aggregate_zero(typ) is pool.aggregate_zero(typ)
    one = pool.integer(i32, 1)
    add = pool.expression(i32, ConstantExprOpcode.ADD, [zero, one])
    assert add is pool.expression(i32, ConstantExprOpcode.ADD, [zero, one])
    assert add is not pool.expression(
        i32, ConstantExprOpcode.ADD, [zero, one], nsw=True
    )
    assert add is not pool.expression(
        i32, ConstantExprOpcode.ADD, [zero, one], nuw=True
    )


def test_reference_bearing_constants_do_not_enter_the_pool() -> None:
    pool = ConstantPool()
    pointer = PointerType(0)
    reference = Value(pointer)
    typ = StructType((pointer,), False)
    first = pool.aggregate(ConstantStruct, typ, [reference])
    assert first is not pool.aggregate(ConstantStruct, typ, [reference])
    expression = pool.expression(pointer, ConstantExprOpcode.BITCAST, [reference])
    assert expression is not pool.expression(
        pointer, ConstantExprOpcode.BITCAST, [reference]
    )


def test_gep_keys_include_flags_and_source_type() -> None:
    pool = ConstantPool()
    pointer = PointerType(0)
    i32, i64 = IntegerType(32), IntegerType(64)
    operands = [pool.null(pointer), pool.integer(i64, 1)]
    first = pool.gep(pointer, i32, operands)
    assert first is pool.gep(pointer, i32, operands)
    assert first is not pool.gep(pointer, i64, operands)
    assert first is not pool.gep(pointer, i32, operands, inbounds=True)
    assert first is not pool.gep(pointer, i32, operands, nusw=True)
    assert first is not pool.gep(pointer, i32, operands, in_range=(0, 4))
