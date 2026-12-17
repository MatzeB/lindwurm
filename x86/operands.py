"""The operands of x86 MIR instructions and how to add them.

The kinds of operand besides registers and states, which the generated
instruction definitions name: immediates, condition codes (`CCODE`),
addresses with their `AddressProperties` and relocations, branch and call
targets. The `add_*` helpers add operands and results with the register
constraints x86 uses: 8, 16 and 32-bit registers as subregisters of 64-bit
ones, scalar floating point in XMM registers."""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass, fields, is_dataclass
from enum import Enum
from typing import Protocol, cast

from ir.ir import (
    INVALID_BLOCK,
    OpOperand,
    Value,
)
from isel.isel import (
    make_operand_constraint,
    make_result_constraint,
)
from mir.jump_table import MIJumpTable
from mir.mifunction import MIFunction
from mir.mioperation import (
    AntiDependencyState,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperation,
    OperandConstraintType,
    ReadRegister,
    ReadState,
    RegisterClassOperand,
    RegisterClassResult,
    ResultConstraintType,
    WriteRegister,
    WriteState,
    add_mi_operand,
    operand_constraints,
    remapped_operand_index,
)
from mir.mistack import StackObject, frame_setup
from mir.mistate import type_state
from mir.registers import RegisterClass
from mir.symbol import SymbolName

from .gen.registers import (
    CLS_FR32,
    CLS_FR32X,
    CLS_FR64,
    CLS_FR64X,
    CLS_GR8,
    CLS_GR8_NOREX,
    CLS_GR16,
    CLS_GR32,
    CLS_GR32_NOREX,
    CLS_GR64,
    CLS_GR64_ABCD,
    CLS_GR64_NOREX,
    CLS_VR128,
    CLS_VR128X,
    CLS_VR256,
    CLS_VR256X,
    CLS_VR512,
    X86SubReg,
)


class RelocationType(Enum):
    ABSOLUTE = 0
    RIPREL = 1
    GOTPCREL = 2
    STACK_ADDRESS = 3
    PLT = 4
    # Thread-local storage (doc/x86_isel.md): the offset of a variable from
    # the thread pointer (local exec) or from its module's block (local
    # dynamic), both absolute 32-bit values; and RIP-relative references to
    # the GOT entry holding the thread pointer offset (initial exec), to the
    # GOT pair `__tls_get_addr` takes (general and local dynamic), to a
    # Darwin variable's descriptor, and to a variable's TLS descriptor in the
    # GOT (general and local dynamic with `-mtls-dialect=gnu2`).
    TPOFF = 5
    DTPOFF = 6
    GOTTPOFF = 7
    TLSGD = 8
    TLSLD = 9
    TLVP = 10
    TLSDESC = 11


class Segment(Enum):
    """A segment override: `%fs:` addresses relative to the thread pointer,
    and each of them for pointers in the address spaces that name one
    (`SEGMENT_ADDRESS_SPACES`)."""

    FS = "fs"
    GS = "gs"
    SS = "ss"


# The address spaces whose pointers are offsets from a segment base, as
# LLVM's X86AS: the pointer is the address `%gs:`, `%fs:` or `%ss:` modifies.
SEGMENT_ADDRESS_SPACES = {256: Segment.GS, 257: Segment.FS, 258: Segment.SS}


@dataclass(slots=True, unsafe_hash=True)
class ConstantAddress:
    offset: int
    relocation: RelocationType = RelocationType.ABSOLUTE
    symbol_or_stackaddress: SymbolName | StackObject | MIJumpTable | None = None

    def jump_table_references(self) -> Iterable[MIJumpTable]:
        if isinstance(self.symbol_or_stackaddress, MIJumpTable):
            yield self.symbol_or_stackaddress

    def symbol_references(self, _kind: object = None) -> Iterable[SymbolName]:
        if isinstance(self.symbol_or_stackaddress, str):
            yield self.symbol_or_stackaddress

    def frame_objects(self) -> Iterable[StackObject | None]:
        if isinstance(self.symbol_or_stackaddress, StackObject):
            yield self.symbol_or_stackaddress
        elif self.relocation is RelocationType.STACK_ADDRESS:
            yield None


@dataclass(slots=True, unsafe_hash=True)
class AddressProperties:
    address: ConstantAddress | None = None
    base: int = -1  # operand index or -1
    index: int = -1  # operand index or -1
    scale: int = 0  # po2-scale (aka how much to left-shift "index" value)
    segment: Segment | None = None

    def jump_table_references(self) -> Iterable[MIJumpTable]:
        if self.address is not None:
            yield from self.address.jump_table_references()

    def symbol_references(self, _kind: object = None) -> Iterable[SymbolName]:
        if self.address is not None:
            yield from self.address.symbol_references()

    def frame_objects(self) -> Iterable[StackObject | None]:
        if self.address is not None:
            yield from self.address.frame_objects()

    def operand_indices(self) -> Iterable[int]:
        return (self.base, self.index)

    def base_class(self) -> RegisterClass:
        return CLS_GR64

    def index_class(self) -> RegisterClass:
        return CLS_GR64

    def operand_classes(self) -> Iterable[tuple[int, RegisterClass]]:
        """Base and index are 64-bit registers (`add_address_op()`), the
        index of a VSIB address a vector register."""
        return ((self.base, self.base_class()), (self.index, self.index_class()))

    def remap_operands(self, mapping: Sequence[int | None]) -> None:
        self.base = remapped_operand_index(mapping, self.base)
        self.index = remapped_operand_index(mapping, self.index)


@dataclass(slots=True, unsafe_hash=True)
class NoRexAddress(AddressProperties):
    """The address of an instruction that reads or writes a high-byte
    register (AH, BH, CH, DH), which no instruction with a REX prefix can
    encode: base and index are registers that need none (LLVM's
    `i8mem_NOREX`)."""

    def base_class(self) -> RegisterClass:
        return CLS_GR64_NOREX

    def index_class(self) -> RegisterClass:
        return CLS_GR64_NOREX


@dataclass(slots=True, unsafe_hash=True)
class XMMIndexAddress(AddressProperties):
    """The VSIB address of an AVX2 gather with its indices in an XMM
    register: each lane's address is the base plus that lane's index,
    sign-extended and scaled, plus the displacement."""

    def index_class(self) -> RegisterClass:
        return CLS_VR128


@dataclass(slots=True, unsafe_hash=True)
class YMMIndexAddress(AddressProperties):
    """A VSIB address with its indices in a YMM register."""

    def index_class(self) -> RegisterClass:
        return CLS_VR256


@dataclass(slots=True, unsafe_hash=True)
class EVEXXMMIndexAddress(AddressProperties):
    """A VSIB address with its indices in an EVEX XMM register."""

    def index_class(self) -> RegisterClass:
        return CLS_VR128X


@dataclass(slots=True, unsafe_hash=True)
class EVEXYMMIndexAddress(AddressProperties):
    """A VSIB address with its indices in an EVEX YMM register."""

    def index_class(self) -> RegisterClass:
        return CLS_VR256X


@dataclass(slots=True, unsafe_hash=True)
class ZMMIndexAddress(AddressProperties):
    """A VSIB address with its indices in an EVEX ZMM register."""

    def index_class(self) -> RegisterClass:
        return CLS_VR512


class CCODE(Enum):
    NEGATED = 0x1

    OVERFLOW = 0x0
    BELOW = 0x2
    CARRY = BELOW
    EQUAL = 0x4
    BELOW_EQUAL = 0x6
    SIGN = 0x8
    PARITY = 0xA
    LESS = 0xC
    LESS_EQUAL = 0xE

    NOT_OVERFLOW = NEGATED | OVERFLOW
    ABOVE_EQUAL = NEGATED | BELOW
    NOT_EQUAL = NEGATED | EQUAL
    ABOVE = NEGATED | BELOW_EQUAL
    NOT_SIGN = NEGATED | SIGN
    NOT_PARITY = NEGATED | PARITY
    GREATER_EQUAL = NEGATED | LESS
    GREATER = NEGATED | LESS_EQUAL

    # After `ucomiss`/`ucomisd`, which sets ZF, PF and CF all three for an
    # unordered pair, the relations of floating-point operands, libfirm's
    # scheme. The low four bits are the hardware condition. FLOAT marks a
    # condition on floating-point flags: inverting one for swapped operands
    # has to keep the unordered case where it was, which the integer
    # conditions cannot say. FLOAT_PARITY also needs PF, which no single
    # instruction tests with another flag: a branch on one is two jumps, a
    # byte or a move two instructions and a combination.
    FLOAT = 0x10
    FLOAT_PARITY = 0x20

    FLOAT_UNORDERED_BELOW = FLOAT | BELOW  # CF=1
    FLOAT_UNORDERED_BELOW_EQUAL = FLOAT | BELOW_EQUAL  # ZF=1 or CF=1
    FLOAT_UNORDERED_EQUAL = FLOAT | EQUAL  # ZF=1
    FLOAT_UNORDERED = FLOAT | PARITY  # PF=1
    FLOAT_ABOVE_EQUAL = NEGATED | FLOAT_UNORDERED_BELOW  # CF=0
    FLOAT_ABOVE = NEGATED | FLOAT_UNORDERED_BELOW_EQUAL  # ZF=0 and CF=0
    FLOAT_ORDERED_NOT_EQUAL = NEGATED | FLOAT_UNORDERED_EQUAL  # ZF=0
    FLOAT_ORDERED = NEGATED | FLOAT_UNORDERED  # PF=0

    FLOAT_BELOW = FLOAT_PARITY | FLOAT | BELOW  # PF=0 and CF=1
    FLOAT_BELOW_EQUAL = FLOAT_PARITY | FLOAT | BELOW_EQUAL  # PF=0 and (ZF or CF)
    FLOAT_EQUAL = FLOAT_PARITY | FLOAT | EQUAL  # PF=0 and ZF=1
    FLOAT_UNORDERED_ABOVE_EQUAL = NEGATED | FLOAT_BELOW  # PF=1 or CF=0
    FLOAT_UNORDERED_ABOVE = NEGATED | FLOAT_BELOW_EQUAL  # PF=1 or (ZF=0, CF=0)
    FLOAT_NOT_EQUAL = NEGATED | FLOAT_EQUAL  # PF=1 or ZF=0


def ccode_hardware(ccode: CCODE) -> CCODE:
    """The condition an instruction encodes for `ccode`: for a FLOAT_PARITY
    one, the part besides the parity flag."""
    return CCODE(ccode.value & 0xF)


def ccode_needs_parity(ccode: CCODE) -> bool:
    """Whether `ccode` also tests the parity flag: PF=0 and the hardware
    condition, or negated, PF=1 or it."""
    return bool(ccode.value & CCODE.FLOAT_PARITY.value)


CCODE_ASMNAME: dict[CCODE, str] = {
    CCODE.OVERFLOW: "o",
    CCODE.NOT_OVERFLOW: "no",
    CCODE.SIGN: "s",
    CCODE.NOT_SIGN: "ns",
    CCODE.PARITY: "p",
    CCODE.NOT_PARITY: "np",
    CCODE.EQUAL: "e",
    CCODE.NOT_EQUAL: "ne",
    CCODE.LESS: "l",
    CCODE.LESS_EQUAL: "le",
    CCODE.GREATER: "g",
    CCODE.GREATER_EQUAL: "ge",
    CCODE.BELOW: "b",
    CCODE.BELOW_EQUAL: "be",
    CCODE.ABOVE: "a",
    CCODE.ABOVE_EQUAL: "ae",
}


# The condition that holds for swapped operands: `a < b` is `b > a`. This is
# not the negation, which is `CCODE.NEGATED` toggled.
CCODE_INVERTED: dict[CCODE, CCODE] = {
    CCODE.BELOW: CCODE.ABOVE,
    CCODE.EQUAL: CCODE.EQUAL,
    CCODE.BELOW_EQUAL: CCODE.ABOVE_EQUAL,
    CCODE.LESS: CCODE.GREATER,
    CCODE.LESS_EQUAL: CCODE.GREATER_EQUAL,
    CCODE.ABOVE_EQUAL: CCODE.BELOW_EQUAL,
    CCODE.NOT_EQUAL: CCODE.NOT_EQUAL,
    CCODE.ABOVE: CCODE.BELOW,
    CCODE.GREATER_EQUAL: CCODE.LESS_EQUAL,
    CCODE.GREATER: CCODE.LESS,
    # Unordered stays unordered with the operands swapped.
    CCODE.FLOAT_UNORDERED_BELOW: CCODE.FLOAT_UNORDERED_ABOVE,
    CCODE.FLOAT_UNORDERED_BELOW_EQUAL: CCODE.FLOAT_UNORDERED_ABOVE_EQUAL,
    CCODE.FLOAT_UNORDERED_ABOVE: CCODE.FLOAT_UNORDERED_BELOW,
    CCODE.FLOAT_UNORDERED_ABOVE_EQUAL: CCODE.FLOAT_UNORDERED_BELOW_EQUAL,
    CCODE.FLOAT_BELOW: CCODE.FLOAT_ABOVE,
    CCODE.FLOAT_BELOW_EQUAL: CCODE.FLOAT_ABOVE_EQUAL,
    CCODE.FLOAT_ABOVE: CCODE.FLOAT_BELOW,
    CCODE.FLOAT_ABOVE_EQUAL: CCODE.FLOAT_BELOW_EQUAL,
    CCODE.FLOAT_EQUAL: CCODE.FLOAT_EQUAL,
    CCODE.FLOAT_NOT_EQUAL: CCODE.FLOAT_NOT_EQUAL,
    CCODE.FLOAT_UNORDERED_EQUAL: CCODE.FLOAT_UNORDERED_EQUAL,
    CCODE.FLOAT_ORDERED_NOT_EQUAL: CCODE.FLOAT_ORDERED_NOT_EQUAL,
    CCODE.FLOAT_UNORDERED: CCODE.FLOAT_UNORDERED,
    CCODE.FLOAT_ORDERED: CCODE.FLOAT_ORDERED,
}


@dataclass(slots=True, frozen=True)
class ImmediateOperand(MIOperandSpec):
    """An immediate field of `size` bits, whose property is a number or the
    address of a symbol. With `rounding` it is the rounding mode in the EVEX
    prefix instead, always a number."""

    size: int
    rounding: bool = False


@dataclass(slots=True, frozen=True)
class CCodeOperand(MIOperandSpec):
    pass


@dataclass(slots=True, frozen=True)
class AddressOperand(MIOperandSpec):
    size: int


@dataclass(slots=True, frozen=True)
class BranchTargetOperand(MIOperandSpec):
    """Encoding of the target selected by the opcode's `control_flow`."""

    size: int


@dataclass(slots=True, frozen=True)
class CallTargetOperand(MIOperandSpec):
    pass


# LLVM's scalar FP classes use the same whole XMM registers as vector values.
_SCALAR_XMM_CLASSES = {
    CLS_FR32: CLS_VR128,
    CLS_FR64: CLS_VR128,
    CLS_FR32X: CLS_VR128X,
    CLS_FR64X: CLS_VR128X,
}


def adjust_register_operand(type: OperandConstraintType) -> None:
    if isinstance(type, RegisterClassOperand):
        register_class = type.register_class
        if (xmm_class := _SCALAR_XMM_CLASSES.get(register_class)) is not None:
            type.register_class = xmm_class
        elif register_class is CLS_GR32:
            type.register_class = CLS_GR64
            type.subregister_index = X86SubReg.sub_32bit
        elif register_class is CLS_GR16:
            type.register_class = CLS_GR64
            type.subregister_index = X86SubReg.sub_16bit
        elif register_class is CLS_GR8:
            type.register_class = CLS_GR64
            type.subregister_index = X86SubReg.sub_8bit
        return

    if isinstance(type, FixedRegisterOperand):
        register32 = type.expected_register
        if register32 not in CLS_GR32:
            return
        for register64 in CLS_GR64:
            if register32 in register64.sub_registers.values():
                type.expected_register = register64
                type.subregister_index = X86SubReg.sub_32bit
        return


def add_reg_op(
    operation: MIOperation,
    operand_spec: MIOperandSpec,
    value: Value,
) -> OpOperand:
    assert isinstance(operand_spec, ReadRegister)
    assert operand_spec.operand_index == len(operation.operands)
    type = make_operand_constraint(operand_spec.constraint)
    adjust_register_operand(type)
    operand = add_mi_operand(operation, type)
    operand.set(value)

    return operand


def add_high_byte_op(
    operation: MIOperation,
    operand_spec: MIOperandSpec,
    value: Value,
) -> OpOperand:
    """Read bits 8 to 15 of `value` as the GR8_NOREX operand of a NOREX
    instruction: AH, BH, CH or DH, which only RAX, RBX, RCX and RDX have."""
    assert isinstance(operand_spec, ReadRegister)
    assert operand_spec.constraint is CLS_GR8_NOREX
    assert operand_spec.operand_index == len(operation.operands)
    constraint = RegisterClassOperand(CLS_GR64_ABCD)
    constraint.subregister_index = X86SubReg.sub_8bit_hi
    operand = add_mi_operand(operation, constraint)
    operand.set(value)
    return operand


def add_reg_res_direct(
    operation: MIOperation,
    constraint: ResultConstraintType,
    tied_to: int | None = None,
) -> Value:
    if isinstance(constraint, RegisterClassResult):
        if (
            xmm_class := _SCALAR_XMM_CLASSES.get(constraint.register_class)
        ) is not None:
            constraint.register_class = xmm_class
        elif constraint.register_class in (CLS_GR8, CLS_GR16):
            constraint.subregister_index = (
                X86SubReg.sub_8bit
                if constraint.register_class is CLS_GR8
                else X86SubReg.sub_16bit
            )
            constraint.register_class = CLS_GR64
    if isinstance(constraint, RegisterClassResult) and constraint.register_class in (
        CLS_GR32,
        CLS_GR32_NOREX,
    ):
        constraint.register_class = (
            CLS_GR64 if constraint.register_class is CLS_GR32 else CLS_GR64_NOREX
        )
        constraint.subregister_index = X86SubReg.sub_32bit
    elif (
        isinstance(constraint, FixedRegisterResult) and constraint.register in CLS_GR32
    ):
        register32 = constraint.register
        for register64 in CLS_GR64:
            if register32 in register64.sub_registers.values():
                constraint.register = register64
                constraint.subregister_index = X86SubReg.sub_32bit
                break

    result = operation.add_result(constraint)
    if tied_to is not None:
        constraints = operand_constraints(operation)
        operand_constraint = constraints[tied_to]
        assert isinstance(operand_constraint, RegisterClassOperand)
        operand_constraint.tied_to = result.number
        assert isinstance(constraint, RegisterClassResult)
        constraint.tied_to = tied_to
    return result


def add_reg_res(operation: MIOperation, operand_spec: MIOperandSpec) -> Value:
    assert isinstance(operand_spec, WriteRegister)
    assert operand_spec.result_index == len(operation.results)
    constraint = make_result_constraint(operand_spec.constraint)
    if operand_spec.early_clobber:
        constraint.early_clobber = True
    tied_to = operand_spec.tied_to
    return add_reg_res_direct(operation, constraint, tied_to)


def add_state_res(operation: MIOperation, operand_spec: MIOperandSpec) -> Value:
    if isinstance(operand_spec, WriteState):
        assert operand_spec.result_index == len(operation.results)
        type = type_state
    elif isinstance(operand_spec, AntiDependencyState):
        assert operand_spec.result_index == len(operation.results)
        # type = type_anti_dependency
        # for now...
        type = type_state
    else:
        raise Exception("invalid operand spec type")
    return operation.add_result(type)


def add_address_op(
    operation: MIOperation,
    operand_spec: MIOperandSpec,
    address: ConstantAddress | None,
    base: Value | None,
    index: Value | None,
    scale: int,
    segment: Segment | None = None,
) -> None:
    assert isinstance(operand_spec, AddressOperand)
    operation_properties = operation.properties
    spec_name = operand_spec.name
    assert spec_name is not None
    properties = getattr(operation_properties, spec_name)
    assert isinstance(properties, AddressProperties)
    properties.address = address
    properties.scale = scale
    properties.segment = segment
    if base is not None:
        constraint = RegisterClassOperand(properties.base_class())
        operand = add_mi_operand(operation, constraint)
        properties.base = operand.number
        operand.set(base)
    if index is not None:
        constraint = RegisterClassOperand(properties.index_class())
        operand = add_mi_operand(operation, constraint)
        properties.index = operand.number
        operand.set(index)
    if address is not None and address.relocation is RelocationType.STACK_ADDRESS:
        # Selection's direct stack accesses (including LEA) require setup.
        # Allocator spill/reload operations are detached here; their main
        # state operand already names the frame-ready state.
        block = operation.block
        if block is not INVALID_BLOCK:
            function = block.parent
            assert isinstance(function, MIFunction)
            add_mi_operand(operation, type_state, frame_setup(function))


def add_state_op(
    operation: MIOperation,
    operand_spec: MIOperandSpec,
    value: Value,
) -> OpOperand:
    assert isinstance(operand_spec, ReadState)
    assert operand_spec.operand_index == len(operation.operands)

    operand = add_mi_operand(operation, type_state)
    operand.set(value)
    return operand


# Typed views of fields shared by generated instruction property classes.
# Use after opcode/spec dispatch has established the field contract; the MIR
# verifier checks each operation against its opcode's concrete properties type.


class ConditionProperties(Protocol):
    cond: CCODE


class SelectHintProperties(Protocol):
    """What a conditional move keeps of the select it comes from, for the
    branch cmov conversion may make of it: the probabilities of the move
    taking its second source (the select's true value) and keeping its
    first, and whether they are the select's own `!prof` weights. They
    follow the sources, not the condition: negating the condition and
    swapping the sources swaps them. `unpredictable` is the select's
    `!unpredictable`: its condition follows no pattern a predictor learns,
    so the move stays one. Fields marked `hint` in the generated
    properties (x86/llvmtables/make_instruction_defs.py)."""

    probabilities: tuple[int, ...] | None
    profiled: bool
    unpredictable: bool


def select_hints(properties: object) -> SelectHintProperties | None:
    """`properties` as select hints, for an opcode whose properties have
    them; else None."""
    if not is_dataclass(properties) or not any(
        field.metadata.get("hint") for field in fields(properties)
    ):
        return None
    return cast(SelectHintProperties, properties)


def immediate_number(value: int | ConstantAddress) -> int | None:
    """The number an immediate is, or None for a symbol's address, whose value
    only the linker knows: a reader that computes with an immediate has to
    decide what to do without one."""
    return value if isinstance(value, int) else None


class ImmediateSourceProperties(Protocol):
    src: int | ConstantAddress


class ImmediateSource2Properties(Protocol):
    src2: int | ConstantAddress


class MemorySourceProperties(Protocol):
    src: AddressProperties


class MemorySource1Properties(Protocol):
    src1: AddressProperties


class MemoryDestinationProperties(Protocol):
    dst: AddressProperties


class DirectCallProperties(Protocol):
    dst: ConstantAddress
