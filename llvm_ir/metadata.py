"""Metadata, kept as the generic tree the textual IR spells out.

Nothing here interprets debug info: a specialized node such as
`!DIGlobalVariable(name: "x", line: 3)` is its name and its fields. That is
enough to carry metadata through the parser and print it back. Globals,
functions, and instructions carry attachments as integer kind IDs and nodes.
The module registers the names of custom kinds in textual order.

Metadata objects compare and hash by identity and use `object.__repr__`;
compare their explicit fields when content matters. The identity checks of
test/unit/test_identity.py include metadata subclasses, so a dataclass
cannot silently change this.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from .values import Value


class Metadata:
    """Anything that may follow a `!`, or stand as a metadata operand.

    Metadata compares and hashes by identity, including strings and other
    leaves. Inspect their fields when comparing content. Object repr avoids
    traversing cyclic or shared metadata graphs in diagnostics.
    """

    __slots__ = ()


type MetadataAttachment = tuple[int, Metadata]


@dataclass(slots=True, eq=False, repr=False)
class MDString(Metadata):
    """`!"text"`"""

    value: bytes


@dataclass(slots=True, eq=False, repr=False)
class MDFieldString(Metadata):
    """A plain `"text"` field of a specialized node, as in `name: "main"`."""

    value: bytes


@dataclass(slots=True, eq=False, repr=False)
class ValueAsMetadata(Metadata):
    """`i32 7`, `ptr @global`: a value used as a metadata operand."""

    value: Value


@dataclass(slots=True, eq=False, repr=False)
class MDKeyword(Metadata):
    """A bare word in a specialized node: `DW_TAG_base_type`, `FullDebug`,
    `true`, or flags joined by `|`."""

    words: tuple[str, ...]


@dataclass(slots=True, eq=False, repr=False)
class MDInteger(Metadata):
    """A plain integer field of a specialized node."""

    value: int


@dataclass(slots=True, eq=False, repr=False)
class MDNode(Metadata):
    """What a `!N` refers to. `distinct` nodes are never merged with a node
    of equal contents."""

    distinct: bool = False
    # The `!N` this node was defined as, None for one written inline.
    number: int | None = None


@dataclass(slots=True, eq=False, repr=False)
class MDTuple(MDNode):
    """`!{ ... }`; an operand may be `null`."""

    operands: list[Metadata | None] = field(default_factory=list)
    # Written without the `!`, as a field of a specialized node:
    # `!GenericDINode(tag: 3, operands: {!0, !1})`.
    bare: bool = False


@dataclass(slots=True, eq=False, repr=False)
class MDSpecializedNode(MDNode):
    """`!DIFile(filename: "a.c", directory: "/")`, `!DIExpression(DW_OP_deref)`:
    a named node with labeled fields, positional arguments, or neither."""

    kind: str = ""
    fields: list[tuple[str | None, Metadata | None]] = field(default_factory=list)


@dataclass(slots=True, eq=False, repr=False)
class MDForwardReference(MDNode):
    """Stands in for a `!N` used before its definition. The parser resolves
    every one of these; none survive in a parsed module."""


@dataclass(slots=True, eq=False, repr=False)
class NamedMetadata:
    """`!name = !{!0, !1}`"""

    name: str
    operands: list[MDNode] = field(default_factory=list)
