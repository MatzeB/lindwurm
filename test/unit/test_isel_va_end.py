from __future__ import annotations

from io import StringIO

import pytest

from cg_test import CGContext, cg_function
from ir.ir import OpResult
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mistate import ANY_STATE_OP
from mir.verify import MIVerifyContext, check_function
from x86.gen.instructions import I_RET64, I_MOV64mr, I_MOV64rm
from x86.isel import x86_select_instructions
from x86.policy import x86_policy


def _select(source: str) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    llvm_function = next(f for f in module.functions if f)
    function = x86_select_instructions(llvm_function, x86_policy(llvm_function))
    verify = MIVerifyContext()
    check_function(verify, function)
    assert not verify.errors, "\n".join(verify.errors)
    return function


@pytest.mark.parametrize(
    "name,space", [("llvm.va_end", 0), ("llvm.va_end.p0", 0), ("llvm.va_end.p5", 5)]
)
def test_va_end_emits_no_code(name: str, space: int) -> None:
    pointer_type = "ptr" if space == 0 else f"ptr addrspace({space})"
    source = f"""
        declare void @{name}({pointer_type})
        define void @finish({pointer_type} %ap) {{
            call void @{name}({pointer_type} %ap)
            ret void
        }}
    """
    function = _select(source)
    assert [op.name for op in function.entry().operations] == [ANY_STATE_OP, I_RET64]
    assert function.entry().outs[0].operands[0].value is function.entry().arguments[0]
    module = parse(StringIO(source))
    assert module is not None
    assembly = StringIO()
    cg_function(CGContext(assembly, {}), module.functions[-1], 0)
    assert "llvm.va_end" not in assembly.getvalue()
    assert "call" not in assembly.getvalue()


@pytest.mark.parametrize("has_store", [False, True])
def test_va_end_forwards_state_across_block_edges(has_store: bool) -> None:
    store = "store i64 %value, ptr %p" if has_store else ""
    function = _select(f"""
        declare void @llvm.va_end.p0(ptr)
        define i64 @finish(ptr %ap, ptr %p, i64 %value) {{
        entry:
            {store}
            call void @llvm.va_end.p0(ptr %ap)
            br label %done
        done:
            %v = load i64, ptr %p
            ret i64 %v
        }}
    """)
    entry = function.entry()
    state = entry.outs[0].operands[0].value
    if has_store:
        assert isinstance(state, OpResult) and state.owner.name is I_MOV64mr
        assert state.owner.operands[0].value is entry.arguments[0]
    else:
        assert state is entry.arguments[0]
    done = entry.outs[0].dest
    load = next(op for op in done.operations if op.name is I_MOV64rm)
    assert load.operands[0].value is done.arguments[0]


def test_unused_pointer_does_not_remove_producer_side_effects() -> None:
    function = _select("""
        declare void @llvm.va_end.p0(ptr)
        define void @finish(ptr %slot) {
            %ap = load volatile ptr, ptr %slot
            call void @llvm.va_end.p0(ptr %ap)
            ret void
        }
    """)
    entry = function.entry()
    load = next(op for op in entry.operations if op.name is I_MOV64rm)
    assert load.operands[0].value is entry.arguments[0]
    assert entry.outs[0].operands[0].value is load.results[0]


def test_va_end_only_pointer_is_not_materialized() -> None:
    function = _select("""
        declare void @llvm.va_end.p0(ptr)
        define void @finish() {
            %ap = alloca {i32, i32, ptr, ptr}
            call void @llvm.va_end.p0(ptr %ap)
            ret void
        }
    """)
    assert [op.name for op in function.entry().operations] == [ANY_STATE_OP, I_RET64]


@pytest.mark.parametrize(
    "name,result,parameters,arguments",
    [
        ("llvm.va_end.p0", "i32", "ptr", "ptr %ap"),
        ("llvm.va_end.p0", "void", "i64", "i64 0"),
        ("llvm.va_end.p0", "void", "", ""),
        ("llvm.va_end.p0", "void", "ptr, ptr", "ptr %ap, ptr %ap"),
        ("llvm.va_end.p1", "void", "ptr", "ptr %ap"),
        ("llvm.va_end.p0.extra", "void", "ptr", "ptr %ap"),
    ],
)
def test_malformed_va_end_is_rejected(
    name: str, result: str, parameters: str, arguments: str
) -> None:
    with pytest.raises(ValueError, match="Invalid va_end intrinsic"):
        _select(f"""
            declare {result} @{name}({parameters})
            define void @finish(ptr %ap) {{
                call {result} @{name}({arguments})
                ret void
            }}
        """)


def test_variadic_va_end_is_rejected() -> None:
    with pytest.raises(ValueError, match="Invalid va_end intrinsic"):
        _select("""
            declare void @llvm.va_end.p0(ptr, ...)
            define void @finish(ptr %ap) {
                call void (ptr, ...) @llvm.va_end.p0(ptr %ap)
                ret void
            }
        """)
