from __future__ import annotations

from dataclasses import dataclass


@dataclass(slots=True, frozen=True)
class Type:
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
    element_type: Type
    num_elements: int

    def size_bytes(self) -> int:
        element_bytes = self.element_type.size_bytes()
        assert element_bytes is not None
        return element_bytes * self.num_elements


@dataclass(slots=True, frozen=True)
class FunctionType(Type):
    return_type: Type
    parameter_types: tuple[Type, ...]
    variable_arguments: bool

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
