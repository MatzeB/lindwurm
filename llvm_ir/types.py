from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass, field


@dataclass(slots=True, frozen=True)
class Type:
    contained_types: tuple[Type, ...] = field(init=False, default=())

    def size_bytes(self) -> int | None:
        """Legacy size approximation; use DataLayout for ABI-sensitive layout."""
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
        object.__setattr__(self, "contained_types", (element_type,))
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
        object.__setattr__(self, "contained_types", (return_type, *parameter_types))
        object.__setattr__(self, "variable_arguments", variable_arguments)

    @property
    def return_type(self) -> Type:
        return self.contained_types[0]

    @property
    def parameter_types(self) -> Iterable[Type]:
        return self.contained_types[1:]

    def size_bytes(self) -> int | None:
        return None


@dataclass(slots=True, frozen=True)
class ByteType(Type):
    """`bN`: raw memory contents of N bits, which may hold pointer bits."""

    bits: int

    def size_bytes(self) -> int:
        return (self.bits + 7) // 8


@dataclass(slots=True, frozen=True)
class VectorType(Type):
    num_elements: int
    # `<vscale x N x T>`: `num_elements` is then the minimum element count.
    scalable: bool

    def __init__(
        self, element_type: Type, num_elements: int, scalable: bool = False
    ) -> None:
        Type.__init__(self)
        object.__setattr__(self, "contained_types", (element_type,))
        object.__setattr__(self, "num_elements", num_elements)
        object.__setattr__(self, "scalable", scalable)

    @property
    def element_type(self) -> Type:
        return self.contained_types[0]


@dataclass(slots=True, frozen=True)
class StructType(Type):
    """A literal struct: `{ i32, ptr }` or packed `<{ i8, i32 }>`.

    Literal structs compare structurally. Use DataLayout.struct_layout() for
    field placement; the legacy `size_bytes()` cannot know the target layout.
    """

    packed: bool

    def __init__(self, element_types: Iterable[Type], packed: bool = False) -> None:
        Type.__init__(self)
        object.__setattr__(self, "contained_types", tuple(element_types))
        object.__setattr__(self, "packed", packed)

    @property
    def element_types(self) -> tuple[Type, ...]:
        return self.contained_types

    @property
    def opaque(self) -> bool:
        return False


@dataclass(slots=True, frozen=True, eq=False)
class IdentifiedStructType(StructType):
    """A struct declared at module level: `%name = type { ... }`.

    Identified by its declaration rather than its contents, so it compares by
    identity; that is also what allows it to contain pointers-to-itself style
    recursion through other identified structs. The body arrives after the
    first mention for forward references, hence `set_body()` on an otherwise
    frozen type. A type without a body is opaque.
    """

    # None for a numbered type (`%0 = type ...`); `Module.struct_types` order
    # decides the number.
    name: str | None
    _has_body: bool

    def __init__(self, name: str | None) -> None:
        StructType.__init__(self, (), False)
        object.__setattr__(self, "name", name)
        object.__setattr__(self, "_has_body", False)

    def set_body(self, element_types: Iterable[Type], packed: bool = False) -> None:
        assert not self._has_body
        object.__setattr__(self, "contained_types", tuple(element_types))
        object.__setattr__(self, "packed", packed)
        object.__setattr__(self, "_has_body", True)

    @property
    def opaque(self) -> bool:
        return not self._has_body

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True, frozen=True)
class TargetExtType(Type):
    """`target("name", types..., ints...)`: opaque to everything but a target."""

    name: str
    int_parameters: tuple[int, ...]

    def __init__(
        self,
        name: str,
        type_parameters: Iterable[Type] = (),
        int_parameters: Iterable[int] = (),
    ) -> None:
        Type.__init__(self)
        object.__setattr__(self, "contained_types", tuple(type_parameters))
        object.__setattr__(self, "name", name)
        object.__setattr__(self, "int_parameters", tuple(int_parameters))

    @property
    def type_parameters(self) -> tuple[Type, ...]:
        return self.contained_types


# Properties of target extension types, from LLVM's `getTargetTypeInfo()`
# in lib/IR/Type.cpp; an unknown name has none of them.
TARGET_HAS_ZERO_INIT = 1
TARGET_CAN_BE_GLOBAL = 2
TARGET_CAN_BE_LOCAL = 4
TARGET_IS_TOKEN_LIKE = 16
_TARGET_PROPERTIES: dict[str, int] = {
    "spirv.Image": TARGET_CAN_BE_GLOBAL | TARGET_CAN_BE_LOCAL,
    "spirv.SignedImage": TARGET_CAN_BE_GLOBAL | TARGET_CAN_BE_LOCAL,
    "spirv.Type": TARGET_CAN_BE_GLOBAL | TARGET_CAN_BE_LOCAL,
    "spirv.IntegralConstant": 0,
    "spirv.Literal": 0,
    "spirv.Padding": TARGET_CAN_BE_GLOBAL,
    "aarch64.svcount": TARGET_HAS_ZERO_INIT | TARGET_CAN_BE_LOCAL,
    "riscv.vector.tuple": TARGET_HAS_ZERO_INIT | TARGET_CAN_BE_LOCAL,
    "dx.Padding": TARGET_CAN_BE_GLOBAL,
    "amdgcn.named.barrier": TARGET_CAN_BE_GLOBAL,
    "amdgpu.stridemark": TARGET_IS_TOKEN_LIKE,
    "wasm.funcref": TARGET_HAS_ZERO_INIT | TARGET_CAN_BE_GLOBAL | TARGET_CAN_BE_LOCAL,
    "wasm.externref": TARGET_HAS_ZERO_INIT | TARGET_CAN_BE_GLOBAL | TARGET_CAN_BE_LOCAL,
}
_TARGET_PREFIX_PROPERTIES: tuple[tuple[str, int], ...] = (
    ("spirv.", TARGET_HAS_ZERO_INIT | TARGET_CAN_BE_GLOBAL | TARGET_CAN_BE_LOCAL),
    ("dx.", TARGET_CAN_BE_GLOBAL | TARGET_CAN_BE_LOCAL | TARGET_IS_TOKEN_LIKE),
)


def target_type_properties(type: TargetExtType) -> int:
    """The `TARGET_*` properties of a target extension type."""
    properties = _TARGET_PROPERTIES.get(type.name)
    if properties is not None:
        return properties
    for prefix, properties in _TARGET_PREFIX_PROPERTIES:
        if type.name.startswith(prefix):
            return properties
    return 0


def contains_non_global_target_type(type: Type) -> bool:
    """Whether `type` is, or holds in an array or struct, a target extension
    type that cannot be the type of a global variable."""
    if isinstance(type, TargetExtType):
        return not target_type_properties(type) & TARGET_CAN_BE_GLOBAL
    if isinstance(type, (ArrayType, StructType)):
        return any(contains_non_global_target_type(t) for t in type.contained_types)
    return False


def make_basic_type(name: str, _size_bytes: int | None) -> Type:
    def size_bytes(_self: object) -> int | None:
        return _size_bytes

    type_class: type[Type] = type(name, (Type,), {"size_bytes": size_bytes})
    result = type_class()
    return result


typ_half = make_basic_type("half", 2)
typ_bfloat = make_basic_type("bfloat", 2)
typ_float = make_basic_type("float", 4)
typ_double = make_basic_type("double", 8)
typ_x86_fp80 = make_basic_type("x86_fp80", 16)
typ_fp128 = make_basic_type("fp128", 16)
typ_ppc_fp128 = make_basic_type("ppc_fp128", 16)
typ_void = make_basic_type("void", None)
typ_label = make_basic_type("label", None)
typ_metadata = make_basic_type("metadata", None)
typ_token = make_basic_type("token", None)
typ_x86_amx = make_basic_type("x86_amx", None)

typ_i1 = IntegerType(1)

FLOATING_POINT_TYPES = frozenset(
    (
        typ_half,
        typ_bfloat,
        typ_float,
        typ_double,
        typ_x86_fp80,
        typ_fp128,
        typ_ppc_fp128,
    )
)


def is_floating_point_type(type: Type) -> bool:
    return type in FLOATING_POINT_TYPES


def supports_fast_math_flags(type: Type) -> bool:
    """Whether a phi, select or call of this type may carry fast-math flags:
    a floating point type or a vector of one, or a literal struct or (nested)
    array made of nothing but one such type."""
    if isinstance(type, StructType):
        element_types = type.element_types
        if (
            isinstance(type, IdentifiedStructType)
            or not element_types
            or any(element != element_types[0] for element in element_types)
        ):
            return False
        type = element_types[0]
    else:
        while isinstance(type, ArrayType):
            type = type.element_type
    if isinstance(type, VectorType):
        type = type.element_type
    return is_floating_point_type(type)


def is_first_class_type(type: Type) -> bool:
    """Whether values of `type` exist: everything but functions, void and
    opaque structs."""
    if isinstance(type, FunctionType) or type is typ_void:
        return False
    return not (isinstance(type, StructType) and type.opaque)


def is_valid_element_type(type: Type) -> bool:
    """Whether `type` may be an array or struct member, or sit in memory."""
    if isinstance(type, FunctionType):
        return False
    return type not in (typ_void, typ_label, typ_metadata, typ_token, typ_x86_amx)


def is_scalable_type(type: Type, _visiting: frozenset[Type] = frozenset()) -> bool:
    """Whether `type` is a scalable vector or holds one, as LLVM's
    `Type::isScalableTy()` says; target extension types are not looked at."""
    if isinstance(type, VectorType):
        return type.scalable
    if not isinstance(type, (ArrayType, StructType)) or type in _visiting:
        return False
    visiting = _visiting | {type}
    return any(is_scalable_type(member, visiting) for member in type.contained_types)


def is_sized_type(
    type: Type,
    _visiting: frozenset[Type] = frozenset(),
    *,
    scalable_is_sized: bool = False,
) -> bool:
    """Whether `type` has a size. That of a scalable vector is only known when
    the program runs, which is enough for an alloca or a getelementptr
    (`scalable_is_sized`) but not for a global."""
    if not is_valid_element_type(type):
        return False
    if isinstance(type, (PointerType, TargetExtType)):
        return True
    if isinstance(type, VectorType):
        return scalable_is_sized or not type.scalable
    if isinstance(type, StructType) and type.opaque:
        return False
    if type in _visiting:
        # A struct containing itself by value has no finite size.
        return False
    visiting = _visiting | {type}
    return all(
        is_sized_type(member, visiting, scalable_is_sized=scalable_is_sized)
        for member in type.contained_types
    )
