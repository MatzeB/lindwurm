from __future__ import annotations

from dataclasses import dataclass, field
from typing import cast

from ir.ir import (
    TERMINATOR,
    Block,
    Operation,
    OpResult,
    Region,
    Value,
)
from ir.mutate import invalidate_operation, replace_uses_with
from isel.isel import new_mi_operation
from mir.extension import (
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
)
from mir.traits import KEEP
from scheduler.schedule import block_rpo
from x86.isel import add_reg_op, add_reg_res

from .extension import x86_extension_rule
from .instructions import (
    I_AND32ri,
    I_AND64ri32,
    I_MOV32ri,
    I_MOV32rr,
    I_MOVSX32rr8,
    I_MOVSX32rr16,
    I_MOVSX64rr8,
    I_MOVSX64rr16,
    I_MOVSX64rr32,
    I_MOVZX32rr8,
    I_MOVZX32rr16,
    I_NEG32r,
    I_SUB32rr,
    MOV32riProperties,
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


def result(operation: Operation, spec: MIOperandSpec) -> OpResult:
    assert isinstance(spec, (WriteRegister, WriteState, AntiDependencyState))
    return operation.results[spec.result_index]


def _combine_sub32rr(ctx: CombineContext, operation: Operation) -> Operation | None:
    op = I_SUB32rr
    result_value = result(operation, op.RES_dst)

    if ctx.iteration >= 1:
        src1 = operand_value(operation, op.OP_src1)
        if isinstance(src1, OpResult):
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


# What an extension guarantees about its result, for instructions that leave
# the low bits of their operand as they are.
_EXTENDING: dict[object, Extensions] = {
    I_MOV32rr: (Extension(32, ExtensionKind.ZERO),),
    I_MOVZX32rr8: (Extension(8, ExtensionKind.ZERO),),
    I_MOVZX32rr16: (Extension(16, ExtensionKind.ZERO),),
    I_MOVSX32rr8: (
        Extension(8, ExtensionKind.SIGN, 32),
        Extension(32, ExtensionKind.ZERO),
    ),
    I_MOVSX32rr16: (
        Extension(16, ExtensionKind.SIGN, 32),
        Extension(32, ExtensionKind.ZERO),
    ),
    I_MOVSX64rr8: (Extension(8, ExtensionKind.SIGN),),
    I_MOVSX64rr16: (Extension(16, ExtensionKind.SIGN),),
    I_MOVSX64rr32: (Extension(32, ExtensionKind.SIGN),),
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


def _combine_operation(ctx: CombineContext, operation: Operation) -> Operation | None:
    if operation._block is None:
        # Removed by an earlier rewrite of this round.
        return None
    op = operation.name
    if op is I_SUB32rr:
        return _combine_sub32rr(ctx, operation)
    if _combine_redundant_extension(ctx, operation):
        return None

    no_use = True
    for result in operation.results:
        if result.uses:
            no_use = False
            break
    if no_use and not operation.has_trait(TERMINATOR) and not operation.has_trait(KEEP):
        assert operation._block is not None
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
