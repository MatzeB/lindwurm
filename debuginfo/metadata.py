"""Read LLVM's debug metadata: typed field access on `DI*` nodes.

`llvm_ir/metadata.py` keeps a specialized node as its kind and labeled
fields; this module reads them as debug info: `DI(node).string("name")` is
the bytes of `name: "x"`, `DI(node).integer("line")` the line or 0,
`DI(node).node("type")` the type node or None, `DI(node).words("flags")` the
flag words of `flags: DIFlagPrototyped | DIFlagArtificial`. A view reads
the node's few fields into a dictionary when it is made.

`debug_units()` gives the compile units of a module, `emitted_units()` those
that ask for debug information to be written, `dwarf_version()` the
version its module flag asks for, `subprogram_of()` the subprogram attached
to a function, and `scope_subprogram()` the one a lexical block is in.
"""

from __future__ import annotations

from collections.abc import Iterator

from llvm_ir.constants import ConstantInt
from llvm_ir.globals import GlobalObject
from llvm_ir.metadata import (
    MDFieldString,
    MDInteger,
    MDKeyword,
    MDNode,
    MDSpecializedNode,
    MDString,
    MDTuple,
    Metadata,
    ValueAsMetadata,
)
from llvm_ir.metadata_kinds import MD_DBG
from llvm_ir.module import Module


class DI:
    """A view of one specialized debug-info node."""

    __slots__ = ("fields", "md")

    def __init__(self, node: MDNode) -> None:
        assert isinstance(node, MDSpecializedNode), node
        self.md = node
        self.fields = {name: value for name, value in node.fields if name is not None}

    @property
    def kind(self) -> str:
        return self.md.kind

    def string(self, name: str) -> bytes:
        """A string field, empty when absent."""
        value = self.fields.get(name)
        if isinstance(value, (MDFieldString, MDString)):
            return value.value
        return b""

    def integer(self, name: str, default: int = 0) -> int:
        value = self.fields.get(name)
        if isinstance(value, MDInteger):
            return value.value
        if isinstance(value, MDKeyword) and len(value.words) == 1:
            word = value.words[0]
            if word in ("true", "false"):
                return int(word == "true")
        if isinstance(value, ValueAsMetadata) and isinstance(value.value, ConstantInt):
            return value.value.value
        return default

    def boolean(self, name: str) -> bool:
        value = self.fields.get(name)
        return isinstance(value, MDKeyword) and value.words == ("true",)

    def words(self, name: str) -> tuple[str, ...]:
        """The words of a keyword field: `DW_TAG_member`, or flags joined
        by `|`; empty when absent."""
        value = self.fields.get(name)
        if isinstance(value, MDKeyword):
            return value.words
        return ()

    def keyword(self, name: str) -> str | None:
        words = self.words(name)
        return words[0] if len(words) == 1 else None

    def node(self, name: str) -> MDNode | None:
        """A node field, None for `null` or absent."""
        value = self.fields.get(name)
        return value if isinstance(value, MDNode) else None

    def operands(self, name: str) -> list[Metadata | None]:
        """The operands of a tuple field such as `elements: !{...}`."""
        value = self.fields.get(name)
        if isinstance(value, MDTuple):
            return value.operands
        return []

    def nodes(self, name: str) -> Iterator[MDNode]:
        """The nodes of a tuple field, skipping `null`."""
        for operand in self.operands(name):
            if isinstance(operand, MDNode):
                yield operand


def is_kind(node: Metadata | None, kind: str) -> bool:
    return isinstance(node, MDSpecializedNode) and node.kind == kind


def debug_units(module: Module) -> list[MDNode]:
    """The compile units `!llvm.dbg.cu` lists, in order."""
    units: list[MDNode] = []
    for named in module.named_metadata:
        if named.name == "llvm.dbg.cu":
            units.extend(
                node for node in named.operands if is_kind(node, "DICompileUnit")
            )
    return units


def emitted_units(module: Module) -> list[MDNode]:
    """The compile units whose emission kind asks for debug information."""
    return [
        unit
        for unit in debug_units(module)
        if DI(unit).keyword("emissionKind") not in (None, "NoDebug")
    ]


def dwarf_version(module: Module) -> int:
    """The version the `"Dwarf Version"` flag asks for, 4 without one, as
    llc."""
    version = module.module_flag("Dwarf Version")
    return 4 if version is None else version


def attachment(value: GlobalObject, kind: int = MD_DBG) -> MDNode | None:
    for name, node in value.metadata:
        if name == kind and isinstance(node, MDNode):
            return node
    return None


def subprogram_of(function: GlobalObject) -> MDNode | None:
    """The `DISubprogram` attached to `function` as `!dbg`, if any."""
    node = attachment(function)
    return node if is_kind(node, "DISubprogram") else None


def is_definition(subprogram: MDNode) -> bool:
    return "DISPFlagDefinition" in DI(subprogram).words("spFlags")


def scope_subprogram(scope: MDNode | None) -> MDNode | None:
    """The subprogram a local scope, such as a lexical block, is in."""
    while scope is not None and not is_kind(scope, "DISubprogram"):
        scope = DI(scope).node("scope")
    return scope
