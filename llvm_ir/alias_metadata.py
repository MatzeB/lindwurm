"""LLVM's alias metadata, as facts that stand on their own without the nodes.

`!tbaa` tags an access with a struct-path type: the base type, the access
type and the offset of the access in the base. Type nodes form a DAG under
one root: a scalar type `!{!"int", !parent, i64 0}` names its parent, a
struct type `!{!"S", !field0, i64 off0, !field1, i64 off1, ...}` its fields
by offset. tbaa_tag() reads a tag into a TBAATag, which holds what LLVM's
TypeBasedAAResult looks at: the types from the base at the offset down to
the root (`path`, the offset into each), the access type and its ancestors
(`chain`). Type nodes are named by their `!N`, unique in a module.
tbaa_disjoint() is TypeBasedAAResult's matchAccessTags(): two accesses
whose types do not allow one to be part of the other never share a byte.
Only the struct-path format clang emits is read; any other tag, and an
access type with several fields, an access of a whole struct, is no fact.

`!alias.scope` and `!noalias` are lists of scopes, each a distinct node in
a domain; inlining makes one per `noalias` argument of the inlined callee.
alias_scopes() reads a list into (scope, domain) pairs by their `!N`.
scopes_disjoint() is ScopedNoAliasAAResult::alias(): A and B are disjoint
when, in some domain of B's `!noalias` list, A has scopes and all of them
are in that list, or the other way round.

An access made of several (merged_alias_facts()) keeps a TBAA tag all of
them share and LLVM's combination of the scopes: the scopes of the domains
every part has scopes in, and the `!noalias` scopes every part names. A
part of one access may keep its facts; leaving any out is always correct.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from .constants import ConstantInt
from .metadata import MDString, MDTuple, Metadata, ValueAsMetadata

type Scopes = tuple[tuple[int, int], ...]


@dataclass(frozen=True, slots=True)
class TBAATag:
    """A struct-path TBAA tag: the access type, its ancestors from itself to
    the root, and the types from the base at the access's offset down to
    the root with the offset into each, all as their `!N`."""

    access: int
    chain: tuple[int, ...]
    path: tuple[tuple[int, int], ...]

    @property
    def base(self) -> int:
        return self.path[0][0]

    @property
    def offset(self) -> int:
        return self.path[0][1]


_PATH_LIMIT = 64


def _integer(operand: Metadata | None) -> int | None:
    if isinstance(operand, ValueAsMetadata) and isinstance(operand.value, ConstantInt):
        return operand.value.value
    return None


def _type_node(operand: Metadata | None) -> MDTuple | None:
    if (
        isinstance(operand, MDTuple)
        and operand.number is not None
        and operand.operands
        and isinstance(operand.operands[0], MDString)
    ):
        return operand
    return None


def _field(node: MDTuple, offset: int) -> tuple[MDTuple, int] | bool | None:
    """The field of a type node that holds `offset`, and the offset into
    it, as TBAAStructTypeNode::getField(); None at the root, False for a
    node not in the struct-path format."""
    operands = node.operands
    if len(operands) == 1:
        return None
    if len(operands) % 2 == 0:
        return False
    fields: list[tuple[MDTuple, int]] = []
    for index in range(1, len(operands), 2):
        child = _type_node(operands[index])
        start = _integer(operands[index + 1])
        if child is None or start is None:
            return False
        fields.append((child, start))
    # The last field starting at or before the offset; the fields are in
    # offset order.
    chosen = fields[-1]
    for position, (_, start) in enumerate(fields):
        if start > offset:
            if position == 0:
                return False
            chosen = fields[position - 1]
            break
    child, start = chosen
    return child, offset - start


def _path(node: MDTuple, offset: int) -> tuple[tuple[int, int], ...] | None:
    path: list[tuple[int, int]] = []
    current: MDTuple | None = node
    while current is not None:
        if len(path) == _PATH_LIMIT:
            return None
        assert current.number is not None
        path.append((current.number, offset))
        found = _field(current, offset)
        if found is False:
            return None
        if found is None:
            break
        assert isinstance(found, tuple)
        current, offset = found
    return tuple(path)


def tbaa_tag(node: Metadata) -> TBAATag | None:
    """The struct-path tag `!{!base, !access, i64 offset}` (an optional
    fourth operand marks constant memory), or None."""
    if not isinstance(node, MDTuple) or len(node.operands) not in (3, 4):
        return None
    base = _type_node(node.operands[0])
    access = _type_node(node.operands[1])
    offset = _integer(node.operands[2])
    if base is None or access is None or offset is None or offset < 0:
        return None
    if len(access.operands) > 3:
        # An access of a struct as a whole: LLVM's rules would set it apart
        # from an access of one of its fields through a pointer to the
        # field's type. No fact is safer.
        return None
    path = _path(base, offset)
    chain = _path(access, 0)
    if path is None or chain is None:
        return None
    assert access.number is not None
    return TBAATag(access.number, tuple(number for number, _ in chain), path)


def _subobject(base: TBAATag, sub: TBAATag, common: int) -> bool | None:
    """TypeBasedAAResult's mayBeAccessToSubobjectOf(): None when `sub` is no
    access into `base`'s object, otherwise whether they may alias."""
    if base.access == base.base == common:
        return True
    for number, offset in base.path:
        if number == sub.base:
            return (
                offset == sub.offset or number == base.access or sub.base == sub.access
            )
    return None


def tbaa_disjoint(first: TBAATag, second: TBAATag) -> bool:
    """Whether accesses with these tags never share a byte."""
    if first == second:
        return False
    common = next((number for number in first.chain if number in second.chain), None)
    if common is None:
        return False
    found = _subobject(first, second, common)
    if found is None:
        found = _subobject(second, first, common)
    # Neither is an access into the other's object, or one is but at a
    # place the other cannot be: matchAccessTags() proves no alias.
    return found is not True


def alias_scopes(node: Metadata) -> Scopes | None:
    """The (scope, domain) pairs of an `!alias.scope` or `!noalias` list,
    or None if the list is not one."""
    if not isinstance(node, MDTuple):
        return None
    pairs: list[tuple[int, int]] = []
    for scope in node.operands:
        if (
            not isinstance(scope, MDTuple)
            or scope.number is None
            or len(scope.operands) < 2
        ):
            return None
        domain = scope.operands[1]
        if not isinstance(domain, MDTuple) or domain.number is None:
            return None
        pairs.append((scope.number, domain.number))
    return tuple(pairs)


def _may_alias_in_scopes(scopes: Scopes | None, noalias: Scopes | None) -> bool:
    if not scopes or not noalias:
        return True
    for domain in {domain for _, domain in noalias}:
        in_domain = {scope for scope, d in scopes if d == domain}
        if in_domain and in_domain <= {scope for scope, d in noalias if d == domain}:
            return False
    return True


def scopes_disjoint(
    first_scopes: Scopes | None,
    first_noalias: Scopes | None,
    second_scopes: Scopes | None,
    second_noalias: Scopes | None,
) -> bool:
    """Whether the scope lists of two accesses keep them apart."""
    return not _may_alias_in_scopes(
        first_scopes, second_noalias
    ) or not _may_alias_in_scopes(second_scopes, first_noalias)


@dataclass(frozen=True, slots=True)
class AliasFacts:
    tbaa: TBAATag | None = None
    alias_scopes: Scopes | None = None
    noalias_scopes: Scopes | None = None


@dataclass(slots=True)
class AliasFactPool:
    """Canonical alias facts within one module, including decoded LLVM nodes."""

    _tags: dict[TBAATag, TBAATag] = field(default_factory=dict)
    _scopes: dict[Scopes, Scopes] = field(default_factory=dict)
    _tag_nodes: dict[Metadata, TBAATag | None] = field(default_factory=dict)
    _scope_nodes: dict[Metadata, Scopes | None] = field(default_factory=dict)

    def intern_tag(self, tag: TBAATag | None) -> TBAATag | None:
        return self._tags.setdefault(tag, tag) if tag is not None else None

    def intern_scopes(self, scopes: Scopes | None) -> Scopes | None:
        return self._scopes.setdefault(scopes, scopes) if scopes is not None else None

    def tag_from_node(self, node: Metadata) -> TBAATag | None:
        if node not in self._tag_nodes:
            self._tag_nodes[node] = self.intern_tag(tbaa_tag(node))
        return self._tag_nodes[node]

    def scopes_from_node(self, node: Metadata) -> Scopes | None:
        if node not in self._scope_nodes:
            self._scope_nodes[node] = self.intern_scopes(alias_scopes(node))
        return self._scope_nodes[node]


def merged_alias_facts(parts: list[AliasFacts], pool: AliasFactPool) -> AliasFacts:
    """The facts an access made of `parts` may keep."""
    if not parts:
        return AliasFacts()
    first = parts[0]
    tbaa = first.tbaa if all(part.tbaa == first.tbaa for part in parts) else None
    scopes: Scopes | None = None
    if all(part.alias_scopes for part in parts):
        domains = set.intersection(
            *({domain for _, domain in part.alias_scopes or ()} for part in parts)
        )
        merged = {
            pair
            for part in parts
            for pair in part.alias_scopes or ()
            if pair[1] in domains
        }
        scopes = tuple(sorted(merged)) or None
    noalias: Scopes | None = None
    if all(part.noalias_scopes for part in parts):
        common = set.intersection(*(set(part.noalias_scopes or ()) for part in parts))
        noalias = tuple(sorted(common)) or None
    return AliasFacts(
        pool.intern_tag(tbaa), pool.intern_scopes(scopes), pool.intern_scopes(noalias)
    )
