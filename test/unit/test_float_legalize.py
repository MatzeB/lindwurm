"""Scalar float constants use target legality rules and MIR-owned pool data."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import LegalizedScalarType
from isel.legalize import (
    SCALAR_LEGALIZATION_RULES,
    ScalarLegalizationContext,
    legalize_scalar_operations,
    legalize_scalar_types,
)
from isel.rewrite import RewriteRule
from llvm_ir.constants import ConstantFP
from llvm_ir.globals import GlobalVariable
from llvm_ir.transform import set_operand
from llvm_ir.types import Type, typ_double, typ_float
from llvm_parse.parser import parse
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mistate import type_state
from mir.verify import MIVerifyContext, check_function
from passes.driver import cg_function
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.driver import context as x86_context
from x86.isel.abi_phases import plan_x86_abi
from x86.isel.legalize import X86ScalarLegalization
from x86.isel.lowering import lower_to_x86
from x86.policy import x86_policy


def _verify(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


@pytest.mark.parametrize("typ,width", [(typ_float, 32), (typ_double, 64)])
@pytest.mark.parametrize("kind", ["zero", "negative_zero", "infinity", "qnan", "snan"])
def test_exact_bits_and_load_state(typ: Type, width: int, kind: str) -> None:
    exponent = 0x7F800000 if width == 32 else 0x7FF0000000000000
    quiet = 1 << (22 if width == 32 else 51)
    bits = {
        "zero": 0,
        "negative_zero": 1 << (width - 1),
        "infinity": exponent,
        "qnan": exponent | quiet | 0x42,
        "snan": exponent | 0x42,
    }[kind]
    spelling = "float" if width == 32 else "double"
    module = parse(StringIO(f"define {spelling} @f() {{ ret {spelling} 0.0 }}"))
    assert module is not None
    source = module.functions[0]
    returned = source.basic_blocks[0].instructions[0]
    constant = ConstantFP(type=typ, bits=bits)
    set_operand(returned, 0, constant)
    symbols, globals_before = dict(module.symbols), tuple(module.globals)
    function = llvm2mir(source)
    plan_x86_abi(function)
    operation = next(
        op for block in function for op in block if op.name is ops.I_FConst
    )
    assert operation.properties == ops.FConstProperties(bits)
    result = operation.results[0]
    policy = X86ScalarLegalization()
    legalize_scalar_types(function, policy)
    # Selection zeroes a register for +0.0; anything else goes to the pool.
    assert legalize_scalar_operations(function, policy) is (kind != "zero")
    assert operation.results[0] is result
    assert g.value_type(result) is typ
    if kind == "zero":
        assert operation.name is ops.I_FConst
        assert operation.properties == ops.FConstProperties(0)
        assert not function.constant_pool
    else:
        assert operation.name is ops.I_Load
        pointer, state = (op.value for op in operation.operands)
        assert isinstance(pointer.type, LegalizedScalarType)
        assert is_arbitrary(state)
        assert operation.results[1].type is type_state
        assert not operation.results[1].uses
        assert operation.props(ops.MemoryAccessProperties).align == width // 8
        (entry,) = function.constant_pool
        assert isinstance(entry, GlobalVariable)
        assert entry.constant and entry.dso_local
        assert isinstance(entry.initializer, ConstantFP)
        assert entry.initializer.type is typ and entry.initializer.bits == bits
        assert g.payload(pointer) is entry
    assert module.symbols == symbols
    assert tuple(module.globals) == globals_before
    assert returned.operands[0] is constant
    _verify(function)
    assert not legalize_scalar_operations(function, policy)


def test_target_can_override_float_constant_rule() -> None:
    module = parse(StringIO("define double @f() { ret double 1.5 }"))
    assert module is not None
    function = llvm2mir(module.functions[0])
    seen: list[Operation] = []

    def keep(_ctx: ScalarLegalizationContext, operation: Operation) -> bool:
        seen.append(operation)
        return False

    # The generic rules with this one instead of the constant pool's.
    policy = X86ScalarLegalization(
        (*SCALAR_LEGALIZATION_RULES, RewriteRule(keep, operations=(ops.I_FConst,)))
    )
    assert not legalize_scalar_operations(function, policy)
    assert len(seen) == 1
    assert seen[0].properties == ops.FConstProperties(0x3FF8000000000000)
    assert not function.constant_pool


def test_pool_deduplicates_without_mutating_source_or_losing_second_compilation() -> (
    None
):
    module = parse(
        StringIO("""
        define double @f(double %x) {
            %a = fadd double %x, 1.5
            %b = fmul double %a, 1.5
            ret double %b
        }
    """)
    )
    assert module is not None
    source = module.functions[0]
    symbols = dict(module.symbols)
    first = lower_to_x86(source, x86_policy(source))
    second = lower_to_x86(source, x86_policy(source))
    assert len(first.constant_pool) == len(second.constant_pool) == 1
    a, b = first.constant_pool[0], second.constant_pool[0]
    assert isinstance(a, GlobalVariable) and isinstance(b, GlobalVariable)
    assert a.name == b.name and a is not b
    assert module.symbols == symbols
    _verify(first)
    _verify(second)


def _assembly(text: str) -> str:
    module = parse(StringIO(text))
    assert module is not None
    output = StringIO()
    ctx = x86_context(output, {})
    for i, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(ctx, function, i)
    return output.getvalue()


def test_pool_symbol_does_not_collide_with_user_global() -> None:
    assembly = _assembly("""
        @const.f.f64.3ff8000000000000 = global i64 42
        define double @f() { ret double 1.5 }
    """)
    assert "const.f.f64.3ff8000000000000.1" in assembly


def test_independent_shared_load_stays_in_a_register_across_blocks() -> None:
    assembly = _assembly("""
        define double @f(double %x, i1 %cond) {
            %c = freeze double 1.5
            br i1 %cond, label %yes, label %no
        yes:
            %a = fadd double %x, %c
            ret double %a
        no:
            %b = fmul double %x, %c
            ret double %b
        }
    """)
    assert "addsd\t" in assembly and "mulsd\t" in assembly
    accesses = [line for line in assembly.splitlines() if "(%rip)" in line]
    assert len(accesses) == 1
    assert all("const.f.f64.3ff8000000000000" in line for line in accesses)
    assert "movsd" in accesses[0]


@pytest.mark.parametrize(
    "body,opcode",
    [
        ("%r = fadd double %x, 1.5\n ret double %r", "addsd"),
        ("%r = fcmp ogt double %x, 1.5\n ret i1 %r", "ucomisd"),
        (
            "%r = call double @llvm.fmuladd.f64(double %x, double %y, double 1.5)\n"
            " ret double %r",
            "vfmadd213sd",
        ),
        (
            "%r = call double @llvm.fmuladd.f64(double %x, double 1.5, double %y)\n"
            " ret double %r",
            "vfmadd132sd",
        ),
    ],
)
def test_constants_fold_as_ordinary_loads(body: str, opcode: str) -> None:
    result = "i1" if "ret i1" in body else "double"
    assembly = _assembly(f"""
        declare double @llvm.fmuladd.f64(double, double, double)
        define {result} @f(double %x, double %y) "target-features"="+fma" {{ {body} }}
    """)
    accesses = [line for line in assembly.splitlines() if "(%rip)" in line]
    assert len(accesses) == 1 and opcode in accesses[0]


def test_late_constants_share_policy_and_survive_selection() -> None:
    module = parse(
        StringIO("""
        define double @f(double %x) { %r = fneg double %x ret double %r }
        define double @g() {
            %v = extractvalue {double, i32} {double 1.5, i32 0}, 0
            ret double %v
        }
    """)
    )
    assert module is not None
    symbols = dict(module.symbols)
    for source, bits in zip(
        module.functions, [1 << 63, 0x3FF8000000000000], strict=True
    ):
        function = lower_to_x86(source, x86_policy(source))
        _verify(function)
        (entry,) = function.constant_pool
        assert isinstance(entry, GlobalVariable)
        assert isinstance(entry.initializer, ConstantFP)
        assert entry.initializer.bits == bits
    assert module.symbols == symbols
