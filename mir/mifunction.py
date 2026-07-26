from __future__ import annotations

from dataclasses import dataclass, field
from typing import cast

from ir.ir import Block, BlockArgument, Operation, OpResult, Region, Value

from .mistate import ANY_STATE_OP, type_state


@dataclass(slots=True, frozen=True)
class Property:
    name: str


SCHEDULED = Property("SCHEDULED")
REGISTERS_ASSIGNED = Property("REGISTERS_ASSIGNED")


@dataclass(slots=True)
class MIFunction(Region):
    # TODO: hack? remove naming stuff later...
    names: set[str] = field(init=False, default_factory=set)
    value_names: dict[int, str] = field(init=False, default_factory=dict)
    properties: set[Property] = field(init=False, default_factory=set)
    any_state_value: OpResult | None = field(init=False, default=None)
    frame_layout: Operation | None = field(init=False, default=None)
    # Bytes the prologue subtracts from rsp; set by the frame layout pass.
    frame_size: int = field(init=False, default=0)

    def entry(self) -> Block:
        return self.blocks[0]

    def exit(self) -> Block:
        return self.blocks[-1]

    def add_property(self, property: Property) -> None:
        self.properties.add(property)

    def has_property(self, property: Property) -> bool:
        return property in self.properties

    def any_state(self) -> Value:
        any_state_value = self.any_state_value
        if any_state_value is None:
            entry = self.entry()
            any_state = Operation(ANY_STATE_OP, block=entry)
            entry.operations.insert(0, any_state)
            any_state_value = any_state.add_result(type_state)
            self.any_state_value = any_state_value
        return any_state_value


def _get_function(value: Value | Block) -> MIFunction | None:
    if isinstance(value, Value):
        if isinstance(value, OpResult):
            block = value.owner._block
        else:
            assert isinstance(value, BlockArgument)
            # A block argument a pass has taken out of its block still has a
            # name to print, not least in the message of whatever went wrong.
            block = value._owner
        if block is None:
            return None
    else:
        assert isinstance(value, Block)
        block = value
    region = block.parent
    if region is None:
        return None
    assert isinstance(region, MIFunction)
    return region


def set_value_name(value: Value | Block, name: str) -> str:
    function = _get_function(value)
    assert function is not None
    names = function.names
    name_try = name
    index = 0
    while name_try in names:
        name_try = f"{name}.{index}"
        index += 1

    value_names = function.value_names
    value_id = id(value)
    value_names[value_id] = name_try
    names.add(name_try)
    return name_try


def get_value_name(value: Value | Block) -> str:
    if isinstance(value, Block) and (block_name := value.name):
        return block_name
    function = _get_function(value)
    if function is None:
        return "$disconnected$"
    value_names = function.value_names
    value_id = id(value)
    name = value_names.get(value_id)
    if name is None:
        name = set_value_name(value, "v")
    return name


def _value__str__(value: object) -> str:
    return get_value_name(cast(Value, value))


Value.__str__ = _value__str__  # ty: ignore[invalid-assignment]


def _block__str__(value: object) -> str:
    return get_value_name(cast(Block, value))


Block.__str__ = _block__str__  # ty: ignore[invalid-assignment]
