"""AArch64 sibling calls: which call before a return becomes B or BR.

`find_tail_calls()` runs before selection and maps each returning block
to the call it jumps to instead, from `last_call()` and the shared
reasons of isel/tail_calls.py, which on AArch64 check the result
extensions of every width (llc's callers trust a `zeroext` or `signext`
result), and those of AArch64:

- caller and callee use the C convention or `fastcc`, which keep the same
  registers and place arguments alike; Darwin's `cxx_fast_tlscc` and
  the others stay calls;
- every argument goes in a register: an outgoing stack area does not
  survive the epilogue;
- the callee returns its result in registers, the same ones the
  function returns, part for part.

A dynamic or realigned stack is no obstacle: the epilogue restores the
stack pointer from the frame pointer before the jump, as before RET.

A `musttail` call that cannot jump, or that is not before its return,
is refused with the reason. Selection skips a matched call where it
selects calls and builds TCRETURNdi or TCRETURNri (aarch64/calls.py) at
the return, which reads LR as RET does; a function whose only call jumps
keeps LR in place and needs no frame for it.

A call that an arrival of a returns-twice call can reach ends its block
as an invoke (isel/returns_twice.py), so it is never last before a
return; others jump, as llc's do.
"""

from __future__ import annotations

from ir.ir import Block, Operation
from isel import matchers as g
from isel.calling_convention import StackBlock
from isel.generic_ops import I_Call, I_Return
from isel.tail_calls import (
    function_sret_argument,
    is_musttail,
    last_call,
    tail_call_obstacle,
)
from llvm_ir.calling_convention import FAST, C
from llvm_ir.types import FunctionType
from mir.mifunction import MIFunction
from mir.mistate import StateType
from passes.refusal import RefusedInputError

from ..policy import AArch64Policy
from .boundary import returns_in_memory
from .leaf import call_locations

_CONVENTIONS = (C, FAST)


def find_tail_calls(
    function: MIFunction, policy: AArch64Policy
) -> dict[Block, Operation]:
    """The call each returning block of `function` jumps to."""
    sret_argument = function_sret_argument(function)
    found: dict[Block, Operation] = {}
    for block in function.blocks[:-1]:
        if block.terminator().name is not I_Return:
            continue
        call = last_call(block)
        if call is None:
            continue
        reason = tail_call_obstacle(
            function,
            block,
            call,
            enabled=policy.tail_calls,
            sret_argument=sret_argument,
            checked_extension_bits=64,
        ) or _obstacle(function, block, call)
        if reason is None:
            found[block] = call
        elif is_musttail(call):
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 musttail: {reason}"
            )
    jumping = set(found.values())
    for block in function.blocks[:-1]:
        for op in block.operations:
            if op.name is I_Call and is_musttail(op) and op not in jumping:
                raise RefusedInputError(
                    f"@{function.name}: unsupported AArch64 musttail: "
                    "it is not in tail position"
                )
    return found


def aarch64_tail_obstacle(
    function: MIFunction, block: Block, call: Operation
) -> str | None:
    """Why `call`, last before the return of `block`, would stay a call on
    AArch64, for the copies of returns (isel/tail_returns.py)."""
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    return tail_call_obstacle(
        function,
        block,
        call,
        enabled=policy.tail_calls,
        sret_argument=function_sret_argument(function),
        checked_extension_bits=64,
    ) or _obstacle(function, block, call)


def _obstacle(function: MIFunction, block: Block, call: Operation) -> str | None:
    """Why `call` cannot jump on AArch64, beyond the shared reasons."""
    properties = g.call_properties(call)
    declaration = g.function_declaration(function)
    if declaration.calling_convention not in _CONVENTIONS:
        return "the function has another calling convention"
    if properties.calling_convention not in _CONVENTIONS:
        return "the callee does not keep the registers the caller keeps"
    caller_type = declaration.value_type
    assert isinstance(caller_type, FunctionType)
    if caller_type.variable_arguments:
        # A musttail call would have to forward the unnamed registers.
        return "the caller is variadic"
    result_type = properties.function_type.return_type
    if returns_in_memory(function.name, result_type):
        return "the callee returns its result in memory"
    if any(isinstance(loc, StackBlock) for loc in call_locations(function, call)):
        return "arguments are passed on the stack"
    returned = [operand.value for operand in block.outs[0].operands[1:]]
    results = [r for r in call.results if not isinstance(r.type, StateType)]
    if returned and returned != results:
        return "the call's result is not what the function returns"
    return None
