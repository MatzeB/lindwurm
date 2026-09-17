from __future__ import annotations

from ir.ir import TERMINATOR, Block, Operation, OperationName, Region
from ir.verify import VerifyContext, check_block


def make_block(region: Region, name: str) -> Block:
    block = Block(parent=region)
    block.name = name
    region.blocks.append(block)
    terminator = OperationName("branch")
    terminator.traits.add(TERMINATOR)
    block.operations.append(Operation(terminator, block))
    return block


def verify_region(region: Region) -> list[str]:
    ctx = VerifyContext()
    for block in region.blocks:
        check_block(ctx, region, block)
    return ctx.errors
