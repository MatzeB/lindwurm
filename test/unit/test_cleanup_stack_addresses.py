from __future__ import annotations

from pathlib import Path

from llvm_parse.parser import parse
from mir.mifunction import MIFunction, get_value_name
from mir.mistack import StackObject, is_frame_ready
from mir.verify import MIVerifyContext, check_function
from x86.combine import x86_combine
from x86.gen.instructions import I_LEA64r, LEA64rProperties
from x86.isel.lowering import lower_to_x86
from x86.passes import x86_place_operations, x86_schedule, x86_split_critical_edges
from x86.placement import localize_fixed_addresses
from x86.policy import x86_policy
from x86.regalloc import x86_allocate_registers


def _address_readers(
    function: MIFunction,
) -> dict[StackObject | str, dict[str, int]]:
    readers: dict[StackObject | str, dict[str, int]] = {}
    for block in function.blocks:
        for operation in block.operations:
            if operation.name is not I_LEA64r:
                continue
            address = operation.props(LEA64rProperties).src.address
            if address is None:
                continue
            target = address.symbol_or_stackaddress
            if not isinstance(target, (StackObject, str)):
                continue
            assert any(
                is_frame_ready(operand.value) for operand in operation.operands
            ) == isinstance(target, StackObject)
            (result,) = operation.results
            by_block = readers.setdefault(target, {})
            block_name = get_value_name(block)
            assert block_name not in by_block
            by_block[block_name] = len(result.uses)
    return readers


def test_cleanup_addresses_recreated_at_normal_and_unwind_readers() -> None:
    path = Path(__file__).parents[1] / "x86/memory/cleanup_stack_addresses.ll"
    with path.open() as stream:
        module = parse(stream)
    assert module is not None
    llvm = next(function for function in module.functions if function.basic_blocks)
    function = lower_to_x86(llvm, x86_policy(llvm))
    x86_combine(function)
    x86_split_critical_edges(function)
    x86_place_operations(function)
    readers = _address_readers(function)
    slots = {slot.name: slot for slot in readers if isinstance(slot, StackObject)}
    slot = slots["slot"]
    loop_slot = slots["loop_slot"]
    symbol = next(target for target in readers if isinstance(target, str))
    assert readers == {
        slot: {"entry": 5},
        loop_slot: {"entry": 3},
        symbol: {"entry": 6},
    }

    localize_fixed_addresses(function, budget=0)
    assert _address_readers(function) == {
        slot: {"entry": 1, "normal": 2, "pad": 2},
        loop_slot: {"entry": 3},
        symbol: {"entry": 2, "normal": 2, "pad": 2},
    }
    context = MIVerifyContext()
    check_function(context, function)
    x86_schedule(function)
    x86_allocate_registers(function)
    check_function(context, function)
    assert context.errors == []
