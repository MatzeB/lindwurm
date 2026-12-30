from __future__ import annotations

from io import StringIO
from typing import cast

import pytest

from ir.ir import Operation
from ir_transform.cse import cse_function
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mistack import StackObject
from mir.verify import MIVerifyContext, check_function
from x86.frame import x86_layout_frame
from x86.gen.instructions import I_LEA64r, I_MOV64mr, I_MOV64rm, LEA64rProperties
from x86.isel.lowering import lower_to_x86
from x86.lifetime import LIFETIME_END, LIFETIME_START
from x86.operands import AddressProperties, MemorySourceProperties
from x86.policy import x86_policy


def _select(source: str) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    llvm_function = next(f for f in module.functions if f.basic_blocks)
    function = lower_to_x86(llvm_function, x86_policy(llvm_function))
    verify = MIVerifyContext()
    check_function(verify, function)
    assert not verify.errors, "\n".join(verify.errors)
    return function


def _slots(function: MIFunction) -> list[StackObject]:
    result: list[StackObject] = []
    for block in function.blocks:
        for operation in block.operations:
            if operation.name is not I_LEA64r:
                continue
            properties = cast(MemorySourceProperties, operation.properties).src
            assert isinstance(properties, AddressProperties)
            address = properties.address
            if (
                address is not None
                and isinstance(address.symbol_or_stackaddress, StackObject)
                and all(slot is not address.symbol_or_stackaddress for slot in result)
            ):
                result.append(address.symbol_or_stackaddress)
    return result


@pytest.mark.parametrize(
    "allocation,size,alignment",
    [
        ("i64", 8, 8),
        ("i64, align 1", 8, 1),
        ("i64, i32 3, align 16", 24, 16),
        ("i24, i32 3", 12, 4),
        ("[3 x i24]", 12, 4),
        ("{ i8, i64 }", 16, 8),
        ("<{ i8, i64 }>", 9, 1),
        ("{}", 1, 1),
        ("i64, i32 0, align 16", 1, 16),
        ("i8, i8 255", 255, 1),
    ],
)
def test_static_allocation_size_and_alignment(
    allocation: str, size: int, alignment: int
) -> None:
    function = _select(f"""
        declare void @consume(ptr)
        define void @test() {{
            %slot = alloca {allocation}
            call void @consume(ptr %slot)
            ret void
        }}
    """)
    (slot,) = _slots(function)
    assert slot.size_bytes == size
    assert slot.alignment == alignment
    x86_layout_frame(function)
    assert function.frame_size >= size
    assert function.frame_size % 16 == 8


def test_explicit_module_layout_controls_size_and_gep_stride() -> None:
    function = _select("""
        target datalayout = "e-p:64:64-i24:64"
        declare void @consume(ptr, ptr)
        define void @test() {
            %slot = alloca i24, i32 3
            %next = getelementptr i24, ptr %slot, i64 1
            call void @consume(ptr %slot, ptr %next)
            ret void
        }
    """)
    (slot,) = _slots(function)
    assert slot.size_bytes == 24
    assert slot.alignment == 8
    offsets = [
        address.offset
        for op in function.entry().operations
        if op.name is I_LEA64r
        and (address := op.props(LEA64rProperties).src.address) is not None
    ]
    assert sorted(offsets) == [0, 8]


def test_equal_sized_allocas_are_not_cse_candidates() -> None:
    function = _select("""
        declare void @consume(ptr, ptr)
        define void @test() {
            %a = alloca i64
            %b = alloca i64
            call void @consume(ptr %a, ptr %b)
            ret void
        }
    """)
    first, second = _slots(function)
    first.name = second.name = None
    assert first is not second and first != second
    cse_function(function)
    assert len(_slots(function)) == 2
    x86_layout_frame(function)
    assert function.frame_size >= 16


@pytest.mark.parametrize("with_size", [False, True])
def test_lifetime_markers_order_memory_state(with_size: bool) -> None:
    parameters = "i64, ptr" if with_size else "ptr"
    arguments = "i64 8, ptr %slot" if with_size else "ptr %slot"
    function = _select(f"""
        declare void @llvm.lifetime.start.p0({parameters})
        declare void @llvm.lifetime.end.p0({parameters})
        define i64 @test(i64 %x) {{
            %slot = alloca i64
            call void @llvm.lifetime.start.p0({arguments})
            store i64 %x, ptr %slot
            call void @llvm.lifetime.end.p0({arguments})
            call void @llvm.lifetime.start.p0({arguments})
            store i64 %x, ptr %slot
            %value = load volatile i64, ptr %slot
            call void @llvm.lifetime.end.p0({arguments})
            ret i64 %value
        }}
    """)
    operations = function.entry().operations
    load = next(op for op in operations if op.name is I_MOV64rm)
    load_state = load.operands[0].value
    assert isinstance(load_state.owner, Operation)
    store = load_state.owner
    assert store.name is I_MOV64mr
    assert load.operands[0].value is store.results[0]
    state = function.entry().outs[0].operands[0].value
    for opcode in (
        LIFETIME_END,
        I_MOV64rm,
        I_MOV64mr,
        LIFETIME_START,
        LIFETIME_END,
        I_MOV64mr,
        LIFETIME_START,
    ):
        assert isinstance(state.owner, Operation)
        assert state.owner.name is opcode
        state = state.owner.operands[0].value
    assert state is function.entry().arguments[0]
    assert not any(op.name.name.startswith("CALL") for op in operations)


def test_marker_only_alloca_does_not_allocate_storage() -> None:
    function = _select("""
        declare void @llvm.lifetime.start.p0(ptr)
        declare void @llvm.lifetime.end.p0(ptr)
        define void @test() {
            %slot = alloca i64
            call void @llvm.lifetime.start.p0(ptr %slot)
            call void @llvm.lifetime.end.p0(ptr %slot)
            ret void
        }
    """)
    assert not _slots(function)
    x86_layout_frame(function)
    assert function.frame_size == 0
    assert function.entry().outs[0].operands[0].value is function.entry().arguments[0]


@pytest.mark.parametrize(
    "allocation,message",
    [
        ("inalloca i64", "inalloca and swifterror"),
        ("swifterror ptr", "inalloca and swifterror"),
        ("i8, i64 -1", "signed 32-bit frame size"),
        ("<vscale x 4 x i32>", "Scalable vectors"),
    ],
)
def test_unsupported_allocas_fail_explicitly(allocation: str, message: str) -> None:
    with pytest.raises(ValueError, match=message):
        _select(f"""
            define ptr @test(i64 %count) {{
                %slot = alloca {allocation}
                ret ptr %slot
            }}
        """)


def test_nonzero_alloca_address_space_is_rejected() -> None:
    with pytest.raises(ValueError, match="nonzero address space"):
        _select("""
            define ptr addrspace(5) @test() {
                %slot = alloca i64, addrspace(5)
                ret ptr addrspace(5) %slot
            }
        """)


@pytest.mark.parametrize("layout", ["E", "p:32:32"])
def test_incompatible_target_layout_is_rejected(layout: str) -> None:
    with pytest.raises(ValueError, match="little-endian data and 64-bit pointers"):
        _select(f'target datalayout = "{layout}"\ndefine void @test() {{ ret void }}')


def test_total_frame_size_limit_includes_all_objects() -> None:
    function = _select("""
        declare void @consume(ptr, ptr)
        define void @test() {
            %a = alloca i8, i64 1073741824
            %b = alloca i8, i64 1073741824
            call void @consume(ptr %a, ptr %b)
            ret void
        }
    """)
    with pytest.raises(ValueError, match="Stack frame exceeds"):
        x86_layout_frame(function)


@pytest.mark.parametrize(
    "signature,arguments",
    [
        ("i32, ptr", "i32 8, ptr %slot"),
        ("i64, ptr", "i64 %n, ptr %slot"),
        ("i64", "i64 8"),
    ],
)
def test_malformed_lifetime_markers_are_rejected(
    signature: str, arguments: str
) -> None:
    with pytest.raises(ValueError, match="Invalid lifetime"):
        _select(f"""
            declare void @llvm.lifetime.start.p0({signature})
            define void @test(i64 %n) {{
                %slot = alloca i64
                call void @llvm.lifetime.start.p0({arguments})
                ret void
            }}
        """)
