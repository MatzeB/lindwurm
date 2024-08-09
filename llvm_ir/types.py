from __future__ import annotations

from dataclasses import dataclass, field
from typing import Iterable


@dataclass(slots=True, frozen=True)
class Type:
    contained_types: list[Type] = field(init=False, default_factory=list)

    def size_bytes(self) -> int | None:
        return None


@dataclass(slots=True, frozen=True)
class IntegerType(Type):
    bits: int

    def size_bytes(self) -> int:
        return (self.bits + 7) // 8


@dataclass(slots=True, frozen=True)
class PointerType(Type):
    address_space_id: int

    def size_bytes(self) -> int:
        # TODO: check datalayout stuff...
        return 8


@dataclass(slots=True, frozen=True)
class ArrayType(Type):
    num_elements: int

    def __init__(self, element_type: Type, num_elements: int) -> None:
        Type.__init__(self)
        self.contained_types.append(element_type)
        object.__setattr__(self, "num_elements", num_elements)

    @property
    def element_type(self) -> Type:
        return self.contained_types[0]

    def size_bytes(self) -> int:
        element_bytes = self.element_type.size_bytes()
        assert element_bytes is not None
        return element_bytes * self.num_elements


@dataclass(slots=True, frozen=True)
class FunctionType(Type):
    variable_arguments: bool

    def __init__(
        self,
        return_type: Type,
        parameter_types: tuple[Type, ...],
        variable_arguments: bool,
    ) -> None:
        Type.__init__(self)
        contained_types = self.contained_types
        contained_types.append(return_type)
        contained_types.extend(parameter_types)
        object.__setattr__(self, "variable_arguments", variable_arguments)

    @property
    def return_type(self) -> Type:
        return self.contained_types[0]

    @property
    def parameter_types(self) -> Iterable[Type]:
        return self.contained_types[1:]

    def size_bytes(self) -> int | None:
        return None


def make_basic_type(name: str, _size_bytes: int | None) -> Type:
    def size_bytes(_self: object) -> int | None:
        return _size_bytes

    type_class: type[Type] = type(name, (Type,), {"size_bytes": size_bytes})
    result = type_class()
    return result


typ_float = make_basic_type("float", 4)
typ_double = make_basic_type("double", 8)
typ_void = make_basic_type("void", None)
typ_label = make_basic_type("label", None)

typ_i1 = IntegerType(1)
