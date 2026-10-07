"""Generic MIR rewrites preserve SSA and state while expanding useful forms."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import BLOCK, Block, Operation, OperationName, Type
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import GeneratedSource
from isel.generic_rewrite import rewrite_generic_mir
from isel.llvm2mir import llvm2mir
from llvm_ir.instructions import FLAG_NSW, Predicate
from llvm_ir.metadata import MDTuple
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function


def test_opcode_matching_covers_block_arguments_and_operation_results() -> None:
    block = Block()
    argument = block.add_argument(Type())
    operation = Operation(OperationName("op"), block)
    result = operation.add_result(Type())
    assert g.matches(argument, BLOCK)
    assert not g.matches(argument, operation.name)
    assert g.matches(result, operation.name)
    assert not g.matches(result, BLOCK)
    assert g.value_block(argument) is block and g.value_block(result) is block


def test_gep_rewrites_to_scaled_pointer_add() -> None:
    module = parse(
        StringIO("""
        define ptr @f(ptr %base, i32 %index) {
          %address = getelementptr inbounds i32, ptr %base, i32 %index
          ret ptr %address
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    assert rewrite_generic_mir(function, module.get_data_layout())
    block = function.entry()
    assert not any(op.name is ops.I_GetElementPtr for op in block)
    multiply = next(op for op in block if op.name is ops.I_Mul)
    ptr_add = next(op for op in block if op.name is ops.I_PtrAdd)
    assert isinstance(multiply.properties, GeneratedSource)
    assert multiply.properties.flags & FLAG_NSW
    assert ptr_add.operands[1].value is multiply.results[0]
    assert block.outs[0].operands[1].value is ptr_add.results[0]
    assert not rewrite_generic_mir(function, module.get_data_layout())
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_abs_rewrites_and_forwards_original_call_state() -> None:
    module = parse(
        StringIO("""
        declare i32 @llvm.abs.i32(i32, i1)
        define i32 @f(ptr %p, i32 %x) {
          store i32 1, ptr %p
          %wrapped = call i32 @llvm.abs.i32(i32 %x, i1 false)
          %poisoned = call i32 @llvm.abs.i32(i32 %wrapped, i1 true)
          ret i32 %poisoned
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[-1])
    assert rewrite_generic_mir(function, module.get_data_layout())
    block = function.entry()
    assert not any(op.name is ops.I_Call for op in block)
    assert len([op for op in block if op.name is ops.I_Freeze]) == 2
    compares = [op for op in block if op.name is ops.I_ICmp]
    assert len(compares) == 2
    assert all(
        isinstance(op.properties, GeneratedSource)
        and op.properties.predicate is Predicate.SLT
        for op in compares
    )
    subtractions = [op for op in block if op.name is ops.I_Sub]
    assert len(subtractions) == 2
    assert isinstance(subtractions[0].properties, GeneratedSource)
    assert isinstance(subtractions[1].properties, GeneratedSource)
    assert subtractions[0].properties.flags == 0
    assert subtractions[1].properties.flags == FLAG_NSW
    selects = [op for op in block if op.name is ops.I_Select]
    assert block.outs[0].operands[1].value is selects[-1].results[0]
    store = next(op for op in block if op.name is ops.I_Store)
    assert block.outs[0].operands[0].value is store.results[-1]
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_freeze_removes_only_proven_defined_inputs() -> None:
    module = parse(
        StringIO("""
        declare noundef i32 @defined()
        define i32 @f(i32 noundef %good, i32 %maybe) {
          %a = freeze i32 %good
          %b = freeze i32 %maybe
          %c = freeze i32 7
          %d = freeze i32 undef
          %e = freeze i32 poison
          %frozen_twice = freeze i32 %b
          %result = call noundef i32 @defined()
          %h = freeze i32 %result
          ret i32 %a
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[-1])
    assert rewrite_generic_mir(function, module.get_data_layout())
    block = function.entry()
    freezes = [op for op in block if op.name is ops.I_Freeze]
    assert len(freezes) == 3
    assert block.outs[0].operands[1].value is block.arguments[1]
    assert not rewrite_generic_mir(function, module.get_data_layout())
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_abs_generated_freeze_uses_noundef_parameter_proof() -> None:
    module = parse(
        StringIO("""
        declare i32 @llvm.abs.i32(i32, i1)
        define i32 @f(i32 noundef %value) {
          %result = call i32 @llvm.abs.i32(i32 %value, i1 false)
          ret i32 %result
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[-1])
    assert rewrite_generic_mir(function, module.get_data_layout())
    assert not any(op.name is ops.I_Freeze for op in function.entry())
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_freeze_definedness_follows_current_mir_operand() -> None:
    module = parse(
        StringIO("""
        define i32 @f(i32 noundef %defined, i32 %unknown) {
          %frozen = freeze i32 %defined
          ret i32 %frozen
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    freeze = next(op for op in function.entry() if op.name is ops.I_Freeze)
    freeze.operands[0].set(function.entry().arguments[2])
    rewrite_generic_mir(function, module.get_data_layout())
    assert freeze in function.entry().operations
    freeze.operands[0].set(function.entry().arguments[1])
    rewrite_generic_mir(function, module.get_data_layout())
    assert freeze not in function.entry().operations
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


@pytest.mark.parametrize(
    "index_bits,pointer_index_bits", [(32, 64), (64, 64), (64, 32)]
)
def test_relative_load_uses_current_operands_and_preserves_state(
    index_bits: int,
    pointer_index_bits: int,
) -> None:
    module = parse(
        StringIO(f"""
        target datalayout = "e-p:64:64:64:{pointer_index_bits}"
        declare ptr @llvm.load.relative.i{index_bits}(ptr, i{index_bits})
        define ptr @f(ptr %base, i{index_bits} %index, ptr %other, ptr %out) {{
          store i32 7, ptr %out
          %v = call ptr @llvm.load.relative.i{index_bits}(
            ptr %base, i{index_bits} %index)
          store ptr %v, ptr %out
          ret ptr %v
        }}
    """)
    )
    assert module is not None
    source = module.functions[-1]
    original = tuple(source.basic_blocks[0].instructions)
    llvm_call = original[1]
    marker = MDTuple(operands=[])
    llvm_call.metadata.extend((("dbg", marker), ("custom", marker)))
    function = llvm2mir(source)
    block = function.entry()
    call = next(op for op in block if op.name is ops.I_Call)
    # MIR is authoritative: expansion must not reuse LLVM's original base.
    base = block.arguments[3]
    call.operands[1].set(base)
    assert rewrite_generic_mir(function, module.get_data_layout())
    assert not rewrite_generic_mir(function, module.get_data_layout())
    assert not any(op.name is ops.I_Call for op in block)
    adds = [op for op in block if op.name is ops.I_PtrAdd]
    load = next(op for op in block if op.name is ops.I_Load)
    first_store, last_store = [op for op in block if op.name is ops.I_Store]
    assert len(adds) == 2
    assert all(add.operands[0].value is base for add in adds)
    offset = adds[0].operands[1].value
    if index_bits == pointer_index_bits:
        assert offset is block.arguments[2]
    else:
        assert isinstance(offset.owner, Operation)
        assert offset.owner.name is (
            ops.I_SExt if index_bits < pointer_index_bits else ops.I_Trunc
        )
        assert offset.owner.operands[0].value is block.arguments[2]
    assert g.value_type(offset) == IntegerType(pointer_index_bits)
    assert load.operands[0].value is adds[0].results[0]
    assert g.value_type(load.results[0]) == IntegerType(32)
    assert g.attr(load, "align") == 4
    assert g.attr(load, "metadata") == [("dbg", marker)]
    assert load.operands[-1].value is first_store.results[-1]
    assert last_store.operands[-1].value is load.results[-1]
    assert last_store.operands[0].value is adds[1].results[0]
    displacement = adds[1].operands[1].value
    if pointer_index_bits == 32:
        assert displacement is load.results[0]
    else:
        assert isinstance(displacement.owner, Operation)
        assert displacement.owner.name is ops.I_SExt
        assert displacement.owner.operands[0].value is load.results[0]
    assert block.outs[0].operands[1].value is adds[1].results[0]
    assert tuple(source.basic_blocks[0].instructions) == original
    assert llvm_call.operands[1] is source.arguments[0]
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


@pytest.mark.parametrize(
    ("cast", "source", "target", "expected"),
    [
        ("zext", "i8 -1", "i32", 255),
        ("sext", "i8 -1", "i32", -1),
        ("sext", "i1 1", "i64", -1),
        ("zext", "i1 1", "i64", 1),
        ("trunc", "i32 383", "i8", 127),
        ("trunc", "i32 255", "i8", -1),
        ("trunc", "i32 3", "i1", 1),
    ],
)
def test_casts_of_constants_fold(
    cast: str, source: str, target: str, expected: int
) -> None:
    module = parse(
        StringIO(f"""
        define {target} @f() {{
          %value = {cast} {source} to {target}
          ret {target} %value
        }}
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    assert rewrite_generic_mir(function, module.get_data_layout())
    block = function.entry()
    assert not any(op.name in (ops.I_ZExt, ops.I_SExt, ops.I_Trunc) for op in block)
    value = block.outs[0].operands[1].value
    assert g.int_constant(value) == expected
    assert g.value_type(value) == IntegerType(int(target[1:]))
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def _rewritten(
    source: str,
    free_narrow_bits: int = 0,
    cheap_factors: tuple[int, ...] = (),
    fold_constant_selects: bool = False,
    extend_loads: bool = False,
) -> list[str]:
    module = parse(StringIO(source))
    assert module is not None
    function = llvm2mir(module.functions[0])
    rewrite_generic_mir(
        function,
        module.get_data_layout(),
        free_narrow_bits=free_narrow_bits,
        cheap_factors=cheap_factors,
        fold_constant_selects=fold_constant_selects,
        extend_loads=extend_loads,
    )
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors
    return [
        op.name.name
        + (f" {g.attr(op, 'pred').name}" if op.name in (ops.I_ICmp, ops.I_FCmp) else "")
        + "".join(
            f" {g.int_constant(o.value)}"
            for o in op.operands
            if g.int_constant(o.value) is not None
        )
        for op in function.entry()
        if op.name not in (ops.I_Constant, ops.I_Return)
    ]


def test_shifted_mask_folds_into_gep_scale() -> None:
    # ((x >> 2) & 63) * 8 is (x & 252) * 2.
    assert _rewritten("""
        define ptr @f(ptr %base, i64 %x) {
          %s = lshr i64 %x, 2
          %m = and i64 %s, 63
          %a = getelementptr inbounds i64, ptr %base, i64 %m
          ret ptr %a
        }
    """) == ["I_And 252", "I_Shl 1", "I_PtrAdd"]


def test_shifted_mask_scale_needs_no_left_shift() -> None:
    assert _rewritten("""
        define i32 @f(i32 %x) {
          %s = lshr i32 %x, 3
          %m = and i32 %s, -1
          %r = shl i32 %m, 3
          ret i32 %r
        }
    """) == ["I_And -8"]


@pytest.mark.parametrize(("shift", "uses"), [(4, ""), (1, "  store i64 %s, ptr %p\n")])
def test_shifted_mask_scale_keeps_other_forms(shift: int, uses: str) -> None:
    # A right shift past the scale, or one read elsewhere, stays.
    operations = _rewritten(f"""
        define i64 @f(i64 %x, ptr %p) {{
          %s = lshr i64 %x, {shift}
        {uses}  %m = and i64 %s, 63
          %r = shl i64 %m, 3
          ret i64 %r
        }}
    """)
    assert "I_LShr " + str(shift) in operations


@pytest.mark.parametrize("narrow", [0, 32])
def test_masked_shift_to_narrow_width_drops_the_mask(narrow: int) -> None:
    operations = _rewritten(
        """
        define i64 @f(i64 %x) {
          %s = lshr i64 %x, 26
          %m = and i64 %s, 63
          ret i64 %m
        }
    """,
        narrow,
    )
    if narrow:
        assert operations == ["I_Trunc", "I_LShr 26", "I_ZExt"]
    else:
        assert operations == ["I_LShr 26", "I_And 63"]


@pytest.mark.parametrize("mask", [31, 127, 64])
def test_masked_shift_keeps_masks_of_other_widths(mask: int) -> None:
    assert _rewritten(
        f"""
        define i64 @f(i64 %x) {{
          %s = lshr i64 %x, 26
          %m = and i64 %s, {mask}
          ret i64 %m
        }}
    """,
        32,
    ) == ["I_LShr 26", f"I_And {mask}"]


@pytest.mark.parametrize(
    ("factor", "expected"),
    [
        (24, ["I_Mul 3", "I_Shl 3"]),
        (48, ["I_Mul 3", "I_Shl 4"]),
        (40, ["I_Mul 5", "I_Shl 3"]),
        (45, ["I_Mul 9", "I_Mul 5"]),
        (9, ["I_Mul 9"]),
        (16, ["I_Mul 16"]),
        (7, ["I_Mul 7"]),
        (-24, ["I_Mul -24"]),
    ],
)
def test_multiply_splits_into_cheap_factors(factor: int, expected: list[str]) -> None:
    source = f"""
        define i64 @f(i64 %x) {{
          %m = mul i64 %x, {factor}
          ret i64 %m
        }}
    """
    assert _rewritten(source, cheap_factors=(3, 5, 9)) == expected
    assert _rewritten(source) == [f"I_Mul {factor}"]


@pytest.mark.parametrize(
    ("condition", "true_value", "false_value", "expected"),
    [
        ("icmp slt", 1, 0, ["I_ICmp SLT", "I_ZExt"]),
        ("icmp slt", 0, 1, ["I_ICmp SGE", "I_ZExt"]),
        ("icmp slt", 43, 42, ["I_ICmp SLT", "I_ZExt", "I_Add 42"]),
        ("icmp slt", 41, 42, ["I_ICmp SGE", "I_ZExt", "I_Add 41"]),
        ("icmp ult", -1, 0, ["I_ICmp UGE", "I_ZExt", "I_Add -1"]),
        ("icmp slt", 16, 0, ["I_ICmp SLT", "I_ZExt", "I_Shl 4"]),
        ("icmp eq", 0, 16, ["I_ICmp NE", "I_ZExt", "I_Shl 4"]),
        ("icmp slt", 131, 3, ["I_ICmp SLT", "I_ZExt", "I_Shl 7", "I_Add 3"]),
        ("icmp slt", 45, 42, ["I_ICmp SLT", "I_ZExt", "I_Mul 3", "I_Add 42"]),
        ("fcmp olt", 2, 10, ["I_FCmp UGE", "I_ZExt", "I_Shl 3", "I_Add 2"]),
        ("fcmp ult", 2, 10, ["I_FCmp OGE", "I_ZExt", "I_Shl 3", "I_Add 2"]),
        ("icmp slt", 7, 100, ["I_ICmp SLT", "I_Select 7 100"]),
    ],
)
def test_select_of_constants_becomes_arithmetic(
    condition: str, true_value: int, false_value: int, expected: list[str]
) -> None:
    operand = "double" if condition.startswith("fcmp") else "i64"
    source = f"""
        define i64 @f({operand} %x, {operand} %y) {{
          %c = {condition} {operand} %x, %y
          %r = select i1 %c, i64 {true_value}, i64 {false_value}
          ret i64 %r
        }}
    """
    assert (
        _rewritten(source, cheap_factors=(3, 5, 9), fold_constant_selects=True)
        == expected
    )


def test_select_of_constants_keeps_a_shared_comparison() -> None:
    operations = _rewritten(
        """
        define i64 @f(i64 %x, i64 %y, ptr %p) {
          %c = icmp slt i64 %x, %y
          %r = select i1 %c, i64 32, i64 48
          store i1 %c, ptr %p
          ret i64 %r
        }
    """,
        fold_constant_selects=True,
    )
    assert operations[:2] == ["I_ICmp SLT", "I_ICmp SGE"]
    assert "I_Select" not in " ".join(operations)


@pytest.mark.parametrize(("true_value", "expected"), [(-1, "I_Sub 0"), (16, "")])
def test_select_of_constants_on_other_conditions(
    true_value: int, expected: str
) -> None:
    operations = _rewritten(
        f"""
        define i64 @f(i1 %c) {{
          %r = select i1 %c, i64 {true_value}, i64 0
          ret i64 %r
        }}
    """,
        fold_constant_selects=True,
    )
    if true_value == -1:
        assert operations == ["I_ZExt", expected]
    else:
        assert operations == ["I_ZExt", "I_Shl 4"]


@pytest.mark.parametrize(
    ("predicate", "bound", "expected"),
    [
        ("ugt", 1, ["I_ICmp EQ 0", "I_ZExt", "I_Add"]),
        ("sgt", 0, ["I_AShr 63", "I_Xor -1", "I_And"]),
        ("slt", 0, ["I_AShr 63", "I_And"]),
        ("sgt", 1, ["I_ICmp SGT 1", "I_Select 1"]),
    ],
)
def test_bounds_by_zero_or_one_lose_their_select(
    predicate: str, bound: int, expected: list[str]
) -> None:
    # The form min/max intrinsics expand to.
    operations = _rewritten(
        f"""
        define i64 @f(i64 %x) {{
          %c = icmp {predicate} i64 %x, {bound}
          %r = select i1 %c, i64 %x, i64 {bound}
          ret i64 %r
        }}
    """,
        fold_constant_selects=True,
    )
    assert operations == expected


@pytest.mark.parametrize(
    ("factor", "width", "expected"),
    [
        # 255 is -1 in 8 bits: x - q * 255 is x + q.
        (255, "i8", ["I_Add", "I_Trunc"]),
        # 254 is -2: x + q * 254 is x - (q << 1).
        (254, "i8", ["I_Shl 1", "I_Sub", "I_Trunc"]),
        # All 16 bits are read: 255 stays.
        (255, "i16", ["I_Mul 255", "I_Sub", "I_Trunc"]),
        # 3 is no smaller as 8 bits.
        (3, "i8", ["I_Mul 3", "I_Sub", "I_Trunc"]),
    ],
)
def test_products_read_in_low_bits_multiply_by_less(
    factor: int, width: str, expected: list[str]
) -> None:
    operation = "add" if factor == 254 else "sub"
    operations = _rewritten(f"""
        define {width} @f(i32 %x, i32 %q) {{
          %m = mul nuw i32 %q, {factor}
          %s = {operation} i32 %x, %m
          %t = trunc i32 %s to {width}
          ret {width} %t
        }}
    """)
    assert operations == expected


def test_negations_fold_into_their_sum() -> None:
    assert _rewritten("""
        define i32 @f(i32 %x, i32 %y) {
          %n = sub i32 0, %y
          %s = add i32 %x, %n
          %m = mul i32 %s, -1
          ret i32 %m
        }
    """) == ["I_Sub", "I_Sub 0"]


@pytest.mark.parametrize("extend_loads", [False, True])
def test_extension_takes_a_load_with_other_users(extend_loads: bool) -> None:
    operations = _rewritten(
        """
        define i32 @f(ptr %p, i32 %k) {
          %v = load i32, ptr %p
          %i = sext i32 %v to i64
          %t = trunc i64 %i to i16
          %w = zext i16 %t to i32
          %r = add i32 %v, %w
          ret i32 %r
        }
    """,
        extend_loads=extend_loads,
    )
    if extend_loads:
        # The add reads the extension truncated; trunc(sext) stays, since
        # the extension has another user.
        assert operations[:3] == ["I_Load", "I_SExt", "I_Trunc"]
    else:
        # Only the truncation reads the extension: it truncates the load.
        assert operations[:2] == ["I_Load", "I_Trunc"]


@pytest.mark.parametrize(
    ("first", "second", "expected"),
    [
        ("sext i8 %x to i32", "sext i32 %a to i64", ["I_SExt"]),
        ("zext i8 %x to i32", "zext i32 %a to i64", ["I_ZExt"]),
        ("zext i8 %x to i32", "sext i32 %a to i64", ["I_ZExt"]),
        ("sext i8 %x to i32", "zext i32 %a to i64", ["I_SExt", "I_ZExt"]),
        ("sext i8 %x to i64", "trunc i64 %a to i64", ["I_SExt"]),
    ],
)
def test_extensions_of_extensions_fold(
    first: str, second: str, expected: list[str]
) -> None:
    if second.startswith("trunc"):
        second = "trunc i64 %a to i32"
        result = "i32"
        expected = ["I_SExt"]
    else:
        result = "i64"
    operations = _rewritten(f"""
        define {result} @f(i8 %x) {{
          %a = {first}
          %b = {second}
          ret {result} %b
        }}
    """)
    assert operations == expected
