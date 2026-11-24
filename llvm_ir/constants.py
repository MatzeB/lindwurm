from __future__ import annotations

from dataclasses import dataclass
from enum import Enum
from typing import ClassVar

from .types import IntegerType, PointerType, Type
from .values import User, Value


class Constant(User):
    pass


class ConstantData(Constant):
    pass


@dataclass(slots=True)
class ConstantInt(ConstantData):
    """An integer of its type's width, as the signed value of that width
    (`i8 255` is -1), except that `i1 true` is 1 (doc/llvm_constants.md)."""

    value: int

    __eq__ = object.__eq__
    __hash__ = object.__hash__

    def is_all_ones(self) -> bool:
        """Whether every bit is set, as LLVM's `isAllOnes()`: -1, and `true`
        for `i1`, which holds 1."""
        typ = self.type
        return self.value == -1 or (
            self.value == 1 and isinstance(typ, IntegerType) and typ.bits == 1
        )


@dataclass(slots=True)
class ConstantByte(ConstantData):
    """A constant of a `bN` byte type."""

    value: int

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class ConstantFP(ConstantData):
    """A floating point constant, as the encoding of its value in the format of
    its own type. See `llvm_ir.float_format` for what the bits mean."""

    bits: int

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class ConstantPointerNull(ConstantData):
    """The null pointer. Its type is all there is to it."""

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class ConstantAggregateZero(ConstantData):
    """`zeroinitializer` of an array, struct or vector type."""

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class ConstantTargetNone(ConstantData):
    """`zeroinitializer` of a target extension type."""

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class ConstantTokenNone(ConstantData):
    """`none`, the only constant of type `token`."""

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class UndefValue(ConstantData):
    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class PoisonValue(UndefValue):
    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class ConstantDataSequential(ConstantData):
    data_elements: bytes

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class ConstantDataArray(ConstantDataSequential):
    """An array of `i8` (or `b8`) spelled as a string: `c"..."`."""


class ConstantAggregate(Constant):
    """A constant built from other constants, its operands, one per element."""


class ConstantArray(ConstantAggregate):
    pass


class ConstantStruct(ConstantAggregate):
    pass


class ConstantVector(ConstantAggregate):
    pass


@dataclass(slots=True)
class ConstantSplat(Constant):
    """`splat (T v)` of a scalable vector type, whose element count is unknown.
    A fixed vector splat is an ordinary `ConstantVector`."""

    OP_value: ClassVar[int] = 0

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class ConstantExprOpcode(Enum):
    """The operations still allowed in a constant expression. The value is the
    keyword."""

    TRUNC = "trunc"
    BITCAST = "bitcast"
    ADDRSPACECAST = "addrspacecast"
    INTTOPTR = "inttoptr"
    PTRTOINT = "ptrtoint"
    PTRTOADDR = "ptrtoaddr"
    ADD = "add"
    SUB = "sub"
    XOR = "xor"
    GETELEMENTPTR = "getelementptr"
    EXTRACTELEMENT = "extractelement"
    INSERTELEMENT = "insertelement"
    SHUFFLEVECTOR = "shufflevector"


CAST_OPCODES = frozenset(
    (
        ConstantExprOpcode.TRUNC,
        ConstantExprOpcode.BITCAST,
        ConstantExprOpcode.ADDRSPACECAST,
        ConstantExprOpcode.INTTOPTR,
        ConstantExprOpcode.PTRTOINT,
        ConstantExprOpcode.PTRTOADDR,
    )
)
BINARY_OPCODES = frozenset(
    (ConstantExprOpcode.ADD, ConstantExprOpcode.SUB, ConstantExprOpcode.XOR)
)


@dataclass(slots=True)
class ConstantExpr(Constant):
    """An operation on constants that is itself a constant, such as the
    address of an array element. A cast converts operand 0 to `type`."""

    opcode: ConstantExprOpcode
    # `add` and `sub` only.
    nuw: bool = False
    nsw: bool = False

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class GetElementPtrConstantExpr(ConstantExpr):
    """`getelementptr` as a constant: operand 0 is the base pointer, the rest
    are the indices."""

    source_element_type: Type | None = None
    inbounds: bool = False
    nusw: bool = False
    # `inrange(start, end)`: the byte range around the result that may be
    # accessed through it.
    in_range: tuple[int, int] | None = None

    OP_base: ClassVar[int] = 0

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class PtrAddConstantExpr(ConstantExpr):
    """Prepared constant byte GEP, printed using LLVM's GEP syntax."""

    def __init__(self, base: Value, offset: ConstantInt) -> None:
        assert isinstance(base.type, PointerType)
        assert isinstance(offset.type, IntegerType)
        ConstantExpr.__init__(
            self,
            type=base.type,
            operands=[base, offset],
            opcode=ConstantExprOpcode.GETELEMENTPTR,
        )


class BlockAddress(Constant):
    """`blockaddress(@function, %block)`. The block is a `BasicBlock` of the
    function, or a `BlockLabel` where the module only declares it."""

    OP_function: ClassVar[int] = 0
    OP_block: ClassVar[int] = 1


@dataclass(slots=True)
class BlockLabel(Value):
    """A block that a `blockaddress` names in a function whose body is not
    in the module: the module's data beside MIR (doc/mir_self_contained.md).
    `label` is the block's name as it is written behind `%`."""

    label: str

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class DSOLocalEquivalent(Constant):
    """`dso_local_equivalent @function`: a function that may be called in its
    place without going through the PLT."""

    OP_global: ClassVar[int] = 0


class NoCFIValue(Constant):
    """`no_cfi @function`: the function's address, exempt from CFI checks."""

    OP_global: ClassVar[int] = 0


@dataclass(slots=True)
class ConstantPtrAuth(Constant):
    """`ptrauth (ptr, key, discriminator, address discriminator,
    deactivation symbol)`: a signed pointer."""

    OP_pointer: ClassVar[int] = 0
    OP_key: ClassVar[int] = 1
    OP_discriminator: ClassVar[int] = 2
    OP_address_discriminator: ClassVar[int] = 3
    OP_deactivation_symbol: ClassVar[int] = 4

    __eq__ = object.__eq__
    __hash__ = object.__hash__
