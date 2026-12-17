"""Simplify selected x86 MIR before placement and scheduling.

Combine arithmetic and expose compared LEA differences for subtraction CSE.
Turn low-byte/word masks into untied zero extensions, remove redundant
extensions and fold byte condition stores while retaining the original
memory-state dependencies. Read the low half of a YMM register in place
instead of copying it out, and let a VEX instruction's XMM result serve as
the low half of a YMM value instead of inserting it into a zeroed one. Read
the second byte of a register as AH, BH, CH or DH where its zero extension or
store is the only reader of a shift right by 8. Remove the ordinary stores to
a local stack object outside its bounds. Copy a scalar or small vector that
is loaded into an XMM register only to be stored and moved to a general
register through the general register instead. Let an indirect tail jump that
passes its target on read it in the argument's register.
"""

from __future__ import annotations

from copy import copy
from dataclasses import dataclass, field
from typing import cast

from ir.ir import (
    INVALID_BLOCK,
    KEEP,
    TERMINATOR,
    Block,
    Operand,
    Operation,
    OpOperand,
    Region,
    Value,
)
from ir.mutate import invalidate_operation, replace_uses_with
from isel.extensions import ExtensionKind
from mir.mioperation import (
    AntiDependencyState,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperationName,
    ReadRegister,
    ReadState,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    WriteState,
    is_mi_operation,
    new_mi_operation,
    operand_constraints,
)
from mir.mistack import StackObject
from mir.registers import RegisterClass
from scheduler.schedule import block_rpo

from .extension_analysis import (
    Extension,
    Extensions,
    KnownExtensions,
    implies_all,
    x86_extension_rule,
)
from .gen.instructions import (
    I_AVX512_512_SET0,
    I_AVX_SET0,
    I_AND32ri,
    I_AND32rr,
    I_AND64ri32,
    I_AND64rr,
    I_CMP32ri,
    I_CMP64ri32,
    I_LEA32r,
    I_LEA64_32r,
    I_LEA64r,
    I_MOV8mr,
    I_MOV8mr_NOREX,
    I_MOV32mr,
    I_MOV32ri,
    I_MOV32rm,
    I_MOV32rr,
    I_MOV64mr,
    I_MOV64ri,
    I_MOV64ri32,
    I_MOV64rm,
    I_MOV64rr,
    I_MOVPDI2DIrr,
    I_MOVPQIto64rr,
    I_MOVSDmr,
    I_MOVSDrm,
    I_MOVSSmr,
    I_MOVSSrm,
    I_MOVZX32rr8,
    I_MOVZX32rr8_NOREX,
    I_MOVZX32rr16,
    I_NEG32r,
    I_SAR32ri,
    I_SAR64ri,
    I_SETCCm,
    I_SETCCr,
    I_SHR32ri,
    I_SHR64ri,
    I_SUB32ri,
    I_SUB32rr,
    I_SUB64ri32,
    I_TAILJMPr64,
    I_VEXTRACTF128rri,
    I_VEXTRACTI32X4Zrri,
    I_VEXTRACTI128rri,
    I_VINSERTI32X4Zrri,
    I_VINSERTI128rri,
    I_VMOVPDI2DIrr,
    I_VMOVPQIto64rr,
    I_VMOVSDmr,
    I_VMOVSDrm,
    I_VMOVSSmr,
    I_VMOVSSrm,
    MOV8mrProperties,
    MOV32riProperties,
    SETCCrProperties,
    VEXTRACTF128rriProperties,
    VEXTRACTI32X4ZrriProperties,
    VEXTRACTI128rriProperties,
    VINSERTI32X4ZrriProperties,
    VINSERTI128rriProperties,
)
from .gen.registers import (
    CLS_GR64_ABCD,
    CLS_GR64_NOREX,
    CLS_GR64_TC,
    CLS_VR128,
    CLS_VR256,
    CLS_VR512_0_15,
    X86SubReg,
)
from .instruction_lists import FULL_STORES, REGISTER_EXTENSIONS
from .operands import (
    AddressOperand,
    AddressProperties,
    ImmediateSource2Properties,
    ImmediateSourceProperties,
    MemorySourceProperties,
    RelocationType,
    add_address_op,
    add_high_byte_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
    immediate_number,
)

DEBUG = False


@dataclass(slots=True)
class CombineContext:
    iteration: int
    extensions: KnownExtensions = field(
        default_factory=lambda: KnownExtensions(x86_extension_rule)
    )


def operand_value(operation: Operation, spec: MIOperandSpec) -> Value:
    assert isinstance(spec, (ReadRegister, ReadState))
    value = operation.operands[spec.operand_index].value
    assert isinstance(value, Value)
    return value


def result(operation: Operation, spec: MIOperandSpec) -> Value:
    assert isinstance(spec, (WriteRegister, WriteState, AntiDependencyState))
    return operation.results[spec.result_index]


def _combine_sub32rr(ctx: CombineContext, operation: Operation) -> Operation | None:
    op = I_SUB32rr
    result_value = result(operation, op.RES_dst)

    if ctx.iteration >= 1:
        src1 = operand_value(operation, op.OP_src1)
        if isinstance(src1.owner, Operation):
            src1_owner = src1.owner
            if (
                src1_owner.name is I_MOV32ri
                and cast(MOV32riProperties, src1_owner.properties).src == 0
            ):
                src2 = operand_value(operation, op.OP_src2)
                result_flags = result(operation, op.RES_EFLAGS)
                block = operation.block
                new_op = I_NEG32r
                new_operation = new_mi_operation(new_op, block)
                add_reg_op(new_operation, new_op.OP_src1, src2)
                new_result_value = add_reg_res(new_operation, new_op.RES_dst)
                new_result_flags = add_reg_res(new_operation, new_op.RES_EFLAGS)
                replace_uses_with(result_value, new_result_value)
                replace_uses_with(result_flags, new_result_flags)
                invalidate_operation(operation)
                return new_operation

    return None


_ZERO = ExtensionKind.ZERO
_SIGN = ExtensionKind.SIGN

# What an extension guarantees about its result, for instructions that leave
# the low bits of their operand as they are.
_EXTENDING: dict[object, Extensions] = {
    I_MOV32rr: (Extension(32, _ZERO),),
    **{
        name: (
            Extension(read, _SIGN if signed else _ZERO, width),
            # The 32-bit `movsx` forms clear the bits above their sign.
            *((Extension(32, _ZERO),) if width == 32 else ()),
        )
        for name, (read, signed, width) in REGISTER_EXTENSIONS.items()
    },
}


def _extension_guarantee(operation: Operation) -> Extensions | None:
    """What `operation` guarantees about the bits above its operand's, if it
    is an extension that keeps the operand's low bits: `movzx`, `movsx`,
    `movl %r, %r`, or `and` with a mask of low bits whose flags nobody reads."""
    name = operation.name
    guarantee = _EXTENDING.get(name)
    if guarantee is not None:
        return guarantee
    if name is I_AND32ri or name is I_AND64ri32:
        if operation.results[1].uses:
            return None
        width = 32 if name is I_AND32ri else 64
        mask = immediate_number(
            cast(ImmediateSource2Properties, operation.properties).src2
        )
        if mask is None:
            return None
        mask &= (1 << width) - 1
        if mask == 0 or mask & (mask + 1) or (width == 64 and mask >= 1 << 31):
            return None
        return (Extension(mask.bit_length(), ExtensionKind.ZERO),)
    return None


def _combine_redundant_extension(ctx: CombineContext, operation: Operation) -> bool:
    """Remove an extension whose operand is extended that way already, as far
    as `ctx.extensions` knows. Instruction selection skips the ones it can
    see; this catches the rest, block arguments among them."""
    guarantee = _extension_guarantee(operation)
    if guarantee is None:
        return False
    source = operation.operands[0].value
    if not implies_all(ctx.extensions.facts(source), guarantee):
        return False
    if DEBUG:
        print(f"Removing redundant extension {operation.name}")
    replace_uses_with(operation.results[0], source)
    invalidate_operation(operation)
    return True


def _combine_mask(operation: Operation) -> Operation | None:
    """Read just the low byte/word instead of tying a dead-flags AND.

    A 32-bit MOVZX also zeros the upper half of its 64-bit allocation. Its
    ordinary GR8 operand selects sub_8bit of GR64, including SIL/DIL and R8B,
    never a high byte or the NOREX form.
    """
    name = operation.name
    if name not in (I_AND32ri, I_AND64ri32, I_AND32rr, I_AND64rr):
        return None
    if operation.results[1].uses:
        return None
    source = operation.operands[0].value
    if name in (I_AND32ri, I_AND64ri32):
        mask = cast(ImmediateSource2Properties, operation.properties).src2
    else:
        mask = None
        for index in (1, 0):
            constant = operation.operands[index].value.owner
            if isinstance(constant, Operation) and constant.name in (
                I_MOV32ri,
                I_MOV64ri,
                I_MOV64ri32,
            ):
                mask = cast(ImmediateSourceProperties, constant.properties).src
                source = operation.operands[1 - index].value
                break
    if mask not in (255, 65535):
        return None
    op = I_MOVZX32rr8 if mask == 255 else I_MOVZX32rr16
    combined = new_mi_operation(op, operation.block)
    add_reg_op(combined, op.OP_src, source)
    value = add_reg_res(combined, op.RES_dst)
    replace_uses_with(operation.results[0], value)
    invalidate_operation(operation)
    return combined


_HIGH_BYTE_SHIFTS = frozenset({I_SHR32ri, I_SHR64ri, I_SAR32ri, I_SAR64ri})


def _high_byte_source(value: Value) -> Value | None:
    """The register whose bits 8 to 15 the low byte of `value` holds:
    `value` shifts it right by 8, without flags anyone reads, for one reader
    (LLVM's `srl_su`). A shift with other readers stays, and a high-byte read
    beside it would only add the register constraints."""
    shift = value.owner
    if (
        not isinstance(shift, Operation)
        or shift.name not in _HIGH_BYTE_SHIFTS
        or cast(ImmediateSource2Properties, shift.properties).src2 != 8
        or len(value.uses) != 1
        or shift.results[1].uses
    ):
        return None
    return shift.operands[0].value


def _in_class(value: Value, register_class: RegisterClass, block: Block) -> Value:
    """`value`, or a copy of it where it arrives in a fixed register outside
    `register_class`, such as an argument in R8. Allocation narrows other
    values to the class (regalloc/class_constraints.py)."""
    constraint = value.type
    if (
        not isinstance(constraint, FixedRegisterResult)
        or constraint.register in register_class
    ):
        return value
    copy = new_mi_operation(I_MOV64rr, block)
    add_reg_op(copy, I_MOV64rr.OP_src, value)
    return add_reg_res(copy, I_MOV64rr.RES_dst)


def _combine_high_byte_extension(operation: Operation) -> Operation | None:
    """`movzbl %ah`: zero-extend the second byte of a register in place of
    shifting it down first (doc/x86_isel.md, "High-byte registers")."""
    if operation.name is not I_MOVZX32rr8:
        return None
    shifted = operation.operands[0].value
    source = _high_byte_source(shifted)
    if source is None:
        return None
    op = I_MOVZX32rr8_NOREX
    combined = new_mi_operation(op, operation.block)
    add_high_byte_op(
        combined, op.OP_src, _in_class(source, CLS_GR64_ABCD, operation.block)
    )
    value = add_reg_res(combined, op.RES_dst)
    shift = shifted.owner
    assert isinstance(shift, Operation)
    replace_uses_with(operation.results[0], value)
    invalidate_operation(operation)
    invalidate_operation(shift)
    return combined


def _combine_high_byte_store(operation: Operation, source: Value) -> Operation | None:
    """`movb %ah, (addr)`: store the second byte of a register in place of
    shifting it down first. Base and index may not need a REX prefix either
    (`NoRexAddress`)."""
    high = _high_byte_source(source)
    if high is None:
        return None
    op = I_MOV8mr_NOREX
    combined = new_mi_operation(op, operation.block, op.properties_type())
    add_state_op(combined, op.OP_state, operand_value(operation, I_MOV8mr.OP_state))
    block = operation.block
    add_high_byte_op(combined, op.OP_src, _in_class(high, CLS_GR64_ABCD, block))
    address = operation.props(MOV8mrProperties).dst
    base = operation.operands[address.base].value if address.base >= 0 else None
    index = operation.operands[address.index].value if address.index >= 0 else None
    if base is not None:
        base = _in_class(base, CLS_GR64_NOREX, block)
    if index is not None:
        index = _in_class(index, CLS_GR64_NOREX, block)
    add_address_op(
        combined,
        op.OP_dst,
        copy(address.address),
        base,
        index,
        address.scale,
        address.segment,
    )
    state = add_state_res(combined, op.RES_state)
    shift = source.owner
    assert isinstance(shift, Operation)
    replace_uses_with(result(operation, I_MOV8mr.RES_state), state)
    invalidate_operation(operation)
    invalidate_operation(shift)
    return combined


def _combine_compared_lea(operation: Operation) -> Operation | None:
    """Expose a displacement-only difference when a live CMP can share flags.

    CSE during placement merges the new SUB with its comparison; scheduling
    then repairs flag lifetimes as it does for every other shared subtraction.
    Leave unpaired LEAs untied and flag-free until the late combine.
    """
    name = operation.name
    if name not in (I_LEA32r, I_LEA64_32r, I_LEA64r):
        return None
    address = cast(MemorySourceProperties, operation.properties).src
    if len(operation.operands) != 1 or address.segment is not None:
        return None
    if not (
        (address.base == 0 and address.index == -1)
        or (address.base == -1 and address.index == 0 and address.scale == 0)
    ):
        return None
    constant = address.address
    if (
        constant is None
        or constant.relocation is not RelocationType.ABSOLUTE
        or constant.symbol_or_stackaddress is not None
        or not -(1 << 31) <= constant.offset < (1 << 31)
    ):
        return None
    wide = name is I_LEA64r
    source = operation.operands[0].value
    comparison = _offset_comparison(source, operation.block, wide, constant.offset)
    if comparison is None:
        return None
    immediate = cast(ImmediateSource2Properties, comparison.properties).src2
    assert isinstance(immediate, int)  # _compares_offset() compared it.
    op = I_SUB64ri32 if wide else I_SUB32ri
    combined = new_mi_operation(op, operation.block, op.properties_type(src2=immediate))
    add_reg_op(combined, op.OP_src1, source)
    difference = add_reg_res(combined, op.RES_dst)
    add_reg_res(combined, op.RES_EFLAGS)
    replace_uses_with(operation.results[0], difference)
    invalidate_operation(operation)
    return combined


def _compares_offset(comparison: Operation, wide: bool, offset: int) -> bool:
    """Whether `comparison` is a CMP of the width whose flags are used and
    whose immediate is the negated `offset`."""
    if (
        comparison.name is not (I_CMP64ri32 if wide else I_CMP32ri)
        or not comparison.results[0].uses
    ):
        return False
    immediate = immediate_number(
        cast(ImmediateSource2Properties, comparison.properties).src2
    )
    if immediate is None:
        return False
    if wide:
        # A 64-bit CMP sign-extends its 32-bit encoded immediate.
        signed = (immediate + (1 << 31)) % (1 << 32) - (1 << 31)
        return offset == -signed
    return not (offset + immediate) & ((1 << 32) - 1)


def _offset_comparison(
    source: Value, block: Block, wide: bool, offset: int
) -> Operation | None:
    """The first use of `source` in its use list that is a comparison in
    `block` with the negated `offset` (`_compares_offset()`), or None.

    A value many offsets are taken from has many uses, each LEA in a block
    of its own: where the block has fewer operations than `source` has uses,
    look among them. With at most one fitting comparison that is the answer;
    with more, the use list decides which comes first."""
    uses = source.uses
    if len(block.operations) < len(uses):
        found = [
            candidate
            for candidate in block.operations
            if _compares_offset(candidate, wide, offset)
            and any(operand.value is source for operand in candidate.operands)
        ]
        if len(found) <= 1:
            return found[0] if found else None
    for use in uses:
        if (
            isinstance(use, OpOperand)
            and use.owner.block is block
            and _compares_offset(use.owner, wide, offset)
        ):
            return use.owner
    return None


def _combine_byte_store(operation: Operation) -> Operation | None:
    """Discard unused upper bits and store a sole SETcc result directly.

    Register extensions preserve the low byte even when other users need
    their upper bits. A SETcc with only this store as a user can instead
    consume flags at the store, retaining its address and state position.
    """
    source_spec = I_MOV8mr.OP_src
    assert isinstance(source_spec, ReadRegister)
    operand = operation.operands[source_spec.operand_index]
    source = operand.value
    while isinstance(source.owner, Operation) and (
        source.owner.name in REGISTER_EXTENSIONS or source.owner.name is I_MOV32rr
    ):
        extension = source.owner
        source = extension.operands[0].value
        operand.set(source)
        if not extension.results[0].uses:
            invalidate_operation(extension)

    if (
        not isinstance(source.owner, Operation)
        or source.owner.name is not I_SETCCr
        or len(source.uses) != 1
        or source.owner.block is not operation.block
    ):
        return _combine_high_byte_store(operation, source)
    setcc = source.owner
    op = I_SETCCm
    combined = new_mi_operation(
        op,
        operation.block,
        op.properties_type(cond=setcc.props(SETCCrProperties).cond),
    )
    add_state_op(combined, op.OP_state, operand_value(operation, I_MOV8mr.OP_state))
    add_reg_op(combined, op.OP_EFLAGS, operand_value(setcc, I_SETCCr.OP_EFLAGS))
    address = operation.props(MOV8mrProperties).dst
    base = operation.operands[address.base].value if address.base >= 0 else None
    index = operation.operands[address.index].value if address.index >= 0 else None
    add_address_op(
        combined,
        op.OP_dst,
        copy(address.address),
        base,
        index,
        address.scale,
        address.segment,
    )
    state = add_state_res(combined, op.RES_state)
    replace_uses_with(result(operation, I_MOV8mr.RES_state), state)
    invalidate_operation(operation)
    invalidate_operation(setcc)
    return combined


def _combine_out_of_bounds_store(operation: Operation) -> bool:
    """Remove an ordinary store to a local stack object at a constant offset
    that writes a byte outside the object. Executing it would be undefined,
    and LLVM's SROA deletes such stores as dead too. They arise on paths a
    program never takes, from loops that the vectorizer unrolled beyond the
    array they fill. Once the frame is laid out, the store would overwrite
    what lies next to the object, the pushed callee-saved registers and the
    return address among them, and the unwind tables (x86/unwind.py) could
    not say where the caller's values are after it."""
    opcode = operation.name
    if not isinstance(opcode, MIOperationName) or opcode not in FULL_STORES:
        return False
    spec = next(
        spec for spec in opcode.operands_results if isinstance(spec, AddressOperand)
    )
    assert spec.name is not None
    properties = getattr(operation.properties, spec.name)
    assert isinstance(properties, AddressProperties)
    address = properties.address
    if (
        address is None
        or properties.base >= 0
        or properties.index >= 0
        or properties.segment is not None
    ):
        return False
    slot = address.symbol_or_stackaddress
    if (
        not isinstance(slot, StackObject)
        # The argument areas belong to the ABI, and a pushed slot to the
        # frame: neither is an object of the program.
        or slot.incoming_offset is not None
        or slot.outgoing_offset is not None
        or slot.pushed is not None
        or 0 <= address.offset <= slot.size_bytes - spec.size // 8
    ):
        return False
    state = operand_value(operation, opcode.OP_state)
    replace_uses_with(result(operation, opcode.RES_state), state)
    invalidate_operation(operation)
    return True


def _reads_low_half(use: Operand) -> bool:
    """Whether `use` reads a whole XMM register, untied, so that it can read
    the XMM register inside a YMM one instead."""
    if not isinstance(use, OpOperand) or not is_mi_operation(use.owner):
        return False
    constraint = operand_constraints(use.owner)[use.number]
    return (
        isinstance(constraint, RegisterClassOperand)
        and constraint.register_class is CLS_VR128
        and constraint.subregister_index is None
        and constraint.tied_to is None
    )


def _owner(use: Operand) -> object:
    return use.owner if isinstance(use, OpOperand) else None


def _read_low_half(
    use: Operand, value: Value, wide_class: RegisterClass = CLS_VR256
) -> None:
    """Let `use` read the low 128 bits of the 256-bit `value` in place, or of
    the 512-bit one with `wide_class` that of ZMM registers; one that reads
    the YMM register around its XMM value (`x.vr128<in x.vr256>`) reads a
    256-bit `value` whole and the low half of a 512-bit one."""
    assert isinstance(use, OpOperand)
    constraint = operand_constraints(use.owner)[use.number]
    assert isinstance(constraint, RegisterClassOperand)
    constraint.register_class = wide_class
    if constraint.outer_class is None:
        constraint.subregister_index = X86SubReg.sub_xmm
    elif wide_class is not CLS_VR256:
        assert constraint.outer_class is CLS_VR256
        constraint.subregister_index = X86SubReg.sub_ymm
    constraint.outer_class = None
    use.set(value)


def _zeroes_upper_half(value: Value) -> bool:
    """Whether `value` is the XMM result of a VEX instruction, which zeroes
    the upper half of the YMM register around it, untied and read only
    whole."""
    producer = value.owner
    constraint = value.type
    return (
        isinstance(producer, Operation)
        and is_mi_operation(producer)
        and isinstance(producer.name, MIOperationName)
        and producer.name.asmstring is not None
        and producer.name.asmstring.startswith("v")
        and isinstance(constraint, RegisterClassResult)
        and constraint.register_class is CLS_VR128
        and constraint.subregister_index is None
        and constraint.tied_to is None
    )


def _whole_operand(operation: Operation, spec: MIOperandSpec) -> bool:
    """Whether operand `spec` reads a whole YMM register as it is."""
    constraint = operand_constraints(operation)[spec.operand_index]  # ty: ignore[unresolved-attribute]
    return (
        isinstance(constraint, RegisterClassOperand)
        and constraint.register_class is CLS_VR256
        and constraint.subregister_index is None
        and constraint.outer_class is None
    )


def _combine_low_half(operation: Operation) -> None:
    """`vextracti128 $0`, or `vextractf128 $0` without AVX2, copies the low
    half of a YMM register out; the instructions that read the copy read it
    in place (`x.vr256<sub_xmm>`), as
    LLVM's EXTRACT_SUBREG does, and `vextracti32x4 $0` the low quarter of a
    ZMM one, read in place from zmm0 to zmm15 (x86/evex.py
    admits the others where it can). `vinserti128 $0` puts an XMM value into a
    zeroed YMM register; a VEX instruction that computes the value zeroes
    the upper half anyway, so its result becomes the 256-bit value, written
    through its XMM register, as LLVM's SUBREG_TO_REG."""
    op = operation.name
    if (
        op is I_VEXTRACTI128rri and operation.props(VEXTRACTI128rriProperties).src2 == 0
    ) or (
        op is I_VEXTRACTF128rri and operation.props(VEXTRACTF128rriProperties).src2 == 0
    ):
        source = operand_value(operation, op.OP_src1)
        for use in list(result(operation, op.RES_dst).uses):
            if _reads_low_half(use):
                _read_low_half(use, source)
        return
    if (
        op is I_VEXTRACTI32X4Zrri
        and operation.props(VEXTRACTI32X4ZrriProperties).idx == 0
    ):
        source = operand_value(operation, I_VEXTRACTI32X4Zrri.OP_src1)
        for use in list(result(operation, I_VEXTRACTI32X4Zrri.RES_dst).uses):
            if _reads_low_half(use):
                _read_low_half(use, source, CLS_VR512_0_15)
        return
    if op is I_VINSERTI128rri and operation.props(VINSERTI128rriProperties).src3 == 1:
        # The upper half put back where it came from.
        whole = operand_value(operation, I_VINSERTI128rri.OP_src1)
        half = operand_value(operation, I_VINSERTI128rri.OP_src2).owner
        if (
            isinstance(half, Operation)
            and half.name is I_VEXTRACTI128rri
            and half.props(VEXTRACTI128rriProperties).src2 == 1
            and operand_value(half, I_VEXTRACTI128rri.OP_src1) is whole
            and _whole_operand(operation, I_VINSERTI128rri.OP_src1)
        ):
            replace_uses_with(result(operation, I_VINSERTI128rri.RES_dst), whole)
            invalidate_operation(operation)
        return
    if op is I_VINSERTI128rri and operation.props(VINSERTI128rriProperties).src3 == 0:
        zero_op, wide_class = I_AVX_SET0, CLS_VR256
    elif (
        op is I_VINSERTI32X4Zrri
        and operation.props(VINSERTI32X4ZrriProperties).src3 == 0
    ):
        # The same of a ZMM register: a VEX instruction zeroes all of it
        # above its XMM result. Its XMM register is one of xmm0 to xmm15.
        zero_op, wide_class = I_AVX512_512_SET0, CLS_VR512_0_15
    else:
        return
    zero = operand_value(operation, op.OP_src1).owner
    low = operand_value(operation, op.OP_src2)
    if not (
        isinstance(zero, Operation)
        and zero.name is zero_op
        and _zeroes_upper_half(low)
        and all(_reads_low_half(use) or _owner(use) is operation for use in low.uses)
    ):
        return
    for use in list(low.uses):
        if _owner(use) is not operation:
            _read_low_half(use, low, wide_class)
    constraint = low.type
    assert isinstance(constraint, RegisterClassResult)
    constraint.register_class = wide_class
    constraint.subregister_index = X86SubReg.sub_xmm
    replace_uses_with(result(operation, op.RES_dst), low)
    invalidate_operation(operation)


# The XMM loads of 8 and 4 bytes, with their stores and moves to a general
# register, and the general register load and store of their width.
_XMM_COPIES: dict[
    MIOperationName,
    tuple[
        frozenset[MIOperationName],
        frozenset[MIOperationName],
        MIOperationName,
        MIOperationName,
    ],
] = {
    I_MOVSDrm: (
        frozenset((I_MOVSDmr, I_VMOVSDmr)),
        frozenset((I_MOVPQIto64rr, I_VMOVPQIto64rr)),
        I_MOV64rm,
        I_MOV64mr,
    ),
    I_VMOVSDrm: (
        frozenset((I_MOVSDmr, I_VMOVSDmr)),
        frozenset((I_MOVPQIto64rr, I_VMOVPQIto64rr)),
        I_MOV64rm,
        I_MOV64mr,
    ),
    I_MOVSSrm: (
        frozenset((I_MOVSSmr, I_VMOVSSmr)),
        frozenset((I_MOVPDI2DIrr, I_VMOVPDI2DIrr)),
        I_MOV32rm,
        I_MOV32mr,
    ),
    I_VMOVSSrm: (
        frozenset((I_MOVSSmr, I_VMOVSSmr)),
        frozenset((I_MOVPDI2DIrr, I_VMOVPDI2DIrr)),
        I_MOV32rm,
        I_MOV32mr,
    ),
}


def _copy_address(
    old: Operation, old_spec: MIOperandSpec, new: Operation, new_spec: MIOperandSpec
) -> None:
    """Give `new` the address of `old`, with the same base and index."""
    name = old_spec.name
    assert name is not None
    address = cast(AddressProperties, getattr(old.properties, name))
    base = old.operands[address.base].value if address.base >= 0 else None
    index = old.operands[address.index].value if address.index >= 0 else None
    add_address_op(
        new,
        new_spec,
        copy(address.address),
        base,
        index,
        address.scale,
        address.segment,
    )


def _combine_xmm_copy(operation: Operation) -> bool:
    """`mov (src), %gpr` and `mov %gpr, (dst)` for a load into an XMM
    register that is only stored and moved to a general register: the
    copy of a small vector whose bits are also an integer, such as a struct
    of two fields copied and returned. The move to the general register
    then goes; without one the copy stays in XMM, as cheap there.

    Generic MIR cannot do this as an integer load, since an integer is
    poison where any of its bytes is while a vector store keeps the
    defined lanes (doc/load_store_combining.md). In registers they are bits.
    """
    load_op = cast(MIOperationName, operation.name)
    stores_ops, moves_ops, load_gpr, store_gpr = _XMM_COPIES[load_op]
    value = result(operation, load_op.RES_dst)
    stores: list[Operation] = []
    moves: list[Operation] = []
    for use in value.uses:
        if not isinstance(use, OpOperand):
            return False
        user = use.owner
        if user.name in stores_ops:
            spec = cast(MIOperationName, user.name).OP_src
            assert isinstance(spec, ReadRegister)
            if use is not user.operands[spec.operand_index]:
                return False
            stores.append(user)
        elif user.name in moves_ops:
            moves.append(user)
        else:
            return False
    if not moves:
        return False
    block = operation.block
    load = new_mi_operation(load_gpr, block, load_gpr.properties_type())
    add_state_op(load, load_gpr.OP_state, operand_value(operation, load_op.OP_state))
    _copy_address(operation, load_op.OP_src, load, load_gpr.OP_src)
    state = add_state_res(load, load_gpr.RES_state)
    word = add_reg_res(load, load_gpr.RES_dst)
    replace_uses_with(result(operation, load_op.RES_state), state)
    for store in stores:
        store_op = cast(MIOperationName, store.name)
        new = new_mi_operation(store_gpr, store.block, store_gpr.properties_type())
        add_state_op(new, store_gpr.OP_state, operand_value(store, store_op.OP_state))
        add_reg_op(new, store_gpr.OP_src, word)
        _copy_address(store, store_op.OP_dst, new, store_gpr.OP_dst)
        replace_uses_with(
            result(store, store_op.RES_state), add_state_res(new, store_gpr.RES_state)
        )
        invalidate_operation(store)
    for move in moves:
        replace_uses_with(result(move, cast(MIOperationName, move.name).RES_dst), word)
        invalidate_operation(move)
    invalidate_operation(operation)
    return True


def _combine_tail_target(operation: Operation) -> None:
    """Jump through the argument register that holds the target, if one does.

    Selection copies the target into a register the epilogue does not
    restore. Where the jump also passes the target on, as an interpreter's
    handler gets its own address, that argument's register holds it at the
    jump whatever happens before, and the copy would need a second one."""
    target = operation.operands[cast(ReadRegister, I_TAILJMPr64.OP_dst).operand_index]
    move = target.value.owner
    if not isinstance(move, Operation) or move.name is not I_MOV64rr:
        return
    source = operand_value(move, I_MOV64rr.OP_src)
    constraints = operand_constraints(operation)
    for operand, constraint in zip(operation.operands, constraints, strict=True):
        if (
            operand.value is source
            and isinstance(constraint, FixedRegisterOperand)
            and constraint.subregister_index is None
            and constraint.expected_register in CLS_GR64_TC
        ):
            constraints[target.number] = FixedRegisterOperand(
                constraint.expected_register
            )
            target.set(source)
            return


def _combine_operation(ctx: CombineContext, operation: Operation) -> Operation | None:
    if operation.block is INVALID_BLOCK:
        # Removed by an earlier rewrite of this round.
        return None
    op = operation.name
    if op is I_SUB32rr:
        return _combine_sub32rr(ctx, operation)
    if op is I_TAILJMPr64:
        _combine_tail_target(operation)
        return None
    if _combine_out_of_bounds_store(operation):
        return None
    if op is I_MOV8mr:
        return _combine_byte_store(operation)
    if op in _XMM_COPIES and _combine_xmm_copy(operation):
        return None
    if _combine_redundant_extension(ctx, operation):
        return None
    if combined := _combine_mask(operation):
        return combined
    if combined := _combine_high_byte_extension(operation):
        return combined
    if combined := _combine_compared_lea(operation):
        return combined
    _combine_low_half(operation)
    if operation.block is INVALID_BLOCK:
        return None

    no_use = True
    for result in operation.results:
        if result.uses:
            no_use = False
            break
    if no_use and not operation.has_trait(TERMINATOR) and not operation.has_trait(KEEP):
        assert operation.block is not INVALID_BLOCK
        if DEBUG:
            print(f"Removing unused {operation.name}")
        invalidate_operation(operation)
        # TODO: return marker about operation removal
        return None

    return None


def _combine_block(block: Block, extensions: KnownExtensions) -> None:
    # TODO: better strategy than just 3 rounds...

    ctx = CombineContext(0, extensions)
    operations = block_rpo(block.operations)
    for operation in operations:
        _combine_operation(ctx, operation)

    ctx.iteration += 1
    operations = block_rpo(block.operations)
    for operation in operations:
        _combine_operation(ctx, operation)

    ctx.iteration += 1
    operations = block_rpo(block.operations)
    for operation in operations:
        _combine_operation(ctx, operation)


def x86_combine(region: Region) -> None:
    extensions = KnownExtensions(x86_extension_rule)
    for block in region.blocks:
        _combine_block(block, extensions)
