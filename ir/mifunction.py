from __future__ import annotations

from dataclasses import dataclass, field

from .mlir import Block, BlockArgument, OpResult, Region, Value


@dataclass(slots=True)
class MIFunction(Region):
    # TODO: hack? remove naming stuff later...
    names: set[str] = field(default_factory=set)
    value_names: dict[int, str] = field(default_factory=dict)

    def entry(self) -> Block:
        return self.blocks[0]

    def exit(self) -> Block:
        return self.blocks[-1]


def _get_function(value: Value | Block) -> MIFunction:
    if isinstance(value, Value):
        if isinstance(value, OpResult):
            block = value.owner.block
        else:
            assert isinstance(value, BlockArgument)
            block = value.owner
        assert block is not None
    else:
        block = value
    region = block.parent
    assert isinstance(region, MIFunction)
    return region


def set_value_name(value: Value | Block, name: str) -> str:
    function = _get_function(value)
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
    function = _get_function(value)
    value_names = function.value_names
    value_id = id(value)
    name = value_names.get(value_id)
    if name is None:
        name = set_value_name(value, "v")
    return name
