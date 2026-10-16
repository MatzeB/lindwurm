"""Call frame information of the final code (doc/x86_unwind.md).

`cfi_rows()` reads a laid-out function as the emitter is about to write it
and says which `.cfi_*` directives go where: at the top of a block whose
description differs from where the block before it in the layout left off,
and after each instruction that changes the description. It needs nothing
but the MIR, which no earlier pass has to prepare for it; that the MIR
suffices is part of what it shows. The emitter calls it for a function with
unwind tables.

The description so far is the CFA: the stack pointer before the call that
entered the function. A forward data flow over the blocks follows how far
RSP, and RBP where a frame pointer is set up, are from it, through the
instructions that move them. The CFA is described relative to RSP where its
distance is known, and relative to RBP after a dynamic alloca, where only
the frame pointer's is.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum

from graph.dfs import postorder
from ir.ir import TERMINATOR, Block, Operation, successor_blocks
from mir.mifunction import BLOCKS_LAYOUTED, MIFunction
from mir.notes import Notes
from mir.registers import assigned_register
from mir.traits import UNSCHEDULED
from target.registers import Register

from .combine import operand_value
from .gen.instructions import (
    I_ADD64ri32,
    I_LEA64r,
    I_MOV64rr,
    I_POP64r,
    I_PUSH64r,
    I_SUB64ri32,
)
from .gen.registers import R_RBP, R_RSP
from .operands import AddressProperties
from .policy import function_policy


class CFIKind(Enum):
    # CFA = register + offset.
    DEF_CFA = "def_cfa"
    # CFA = the CFA's register + offset.
    DEF_CFA_OFFSET = "def_cfa_offset"
    # CFA = register + the CFA's offset.
    DEF_CFA_REGISTER = "def_cfa_register"


@dataclass(slots=True, frozen=True)
class CFIDirective:
    kind: CFIKind
    register: Register | None = None
    offset: int = 0

    def assembly(self) -> str:
        arguments: list[str] = []
        if self.register is not None:
            arguments.append(f"%{self.register.asmname}")
        if self.kind is not CFIKind.DEF_CFA_REGISTER:
            arguments.append(f"{self.offset:d}")
        return f".cfi_{self.kind.value} {', '.join(arguments)}"


@dataclass(slots=True)
class CFIRows:
    """The directives at the top of blocks and after operations."""

    at_top: dict[Block, list[CFIDirective]] = field(default_factory=dict)
    after: dict[Operation, list[CFIDirective]] = field(default_factory=dict)


# The return address the call pushed: on entry RSP is 8 below the CFA.
_ENTRY_OFFSET = -8


@dataclass(slots=True, frozen=True)
class _Frame:
    """How far RSP and RBP are from the CFA (their value minus it), where
    known; None where not."""

    rsp: int | None
    rbp: int | None


@dataclass(slots=True, frozen=True)
class _Row:
    """The CFA rule: CFA = register + offset."""

    register: Register
    offset: int


_ENTRY = _Frame(_ENTRY_OFFSET, None)
_INITIAL_ROW = _Row(R_RSP, -_ENTRY_OFFSET)


def _defines(operation: Operation, register: Register) -> bool:
    return any(assigned_register(result) is register for result in operation.results)


def _offset_of(register: Register | None, frame: _Frame) -> int | None:
    if register is R_RSP:
        return frame.rsp
    if register is R_RBP:
        return frame.rbp
    return None


def _defined_offset(operation: Operation, frame: _Frame) -> int | None:
    """How far the RSP or RBP `operation` defines is from the CFA."""
    name = operation.name
    if name is I_PUSH64r:
        return None if frame.rsp is None else frame.rsp - 8
    if name is I_POP64r:
        return None if frame.rsp is None else frame.rsp + 8
    if name in (I_ADD64ri32, I_SUB64ri32):
        source = _offset_of(
            assigned_register(operand_value(operation, I_ADD64ri32.OP_src1)), frame
        )
        if source is None:
            return None
        size = operation.properties.src2
        return source + size if name is I_ADD64ri32 else source - size
    if name is I_LEA64r:
        address = operation.properties.src
        assert isinstance(address, AddressProperties)
        if (
            address.base < 0
            or address.index >= 0
            or address.address is None
            or address.address.symbol_or_stackaddress is not None
        ):
            return None
        source = _offset_of(
            assigned_register(operation.operands[address.base].value), frame
        )
        return None if source is None else source + address.address.offset
    if name is I_MOV64rr:
        return _offset_of(assigned_register(operation.operands[0].value), frame)
    return None


def _step(operation: Operation, frame: _Frame) -> _Frame:
    """The frame after `operation`."""
    rsp, rbp = frame.rsp, frame.rbp
    if _defines(operation, R_RSP):
        rsp = _defined_offset(operation, frame)
    if _defines(operation, R_RBP):
        # A pop into RBP defines RSP too; only the RSP result moves by 8.
        rbp = None if operation.name is I_POP64r else _defined_offset(operation, frame)
    return _Frame(rsp, rbp)


def _meet(a: _Frame, b: _Frame) -> _Frame:
    return _Frame(a.rsp if a.rsp == b.rsp else None, a.rbp if a.rbp == b.rbp else None)


def _frames_at_entry(function: MIFunction) -> dict[Block, _Frame]:
    """The frame at the top of each block reachable from the entry."""
    order = list(reversed(postorder((function.entry(),), successor_blocks)))
    at_entry: dict[Block, _Frame] = {function.entry(): _ENTRY}
    changed = True
    while changed:
        changed = False
        for block in order:
            frame = at_entry.get(block)
            if frame is None:
                continue
            for operation in block.operations:
                frame = _step(operation, frame)
            for successor in successor_blocks(block):
                known = at_entry.get(successor)
                merged = frame if known is None else _meet(known, frame)
                if merged != known:
                    at_entry[successor] = merged
                    changed = True
    return at_entry


def _row(frame: _Frame, function: MIFunction) -> _Row:
    if frame.rsp is not None:
        return _Row(R_RSP, -frame.rsp)
    if frame.rbp is not None:
        return _Row(R_RBP, -frame.rbp)
    raise ValueError(f"@{function.name}: the CFA is neither RSP- nor RBP-relative here")


def _directive(old: _Row, new: _Row) -> CFIDirective:
    if old.register is new.register:
        return CFIDirective(CFIKind.DEF_CFA_OFFSET, offset=new.offset)
    if old.offset == new.offset:
        return CFIDirective(CFIKind.DEF_CFA_REGISTER, new.register)
    return CFIDirective(CFIKind.DEF_CFA, new.register, new.offset)


def cfi_rows(function: MIFunction) -> CFIRows:
    """The CFA rows of a laid-out function, in its block order: rows follow
    addresses, so each block is reconciled with the one before it."""
    assert function.has_property(BLOCKS_LAYOUTED)
    rows = CFIRows()
    at_entry = _frames_at_entry(function)
    emitted = _INITIAL_ROW
    for block in function.blocks[:-1]:
        frame = at_entry.get(block)
        if frame is None:
            continue
        row = _row(frame, function)
        if row != emitted:
            rows.at_top[block] = [_directive(emitted, row)]
            emitted = row
        for operation in block.operations:
            if operation.has_trait(UNSCHEDULED):
                continue
            frame = _step(operation, frame)
            if operation.has_trait(TERMINATOR):
                break
            after = _row(frame, function)
            if after != emitted:
                rows.after[operation] = [_directive(emitted, after)]
                emitted = after
    return rows


def cfi_notes(function: MIFunction) -> Notes:
    """The directives the emitter writes, as notes on the blocks and
    operations they belong to (`--print-analysis`): none for a function
    without unwind tables."""
    notes = Notes()
    if not function_policy(function).unwind_table:
        return notes
    rows = cfi_rows(function)
    for item, directives in (*rows.at_top.items(), *rows.after.items()):
        for directive in directives:
            notes.add(item, directive.assembly())
    return notes
