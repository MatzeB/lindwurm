from __future__ import annotations

from io import StringIO

import pytest

from isel.metadata import MetadataValueIndex
from isel.preparation import isel_preparation, lower_geps
from llvm_ir.constants import ConstantInt, GetElementPtrConstantExpr, PtrAddConstantExpr
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.instructions import GetElementPtr, Mul, PtrAdd, SExt, Trunc
from llvm_ir.metadata import MDTuple, ValueAsMetadata
from llvm_ir.module import Module
from llvm_ir.transform import set_operand
from llvm_ir.types import IntegerType, PointerType
from llvm_ir.values import User, Value
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from mir.verify import MIVerifyContext, check_function
from x86.gen.instructions import I_CALL64m, I_LEA64r, I_MOV32rm, I_TAILJMPm64
from x86.isel.lowering import lower_to_x86
from x86.policy import x86_policy


def _module(source: str) -> Module:
    module = parse(StringIO(source))
    assert module is not None
    return module


def _print(module: Module) -> str:
    stream = StringIO()
    print_module(print_context(stream, module), module)
    return stream.getvalue()


def _check_uses(module: Module) -> None:
    visited: set[Value] = set()

    def visit(value: Value) -> None:
        if value in visited:
            return
        visited.add(value)
        for use in value.uses:
            assert use.user.operands[use.index] is value
        if isinstance(value, User):
            for i, operand in enumerate(value.operands):
                assert sum(u.user is value and u.index == i for u in operand.uses) == 1
                visit(operand)

    for function in module.functions:
        for block in function:
            for instruction in block:
                assert instruction.parent is block
                visit(instruction)


def test_multidimensional_normal_form_and_roundtrip() -> None:
    module = _module("""
        define ptr @test(ptr %p, i32 %row, i32 %col) {
            %r = getelementptr inbounds [33 x i32], ptr %p, i32 %row, i32 %col
            ret ptr %r
        }
    """)
    function = module.functions[0]
    old = function.basic_blocks[0].instructions[0]
    assert isel_preparation(function)
    instructions = function.basic_blocks[0].instructions
    assert [type(i) for i in instructions[:-1]] == [
        SExt,
        Mul,
        PtrAdd,
        SExt,
        Mul,
        PtrAdd,
    ]
    factors = [i.operands[1] for i in instructions if isinstance(i, Mul)]
    assert all(isinstance(factor, ConstantInt) for factor in factors)
    assert [factor.value for factor in factors if isinstance(factor, ConstantInt)] == [
        132,
        4,
    ]
    assert instructions[-2].name == "r"
    assert old._parent is None and not old.uses and not old.operands
    _check_uses(module)
    output = _print(module)
    assert "inbounds" not in output
    assert not isel_preparation(function)
    assert _print(module) == output
    reparsed = _module(output)
    assert isel_preparation(reparsed.functions[0])
    assert _print(reparsed) == output


@pytest.mark.parametrize(
    "source_type,indices,offset,layout",
    [
        ("{i8, [3 x i32]}", "i64 2, i32 1, i64 -1", 32, ""),
        ("<{i8, [3 x i32]}>", "i64 2, i32 1, i64 -1", 23, ""),
        ("i32", "i8 255", -4, ""),
        ("i32", "i128 18446744073709551617", 4, ""),
        ("[3 x i24]", "i64 2, i64 1", 28, ""),
        ("[3 x i32]", "i64 0, i64 1", 8, "i32:64"),
        ("<3 x i32>", "i64 0, i64 1", 4, "i32:64"),
        ("i8", "i64 4294967295", -1, "p:64:64:64:32"),
        ("[4294967296 x i8]", "i64 1", 0, "p:64:64:64:32"),
        ("{}", "i64 -1", 0, ""),
    ],
)
def test_constant_offsets(
    source_type: str, indices: str, offset: int, layout: str
) -> None:
    module = _module(f"""
        define ptr @test(ptr %p) {{
            %r = getelementptr {source_type}, ptr %p, {indices}
            ret ptr %r
        }}
    """)
    function = module.functions[0]
    function.parent.data_layout = DataLayout(layout)
    isel_preparation(function)
    result = function.basic_blocks[0].instructions[-1].operands[0]
    if offset:
        assert isinstance(result, PtrAdd)
        assert isinstance(result.operands[1], ConstantInt)
        assert result.operands[1].value == offset
        assert isinstance(result.operands[1].type, IntegerType)
        assert result.operands[1].type.bits == DataLayout(layout).index_size_bits()
    else:
        assert result is function.arguments[0]
    _check_uses(module)


def test_narrow_index_arithmetic_stays_before_extension() -> None:
    module = _module("""
        define ptr @test(ptr %p, i32 %x) {
            %idx = add i32 %x, 1
            %r = getelementptr i64, ptr %p, i32 %idx
            ret ptr %r
        }
    """)
    function = module.functions[0]
    index = function.basic_blocks[0].instructions[0]
    isel_preparation(function)
    cast = function.basic_blocks[0].instructions[1]
    assert isinstance(cast, SExt) and cast.operands[0] is index


def test_index_width_is_not_pointer_width() -> None:
    module = _module("""
        define ptr addrspace(3) @test(ptr addrspace(3) %p, i64 %x) {
            %r = getelementptr i8, ptr addrspace(3) %p, i64 %x
            ret ptr addrspace(3) %r
        }
    """)
    function = module.functions[0]
    function.parent.data_layout = DataLayout("p3:64:64:64:32")
    isel_preparation(function)
    cast, add, _ = function.basic_blocks[0].instructions
    assert isinstance(cast, Trunc) and isinstance(cast.type, IntegerType)
    assert cast.type.bits == 32
    assert isinstance(add, PtrAdd) and isinstance(add.type, PointerType)
    assert add.type.address_space_id == 3


def test_constant_expression_and_phi_operands() -> None:
    module = _module("""
        @array = external global [4 x i32]
        define ptr @test(i32 %choice) {
        entry:
            %c = icmp eq i32 %choice, 0
            br i1 %c, label %a, label %b
        a:
            br label %join
        b:
            br label %join
        join:
            %r = phi ptr [getelementptr ([4 x i32], ptr @array, i64 0, i64 2), %a],
                         [getelementptr (i32, ptr getelementptr
                             ([4 x i32], ptr @array, i64 0, i64 1), i64 2), %b]
            ret ptr %r
        }
    """)
    function = module.functions[0]
    isel_preparation(function)
    phi = function.basic_blocks[-1].instructions[0]
    assert isinstance(phi.operands[0], PtrAddConstantExpr)
    assert isinstance(phi.operands[0].operands[1], ConstantInt)
    assert phi.operands[0].operands[1].value == 8
    _check_uses(module)
    output = _print(module)
    assert not isel_preparation(function)
    reparsed = _module(output)
    isel_preparation(reparsed.functions[0])
    assert output == _print(reparsed)
    machine = lower_to_x86(function, x86_policy(function))
    verify = MIVerifyContext()
    check_function(verify, machine)
    assert not verify.errors


def test_metadata_and_name_collision() -> None:
    module = _module("""
        define ptr @test(ptr %p, i32 %gep.prep.0) {
            %r = getelementptr i64, ptr %p, i32 %gep.prep.0
            ret ptr %r
        }
    """)
    function = module.functions[0]
    gep, ret = function.basic_blocks[0].instructions
    reference = ValueAsMetadata(gep)
    ret.metadata.append(
        (module.metadata_kinds.register("custom"), MDTuple(operands=[reference]))
    )
    isel_preparation(function)
    assert reference.value is ret.operands[0]
    names = [a.name for a in function.arguments] + [
        i.name for i in function.basic_blocks[0] if i.name
    ]
    assert len(names) == len(set(names))


def test_module_metadata_index_tracks_replaced_values() -> None:
    module = _module("""
        @before = external global i32
        @middle = external global i32
        @after = external global i32
        define void @first() { ret void, !keep !0 }
        define void @second() { ret void, !keep !0 }
        !0 = distinct !{ptr @before, !0}
    """)
    node = module.metadata_nodes[0]
    assert isinstance(node, MDTuple)
    reference = node.operands[0]
    assert isinstance(reference, ValueAsMetadata)
    before, middle, after = (
        module.symbols[name] for name in ("before", "middle", "after")
    )
    index = MetadataValueIndex()
    index.replace(index.in_function(module.functions[0]), {before: middle})
    assert reference.value is middle
    index.replace(index.in_function(module.functions[1]), {middle: after})
    assert reference.value is after


def test_shared_constant_is_not_mutated_in_other_functions() -> None:
    module = _module("""
        @array = external global [4 x i32]
        define ptr @first() {
            ret ptr getelementptr ([4 x i32], ptr @array, i64 0, i64 2)
        }
        define ptr @second() { ret ptr null }
    """)
    first, second = module.functions
    first_ret = first.basic_blocks[0].instructions[0]
    second_ret = second.basic_blocks[0].instructions[0]
    original = first_ret.operands[0]
    assert isinstance(original, GetElementPtrConstantExpr)
    set_operand(second_ret, 0, original)
    isel_preparation(first)
    assert isinstance(first_ret.operands[0], PtrAddConstantExpr)
    assert second_ret.operands[0] is original
    assert len(original.operands) == 3
    _check_uses(module)
    isel_preparation(second)
    assert isinstance(second_ret.operands[0], PtrAddConstantExpr)
    _check_uses(module)


@pytest.mark.parametrize(
    "gep,message",
    [
        ("getelementptr {i32}, ptr %p, i64 0, i32 2", "out of range"),
        ("getelementptr {i32}, ptr %p, i64 0, i32 %x", "constant i32"),
        ("getelementptr i32, ptr %p, i64 0, i32 1", "non-aggregate"),
        ("getelementptr <vscale x 4 x i32>, ptr %p, i64 1", "Scalable"),
        ("getelementptr <4 x i1>, ptr %p, i64 0, i32 1", "byte-addressable"),
    ],
)
def test_invalid_gep_is_rejected_before_mutation(gep: str, message: str) -> None:
    module = _module(f"""
        define ptr @test(ptr %p, i32 %x) {{
            %valid = getelementptr i32, ptr %p, i64 1
            %invalid = {gep}
            ret ptr %invalid
        }}
    """)
    before = _print(module)
    with pytest.raises(LayoutError, match=message):
        isel_preparation(module.functions[0])
    assert _print(module) == before
    _check_uses(module)


@pytest.mark.parametrize("consumer", ["load", "call", "tail", "return"])
def test_shared_address_matcher(consumer: str) -> None:
    suffix = {
        "load": "%v = load i32, ptr %r\nret i32 %v",
        "call": "%f = load ptr, ptr %r\n%v = notail call i32 %f()\nret i32 %v",
        "tail": "%f = load ptr, ptr %r\n%v = tail call i32 %f()\nret i32 %v",
        "return": "ret ptr %r",
    }[consumer]
    result_type = "ptr" if consumer == "return" else "i32"
    module = _module(f"""
        define {result_type} @test(ptr %p, i64 %x) {{
            %r = getelementptr {{i64, [8 x i32]}}, ptr %p, i64 0, i32 1, i64 %x
            {suffix}
        }}
    """)
    llvm_function = module.functions[0]
    machine = lower_to_x86(llvm_function, x86_policy(llvm_function))
    expected = {
        "load": I_MOV32rm,
        "call": I_CALL64m,
        "tail": I_TAILJMPm64,
        "return": I_LEA64r,
    }[consumer]
    operations = machine.entry().operations
    assert sum(op.name is expected for op in operations) == 1
    if consumer != "return":
        assert not any(op.name is I_LEA64r for op in operations)
    verify = MIVerifyContext()
    check_function(verify, machine)
    assert not verify.errors


def test_scalar_gep_preparation_leaves_vector_geps() -> None:
    module = parse(
        StringIO("""
        define <2 x ptr> @f(ptr %p, <2 x i64> %indices, i64 %index) {
          %base = getelementptr i32, ptr %p, i64 %index
          %result = getelementptr i32, ptr %base, <2 x i64> %indices
          ret <2 x ptr> %result
        }
    """)
    )
    assert module is not None
    function = module.functions[0]
    assert lower_geps(function, scalar_only=True)
    assert not lower_geps(function, scalar_only=True)
    geps = [
        inst for block in function for inst in block if isinstance(inst, GetElementPtr)
    ]
    assert len(geps) == 1
    assert geps[0].name == "result"
    assert isinstance(geps[0].operands[0], PtrAdd)
