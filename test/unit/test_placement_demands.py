from __future__ import annotations

from pathlib import Path
from typing import cast

import pytest

from graph.demand_placement import PlacementBudget
from ir.ir import Block, Operation
from ir_transform.placement import place_operations
from llvm_parse.parser import parse
from mir.mifunction import MIFunction, get_value_name
from mir.verify import MIVerifyContext, check_function
from x86.combine import x86_combine
from x86.cse import X86CSE
from x86.isel.lowering import lower_to_x86
from x86.operands import AddressProperties, MemorySourceProperties
from x86.passes import x86_place_operations, x86_schedule, x86_split_critical_edges
from x86.placement import clone_properties
from x86.policy import x86_policy
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers


def _function(name: str) -> MIFunction:
    with (
        Path(__file__).parent.parent / "x86/loops/demand_placement.ll"
    ).open() as source:
        module = parse(source)
    assert module is not None
    llvm = next(function for function in module.functions if function.name == name)
    function = lower_to_x86(llvm, x86_policy(llvm))
    x86_combine(function)
    x86_split_critical_edges(function)
    return function


def _verify(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert context.errors == []


def _place(
    function: MIFunction, *, enabled: bool = True, budget: PlacementBudget | None = None
) -> None:
    place_operations(
        function,
        UNSPILLABLE_REGISTERS,
        X86CSE(),
        demand_placement=enabled,
        placement_budget=budget,
        clone_properties=clone_properties,
    )
    _verify(function)


def _computations(function: MIFunction) -> list[Operation]:
    # Track the duplicated a*3 expression, not unrelated LEAs such as a loop's
    # induction update. Generic MIR no longer rewrites that update beforehand.
    result = []
    for block in function:
        for operation in block:
            if operation.name.name != "LEA64_32r":
                continue
            address = cast(MemorySourceProperties, operation.properties).src
            assert isinstance(address, AddressProperties)
            if (
                address.scale == 1
                and address.base >= 0
                and address.index >= 0
                and operation.operands[address.base].value
                is operation.operands[address.index].value
            ):
                result.append(operation)
    return result


def _edges(function: MIFunction) -> dict[Block, tuple[object, ...]]:
    return {block: tuple(block.outs) for block in function.blocks}


@pytest.mark.parametrize("name", ["duplicate_join", "duplicate_loop"])
def test_copies_cover_join_without_changing_cfg(name: str) -> None:
    function = _function(name)
    edges = _edges(function)
    _place(function)
    assert _edges(function) == edges
    computations = _computations(function)
    expected = (
        {"first", "second"} if name == "duplicate_join" else {"preheader", "second"}
    )
    assert {get_value_name(operation.block) for operation in computations} == expected
    assert len(computations) == 2
    join = next(block for block in function.blocks if get_value_name(block) == "join")
    assert len(join.arguments) == 2  # state and merged computation
    assert computations[0].results[0].type is not computations[1].results[0].type
    addresses = [
        cast(MemorySourceProperties, operation.properties).src
        for operation in computations
    ]
    assert all(isinstance(address, AddressProperties) for address in addresses)
    assert addresses[0] is not addresses[1]
    x86_schedule(function)
    _verify(function)
    x86_allocate_registers(function)
    _verify(function)


@pytest.mark.parametrize(
    "mode",
    ["default", "x86_default", "disabled", "no_fuel", "query_limit", "copy_limit"],
)
def test_baseline_fallback(mode: str) -> None:
    function = _function("duplicate_join")
    budgets = {
        "no_fuel": PlacementBudget(remaining=0),
        "query_limit": PlacementBudget(per_query=1),
        "copy_limit": PlacementBudget(max_sites=1),
    }
    if mode == "default":
        place_operations(function, UNSPILLABLE_REGISTERS, X86CSE())
        _verify(function)
    elif mode == "x86_default":
        x86_place_operations(function)
        _verify(function)
    else:
        _place(function, enabled=mode != "disabled", budget=budgets.get(mode))
    computations = _computations(function)
    assert len(computations) == 1
    assert computations[0].block is function.entry()
    x86_schedule(function)
    _verify(function)


def test_declined_property_copy_leaves_original_intact() -> None:
    function = _function("duplicate_join")
    place_operations(
        function,
        UNSPILLABLE_REGISTERS,
        X86CSE(),
        demand_placement=True,
        clone_properties=lambda _: None,
    )
    _verify(function)
    assert len(_computations(function)) == 1
