from __future__ import annotations

from dataclasses import dataclass, field
from typing import TYPE_CHECKING

from .attributes import Attribute, AttributeGroup
from .globals import GlobalObject
from .values import Use, Value

if TYPE_CHECKING:
    from collections.abc import Iterable, Iterator

    from .basic_block import BasicBlock
    from .module import Module


@dataclass(slots=True)
class Argument(Value):
    """Formal function argument"""

    number: int
    attributes: tuple[Attribute, ...] = ()
    _parent: Function | None = field(init=False, default=None, repr=False)

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class Function(GlobalObject):
    _parent: Module | None = field(default=None, repr=False)
    arguments: list[Argument] = field(default_factory=list)
    return_attributes: tuple[Attribute, ...] = ()
    attributes: tuple[Attribute, ...] = ()
    attribute_groups: list[AttributeGroup] = field(default_factory=list)
    basic_blocks: list[BasicBlock] = field(init=False, default_factory=list)
    # The number of the calling convention, see `llvm_ir.calling_convention`.
    calling_convention: int = field(init=False, default=0)
    # An intrinsic the input called without declaring it, as the assembler
    # allows. The printer writes the declaration out: its output is complete.
    declared_implicitly: bool = field(init=False, default=False)
    # A definition whose body `strip_definition()` dropped after its
    # transfer: no longer one, but still defined in this module.
    definition_stripped: bool = field(init=False, default=False)
    # `prefalign(N)`: the alignment the code generator gives the function
    # when it optimizes for speed, in place of the target's default; 0 if
    # the input does not say. The minimum, `align N`, is `alignment`.
    preferred_alignment: int = field(init=False, default=0)
    # The name of the garbage collector strategy: `gc "name"`.
    gc: bytes | None = field(init=False, default=None)
    # Where among the operands the constants hung off a function are, if it
    # has them. They are operands so that a forward reference gets resolved.
    _personality_index: int | None = field(init=False, default=None)
    _prefix_index: int | None = field(init=False, default=None)
    _prologue_index: int | None = field(init=False, default=None)

    def defined_in_module(self) -> bool:
        """Whether the module defines the function, now or before
        `strip_definition()` dropped its body."""
        return bool(self.basic_blocks) or self.definition_stripped

    def isIntrinsic(self) -> bool:  # noqa: N802 -- Match LLVM's API.
        """Whether the function's name is in LLVM's reserved intrinsic namespace."""
        return self.name is not None and self.name.startswith("llvm.")

    @property
    def parent(self) -> Module:
        parent = self._parent
        assert parent is not None
        return parent

    def _add_operand(self, value: Value) -> int:
        operands = self.operands
        index = len(operands)
        operands.append(value)
        value.uses.append(Use(self, index))
        return index

    def _operand(self, index: int | None) -> Value | None:
        return self.operands[index] if index is not None else None

    @property
    def personality(self) -> Value | None:
        """`personality ptr @function`: what unwinding through this function
        consults."""
        return self._operand(self._personality_index)

    def set_personality(self, value: Value) -> None:
        assert self._personality_index is None
        self._personality_index = self._add_operand(value)

    @property
    def prefix_data(self) -> Value | None:
        """`prefix <constant>`: data placed right in front of the entry point."""
        return self._operand(self._prefix_index)

    def set_prefix_data(self, value: Value) -> None:
        assert self._prefix_index is None
        self._prefix_index = self._add_operand(value)

    @property
    def prologue_data(self) -> Value | None:
        """`prologue <constant>`: bytes placed at the start of the body."""
        return self._operand(self._prologue_index)

    def set_prologue_data(self, value: Value) -> None:
        assert self._prologue_index is None
        self._prologue_index = self._add_operand(value)

    def __iter__(self) -> Iterator[BasicBlock]:
        return iter(self.basic_blocks)

    def __bool__(self) -> bool:
        return bool(self.basic_blocks)

    def append(self, basic_block: BasicBlock) -> None:
        basic_block._parent = self
        self.basic_blocks.append(basic_block)

    def extend(self, basic_blocks: Iterable[BasicBlock]) -> None:
        for basic_block in basic_blocks:
            self.append(basic_block)

    __eq__ = object.__eq__
    __hash__ = object.__hash__
