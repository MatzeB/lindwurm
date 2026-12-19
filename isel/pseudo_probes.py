"""Pseudo probes before the transfer: read from LLVM IR, and taken off it.

LLVM IR has a block's probe as a call of the intrinsic

    call void @llvm.pseudoprobe(i64 guid, i64 index, i32 attributes, i64 factor)

and a call's in the discriminator of its `!dbg` location. The intrinsic is
an instruction with side effects for whoever looks at a block, so the
pipeline's first stage takes the calls of it off the code before anything
else reads it (doc/pseudo_probes.md):

    probes = detach_pseudo_probes(llvm_function)   # by LLVM block

`CallProbes.probe()` reads the probe of a call, for the transfer. The
module's `!llvm.pseudo_probe_desc` says that it has probes; without it
nothing would find their functions, and as with llc there are none.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from hashlib import md5

from debuginfo.metadata import DI, is_kind, scope_subprogram
from llvm_ir.basic_block import BasicBlock
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.instructions import CallBase, Instruction
from llvm_ir.metadata import MDNode
from llvm_ir.metadata_kinds import MD_DBG
from llvm_ir.module import Module
from llvm_ir.transform import erase_instructions
from mir.pseudo_probe import ProbeKind, PseudoProbe

PROBE_INTRINSIC = "llvm.pseudoprobe"
PROBE_DESCRIPTORS = "llvm.pseudo_probe_desc"

_U64 = (1 << 64) - 1

# What the coroutine passes append to a function's name after the probes
# have their numbers, and in front of it ThinLTO to a local function's.
_COROUTINE_SUFFIXES = (b".cleanup", b".destroy", b".resume")
_PROMOTED = re.compile(rb"\.llvm\.[^.]*\Z")


def has_pseudo_probes(module: Module) -> bool:
    return any(named.name == PROBE_DESCRIPTORS for named in module.named_metadata)


def function_guid(linkage_name: bytes) -> int:
    """LLVM's GUID of an external function."""
    digest = md5(linkage_name, usedforsecurity=False).digest()
    return int.from_bytes(digest[:8], "little")


def _discriminator_probe(discriminator: int) -> tuple[int, ProbeKind, int] | None:
    """The index, kind and attributes in a discriminator, by LLVM's
    `PseudoProbeDwarfDiscriminator`; None if it is an ordinary one."""
    if discriminator & 7 != 7 or not discriminator & ~7:
        return None
    # Bit 28 says that the index shares its bits with a base discriminator.
    mask = 0x1FFF if discriminator & (1 << 28) else 0xFFFF
    kind = discriminator >> 26 & 3
    if kind > ProbeKind.DIRECT_CALL:
        return None
    return discriminator >> 3 & mask, ProbeKind(kind), discriminator >> 29 & 7


def _discriminator(location: DI) -> int:
    scope = location.node("scope")
    if not is_kind(scope, "DILexicalBlockFile"):
        return 0
    assert scope is not None
    return DI(scope).integer("discriminator")


@dataclass(slots=True)
class CallProbes:
    """Reads what `!dbg` locations say about probes, each node once."""

    _guids: dict[MDNode, int] = field(default_factory=dict)
    _stacks: dict[MDNode, tuple[tuple[int, int], ...]] = field(default_factory=dict)

    def probe(self, call: Instruction) -> PseudoProbe | None:
        """The probe of the call itself."""
        node = _location(call)
        if node is None:
            return None
        location = DI(node)
        found = _discriminator_probe(_discriminator(location))
        if found is None:
            return None
        index, kind, attributes = found
        if kind is ProbeKind.BLOCK:
            return None
        return PseudoProbe(
            self._guid(location),
            index,
            kind,
            attributes,
            self.inline_stack(location.node("inlinedAt")),
        )

    def inline_stack(self, site: MDNode | None) -> tuple[tuple[int, int], ...]:
        """The calls that code inlined at `site` came through, the outermost
        first; index 0 for a call without a probe."""
        if site is None:
            return ()
        stack = self._stacks.get(site)
        if stack is None:
            location = DI(site)
            found = _discriminator_probe(_discriminator(location))
            stack = (
                *self.inline_stack(location.node("inlinedAt")),
                (self._guid(location), 0 if found is None else found[0]),
            )
            self._stacks[site] = stack
        return stack

    def _guid(self, location: DI) -> int:
        subprogram = scope_subprogram(location.node("scope"))
        if subprogram is None:
            return function_guid(b"")
        guid = self._guids.get(subprogram)
        if guid is None:
            view = DI(subprogram)
            name = view.string("linkageName") or view.string("name")
            for suffix in _COROUTINE_SUFFIXES:
                name = name.removesuffix(suffix)
            name = _PROMOTED.sub(b"", name)
            guid = self._guids[subprogram] = function_guid(name)
        return guid


def _location(instruction: Instruction) -> MDNode | None:
    for kind, node in instruction.metadata or ():
        if kind == MD_DBG and isinstance(node, MDNode):
            return node
    return None


def _operand(call: CallBase, position: int) -> int:
    value = call.operands[CallBase.OP_target + 1 + position]
    assert isinstance(value, ConstantInt), value
    return value.value


def detach_pseudo_probes(
    llvm_function: Function,
) -> dict[BasicBlock, tuple[PseudoProbe, ...]]:
    """Erase the calls of `llvm.pseudoprobe`, and return the probes they
    were for each block that had any, none in a module without
    descriptors."""
    module = llvm_function.parent
    intrinsic = module.symbols.get(PROBE_INTRINSIC)
    if intrinsic is None or not intrinsic.uses:
        return {}
    reader = CallProbes() if has_pseudo_probes(module) else None
    result: dict[BasicBlock, tuple[PseudoProbe, ...]] = {}
    erased: set[Instruction] = set()
    for block in llvm_function.basic_blocks:
        probes: list[PseudoProbe] = []
        for instruction in block:
            if (
                not isinstance(instruction, CallBase)
                or instruction.operands[CallBase.OP_target] is not intrinsic
            ):
                continue
            erased.add(instruction)
            if reader is None:
                continue
            node = _location(instruction)
            site = None if node is None else DI(node).node("inlinedAt")
            probes.append(
                PseudoProbe(
                    _operand(instruction, 0) & _U64,
                    _operand(instruction, 1) & _U64,
                    ProbeKind.BLOCK,
                    _operand(instruction, 2),
                    reader.inline_stack(site),
                )
            )
        if probes:
            result[block] = tuple(probes)
    if erased:
        erase_instructions(llvm_function, erased.__contains__)
    return result
