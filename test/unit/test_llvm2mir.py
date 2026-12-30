"""The initial LLVM transfer preserves SSA and serial side-effect order."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_constant
from isel.generic_ops import (
    CallProperties,
    I_Add,
    I_Alloca,
    I_CleanupPad,
    I_Constant,
    I_Global,
    I_Load,
    I_SDiv,
    I_Select,
    I_SRem,
    I_Store,
    I_UDiv,
    I_URem,
    LLVMSourceProperties,
)
from isel.generic_rewrite import rewrite_generic_mir
from isel.llvm2mir import LLVM_TO_GENERIC
from llvm_ir.basic_block import Instruction
from llvm_ir.constants import (
    Constant,
    ConstantExpr,
    ConstantInt,
    PoisonValue,
    UndefValue,
)
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import Add
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.arbitrary import ARBITRARY_STATE
from mir.mifunction import (
    HOT_ENTRY,
    PROFILED,
    get_value_name,
    has_profiled_probabilities,
    successor_probabilities,
)
from mir.mioperation import MIOperationProperties
from mir.mistate import STATE_JOIN, StateType
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_function
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.print import print_context


def test_transfer_phi_constants_and_state_edges() -> None:
    assert LLVM_TO_GENERIC[Add] is I_Add
    assert issubclass(ConstantInt, Constant)
    assert LLVM_TO_GENERIC[Constant] is I_Constant
    assert LLVM_TO_GENERIC[GlobalValue] is I_Global
    module = parse(
        StringIO("""
        define i32 @f(ptr %p, i1 %test) {
        entry:
          %a = load i32, ptr %p
          store i32 %a, ptr %p
          br i1 %test, label %left, label %right
        left:
          %b = add i32 %a, 1
          br label %join
        right:
          br label %join
        join:
          %v = phi i32 [ %b, %left ], [ %a, %right ]
          ret i32 %v
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    entry, left, right, join, exit_block = function.blocks
    load = next(op for op in entry if op.name is I_Load)
    store = next(op for op in entry if op.name is I_Store)
    add = next(op for op in left if op.name is I_Add)

    # A copy of the instruction's fields, not the instruction.
    assert isinstance(load.properties, ops.LoadProperties)
    assert load.operands[-1].value is entry.arguments[0]
    assert store.operands[-1].value is load.results[-1]
    assert entry.outs[0].operands[0].value is store.results[-1]
    assert left.outs[0].operands[1].value is add.results[0]
    assert right.outs[0].operands[1].value is load.results[0]
    assert join.outs[0].operands[0].value is join.arguments[0]
    assert join.outs[0].operands[1].value is join.arguments[1]
    assert isinstance(exit_block.arguments[0].type, StateType)
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_invoke_threads_state_to_normal_and_unwind_edges() -> None:
    source = Path(__file__).parents[1] / "x86/calls/invoke.ll"
    with source.open() as stream:
        module = parse(stream)
    assert module is not None
    function = llvm2mir(module.functions[-1])
    call_block = next(block for block in function if get_value_name(block) == "call")
    invoke = call_block.terminator()
    state = invoke.results[-1]
    assert len(call_block.outs) == 2
    assert all(edge.operands[0].value is state for edge in call_block.outs)
    assert call_block.outs[0].operands[1].value is invoke.results[0]


def test_duplicate_edges_share_a_single_phi_input() -> None:
    module = parse(
        StringIO("""
        define i32 @f(i1 %choice, i32 %value) {
        entry:
          br i1 %choice, label %join, label %join
        join:
          %result = phi i32 [ %value, %entry ]
          ret i32 %result
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    entry = function.entry()
    assert len(entry.outs) == 2
    assert entry.outs[0].operands[1].value is entry.arguments[2]
    assert entry.outs[1].operands[1].value is entry.arguments[2]


def test_constants_and_globals_are_opaque_values() -> None:
    module = parse(
        StringIO("""
        @g = global i32 1
        define i64 @f() {
          %value = load i32, ptr @g
          ret i64 ptrtoint (ptr @g to i64)
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    constants = [op for op in function.entry() if op.name is I_Constant]
    globals = [op for op in function.entry() if op.name is I_Global]
    assert len(constants) == len(globals) == 1
    assert isinstance(constants[0].properties, LLVMSourceProperties)
    assert isinstance(constants[0].properties.value, ConstantExpr)
    assert constants[0].operands == []
    assert globals[0].operands == []


def test_undef_and_poison_have_distinct_native_definitions() -> None:
    module = parse(
        StringIO("""
        define i32 @f() {
          %a = freeze i32 undef
          %b = freeze i32 poison
          %result = add i32 %a, %b
          ret i32 %result
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    freezes = [op for op in function.entry() if op.name is ops.I_Freeze]
    for freeze, name, constant_class in zip(
        freezes,
        (ops.I_UndefValue, ops.I_PoisonValue),
        (UndefValue, PoisonValue),
        strict=True,
    ):
        operand = freeze.operands[0].value
        assert isinstance(operand.owner, Operation)
        definition = operand.owner
        assert definition.name is name
        assert type(definition.properties) is MIOperationProperties
        assert not definition.operands
        assert g.value_type(operand) == IntegerType(32)
        assert g.payload(operand) is operand
        # Scratch builders use the same representation as frontend transfer.
        scratch = build_constant(function, constant_class(IntegerType(32)))
        assert isinstance(scratch.owner, Operation)
        assert scratch.owner.name is name
        assert type(scratch.owner.properties) is MIOperationProperties
    assert not rewrite_generic_mir(function)
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_transfer_existing_llvm_corpus() -> None:
    test_directory = Path(__file__).parents[1]
    count = 0
    for path in sorted(
        path for path in test_directory.rglob("*.ll") if "unit" not in path.parts
    ):
        with path.open() as stream:
            module = parse(stream)
        assert module is not None, path
        for source in module.functions:
            if not source.basic_blocks:
                continue
            for function in (
                llvm2mir(source),
                llvm2mir(
                    source,
                    parallel_loads=False,
                    constant_load_state=False,
                    pure_call_state=False,
                    safe_div_state=False,
                    fixed_alloca_state=False,
                    no_code_intrinsic_state=False,
                    parallel_read_calls=False,
                ),
            ):
                ctx = MIVerifyContext()
                check_function(ctx, function)
                assert not ctx.errors, (path, source.name, ctx.errors)
                rewrite_generic_mir(function)
                ctx = MIVerifyContext()
                check_function(ctx, function)
                assert not ctx.errors, (path, source.name, ctx.errors)
            count += 1
    assert count >= 700


def test_parallel_loads_join_before_ordered_effect() -> None:
    module = parse(
        StringIO("""
        define i32 @f(ptr %p, ptr %q) {
          %a = load i32, ptr %p
          %b = load i32, ptr %q
          %sum = add i32 %a, %b
          store i32 %sum, ptr %p
          ret i32 %sum
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    block = function.entry()
    loads = [op for op in block if op.name is I_Load]
    store = next(op for op in block if op.name is I_Store)
    join = next(op for op in block if op.name is STATE_JOIN)
    assert all(load.operands[-1].value is block.arguments[0] for load in loads)
    assert {operand.value for operand in join.operands} == {
        load.results[-1] for load in loads
    }
    assert store.operands[-1].value is join.results[0]
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors

    serial = llvm2mir(module.functions[0], parallel_loads=False).entry()
    serial_loads = [op for op in serial if op.name is I_Load]
    serial_store = next(op for op in serial if op.name is I_Store)
    assert serial_loads[1].operands[-1].value is serial_loads[0].results[-1]
    assert serial_store.operands[-1].value is serial_loads[1].results[-1]
    assert not any(op.name is STATE_JOIN for op in serial)


def test_independent_state_policies() -> None:
    module = parse(
        StringIO("""
        @constant = internal constant i32 7, align 4
        @mutable = internal global i32 8, align 4
        declare i32 @pure(i32) nounwind willreturn speculatable memory(none)
        declare i32 @read(i32) nounwind willreturn memory(none)
        define i32 @f(ptr %p) {
          store i32 1, ptr %p
          %a = load i32, ptr @constant, align 4
          %b = load i32, ptr @mutable, align 4
          %c = call i32 @pure(i32 %a)
          %d = call i32 @read(i32 %b)
          ret i32 %d
        }
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source, constant_load_state=True, pure_call_state=True)
    block = function.entry()
    store = next(op for op in block if op.name is I_Store)
    loads = [op for op in block if op.name is I_Load]
    calls = [op for op in block if isinstance(op.properties, CallProperties)]
    arbitrary = next(op for op in block if op.name is ARBITRARY_STATE).results[0]
    assert loads[0].operands[-1].value is arbitrary
    assert loads[1].operands[-1].value is store.results[-1]
    assert calls[0].operands[-1].value is arbitrary
    assert calls[1].operands[-1].value is loads[1].results[-1]
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors

    default = llvm2mir(
        source,
        parallel_loads=False,
        constant_load_state=False,
        pure_call_state=False,
    ).entry()
    default_loads = [op for op in default if op.name is I_Load]
    default_calls = [op for op in default if isinstance(op.properties, CallProperties)]
    assert (
        default_loads[0].operands[-1].value
        is next(op for op in default if op.name is I_Store).results[-1]
    )
    assert default_calls[0].operands[-1].value is default_loads[1].results[-1]
    assert not any(op.name is ARBITRARY_STATE for op in default)


def test_proven_safe_divisions_have_no_state_result() -> None:
    module = parse(
        StringIO("""
        define i32 @f(ptr %p, i32 %x, i32 %y) {
          store i32 1, ptr %p
          %nonzero = or i32 %y, 1
          %a = udiv i32 %x, 3
          %b = urem i32 %x, %nonzero
          %c = sdiv i32 %x, 2
          %d = sdiv i32 2, -1
          %e = srem i32 %x, -1
          %f = udiv i32 %x, %y
          %g = udiv i32 %x, 0
          ret i32 %a
        }
    """)
    )
    assert module is not None
    source = module.functions[0]
    function = llvm2mir(source, safe_div_state=True)
    block = function.entry()
    arbitrary = next(op for op in block if op.name is ARBITRARY_STATE).results[0]
    store = next(op for op in block if op.name is I_Store)
    divisions = [op for op in block if op.name in (I_UDiv, I_URem, I_SDiv, I_SRem)]
    assert len(divisions) == 7
    for op in divisions[:4]:
        assert len(op.results) == 1
        assert op.operands[-1].value is arbitrary
    assert divisions[4].operands[-1].value is store.results[-1]
    assert divisions[5].operands[-1].value is divisions[4].results[-1]
    assert divisions[6].operands[-1].value is divisions[5].results[-1]
    assert block.outs[0].operands[0].value is divisions[6].results[-1]
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors

    serial = llvm2mir(source, safe_div_state=False).entry()
    serial_divisions = [
        op for op in serial if op.name in (I_UDiv, I_URem, I_SDiv, I_SRem)
    ]
    assert all(len(op.results) == 2 for op in serial_divisions)
    assert not any(op.name is ARBITRARY_STATE for op in serial)


def test_vector_divisions_by_safe_constants_have_no_state_result() -> None:
    # Every lane of the divisor a nonzero constant, and for signed division
    # none -1, as LLVM's isSafeToSpeculativelyExecute(): the loads around a
    # vectorized division by a constant are not ordered by it.
    module = parse(
        StringIO("""
        define <4 x i32> @f(ptr %p, <4 x i32> %x) {
          %v = load <4 x i32>, ptr %p
          %a = udiv <4 x i32> %v, splat (i32 7)
          %b = srem <4 x i32> %x, <i32 3, i32 -5, i32 7, i32 9>
          %w = load <4 x i32>, ptr %p
          %c = urem <4 x i32> %x, <i32 3, i32 0, i32 7, i32 9>
          %d = sdiv <4 x i32> %x, <i32 3, i32 -1, i32 7, i32 9>
          %e = udiv <4 x i32> %x, <i32 3, i32 poison, i32 7, i32 9>
          %s = add <4 x i32> %a, %w
          ret <4 x i32> %s
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0], safe_div_state=True)
    block = function.entry()
    arbitrary = next(op for op in block if op.name is ARBITRARY_STATE).results[0]
    loads = [op for op in block if op.name is I_Load]
    divisions = [op for op in block if op.name in (I_UDiv, I_URem, I_SDiv, I_SRem)]
    assert len(divisions) == 5
    for op in divisions[:2]:
        assert len(op.results) == 1
        assert op.operands[-1].value is arbitrary
    for op in divisions[2:]:
        assert len(op.results) == 2
    # The second load reads the state the first read, not one after `%a`.
    assert loads[1].operands[-1].value is loads[0].operands[-1].value
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


@pytest.mark.parametrize("transparent", [False, True])
@pytest.mark.parametrize("stem", ["start", "end"])
@pytest.mark.parametrize(
    "result_type,suffix,parameters,arguments",
    [
        ("void", "p0", "i32, ptr", "i32 4, ptr %p"),
        ("void", "p0", "i64, ptr", "i64 %n, ptr %p"),
        ("void", "p0", "i64, ptr", "i64 undef, ptr %p"),
        ("void", "p0", "i64", "i64 4"),
        ("void", "p1", "ptr", "ptr %p"),
        ("void", "p0", "", ""),
        ("i32", "p0", "ptr", "ptr %p"),
        ("void", "p0", "ptr, ...", "ptr %p"),
    ],
)
def test_lifetime_validation_precedes_state_policy(
    transparent: bool,
    stem: str,
    result_type: str,
    suffix: str,
    parameters: str,
    arguments: str,
) -> None:
    name = f"llvm.lifetime.{stem}.{suffix}"
    call_type = f"{result_type} ({parameters})" if "..." in parameters else result_type
    module = parse(
        StringIO(f"""
        declare {result_type} @{name}({parameters})
        define void @f(ptr %p, i64 %n) {{
          call {call_type} @{name}({arguments})
          ret void
        }}
    """)
    )
    assert module is not None
    with pytest.raises(ValueError, match="Invalid lifetime"):
        llvm2mir(module.functions[-1], no_code_intrinsic_state=transparent)


@pytest.mark.parametrize("transparent", [False, True])
@pytest.mark.parametrize("stem", ["start", "end"])
@pytest.mark.parametrize("with_size", [False, True])
@pytest.mark.parametrize("address_space", [0, 1])
def test_lifetime_signatures_keep_original_pointer_types(
    transparent: bool, stem: str, with_size: bool, address_space: int
) -> None:
    typ = "ptr" if address_space == 0 else f"ptr addrspace({address_space})"
    name = f"llvm.lifetime.{stem}.p{address_space}"
    parameters = f"i64, {typ}" if with_size else typ
    arguments = f"i64 -1, {typ} %p" if with_size else f"{typ} %p"
    module = parse(
        StringIO(f"""
        declare void @{name}({parameters})
        define void @f({typ} %p) {{
          call void @{name}({arguments})
          ret void
        }}
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[-1], no_code_intrinsic_state=transparent)
    call = next(
        op for op in function.entry() if isinstance(op.properties, CallProperties)
    )
    assert len(call.results) == 1
    assert g.pointer_address_space(g.call_arguments(call)[-1]) == address_space
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_fixed_entry_alloca_and_no_code_intrinsics_are_transparent() -> None:
    module = parse(
        StringIO("""
        declare void @llvm.assume(i1)
        declare void @llvm.lifetime.start.p0(i64, ptr)
        define void @f(i32 %n, i1 %condition) {
        entry:
          %fixed = alloca i32
          %dynamic = alloca i32, i32 %n
          call void @llvm.assume(i1 %condition)
          call void @llvm.lifetime.start.p0(i64 4, ptr %fixed)
          br label %next
        next:
          %later = alloca i32
          ret void
        }
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source, fixed_alloca_state=True, no_code_intrinsic_state=True)
    entry, following, _ = function.blocks
    allocas = [op for op in entry if op.name is I_Alloca]
    calls = [op for op in entry if isinstance(op.properties, CallProperties)]
    assert len(allocas[0].results) == 1
    assert len(allocas[0].operands) == 1
    assert len(allocas[1].results) == 2
    assert allocas[1].operands[-1].value is entry.arguments[0]
    assume, lifetime = calls
    assert not assume.results
    assert all(
        not isinstance(operand.value.type, StateType) for operand in assume.operands
    )
    assert len(lifetime.results) == 1
    assert lifetime.operands[-1].value is allocas[1].results[-1]
    assert entry.outs[0].operands[0].value is lifetime.results[-1]
    later = next(op for op in following if op.name is I_Alloca)
    assert len(later.results) == 2
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors

    serial = llvm2mir(source, fixed_alloca_state=False, no_code_intrinsic_state=False)
    assert len(next(op for op in serial.entry() if op.name is I_Alloca).results) == 2
    assert all(
        len(op.results) == 1
        for op in serial.entry()
        if isinstance(op.properties, CallProperties)
    )


def test_constant_global_gep_load_checks_bounds_and_alignment() -> None:
    module = parse(
        StringIO("""
        @table = internal constant [4 x i32] [i32 1, i32 2, i32 3, i32 4], align 16
        define i32 @f() {
          %inside = getelementptr [4 x i32], ptr @table, i32 0, i32 2
          %a = load i32, ptr %inside, align 4
          %outside = getelementptr [4 x i32], ptr @table, i32 0, i32 4
          %b = load i32, ptr %outside, align 4
          %unaligned = getelementptr i8, ptr @table, i32 1
          %c = load i32, ptr %unaligned, align 4
          ret i32 %a
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0], constant_load_state=True)
    entry = function.entry()
    loads = [op for op in entry if op.name is I_Load]
    arbitrary = next(op for op in entry if op.name is ARBITRARY_STATE).results[0]
    assert loads[0].operands[-1].value is arbitrary
    assert loads[1].operands[-1].value is entry.arguments[0]
    assert loads[2].operands[-1].value is entry.arguments[0]
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_speculatable_read_only_call_joins_load_group() -> None:
    module = parse(
        StringIO("""
        declare i32 @read(ptr) nounwind willreturn speculatable nosync memory(read)
        declare i32 @sync(ptr) nounwind willreturn speculatable memory(read)
        define i32 @f(ptr %p, ptr %q) {
          %a = load i32, ptr %p
          %b = call i32 @read(ptr %q)
          store i32 %a, ptr %p
          %c = call i32 @sync(ptr %q)
          ret i32 %c
        }
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source, parallel_read_calls=True)
    entry = function.entry()
    load = next(op for op in entry if op.name is I_Load)
    calls = [op for op in entry if isinstance(op.properties, CallProperties)]
    store = next(op for op in entry if op.name is I_Store)
    join = next(op for op in entry if op.name is STATE_JOIN)
    assert load.operands[-1].value is entry.arguments[0]
    assert calls[0].operands[-1].value is entry.arguments[0]
    assert {operand.value for operand in join.operands} == {
        load.results[-1],
        calls[0].results[-1],
    }
    assert store.operands[-1].value is join.results[0]
    assert calls[1].operands[-1].value is store.results[-1]
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors

    serial = llvm2mir(source, parallel_read_calls=True, parallel_loads=False).entry()
    serial_load = next(op for op in serial if op.name is I_Load)
    serial_call = next(op for op in serial if isinstance(op.properties, CallProperties))
    assert serial_call.operands[-1].value is serial_load.results[-1]


def test_no_code_marker_does_not_split_load_group() -> None:
    module = parse(
        StringIO("""
        declare void @llvm.assume(i1)
        define i32 @f(ptr %p, ptr %q, i1 %condition) {
          %a = load i32, ptr %p
          call void @llvm.assume(i1 %condition)
          %b = load i32, ptr %q
          store i32 %a, ptr %p
          ret i32 %b
        }
    """)
    )
    assert module is not None
    block = llvm2mir(module.functions[-1]).entry()
    loads = [op for op in block if op.name is I_Load]
    marker = next(op for op in block if isinstance(op.properties, CallProperties))
    join = next(op for op in block if op.name is STATE_JOIN)
    assert all(load.operands[-1].value is block.arguments[0] for load in loads)
    assert not marker.results
    assert {operand.value for operand in join.operands} == {
        load.results[-1] for load in loads
    }


def test_edgeless_exits_keep_preceding_effects_live() -> None:
    for terminator in ("unreachable", "resume {ptr, i32} zeroinitializer"):
        module = parse(
            StringIO(f"""
            declare void @g()
            define void @f(ptr %p) {{
              store i32 42, ptr %p
              call void @g()
              {terminator}
            }}
        """)
        )
        assert module is not None
        function = llvm2mir(module.functions[-1])
        entry = function.entry()
        call = next(op for op in entry if isinstance(op.properties, CallProperties))
        assert entry.terminator().operands[-1].value is call.results[-1]
        assert not entry.outs
        ctx = MIVerifyContext()
        check_function(ctx, function)
        assert not ctx.errors


def test_funclet_pad_is_ordered() -> None:
    module = parse(
        StringIO("""
        define void @f() {
          %pad = cleanuppad within none []
          unreachable
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    pad = next(op for op in function.entry() if op.name is I_CleanupPad)
    assert pad.operands[-1].value is function.entry().arguments[0]
    assert function.entry().terminator().operands[-1].value is pad.results[-1]


def test_missing_live_phi_input_is_rejected() -> None:
    module = parse(
        StringIO("""
        define i32 @f(i1 %c) {
        entry:
          br i1 %c, label %left, label %join
        left:
          br label %join
        join:
          %v = phi i32 [ 7, %left ]
          ret i32 %v
        }
    """)
    )
    assert module is not None
    with pytest.raises(ValueError, match="Missing incoming value for live phi"):
        llvm2mir(module.functions[0])


def test_opcode_mapping_does_not_imply_purity(monkeypatch: pytest.MonkeyPatch) -> None:
    module = parse(StringIO("define void @f() { ret void }"))
    assert module is not None
    source = module.functions[0]
    block = source.basic_blocks[0]
    block.instructions.insert(0, Instruction(IntegerType(32), (), block))
    monkeypatch.setitem(LLVM_TO_GENERIC, Instruction, I_Add)
    with pytest.raises(
        NotImplementedError, match="No state classification for Instruction"
    ):
        llvm2mir(source)


def test_instruction_snapshot_keeps_interpreted_metadata() -> None:
    module = parse(
        StringIO(
            """
            define i32 @f(ptr %p, ptr %q, i1 %c) {
              %v = load i32, ptr %p, align 4, !range !0
              %r = load ptr, ptr %q, !nonnull !1
              %s = select i1 %c, i32 %v, i32 0, !unpredictable !1, !prof !2
              ret i32 %s
            }
            !0 = !{i32 0, i32 10}
            !1 = !{}
            !2 = !{!"branch_weights", i32 1, i32 3}
            """
        )
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    entry = function.entry()
    value, pointer = (op for op in entry if op.name is I_Load)
    select = next(op for op in entry if op.name is I_Select)
    assert (
        value.props(ops.LoadProperties).range == (0, 10)
        and value.props(ops.MemoryAccessProperties).align == 4
    )
    assert pointer.props(ops.LoadProperties).nonnull
    assert select.props(ops.SelectProperties).unpredictable
    assert select.props(ops.SelectProperties).profiled
    assert g.select_probabilities(select) == (1 << 29, 3 << 29)
    out = StringIO()
    print_function(print_context(out), function)
    text = out.getvalue()
    assert "range=(0, 10)" in text and "nonnull=true" in text
    assert "unpredictable=true" in text and "probabilities=(" in text


def test_overaligned_entry_alloca_keeps_its_state() -> None:
    module = parse(
        StringIO("""
        target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
        define void @f() {
          %fixed = alloca i32, align 16
          %aligned = alloca i32, align 64
          ret void
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[-1], fixed_alloca_state=True)
    fixed, aligned = [op for op in function.entry() if op.name is I_Alloca]
    assert len(fixed.results) == 1
    assert len(aligned.results) == 2


def test_strictfp_refuses_default_environment_operations() -> None:
    module = parse(
        StringIO("""
        declare void @llvm.set.rounding(i32)
        define float @f(float %x) strictfp {
          call void @llvm.set.rounding(i32 0) strictfp
          %y = fadd float %x, %x
          ret float %y
        }
    """)
    )
    assert module is not None
    with pytest.raises(ValueError, match="FAdd in a strictfp function"):
        llvm2mir(module.functions[-1])


@pytest.mark.parametrize(
    ("prof", "profiled"),
    [
        # Training never entered it: no branch weights, no profile.
        ('!{!"function_entry_count", i64 0}', False),
        ('!{!"function_entry_count", i64 1}', True),
        ('!{!"function_entry_count", i64 12345}', True),
        # Sample profiles write -1 for a function they saw nothing of.
        ('!{!"function_entry_count", i64 -1}', False),
        ('!{!"synthetic_function_entry_count", i64 7}', False),
        (None, False),
    ],
)
def test_function_entry_count_marks_profiled(prof: str | None, profiled: bool) -> None:
    attachment = " !prof !0" if prof is not None else ""
    node = f"!0 = {prof}" if prof is not None else ""
    module = parse(StringIO(f"define void @f(){attachment} {{ ret void }}\n{node}"))
    assert module is not None
    function = llvm2mir(module.functions[0])
    assert function.has_property(PROFILED) is profiled


_SUMMARY = """
!llvm.module.flags = !{!1}
!1 = !{i32 1, !"ProfileSummary", !2}
!2 = !{!3, !4}
!3 = !{!"ProfileFormat", !"InstrProf"}
!4 = !{!"DetailedSummary", !5}
!5 = !{!6, !7, !8}
!6 = !{i32 10000, i64 5000, i32 1}
!7 = !{i32 990000, i64 1000, i32 4}
!8 = !{i32 999999, i64 2, i32 9}
"""


@pytest.mark.parametrize(
    ("count", "summary", "hot"),
    [
        # The hot count is the minimum of the first entry reaching 99%.
        (1000, True, True),
        (5000, True, True),
        (999, True, False),
        # Without a summary nothing is hot.
        (5000, False, False),
    ],
)
def test_function_entry_count_marks_hot_entry(
    count: int, summary: bool, hot: bool
) -> None:
    text = (
        "define void @f() !prof !0 { ret void }\n"
        f'!0 = !{{!"function_entry_count", i64 {count}}}\n'
        + (_SUMMARY if summary else "")
    )
    module = parse(StringIO(text))
    assert module is not None
    function = llvm2mir(module.functions[0])
    assert function.has_property(PROFILED)
    assert function.has_property(HOT_ENTRY) is hot


@pytest.mark.parametrize(
    ("prof", "profiled"),
    [
        ('!{!"branch_weights", i32 36, i32 64}', True),
        ('!{!"branch_weights", !"expected", i32 1, i32 2000}', True),
        # A pass that made the branch says it has no weights.
        ('!{!"unknown", !"instcombine"}', False),
        # Training never reached the branch.
        (None, False),
    ],
)
def test_branch_weights_mark_profiled_probabilities(
    prof: str | None, profiled: bool
) -> None:
    attachment = ", !prof !0" if prof is not None else ""
    node = f"!0 = {prof}" if prof is not None else ""
    module = parse(
        StringIO(
            "define void @f(i1 %c) {\n"
            f"  br i1 %c, label %a, label %b{attachment}\n"
            "a:\n  ret void\nb:\n  ret void\n}\n" + node
        )
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    entry = function.blocks[0]
    assert successor_probabilities(entry) is not None
    assert has_profiled_probabilities(entry) is profiled
