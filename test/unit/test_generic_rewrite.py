"""Generic MIR rewrites preserve SSA and state while expanding useful forms."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import BLOCK, Block, Operation, OperationName, Type
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_rewrite import (
    GENERIC_REWRITES,
    GENERIC_RULES,
    R_EXTEND_THROUGH_ADD,
    R_FOLD_CONSTANT_SELECT,
    GenericRewriteContext,
    GenericRewritePolicy,
    rewrite_generic_mir,
)
from isel.rewrite import Rewrites, rewrites_of
from llvm_ir.instructions import FLAG_NSW, Predicate
from llvm_ir.metadata import MDTuple
from llvm_ir.metadata_kinds import MD_DBG
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.definition_order import sort_into_definition_order
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir as llvm2mir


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
    assert rewrite_generic_mir(function)
    block = function.entry()
    assert not any(op.name is ops.I_GetElementPtr for op in block)
    multiply = next(op for op in block if op.name is ops.I_Mul)
    ptr_add = next(op for op in block if op.name is I_PtrAdd)
    assert multiply.props(ops.BinOpProperties).flags & FLAG_NSW
    assert ptr_add.operands[1].value is multiply.results[0]
    assert block.outs[0].operands[1].value is ptr_add.results[0]
    assert not rewrite_generic_mir(function)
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
    assert rewrite_generic_mir(function)
    block = function.entry()
    assert not any(op.name is ops.I_BuiltinCall for op in block)
    assert len([op for op in block if op.name is ops.I_Freeze]) == 2
    compares = [op for op in block if op.name is ops.I_ICmp]
    assert len(compares) == 2
    assert all(op.props(ops.CompareProperties).pred is Predicate.SLT for op in compares)
    subtractions = [op for op in block if op.name is ops.I_Sub]
    assert len(subtractions) == 2
    assert subtractions[0].props(ops.BinOpProperties).flags == 0
    assert subtractions[1].props(ops.BinOpProperties).flags == FLAG_NSW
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
    assert rewrite_generic_mir(function)
    block = function.entry()
    freezes = [op for op in block if op.name is ops.I_Freeze]
    assert len(freezes) == 3
    assert block.outs[0].operands[1].value is block.arguments[1]
    assert not rewrite_generic_mir(function)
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
    assert rewrite_generic_mir(function)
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
    rewrite_generic_mir(function)
    assert freeze in function.entry().operations
    freeze.operands[0].set(function.entry().arguments[1])
    rewrite_generic_mir(function)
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
    llvm_call.metadata.extend(
        ((MD_DBG, marker), (module.metadata_kinds.register("custom"), marker))
    )
    function = llvm2mir(source)
    block = function.entry()
    call = next(op for op in block if op.name is ops.I_BuiltinCall)
    # MIR is authoritative: expansion must not reuse LLVM's original base.
    base = block.arguments[3]
    call.operands[0].set(base)
    assert rewrite_generic_mir(function)
    assert not rewrite_generic_mir(function)
    assert not any(op.name is ops.I_BuiltinCall for op in block)
    if pointer_index_bits == 32:
        adds = [op for op in block if op.name is ops.I_Add]
        addresses = [op.results[0] for op in block if op.name is ops.I_IntToPtr]
        bases = [op for op in block if op.name is ops.I_PtrToInt]
        assert len(bases) == 2
        assert all(cast.operands[0].value is base for cast in bases)
        assert not any(op.name is I_PtrAdd for op in block)
    else:
        adds = [op for op in block if op.name is I_PtrAdd]
        addresses = [op.results[0] for op in adds]
        assert all(add.operands[0].value is base for add in adds)
    load = next(op for op in block if op.name is ops.I_Load)
    first_store, last_store = [op for op in block if op.name is ops.I_Store]
    assert len(adds) == 2
    assert len(addresses) == 2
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
    assert load.operands[0].value is addresses[0]
    assert g.value_type(load.results[0]) == IntegerType(32)
    assert load.props(ops.MemoryAccessProperties).align == 4
    # Metadata stays behind in LLVM: MIR keeps what passes interpret.
    assert not hasattr(load.properties, "metadata")
    assert load.operands[-1].value is first_store.results[-1]
    assert last_store.operands[-1].value is load.results[-1]
    assert last_store.operands[0].value is addresses[1]
    displacement = adds[1].operands[1].value
    if pointer_index_bits == 32:
        assert displacement is load.results[0]
    else:
        assert isinstance(displacement.owner, Operation)
        assert displacement.owner.name is ops.I_SExt
        assert displacement.owner.operands[0].value is load.results[0]
    assert block.outs[0].operands[1].value is addresses[1]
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
    assert rewrite_generic_mir(function)
    block = function.entry()
    assert not any(op.name in (ops.I_ZExt, ops.I_SExt, ops.I_Trunc) for op in block)
    value = block.outs[0].operands[1].value
    assert g.int_constant(value) == expected
    assert g.value_type(value) == IntegerType(int(target[1:]))
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


# The generic rules with selects of two constants folded, as on x86.
_CONSTANT_SELECTS = rewrites_of(*GENERIC_RULES, R_FOLD_CONSTANT_SELECT)


def _rewritten(
    source: str,
    free_narrow_bits: int = 0,
    cheap_factors: tuple[int, ...] = (),
    free_load_extensions: bool = False,
    rewrites: Rewrites[GenericRewriteContext] = GENERIC_REWRITES,
) -> list[str]:
    module = parse(StringIO(source))
    assert module is not None
    function = llvm2mir(module.functions[0])
    rewrite_generic_mir(
        function,
        GenericRewritePolicy(
            free_narrow_bits=free_narrow_bits,
            cheap_factors=cheap_factors,
            free_load_extensions=free_load_extensions,
        ),
        rewrites=rewrites,
    )
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors
    # Where the rules left an operation in its list says nothing.
    sort_into_definition_order(function.blocks)
    return [
        op.name.name
        + (
            f" {op.props(ops.CompareProperties).pred.name}"
            if op.name in (ops.I_ICmp, ops.I_FCmp)
            else ""
        )
        + "".join(
            f" {g.int_constant(o.value)}"
            for o in op.operands
            if g.int_constant(o.value) is not None
        )
        for op in function.entry()
        if op.name not in (ops.I_Constant, ops.I_IConst, ops.I_FConst, ops.I_Return)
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
    """) == ["and 252", "shl 1", "ptr_add"]


def test_shifted_mask_scale_needs_no_left_shift() -> None:
    assert _rewritten("""
        define i32 @f(i32 %x) {
          %s = lshr i32 %x, 3
          %m = and i32 %s, -1
          %r = shl i32 %m, 3
          ret i32 %r
        }
    """) == ["and -8"]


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
    assert "lshr " + str(shift) in operations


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
        assert operations == ["trunc", "lshr 26", "zext"]
    else:
        assert operations == ["lshr 26", "and 63"]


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
    ) == ["lshr 26", f"and {mask}"]


@pytest.mark.parametrize(
    ("factor", "expected"),
    [
        (24, ["mul 3", "shl 3"]),
        (48, ["mul 3", "shl 4"]),
        (40, ["mul 5", "shl 3"]),
        (45, ["mul 9", "mul 5"]),
        (9, ["mul 9"]),
        (16, ["mul 16"]),
        (7, ["mul 7"]),
        (-24, ["mul -24"]),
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
    assert _rewritten(source) == [f"mul {factor}"]


@pytest.mark.parametrize(
    ("condition", "true_value", "false_value", "expected"),
    [
        ("icmp slt", 1, 0, ["icmp SLT", "zext"]),
        ("icmp slt", 0, 1, ["icmp SGE", "zext"]),
        ("icmp slt", 43, 42, ["icmp SLT", "zext", "add 42"]),
        ("icmp slt", 41, 42, ["icmp SGE", "zext", "add 41"]),
        ("icmp ult", -1, 0, ["icmp UGE", "zext", "add -1"]),
        ("icmp slt", 16, 0, ["icmp SLT", "zext", "shl 4"]),
        ("icmp eq", 0, 16, ["icmp NE", "zext", "shl 4"]),
        ("icmp slt", 131, 3, ["icmp SLT", "zext", "shl 7", "add 3"]),
        ("icmp slt", 45, 42, ["icmp SLT", "zext", "mul 3", "add 42"]),
        ("fcmp olt", 2, 10, ["fcmp UGE", "zext", "shl 3", "add 2"]),
        ("fcmp ult", 2, 10, ["fcmp OGE", "zext", "shl 3", "add 2"]),
        ("icmp slt", 7, 100, ["icmp SLT", "select 7 100"]),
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
        _rewritten(source, cheap_factors=(3, 5, 9), rewrites=_CONSTANT_SELECTS)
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
        rewrites=_CONSTANT_SELECTS,
    )
    assert [name for name in operations if name.startswith("icmp")] == [
        "icmp SLT",
        "icmp SGE",
    ]
    assert "select" not in " ".join(operations)


@pytest.mark.parametrize(("true_value", "expected"), [(-1, "sub 0"), (16, "")])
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
        rewrites=_CONSTANT_SELECTS,
    )
    if true_value == -1:
        assert operations == ["zext", expected]
    else:
        assert operations == ["zext", "shl 4"]


@pytest.mark.parametrize(
    ("predicate", "bound", "expected"),
    [
        ("ugt", 1, ["icmp EQ 0", "zext", "add"]),
        ("sgt", 0, ["ashr 63", "xor -1", "and"]),
        ("slt", 0, ["ashr 63", "and"]),
        ("sgt", 1, ["icmp SGT 1", "select 1"]),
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
        rewrites=_CONSTANT_SELECTS,
    )
    assert operations == expected


@pytest.mark.parametrize(
    ("factor", "width", "expected"),
    [
        # 255 is -1 in 8 bits: x - q * 255 is x + q.
        (255, "i8", ["add", "trunc"]),
        # 254 is -2: x + q * 254 is x - (q << 1).
        (254, "i8", ["shl 1", "sub", "trunc"]),
        # All 16 bits are read: 255 stays.
        (255, "i16", ["mul 255", "sub", "trunc"]),
        # 3 is no smaller as 8 bits.
        (3, "i8", ["mul 3", "sub", "trunc"]),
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
    """) == ["sub", "sub 0"]


@pytest.mark.parametrize("free_load_extensions", [False, True])
def test_truncation_bypasses_unneeded_load_extension(
    free_load_extensions: bool,
) -> None:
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
        free_load_extensions=free_load_extensions,
    )
    # The wide bits are unused, so the truncation reads the load directly.
    assert operations[:3] == ["load", "trunc", "zext"]


@pytest.mark.parametrize(
    ("first", "second", "expected"),
    [
        ("sext i8 %x to i32", "sext i32 %a to i64", ["sext"]),
        ("zext i8 %x to i32", "zext i32 %a to i64", ["zext"]),
        ("zext i8 %x to i32", "sext i32 %a to i64", ["zext"]),
        ("sext i8 %x to i32", "zext i32 %a to i64", ["sext", "zext"]),
        ("sext i8 %x to i64", "trunc i64 %a to i64", ["sext"]),
    ],
)
def test_extensions_of_extensions_fold(
    first: str, second: str, expected: list[str]
) -> None:
    if second.startswith("trunc"):
        second = "trunc i64 %a to i32"
        result = "i32"
        expected = ["sext"]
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


@pytest.mark.parametrize(
    ("inner", "expected"),
    [
        # The i8 fits the i16: its i64 extension is the i16's, the add widens
        # (the old trunc is left unread, a new one stands for the narrow add).
        ("i8", ["sext", "add 1", "trunc", "trunc"]),
        # The i32 does not: the i16's extension is not the i32's, the add stays.
        ("i32", ["sext", "trunc", "add 1", "sext"]),
    ],
)
def test_extension_through_add_reuses_only_a_narrower_source(
    inner: str, expected: list[str]
) -> None:
    # The simplifier would fold the trunc of the sext first; the rule alone
    # must not take the i64 for the extension of the truncated value.
    assert (
        _rewritten(
            f"""
        define i64 @f({inner} %z) {{
          %s = sext {inner} %z to i64
          %t = trunc i64 %s to i16
          %a = add nsw i16 %t, 1
          %r = sext i16 %a to i64
          ret i64 %r
        }}
    """,
            rewrites=rewrites_of(R_EXTEND_THROUGH_ADD),
        )
        == expected
    )
