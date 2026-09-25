from __future__ import annotations

from collections import defaultdict
from dataclasses import dataclass

from target.registers import Register, RegisterClass


@dataclass(frozen=True, slots=True)
class Attribute:
    name: str


@dataclass(slots=True, frozen=True)
class OperandInfo:
    pass


@dataclass(frozen=True, slots=True)
class RegisterOperandInfo(OperandInfo):
    register_class: RegisterClass | None
    writes: bool
    fixed_register: Register | None


@dataclass(frozen=True, slots=True)
class SameRegisterOperandInfo(OperandInfo):
    other_idx: int
    writes: bool


@dataclass(frozen=True, slots=True)
class AddressOperandInfo(OperandInfo):
    name: str
    target_size_bits: int | None
    addr_size_bits: int


@dataclass(frozen=True, slots=True)
class ImmediateOperandInfo(OperandInfo):
    name: str
    size: int
    zero_extend: bool


@dataclass(frozen=True, slots=True)
class BranchTargetOperandInfo(OperandInfo):
    name: str
    addr_size_bits: int


def regopread(
    regclass: RegisterClass, fixed_register: Register | None = None
) -> RegisterOperandInfo:
    return RegisterOperandInfo(regclass, writes=False, fixed_register=fixed_register)


def regopwrite(
    regclass: RegisterClass, fixed_register: Register | None = None
) -> RegisterOperandInfo:
    return RegisterOperandInfo(regclass, writes=True, fixed_register=fixed_register)


def regopsame(other_idx: int, writes: bool) -> SameRegisterOperandInfo:
    return SameRegisterOperandInfo(other_idx, writes=writes)


@dataclass(frozen=True, slots=True)
class InstructionInfo:
    mnemonics: tuple[str, ...]
    attributes: tuple[Attribute, ...]
    operands: tuple[OperandInfo, ...]
    parse: tuple[int, ...]


instructions: dict[str, list[InstructionInfo]] = defaultdict(list)


def i(
    mnemonics: tuple[str, ...],
    attributes: tuple[Attribute, ...],
    operands: tuple[OperandInfo, ...],
    parse: tuple[int, ...],
) -> None:
    info = InstructionInfo(mnemonics, attributes, operands, parse)
    for m in mnemonics:
        instructions[m].append(info)


operandkinds: dict[str, OperandInfo] = {}


def _imm(
    name: str,
    size_bits: int,
    zero_extend: bool = False,
    encoding_bits: int = 0,  # noqa: ARG001
) -> ImmediateOperandInfo:
    info = ImmediateOperandInfo(
        name,
        size_bits,
        zero_extend=zero_extend,
    )
    assert name not in operandkinds
    operandkinds[name] = info
    return info


def _addr(
    name: str,
    target_size_bits: int | None,
    addr_size_bits: int = 64,
    read_only: bool = False,  # noqa: ARG001
    write_only: bool = False,  # noqa: ARG001
) -> AddressOperandInfo:
    info = AddressOperandInfo(
        name, target_size_bits=target_size_bits, addr_size_bits=addr_size_bits
    )
    assert name not in operandkinds
    operandkinds[name] = info
    return info


def _brtarget(
    name: str,
    addr_size_bits: int,
) -> BranchTargetOperandInfo:
    info = BranchTargetOperandInfo(name, addr_size_bits=addr_size_bits)
    assert name not in operandkinds
    operandkinds[name] = info
    return info


i8imm = _imm("i8imm", 8)
i16imm = _imm("i16imm", 16)
i32imm = _imm("i32imm", 32)
i64imm = _imm("i64imm", 64)
u8imm = _imm("u8imm", 8, zero_extend=True)

i64i32imm = _imm("i64i32imm", 64, encoding_bits=32)
i64i8imm = _imm("i64i8imm", 64, encoding_bits=8)
i64u8imm = _imm("i64u8imm", 64, encoding_bits=8, zero_extend=True)

i32i8imm = _imm("i32i8imm", 32, encoding_bits=8)
i32u8imm = _imm("i32u8imm", 32, encoding_bits=8, zero_extend=True)

i16i8imm = _imm("i16i8imm", 16, encoding_bits=8)
i16u8imm = _imm("i16u8imm", 16, encoding_bits=8, zero_extend=True)

i64i32imm_brtarget = _brtarget("i64i32imm_brtarget", 64)
i32imm_brtarget = _brtarget("i32imm_brtarget", 32)
i16imm_brtarget = _brtarget("i16imm_brtarget", 16)
brtarget8 = _brtarget("brtarget8", 8)
i8imm_brtarget = _brtarget("i8imm_brtarget", 8)
brtarget16 = _brtarget("brtarget16", 16)
brtarget32 = _brtarget("brtarget32", 32)

ccode = _imm("ccode", 0)

i8mem = _addr("i8mem", 8)
i16mem = _addr("i16mem", 16)
i32mem = _addr("i32mem", 32)
i64mem = _addr("i64mem", 64)
i128mem = _addr("i128mem", 128)
i256mem = _addr("i256mem", 256)
i512mem = _addr("i512mem", 512)

f32mem = _addr("f32mem", 32)
f64mem = _addr("f64mem", 64)
f80mem = _addr("f80mem", 80)
f128mem = _addr("f128mem", 128)
f256mem = _addr("f256mem", 256)

ssmem = _addr("ssmem", 32)
sdmem = _addr("sdmem", 64)

lea64mem = _addr("lea64mem", target_size_bits=None, addr_size_bits=64)
lea64_32mem = _addr("lea64_32mem", target_size_bits=None, addr_size_bits=32)

anymem = _addr("anymem", 64)  # can't deduce size/read/write :-(
opaquemem = _addr("opaquemem", 1024)

srcidx8 = _addr("srcidx8", 8, read_only=True)
srcidx16 = _addr("srcidx16", 16, read_only=True)
srcidx32 = _addr("srcidx32", 32, read_only=True)
srcidx64 = _addr("srcidx64", 64, read_only=True)
dstidx8 = _addr("dstidx8", 8, write_only=True)
dstidx16 = _addr("dstidx16", 16, write_only=True)
dstidx32 = _addr("dstidx32", 32, write_only=True)
dstidx64 = _addr("dstidx64", 64, write_only=True)

attributes = {}


def _attr(name: str) -> Attribute:
    attribute = Attribute(name)
    attributes[name] = attribute
    return attribute


is_call = _attr("is_call")
is_return = _attr("is_return")
is_compare = _attr("is_compare")
is_terminator = _attr("is_terminator")
is_branch = _attr("is_branch")
is_indirect_branch = _attr("is_indirect_branch")
may_load = _attr("may_load")
may_store = _attr("may_store")
has_side_effects = _attr("has_side_effects")
