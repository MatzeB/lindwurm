from __future__ import annotations

from dataclasses import dataclass


@dataclass(slots=True)
class Type:
    pass


@dataclass(slots=True)
class IntegerType(Type):
    bits: int


@dataclass(slots=True)
class PointerType(Type):
    address_space_id: int


@dataclass(slots=True)
class FunctionType(Type):
    return_type: Type
    parameter_types: list[Type]
    variable_arguments: bool


def make_basic_type(name: str) -> Type:
    type_class: type[Type] = type(name, (Type,), {})
    result = type_class()
    return result


typ_float = make_basic_type("float")
typ_double = make_basic_type("double")
typ_void = make_basic_type("void")
typ_label = make_basic_type("label")

typ_i1 = IntegerType(1)
