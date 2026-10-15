"""Find LLVM value references hidden in metadata, outside ordinary use lists."""

from __future__ import annotations

from identity import IdentityKey, identity_key
from llvm_ir.function import Function
from llvm_ir.instructions import MetadataAsValue
from llvm_ir.metadata import MDSpecializedNode, MDTuple, Metadata, ValueAsMetadata


def metadata_values(function: Function) -> list[ValueAsMetadata]:
    """Metadata references aren't represented in Value.uses."""
    seen: set[IdentityKey[Metadata]] = set()
    values: list[ValueAsMetadata] = []

    def visit(metadata: Metadata | None) -> None:
        if metadata is None or identity_key(metadata) in seen:
            return
        seen.add(identity_key(metadata))
        if isinstance(metadata, ValueAsMetadata):
            values.append(metadata)
        elif isinstance(metadata, MDTuple):
            for operand in metadata.operands:
                visit(operand)
        elif isinstance(metadata, MDSpecializedNode):
            for _, operand in metadata.fields:
                visit(operand)

    for node in function.parent.metadata_nodes.values():
        visit(node)
    for named in function.parent.named_metadata:
        for node in named.operands:
            visit(node)
    for _, node in function.metadata:
        visit(node)
    for block in function:
        for instruction in block:
            for _, node in instruction.metadata:
                visit(node)
            for operand in instruction.operands:
                if isinstance(operand, MetadataAsValue):
                    visit(operand.metadata)
    return values
