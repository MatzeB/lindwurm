"""Simplify selected x86 MIR before placement and scheduling.

Combine arithmetic and expose compared LEA differences for subtraction CSE.
Turn low-byte/word masks into untied zero extensions, remove redundant
extensions and fold byte condition stores while retaining the original
memory-state dependencies.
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
    Operation,
    OpOperand,
    Region,
    Value,
)
from ir.mutate import invalidate_operation, replace_uses_with
from isel.extension import (
    Extension,
    ExtensionKind,
    Extensions,
    KnownExtensions,
    implies_all,
)
from mir.mioperation import (
    AntiDependencyState,
    MIOperandSpec,
    ReadRegister,
    ReadState,
    WriteRegister,
    WriteState,
    new_mi_operation,
)
from scheduler.schedule import block_rpo

from .extension import x86_extension_rule
from .gen.instructions import (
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
    I_MOV32ri,
    I_MOV32rr,
    I_MOV64ri,
    I_MOV64ri32,
    I_MOVZX32rr8,
    I_MOVZX32rr16,
    I_NEG32r,
    I_SETCCm,
    I_SETCCr,
    I_SUB32ri,
    I_SUB32rr,
    I_SUB64ri32,
    MOV32riProperties,
)
from .instruction_lists import REGISTER_EXTENSIONS
from .operands import (
    RelocationType,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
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
        mask = operation.properties.src2 & ((1 << width) - 1)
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
        mask = operation.properties.src2
    else:
        mask = None
        for index in (1, 0):
            constant = operation.operands[index].value.owner
            if isinstance(constant, Operation) and constant.name in (
                I_MOV32ri,
                I_MOV64ri,
                I_MOV64ri32,
            ):
                mask = constant.properties.src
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


def _combine_compared_lea(operation: Operation) -> Operation | None:
    """Expose a displacement-only difference when a live CMP can share flags.

    CSE during placement merges the new SUB with its comparison; scheduling
    then repairs flag lifetimes as it does for every other shared subtraction.
    Leave unpaired LEAs untied and flag-free until the late combine.
    """
    name = operation.name
    if name not in (I_LEA32r, I_LEA64_32r, I_LEA64r):
        return None
    address = operation.properties.src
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
    cmp = I_CMP64ri32 if wide else I_CMP32ri
    source = operation.operands[0].value
    for use in source.uses:
        if not isinstance(use, OpOperand):
            continue
        comparison = use.owner
        if (
            comparison.name is not cmp
            or comparison.block is not operation.block
            or not comparison.results[0].uses
        ):
            continue
        immediate = comparison.properties.src2
        if wide:
            # A 64-bit CMP sign-extends its 32-bit encoded immediate.
            signed = (immediate + (1 << 31)) % (1 << 32) - (1 << 31)
            if constant.offset != -signed:
                continue
        elif (constant.offset + immediate) & ((1 << 32) - 1):
            continue
        op = I_SUB64ri32 if wide else I_SUB32ri
        combined = new_mi_operation(
            op, operation.block, op.properties_type(src2=immediate)
        )
        add_reg_op(combined, op.OP_src1, source)
        difference = add_reg_res(combined, op.RES_dst)
        add_reg_res(combined, op.RES_EFLAGS)
        replace_uses_with(operation.results[0], difference)
        invalidate_operation(operation)
        return combined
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
        return None
    setcc = source.owner
    op = I_SETCCm
    combined = new_mi_operation(
        op, operation.block, op.properties_type(cond=setcc.properties.cond)
    )
    add_state_op(combined, op.OP_state, operand_value(operation, I_MOV8mr.OP_state))
    add_reg_op(combined, op.OP_EFLAGS, operand_value(setcc, I_SETCCr.OP_EFLAGS))
    address = operation.properties.dst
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


def _combine_operation(ctx: CombineContext, operation: Operation) -> Operation | None:
    if operation.block is INVALID_BLOCK:
        # Removed by an earlier rewrite of this round.
        return None
    op = operation.name
    if op is I_SUB32rr:
        return _combine_sub32rr(ctx, operation)
    if op is I_MOV8mr:
        return _combine_byte_store(operation)
    if _combine_redundant_extension(ctx, operation):
        return None
    if combined := _combine_mask(operation):
        return combined
    if combined := _combine_compared_lea(operation):
        return combined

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
