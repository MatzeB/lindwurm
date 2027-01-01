"""Which call before a return may become a tail jump: the checks every
target shares, on generic MIR before selection.

`last_call()` finds the call a returning block ends with, and
`tail_call_obstacle()` says why it cannot jump, or None. A target adds its
own reasons after these (where arguments and results go, which registers
the callee keeps, what an indirect target can be in) and raises
`musttail_error()` for a `musttail` call that cannot jump. Selection then
builds the jump in place of the call and its return (doc/x86_isel.md,
"Tail calls").
"""

from __future__ import annotations

from collections.abc import Sequence
from typing import TypeGuard

from ir.ir import Block, Operation, OpOperand, Value
from isel import generic_ops
from isel import matchers as g
from isel.call_signature import call_argument_attributes, call_return_attributes
from isel.generic_ext_ops import I_PtrAdd
from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import TailCallKind
from llvm_ir.types import FunctionType, IntegerType, PointerType, typ_void
from mir.arbitrary import is_arbitrary_instance
from mir.mifunction import MIFunction
from mir.mistate import state_operand, state_result

# What a callee's result extension must give for the caller's promise.
_EXTENSIONS = ("zeroext", "signext")

# Operations whose result may point where one of their data inputs does.
_PASS_ADDRESS = frozenset(
    (
        I_PtrAdd,
        generic_ops.I_GetElementPtr,
        generic_ops.I_Select,
        generic_ops.I_Freeze,
        generic_ops.I_IntToPtr,
        generic_ops.I_PtrToInt,
        generic_ops.I_AddrSpaceCast,
        generic_ops.I_Add,
        generic_ops.I_Sub,
        generic_ops.I_And,
        generic_ops.I_Or,
        generic_ops.I_Xor,
    )
)
# Values one search for an alloca behind the arguments may visit.
_ARGUMENT_WORK = 64


def _ends_lifetime(owner: object) -> TypeGuard[Operation]:
    return (
        isinstance(owner, Operation)
        and owner.name is generic_ops.I_BuiltinCall
        and owner.props(generic_ops.BuiltinCallProperties).callee_name.startswith(
            "llvm.lifetime.end"
        )
    )


def last_call(block: Block) -> Operation | None:
    """The call that can be the last thing the returning `block` does: the
    one its last state comes from, or the one whose value it returns if
    nothing waits for that call's state, as with a libcall on the arbitrary
    state. The state edges say so, not the operation list. Lifetime ends
    after the call are passed over, as llc does: the frame they end goes
    with the jump; a call that might reach their alloca stays a call
    (`tail_call_obstacle()`)."""
    edge = block.outs[0]
    state = edge.operands[0].value
    while _ends_lifetime(state.owner):
        state = state_operand(state.owner).value
    call = state.owner
    if isinstance(call, Operation) and call.name is generic_ops.I_Call:
        return call
    values = edge.operands[1:]
    if len(values) != 1:
        return None
    call = values[0].value.owner
    if (
        isinstance(call, Operation)
        and call.name is generic_ops.I_Call
        and call.block is block
        and not state_result(call).uses
    ):
        return call
    return None


def is_musttail(call: Operation) -> bool:
    return g.call_properties(call).tail_kind is TailCallKind.MUSTTAIL


def musttail_error(reason: str) -> ValueError:
    return ValueError(f"Unsupported musttail call: {reason}")


def sret_index(attributes: Sequence[tuple[Attribute, ...]]) -> int | None:
    """The argument carrying an `sret` pointer."""
    return next(
        (
            index
            for index, group in enumerate(attributes)
            if any(not a.is_string and a.name == "sret" for a in group)
        ),
        None,
    )


def _guard_slot(alloca: Operation) -> bool:
    """Whether `alloca` is the stack protector's slot, whose address no
    callee can have (llvm_transform/stack_protector.py), as llc lets such a
    function jump: it is the slot operand of exactly one
    `llvm.stackprotector` call, which stores the guard into it, and
    otherwise only the address of loads. Stored, passed to a call, on an
    edge or used any other way, it is an alloca like the others."""
    protector = 0
    for use in g.data_uses(alloca):
        if not isinstance(use, OpOperand):
            return False
        user = use.owner
        if user.name is generic_ops.I_Load and use is user.operands[0]:
            continue
        if (
            user.name is generic_ops.I_BuiltinCall
            and user.props(generic_ops.BuiltinCallProperties).callee_name
            == "llvm.stackprotector"
            and use is user.operands[1]
            and user.operands[0].value is not alloca
        ):
            protector += 1
            continue
        return False
    return protector == 1


def _passes_alloca(call: Operation) -> bool:
    """Whether an argument of `call` visibly comes from an alloca: through
    address arithmetic, casts, selects and block arguments. A search that
    runs too long counts as found."""
    pending = list(g.call_arguments(call))
    seen: set[Value] = set(pending)
    work = _ARGUMENT_WORK
    while pending:
        work -= 1
        if work < 0:
            return True
        value = pending.pop()
        owner = value.owner
        if isinstance(owner, Block):
            inputs = [edge.operands[value.number].value for edge in owner.ins]
        elif not isinstance(owner, Operation):
            continue
        elif owner.name is generic_ops.I_Alloca:
            return True
        elif owner.name in _PASS_ADDRESS:
            inputs = list(g.data_inputs(owner))
        else:
            continue
        for item in inputs:
            if item not in seen:
                seen.add(item)
                pending.append(item)
    return False


def tail_call_obstacle(
    function: MIFunction,
    block: Block,
    call: Operation,
    *,
    enabled: bool,
    sret_argument: Value | None,
    checked_extension_bits: int,
) -> str | None:
    """Why `call`, the `last_call()` of the returning `block`, cannot be a
    tail jump on any target; None if nothing shared is in the way.

    `enabled` is false under `"disable-tail-calls"="true"`, which leaves
    only `musttail` calls jumps, as in llc. `sret_argument` is the
    function's own `sret` pointer: a call may pass that on, as llc allows,
    but no other. A caller's `zeroext` or `signext` result promises what
    its callee's must then promise too, for results up to
    `checked_extension_bits` wide, those whose extension the target's
    callers trust (LLVM's `attributesPermitTailCall()`); dropping the
    callee's is fine.

    A plain call declines any function with an alloca, because its storage
    must remain alive until the callee has returned. The `tail` and
    `musttail` markers promise that the callee does not access it, and llc
    trusts them: so do we, except where an argument visibly comes from an
    alloca (`_passes_alloca()`), so that a program that works today despite
    a wrong marker keeps working. The stack protector's slot does not count.
    """
    properties = g.call_properties(call)
    musttail = properties.tail_kind is TailCallKind.MUSTTAIL
    # A plain call is eligible too, but `notail` forbids a jump.
    if properties.tail_kind is TailCallKind.NOTAIL or (not enabled and not musttail):
        return "tail calls are disabled"
    declaration = g.function_declaration(function)
    caller_type = declaration.value_type
    assert isinstance(caller_type, FunctionType)
    if not musttail and (
        caller_type.variable_arguments or properties.forwards_variadic_arguments
    ):
        return "the caller is variadic"
    returned = [operand.value for operand in block.outs[0].operands[1:]]
    callee_type = properties.function_type.return_type
    if returned:
        undefined = (
            musttail
            and not g.data_uses(call)
            and (
                is_arbitrary_instance(returned[0])
                or g.matches(returned[0], generic_ops.I_UndefValue)
                or g.matches(returned[0], generic_ops.I_PoisonValue)
            )
        )
        if (
            callee_type is typ_void
            or not (
                undefined
                or (returned[0] is g.result_value(call) and len(g.data_uses(call)) == 1)
            )
            or callee_type != caller_type.return_type
        ):
            # A musttail call's `ret undef` returns the callee's result.
            return "the call's result is not what the function returns"
        if isinstance(callee_type, IntegerType) and (
            callee_type.bits <= checked_extension_bits
        ):
            given = {a.name for a in call_return_attributes(call)}
            if any(
                a.name in _EXTENSIONS and a.name not in given
                for a in declaration.return_attributes
            ):
                return "the callee does not extend the result as the function does"
    elif callee_type is not typ_void and (
        musttail
        or caller_type.return_type is not typ_void
        or not (
            isinstance(callee_type, PointerType)
            or (isinstance(callee_type, IntegerType) and callee_type.bits <= 64)
        )
        or g.data_uses(call)
    ):
        return "the call's result is not what the function returns"
    target = call.operands[0].value
    if (
        not isinstance(g.payload(target), GlobalValue)
        and properties.calling_convention != declaration.calling_convention
    ):
        return "an indirect callee has another calling convention"
    if (
        not musttail
        and any(
            inst.name is generic_ops.I_Alloca and not _guard_slot(inst)
            for b in function
            for inst in b
        )
        and (properties.tail_kind is not TailCallKind.TAIL or _passes_alloca(call))
    ):
        return "the function has an alloca"
    unsupported = {"inalloca", "preallocated"}
    if not musttail:
        unsupported.add("byval")
    attributes = [
        *properties.argument_attributes,
        *(arg.attributes for arg in declaration.arguments),
    ]
    callee = g.payload(target)
    if isinstance(callee, Function):
        attributes.extend(arg.attributes for arg in callee.arguments)
    if any(attr.name in unsupported for group in attributes for attr in group):
        return "an argument is byval, inalloca or preallocated"
    arguments = g.call_arguments(call)
    call_sret = sret_index(
        [call_argument_attributes(call, i) for i in range(len(arguments))]
    )
    if (sret_argument is not None or call_sret is not None) and (
        sret_argument is None
        or call_sret is None
        or arguments[call_sret] is not sret_argument
    ):
        return "the call does not pass on the function's own sret pointer"
    return None


def function_sret_argument(function: MIFunction) -> Value | None:
    """The function's own `sret` pointer where it returns nothing, which a
    tail call may pass on (`tail_call_obstacle()`)."""
    declaration = g.function_declaration(function)
    caller_type = declaration.value_type
    assert isinstance(caller_type, FunctionType)
    sret = sret_index([argument.attributes for argument in declaration.arguments])
    if sret is None or caller_type.return_type is not typ_void:
        return None
    return function.entry().arguments[1 + sret]


def shared_tail_obstacle(
    function: MIFunction, block: Block, call: Operation
) -> str | None:
    """The shared reasons alone, for a target whose own need selection's
    context: x86, whose callers trust only `i1` extensions."""
    policy = function.policy
    return tail_call_obstacle(
        function,
        block,
        call,
        enabled=getattr(policy, "tail_calls", True),
        sret_argument=function_sret_argument(function),
        checked_extension_bits=1,
    )
