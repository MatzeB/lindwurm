"""LLVM type layout, independent of instruction selection and frame layout.

Construct a DataLayout from a module's `target datalayout` string. Omitted
specifications use LLVM's defaults, not those of the host or target triple.
Sizes, alignments and field offsets are in bytes unless explicitly named bits.

See https://llvm.org/docs/LangRef.html#data-layout and LLVM's DataLayout.cpp.
Fixed layouts are supported; scalable and target extension types raise
LayoutError rather than returning a guessed size. No type layouts are cached:
identified structs can acquire their bodies after the DataLayout is created.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from llvm_ir.identity import IdentityKey, identity_key

from .float_format import float_type_bits
from .types import (
    ArrayType,
    ByteType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
    is_floating_point_type,
)


class LayoutError(ValueError):
    """An invalid layout specification or a type without a supported layout."""


@dataclass(slots=True, frozen=True)
class StructLayout:
    """Field placement, including inter-field and natural trailing padding.

    `alignment` is the maximum field alignment (one for packed/empty structs).
    An aggregate ABI alignment override can increase `abi_alignment(type)` and
    `alloc_size(type)` without changing these field offsets or `size_bytes`.
    """

    size_bytes: int
    alignment: int
    field_offsets: tuple[int, ...]


@dataclass(slots=True, frozen=True)
class _PointerLayout:
    size_bits: int
    abi_alignment: int
    index_bits: int


def _number(text: str, *, bits: int = 24, allow_zero: bool = False) -> int:
    if not text.isascii() or not text.isdecimal():
        raise LayoutError(f"Expected an unsigned integer, got {text!r}")
    value = int(text)
    if value >= 1 << bits or (value == 0 and not allow_zero):
        raise LayoutError(f"Value out of range: {text!r}")
    return value


def _alignment(text: str, *, allow_zero: bool = False) -> int:
    bits = _number(text, bits=16, allow_zero=allow_zero)
    if bits == 0:
        return 1
    if bits < 8 or bits & (bits - 1):
        raise LayoutError("Alignment must be a power of two times eight bits")
    return bits // 8


def _alignments(fields: list[str], *, aggregate: bool = False) -> int:
    """Validate ABI/preferred alignment fields, retaining the ABI alignment."""
    if not 1 <= len(fields) <= 2:
        raise LayoutError("Expected ABI alignment and optional preferred alignment")
    abi = _alignment(fields[0], allow_zero=aggregate)
    preferred = _alignment(fields[1]) if len(fields) == 2 else abi
    if preferred < abi:
        raise LayoutError("Preferred alignment is less than ABI alignment")
    return abi


def _align_up(size: int, alignment: int) -> int:
    return (size + alignment - 1) & -alignment


@dataclass(slots=True, frozen=True)
class DataLayout:
    """A snapshot of a module's layout specification.

    Layout-independent specifications (mangling, native integer widths,
    function-pointer alignment) are validated but do not affect the type
    queries here; non-integral address spaces are only recorded. Unknown
    specifications are rejected.

    Immutable once parsed: only parsing sets the fields. The tables are left
    out of the hash; the specification determines them.
    """

    specification: bytes | str = b""
    little_endian: bool = field(init=False, default=True)
    stack_alignment: int | None = field(init=False, default=None)
    program_address_space: int = field(init=False, default=0)
    globals_address_space: int = field(init=False, default=0)
    alloca_address_space: int = field(init=False, default=0)
    # Address spaces whose pointers have no fixed integer value (`ni:`).
    non_integral_address_spaces: frozenset[int] = field(init=False, default=frozenset())
    _integers: dict[int, int] = field(
        init=False, hash=False, default_factory=lambda: {8: 1, 16: 2, 32: 4, 64: 4}
    )
    _floats: dict[int, int] = field(
        init=False,
        hash=False,
        default_factory=lambda: {16: 2, 32: 4, 64: 8, 128: 16},
    )
    _vectors: dict[int, int] = field(init=False, hash=False, default_factory=dict)
    _pointers: dict[int, _PointerLayout] = field(
        init=False, hash=False, default_factory=lambda: {0: _PointerLayout(64, 8, 64)}
    )
    _aggregate_alignment: int = field(init=False, default=1)
    _vectors_element_aligned: bool = field(init=False, default=False)
    # The layouts asked for so far: a struct of large nested structs, such as
    # CPython's `_PyRuntimeState`, takes thousands of steps to lay out and is
    # asked about for every address computed into it. A struct gets its body
    # once, and an opaque one has no layout to remember.
    _structs: dict[IdentityKey[StructType], StructLayout] = field(
        init=False, hash=False, compare=False, repr=False, default_factory=dict
    )

    def __post_init__(self) -> None:
        specification = self.specification
        if isinstance(specification, bytes):
            try:
                specification = specification.decode("ascii")
            except UnicodeDecodeError as error:
                raise LayoutError("Data layout must be ASCII") from error
        if not specification:
            return
        for component in specification.split("-"):
            try:
                self._parse_component(component)
            except LayoutError as error:
                raise LayoutError(
                    f"Invalid data layout {component!r}: {error}"
                ) from error

    @property
    def specification_bytes(self) -> bytes:
        """The original specification in LLVM's byte-string representation."""
        text = self.specification
        return text.encode("ascii") if isinstance(text, str) else text

    def _set(self, name: str, value: object) -> None:
        """Parsing sets a field of the otherwise frozen layout."""
        object.__setattr__(self, name, value)

    def _parse_component(self, component: str) -> None:
        if not component:
            raise LayoutError("Empty specification")
        if component in ("e", "E"):
            self._set("little_endian", component == "e")
            return
        if component == "ve":
            self._set("_vectors_element_aligned", True)
            return
        kind, rest = component[0], component[1:]
        if kind in "ifv":
            fields = rest.split(":")
            width = _number(fields[0])
            alignment = _alignments(fields[1:])
            if kind == "i" and width == 8 and alignment != 1:
                raise LayoutError("i8 must have byte alignment")
            table = {"i": self._integers, "f": self._floats, "v": self._vectors}[kind]
            table[width] = alignment
        elif kind == "a":
            fields = rest.split(":")
            if fields[0] and _number(fields[0], allow_zero=True) != 0:
                raise LayoutError("Aggregate size must be absent or zero")
            self._set("_aggregate_alignment", _alignments(fields[1:], aggregate=True))
        elif kind == "p":
            fields = rest.split(":")
            if not 3 <= len(fields) <= 5:
                raise LayoutError("Expected p[AS]:size:abi[:preferred[:index]]")
            # Pointer flags and named address spaces need additional modeling.
            address_space = _number(fields[0], allow_zero=True) if fields[0] else 0
            size = _number(fields[1])
            alignment = _alignments(fields[2:4])
            index = _number(fields[4]) if len(fields) == 5 else size
            if index > size:
                raise LayoutError("Pointer index width exceeds pointer size")
            self._pointers[address_space] = _PointerLayout(size, alignment, index)
        elif kind == "S":
            self._set("stack_alignment", _alignment(rest))
        elif kind in "PGA":
            address_space = _number(rest, allow_zero=True)
            if kind == "P":
                self._set("program_address_space", address_space)
            elif kind == "G":
                self._set("globals_address_space", address_space)
            else:
                self._set("alloca_address_space", address_space)
        elif component.startswith("ni:"):
            self._set(
                "non_integral_address_spaces",
                self.non_integral_address_spaces
                | {
                    _number(address_space) for address_space in component[3:].split(":")
                },
            )
        elif kind == "n":
            for width in rest.split(":"):
                _number(width)
        elif kind == "F" and rest[:1] in ("i", "n"):
            _alignment(rest[1:])
        elif kind == "m" and rest in (":e", ":l", ":m", ":o", ":x", ":w", ":a"):
            pass
        elif kind == "s":
            # LLVM ignores this obsolete stack-object alignment specification.
            pass
        else:
            raise LayoutError("Unknown or unsupported specification")

    def _pointer_layout(self, address_space: int) -> _PointerLayout:
        if not 0 <= address_space < 1 << 24:
            raise LayoutError("Pointer address space must be a 24-bit integer")
        return self._pointers.get(address_space, self._pointers[0])

    def pointer_size_bits(self, address_space: int = 0) -> int:
        """Width of the pointer representation, which may exceed address width."""
        return self._pointer_layout(address_space).size_bits

    def index_size_bits(self, address_space: int = 0) -> int:
        """Width used for GEP address calculations in this address space."""
        return self._pointer_layout(address_space).index_bits

    def size_in_bits(self, type: Type) -> int:
        """Bits the value occupies, without padding: 1 for `i1`."""
        bits, _alignment = self._type_layout(type, frozenset())
        return bits

    def store_size(self, type: Type) -> int:
        """Bytes a store may overwrite, including padding inside aggregates."""
        bits, _alignment = self._type_layout(type, frozenset())
        return (bits + 7) // 8

    def alloc_size(self, type: Type) -> int:
        """Stride between objects, including trailing ABI alignment padding."""
        bits, alignment = self._type_layout(type, frozenset())
        return _align_up((bits + 7) // 8, alignment)

    def abi_alignment(self, type: Type) -> int:
        """Minimum ABI alignment in bytes, independent of explicit alloca align."""
        _bits, alignment = self._type_layout(type, frozenset())
        return alignment

    def struct_layout(self, type: StructType) -> StructLayout:
        """Offsets of every field, natural struct alignment and padded size."""
        return self._struct_layout(type, frozenset())

    def _type_layout(
        self, type: Type, visiting: frozenset[IdentityKey[StructType]]
    ) -> tuple[int, int]:
        """Bit size and ABI byte alignment; never use the legacy size_bytes()."""
        if isinstance(type, (IntegerType, ByteType)):
            if type.bits <= 0:
                raise LayoutError("Type bit width must be positive")
            width = min(
                (width for width in self._integers if width >= type.bits),
                default=max(self._integers),
            )
            return type.bits, self._integers[width]
        if isinstance(type, PointerType):
            pointer = self._pointer_layout(type.address_space_id)
            return pointer.size_bits, pointer.abi_alignment
        if is_floating_point_type(type):
            bits = float_type_bits(type)
            return bits, self._floats.get(bits, 1 << ((bits + 7) // 8 - 1).bit_length())
        if isinstance(type, ArrayType):
            if type.num_elements < 0:
                raise LayoutError("Array element count must be non-negative")
            bits, alignment = self._type_layout(type.element_type, visiting)
            stride = _align_up((bits + 7) // 8, alignment)
            return type.num_elements * stride * 8, alignment
        if isinstance(type, VectorType):
            if type.scalable:
                raise LayoutError("Scalable vectors have no supported fixed layout")
            if type.num_elements <= 0:
                raise LayoutError("Vector element count must be positive")
            element = type.element_type
            if not (
                isinstance(element, (IntegerType, ByteType, PointerType))
                or is_floating_point_type(element)
            ):
                raise LayoutError("Unsupported vector element type")
            bits, element_alignment = self._type_layout(element, visiting)
            bits *= type.num_elements
            natural = 1 << ((bits + 7) // 8 - 1).bit_length()
            fallback = element_alignment if self._vectors_element_aligned else natural
            return bits, self._vectors.get(bits, fallback)
        if isinstance(type, StructType):
            layout = self._struct_layout(type, visiting)
            alignment = (
                1 if type.packed else max(layout.alignment, self._aggregate_alignment)
            )
            return layout.size_bytes * 8, alignment
        raise LayoutError(f"No supported fixed layout for {type.__class__.__name__}")

    def _struct_layout(
        self, type: StructType, visiting: frozenset[IdentityKey[StructType]]
    ) -> StructLayout:
        if type.opaque:
            raise LayoutError("Opaque struct has no layout")
        key = identity_key(type)
        known = self._structs.get(key)
        if known is not None:
            return known
        if key in visiting:
            raise LayoutError("Recursive by-value struct has no finite layout")
        visiting = visiting | {key}
        offsets: list[int] = []
        size = 0
        alignment = 1
        for element in type.element_types:
            bits, element_alignment = self._type_layout(element, visiting)
            field_alignment = 1 if type.packed else element_alignment
            alignment = max(alignment, field_alignment)
            size = _align_up(size, field_alignment)
            offsets.append(size)
            # Packed structs remove inter-field padding, not padding within the
            # field's allocation (e.g. i24 still occupies four bytes).
            size += _align_up((bits + 7) // 8, element_alignment)
        layout = StructLayout(_align_up(size, alignment), alignment, tuple(offsets))
        self._structs[key] = layout
        return layout
