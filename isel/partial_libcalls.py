"""Inline the common case of `sqrt` and `sqrtf` calls in generic MIR, as
LLVM's PartiallyInlineLibCalls does.

`partially_inline_libcalls()` runs on unscheduled generic MIR right after
the transfer. A call to the C library's `sqrt` or `sqrtf` that may set
`errno` becomes the square root instruction (`llvm.sqrt`), and only where
the argument is negative or NaN, where the instruction's NaN result is
right but `errno` has to be set as well, the call itself:

    %r = llvm.sqrt(%x)
    br (fcmp oge %x, 0.0), ^split(%r), ^call.sqrt
  ^call.sqrt:
    %r2 = sqrt(%x)
    br ^split(%r2)

What reads the call's result moves into the join (`split_after()` in
isel/split_block.py). The library call branch is predicted as rarely taken
as an unordered comparison, so that block layout puts it out of line and
the register allocator its spills and reloads there (doc/isel.md, "Square
roots that set errno").

A call that does not write memory, `errno` included, becomes the intrinsic
alone, as SelectionDAGBuilder selects one: `sqrt` and `sqrtf`, and the
roundings `floor`, `ceil`, `trunc`, `rint`, `nearbyint` and `roundeven`
with their `f` forms, which never set `errno`.

A call qualifies as LLVM's TargetLibraryInfo would recognize it
(`library_function()`, which isel/memcmp.py shares): the callee has
external linkage and the prototype of the C function, the call is not
`nobuiltin`, `strictfp` or `musttail` and has no operand bundles, and the
calling function has neither `"no-builtins"` nor `"no-builtin-NAME"` for
the callee (`builtin_disabled()`), clang's -fno-builtin. A square
root that may set `errno` needs a fast square root of the type in
the target too (`fast_sqrt`).
"""

from __future__ import annotations

from collections.abc import Callable, Iterable

from analysis.branch_probability import (
    FPH_ORD_WEIGHT,
    FPH_UNO_WEIGHT,
    taken_probabilities,
)
from ir.ir import Operation, Value
from ir.mutate import replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import LLVMValueType
from isel.rewrite import (
    as_value,
    declare_function,
    emit,
    emit_before,
    insert_before,
)
from isel.split_block import BlockNames, split_after
from llvm_ir.attributes import Attribute
from llvm_ir.constants import ConstantFP
from llvm_ir.function import Function
from llvm_ir.instructions import Predicate, TailCallKind
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, Type, typ_double, typ_float, typ_i1, typ_void
from mir.arbitrary import arbitrary_state
from mir.mifunction import (
    MIFunction,
    get_value_name,
    operation_function,
    set_successor_probabilities,
)
from mir.mistate import StateType, type_state

FastSqrt = Callable[[Type], bool]

# The library functions that are an intrinsic where they write no memory:
# the type and the intrinsic, by name.
_INTRINSICS: dict[str, tuple[Type, str]] = {
    f"{function}{suffix}": (typ, f"llvm.{function}.{intrinsic_suffix}")
    for function in (
        "sqrt",
        "floor",
        "ceil",
        "trunc",
        "rint",
        "nearbyint",
        "roundeven",
    )
    for suffix, typ, intrinsic_suffix in (
        ("", typ_double, "f64"),
        ("f", typ_float, "f32"),
    )
}

_LOCAL = (Linkage.PRIVATE, Linkage.INTERNAL)


def _names(attributes: tuple[Attribute, ...]) -> dict[str, object]:
    return {a.name: a.argument for a in attributes if not a.is_string}


def _callee_attributes(callee: Function) -> dict[str, object]:
    return _names(
        (
            *callee.attributes,
            *(a for group in callee.attribute_groups for a in group.attributes),
        )
    )


def _writes_no_memory(attributes: dict[str, object]) -> bool:
    return (
        "readnone" in attributes
        or "readonly" in attributes
        or attributes.get("memory") in ("none", "read")
    )


def builtin_disabled(attributes: Iterable[Attribute], name: str) -> bool:
    """Whether a function with `attributes` calls the C library's function
    `name` as an ordinary function: `"no-builtins"` (clang's -fno-builtin)
    says so for all of them, `"no-builtin-NAME"` (-fno-builtin-NAME) for
    one, as LLVM's TargetLibraryInfo reads them."""
    disabled = f"no-builtin-{name}"
    return any(a.name in ("no-builtins", disabled) for a in attributes)


def library_function(call: Operation, function_type: FunctionType) -> str | None:
    """The name of the C library function a call calls, if it calls one
    of `function_type` as LLVM's TargetLibraryInfo would recognize it: the
    callee has external linkage and that prototype, the call is not
    `nobuiltin`, `strictfp` or `musttail` and has no operand bundles, and
    the calling function does not turn the builtin off."""
    if call.name is not ops.I_Call or g.attr(call, "bundles"):
        return None
    callee = g.payload(call.operands[0].value)
    if not isinstance(callee, Function) or callee.linkage in _LOCAL:
        return None
    if (
        g.attr(call, "function_type") != function_type
        or callee.value_type != function_type
    ):
        return None
    if g.attr(call, "tail_kind") is TailCallKind.MUSTTAIL:
        return None
    attributes = _names(tuple(g.attr(call, "attributes") or ()))
    if "strictfp" in attributes:
        return None
    if "nobuiltin" in attributes or (
        "nobuiltin" in _callee_attributes(callee) and "builtin" not in attributes
    ):
        return None
    caller = operation_function(call)
    if caller is not None and builtin_disabled(caller.attributes, callee.name):
        return None
    return callee.name


def _library_call(call: Operation) -> tuple[Type, str] | None:
    """The type and the intrinsic of a call of a library function of
    `_INTRINSICS`."""
    if call.name is not ops.I_Call:
        return None
    callee = g.payload(call.operands[0].value)
    if not isinstance(callee, Function):
        return None
    entry = _INTRINSICS.get(callee.name)
    if entry is None:
        return None
    typ = entry[0]
    if library_function(call, FunctionType(typ, (typ,), False)) is None:
        return None
    return entry


def _writes_memory(call: Operation) -> bool:
    callee = g.payload(call.operands[0].value)
    assert isinstance(callee, Function)
    attributes = _names(tuple(g.attr(call, "attributes") or ()))
    return not (
        _writes_no_memory(attributes) or _writes_no_memory(_callee_attributes(callee))
    )


def _state_result(call: Operation) -> Value:
    (result,) = (r for r in call.results if isinstance(r.type, StateType))
    return result


def _instruction(call: Operation, typ: Type, intrinsic: str) -> Operation:
    """The call of the square root intrinsic, ordered after nothing."""
    function_type = FunctionType(typ, (typ,), False)
    declaration = declare_function(call, intrinsic, function_type)
    (argument,) = g.call_arguments(call)
    target = as_value(call.block, declaration)
    insert_before(call, target)
    operation = emit(
        call.block,
        ops.I_Call,
        typ,
        (target, argument),
        function_type=function_type,
        num_arguments=1,
    )
    insert_before(call, operation)
    function = call.block.parent
    assert isinstance(function, MIFunction)
    operation.add_operand(arbitrary_state(function))
    operation.add_result(type_state)
    return operation


def _inline(call: Operation, typ: Type, intrinsic: str, names: BlockNames) -> None:
    block = call.block
    join, state = split_after(call, names, f"{get_value_name(block)}.split")
    fast = _instruction(call, typ, intrinsic).results[0]
    (argument,) = g.call_arguments(call)
    zero = as_value(block, ConstantFP(typ, bits=0))
    insert_before(call, zero)
    condition = emit_before(
        call, ops.I_FCmp, typ_i1, (argument, zero), pred=Predicate.OGE
    ).results[0]

    library = names.new("call.sqrt")
    block.operations.remove(call)
    call.block = library
    library.operations.append(call)
    (state_operand,) = (o for o in call.operands if isinstance(o.value.type, StateType))
    state_operand.set(library.arguments[0])

    result = join.add_argument(LLVMValueType(typ))
    replace_uses_with(call.results[0], result)
    replace_uses_with(_state_result(call), join.arguments[0])

    emit(block, ops.I_Br, typ_void, (condition,))
    block.add_successor(join, (state, fast))
    block.add_successor(library, (state,))
    set_successor_probabilities(
        block, taken_probabilities(FPH_ORD_WEIGHT, FPH_UNO_WEIGHT)
    )
    emit(library, ops.I_Br, typ_void, ())
    library.add_successor(join, (_state_result(call), call.results[0]))
    function = names.function
    function.blocks.insert(function.blocks.index(join) + 1, library)


def partially_inline_libcalls(function: MIFunction, fast_sqrt: FastSqrt) -> bool:
    """Replace the calls of `function` to library functions that are
    intrinsics by the intrinsics; keep a `sqrt` or `sqrtf` call for the
    arguments where it sets `errno`."""
    calls = [
        (operation, entry)
        for block in function
        for operation in block
        if (entry := _library_call(operation)) is not None
    ]
    names = BlockNames(function)
    changed = False
    for call, (typ, intrinsic) in calls:
        if not _writes_memory(call):
            function_type = g.attr(call, "function_type")
            target = as_value(
                call.block, declare_function(call, intrinsic, function_type)
            )
            insert_before(call, target)
            call.operands[0].set(target)
        elif intrinsic.startswith("llvm.sqrt.") and fast_sqrt(typ):
            _inline(call, typ, intrinsic, names)
        else:
            continue
        changed = True
    return changed
