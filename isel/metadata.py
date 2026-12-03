"""Update LLVM value references hidden in metadata, outside ordinary use lists."""

from __future__ import annotations

from collections.abc import Iterable, Iterator
from dataclasses import dataclass, field
from itertools import chain

from llvm_ir.function import Function
from llvm_ir.instructions import MetadataAsValue
from llvm_ir.metadata import MDSpecializedNode, MDTuple, Metadata, ValueAsMetadata
from llvm_ir.module import Module
from llvm_ir.values import Value


def _metadata_values(
    roots: Iterable[Metadata | None],
    seen: set[Metadata],
    excluded: set[Metadata] | None = None,
) -> Iterator[ValueAsMetadata]:
    for root in roots:
        pending = [root]
        while pending:
            node = pending.pop()
            if (
                node is None
                or node in seen
                or (excluded is not None and node in excluded)
            ):
                continue
            seen.add(node)
            if isinstance(node, ValueAsMetadata):
                yield node
            elif isinstance(node, MDTuple):
                pending.extend(node.operands)
            elif isinstance(node, MDSpecializedNode):
                pending.extend(operand for _, operand in node.fields)


def _function_roots(function: Function) -> Iterator[Metadata | None]:
    for _, node in function.metadata:
        yield node
    for block in function:
        for instruction in block:
            for _, node in instruction.metadata:
                yield node
            for operand in instruction.operands:
                if isinstance(operand, MetadataAsValue):
                    yield operand.metadata


def _replacement(value: Value, replacements: dict[Value, Value]) -> Value:
    while value in replacements:
        value = replacements[value]
    return value


@dataclass(slots=True)
class MetadataValueIndex:
    """Cache a module's numbered and named graphs during LLVM preparation.

    Module roots and graph edges are stable during this stage. A graph's
    ValueAsMetadata leaves can change values only through replace(), which
    keeps the reverse index up to date. Inline attachments remain local.
    """

    _module: Module | None = field(default=None, init=False, repr=False)
    _seen: set[Metadata] = field(default_factory=set, init=False, repr=False)
    _references: dict[Value, list[ValueAsMetadata]] = field(
        default_factory=dict, init=False, repr=False
    )

    def in_function(self, function: Function) -> list[ValueAsMetadata]:
        module = function.parent
        if self._module is not module:
            self._module = module
            self._seen.clear()
            self._references.clear()
            roots = chain(
                module.metadata_nodes.values(),
                (node for named in module.named_metadata for node in named.operands),
            )
            for reference in _metadata_values(roots, self._seen):
                self._references.setdefault(reference.value, []).append(reference)
        return list(_metadata_values(_function_roots(function), set(), self._seen))

    def replace(
        self, local_references: list[ValueAsMetadata], replacements: dict[Value, Value]
    ) -> None:
        for value in replacements:
            references = self._references.pop(value, None)
            if references is not None:
                replacement = _replacement(value, replacements)
                for reference in references:
                    reference.value = replacement
                self._references.setdefault(replacement, []).extend(references)
        for reference in local_references:
            reference.value = _replacement(reference.value, replacements)
