from __future__ import annotations

from io import StringIO
from pathlib import Path

from isel.generic_ops import I_Constant, LLVMSourceProperties
from isel.preparation import lower_geps
from llvm_ir.constant_pool import ConstantPool
from llvm_ir.constants import (
    BlockAddress,
    BlockLabel,
    ConstantExprOpcode,
    ConstantStruct,
    ConstantVector,
)
from llvm_ir.globals import GlobalVariable
from llvm_ir.metadata import MDTuple, ValueAsMetadata
from llvm_ir.module import Module
from llvm_ir.transform import (
    clear_operands,
    replace_all_uses_with,
    set_operand,
    strip_definition,
)
from llvm_ir.types import (
    IntegerType,
    PointerType,
    StructType,
    VectorType,
    typ_double,
    typ_float,
)
from llvm_ir.values import User, Value
from llvm_parse.parser import parse
from test.llvm_parse.check_llvm_uses import check_uses
from test.mir.fixtures import transfer_to_mir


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


def test_all_ones_in_every_width() -> None:
    # `i1 true` stays 1, the signed value of every other width; all ones
    # either way.
    pool = Module("a").constants
    i1 = IntegerType(1)
    assert pool.integer(i1, -1).value == 1
    for bits in (1, 8, 64):
        typ = IntegerType(bits)
        assert pool.integer(typ, -1).is_all_ones()
        assert pool.integer(typ, (1 << bits) - 1).is_all_ones()
        assert not pool.integer(typ, 0).is_all_ones()
    assert not pool.integer(IntegerType(8), 1).is_all_ones()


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


def _initializer(module: Module, name: str) -> Value:
    value = module.symbols[name]
    assert isinstance(value, GlobalVariable) and value.initializer is not None
    return value.initializer


def test_parser_uniques_literals_without_changing_reference_rewriting() -> None:
    path = Path(__file__).parents[1] / "llvm_parse/constant_uniquing.ll"
    with path.open() as file:
        module = parse(file)
    assert module is not None
    for name in [
        "integer",
        "wrapped",
        "nan",
        "null",
        "undef",
        "poison",
        "vector",
        "bytes",
        "expr",
    ]:
        assert _initializer(module, name + "_a") is _initializer(module, name + "_b")
    for left, right in [
        ("positive_zero", "negative_zero"),
        ("nan_a", "nan_other"),
        ("undef_a", "poison_a"),
        ("vector_zero", "aggregate_zero"),
        ("bytes_a", "byte_array"),
        ("expr_a", "expr_nsw"),
        ("address_a", "address_b"),
    ]:
        assert _initializer(module, left) is not _initializer(module, right)
    for name in ["address_a", "address_b"]:
        value = _initializer(module, name)
        assert isinstance(value, User)
        assert value.operands[0] is module.symbols["later_data"]
    check_uses(module.globals)
    strip_definition(module.functions[0])
    labels = _initializer(module, "labels")
    assert isinstance(labels, User)
    for label in labels.operands:
        assert isinstance(label, BlockAddress)
        assert isinstance(label.operands[1], BlockLabel)
    check_uses(module.globals)


def test_module_pools_do_not_share_parsed_values() -> None:
    source = "@x = global i32 19\n"
    a, b = parse(StringIO(source)), parse(StringIO(source))
    assert a is not None and b is not None
    assert _initializer(a, "x") is not _initializer(b, "x")


def test_shared_literal_uses_survive_operand_mutation() -> None:
    pool = ConstantPool()
    typ = IntegerType(64)
    one, two = pool.integer(typ, 1), pool.integer(typ, 2)
    left, right = User(typ, [one, one]), User(typ, [one])
    set_operand(left, 0, two)
    check_uses([left, right])
    clear_operands(left)
    check_uses([left, right])
    assert len(one.uses) == 1 and one.uses[0].user is right
    replace_all_uses_with(one, two)
    check_uses([left, right])
    assert not one.uses and right.operands[0] is two


def test_metadata_and_gep_preparation_use_module_literals() -> None:
    path = Path(__file__).parents[1] / "llvm_parse/constant_uniquing.ll"
    with path.open() as file:
        module = parse(file)
    assert module is not None
    metadata = module.metadata_nodes[0]
    assert isinstance(metadata, MDTuple)
    for operand in metadata.operands:
        assert isinstance(operand, ValueAsMetadata)
        assert operand.value is _initializer(module, "integer_a")
    function = next(f for f in module.functions if f.name == "indexed")
    assert function.name == "indexed" and lower_geps(function)
    scaled = function.basic_blocks[0].instructions[0]
    assert scaled.operands[1] is module.constants.integer(IntegerType(64), 4)
    check_uses(module.globals)


def test_llvm_literal_identity_does_not_choose_mir_materialization() -> None:
    path = Path(__file__).parents[1] / "llvm_parse/constant_uniquing.ll"
    with path.open() as file:
        module = parse(file)
    assert module is not None
    source = module.functions[-1]
    assert source.name == "vector_uses"
    added, changed, _ = source.basic_blocks[0].instructions
    assert added.operands[1] is changed.operands[1]
    function = transfer_to_mir(source)
    definitions = [
        operation
        for block in function.blocks
        for operation in block.operations
        if operation.name is I_Constant
        and operation.props(LLVMSourceProperties).value is added.operands[1]
    ]
    assert len(definitions) == 2
