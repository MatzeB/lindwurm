"""Reuse arithmetic NZCV in scheduled blocks before register allocation,
and, before emission, drop a compare whose equal flags survive from the
single predecessor (reuse_surviving_aarch64_compares())."""

from __future__ import annotations

from collections.abc import KeysView
from dataclasses import fields
from typing import Protocol, cast

from ir.ir import Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import SCHEDULED, MIFunction, is_landing_pad
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    MIOperationProperties,
    RegisterClassResult,
    WriteRegister,
    clobbered_register_units,
    operand_constraints,
)

from .gen import instructions as i
from .gen import registers as r
from .instruction_lists import FLAG_SETTING_FORMS

_COMPARE = frozenset(FLAG_SETTING_FORMS.values())
_SWAP = {0: 0, 1: 1, 2: 9, 3: 8, 8: 3, 9: 2, 10: 13, 11: 12, 12: 11, 13: 10}
_ZERO = {0: 0, 1: 1, 10: 5, 11: 4}  # EQ, NE, GE as PL, LT as MI


class _Immediate(Protocol):
    imm: int


class _Condition(Protocol):
    cond: int


def _match(
    op: Operation, form: MIOperationName, cmp: Operation, cond: int
) -> int | None:
    if op.results[0] is cmp.operands[0].value:
        word = cast(WriteRegister, form.RES_Rd).constraint is r.CLS_GPR32
        # TST of the masked result with the same mask.
        if (
            form in (i.I_ANDSWri, i.I_ANDSXri)
            and cmp.name is form
            and cast(_Immediate, op.properties).imm
            == cast(_Immediate, cmp.properties).imm
        ):
            return cond
        compare = i.I_SUBSWri if word else i.I_SUBSXri
        if cmp.name is not compare or cast(_Immediate, cmp.properties).imm != 0:
            return None
        # ANDS clears V. ADD/SUB can leave V set, so only use N and Z.
        logical = form in (i.I_ANDSWri, i.I_ANDSXri, i.I_ANDSWrs, i.I_ANDSXrs)
        return cond if logical and cond in (12, 13) else _ZERO.get(cond)
    if cmp.name is not form:
        return None
    props = op.props(MIOperationProperties)
    if any(
        getattr(props, f.name) != getattr(cmp.properties, f.name)
        for f in fields(props)
        if f.init
    ):
        return None
    # The same subtraction supplies all four flags. A negative immediate
    # compare is already encoded as ADDS of the corresponding positive one.
    if all(a.value is b.value for a, b in zip(op.operands, cmp.operands, strict=True)):
        return cond
    if (
        form in (i.I_SUBSWrs, i.I_SUBSXrs)
        and isinstance(props, (i.SUBWrsProperties, i.SUBXrsProperties))
        and not props.shift
        and op.operands[0].value is cmp.operands[1].value
        and op.operands[1].value is cmp.operands[0].value
    ):
        return _SWAP.get(cond)
    return None


def _reuse(block: Block, index: int, cmp: Operation) -> bool:
    if (
        cmp.results[0].uses
        or not isinstance(cmp.results[0].type, RegisterClassResult)
        or len(cmp.results[1].uses) != 1
    ):
        return False
    (use,) = cmp.results[1].uses
    if not isinstance(use, OpOperand) or use.owner.block is not block:
        return False
    reader = use.owner
    if not hasattr(reader.properties, "cond"):
        return False
    condition = cast(_Condition, reader.properties)
    # These backwards walks are disjoint. Each compare writes NZCV.
    for pos in range(index - 1, -1, -1):
        op = block.operations[pos]
        if clobbered_register_units(op) & r.R_NZCV.register_units or any(
            isinstance(c, FixedRegisterOperand) and c.expected_register is r.R_NZCV
            for c in operand_constraints(op)
        ):
            break
        if reader.name is i.I_Bcc and (
            pos != index - 1 or block.operations[index + 1] is not reader
        ):
            break
        form = FLAG_SETTING_FORMS.get(op.name)
        if form is None or not isinstance(
            result := op.results[0].type, RegisterClassResult
        ):
            continue
        if isinstance(op.properties, i.ADDXriProperties) and not isinstance(
            op.properties.imm, int
        ):
            continue
        cond = _match(op, form, cmp, condition.cond)
        if cond is None:
            continue
        props = op.props(MIOperationProperties)
        new = form.properties_type(
            **{f.name: getattr(props, f.name) for f in fields(props) if f.init}
        )
        new.operand_constraints = props.operand_constraints
        op.name = form
        op.properties = new
        # The flag-setting forms encode ZR for destination 31, never SP.
        if result.register_class is r.CLS_GPR64sp:
            result.register_class = r.CLS_GPR64
        elif result.register_class is r.CLS_GPR32sp:
            result.register_class = r.CLS_GPR32
        condition.cond = cond
        replace_uses_with(cmp.results[1], op.add_result(FixedRegisterResult(r.R_NZCV)))
        return True
    return False


def _writes_flags(op: Operation) -> bool:
    return bool(clobbered_register_units(op) & r.R_NZCV.register_units) or any(
        isinstance(result.type, FixedRegisterResult)
        and result.type.register is r.R_NZCV
        for result in op.results
    )


def _repeat(
    block: Block, index: int, cmp: Operation, removed: KeysView[Operation]
) -> bool:
    """Drop a compare equal to the one NZCV still holds, as selection
    repeats a compare for each reader (`_condition_readers()`). Readers in
    between keep the flags; a B.cond keeps its own compare beside it for
    fusion."""
    if cmp.results[0].uses or len(cmp.results) != 2:
        return False
    flags = cmp.results[1]
    if not flags.uses or any(
        not isinstance(use, OpOperand)
        or use.owner.block is not block
        or use.owner.name is i.I_Bcc
        for use in flags.uses
    ):
        return False
    for pos in range(index - 1, -1, -1):
        op = block.operations[pos]
        if op in removed or not _writes_flags(op):
            continue
        if (
            op.name is not cmp.name
            or len(op.results) != 2
            or any(
                a.value is not b.value
                for a, b in zip(op.operands, cmp.operands, strict=True)
            )
            or any(
                getattr(op.properties, f.name) != getattr(cmp.properties, f.name)
                for f in fields(op.props(MIOperationProperties))
                if f.init
            )
        ):
            return False
        replace_uses_with(flags, op.results[1])
        return True
    return False


def reuse_aarch64_flags(function: MIFunction) -> None:
    """Extend a local flag lifetime only across instructions independent of
    NZCV, or across readers of the flags a repeated compare would set."""
    assert function.has_property(SCHEDULED)
    for block in function.blocks:
        removed: dict[Operation, None] = {}
        for k, op in enumerate(block.operations):
            if op.name in _COMPARE and (
                _repeat(block, k, op, removed.keys()) or _reuse(block, k, op)
            ):
                removed[op] = None
        for op in removed:
            invalidate_operation(op)


# Operations one search for surviving flags looks at (_surviving()).
_SURVIVAL_BUDGET = 64


def _same_compare(a: Operation, b: Operation) -> bool:
    return (
        a.name is b.name
        and len(a.results) == 2
        and not a.results[0].uses
        and len(a.operands) == len(b.operands)
        and all(x.value is y.value for x, y in zip(a.operands, b.operands, strict=True))
        and operand_constraints(a) == operand_constraints(b)
        and all(
            getattr(a.properties, f.name) == getattr(b.properties, f.name)
            for f in fields(a.props(MIOperationProperties))
            if f.init and f.name != "operand_constraints"
        )
    )


def _surviving(cmp: Operation, entry: Block) -> Value | None:
    """The NZCV result of a compare equal to `cmp` whose flags nothing
    writes on the way to it: back through the block, then through each
    single predecessor, at most _SURVIVAL_BUDGET operations; None where a
    join, a landing pad or the entry ends the way first."""
    block = cmp.block
    end = block.operations.index(cmp)
    budget = _SURVIVAL_BUDGET
    seen: set[Block] = set()
    while block not in seen:
        seen.add(block)
        for previous in reversed(block.operations[:end]):
            if previous.name is cmp.name and _same_compare(previous, cmp):
                return previous.results[1]
            if _writes_flags(previous):
                return None
            budget -= 1
            if not budget:
                return None
        if block is entry or len(block.ins) != 1 or is_landing_pad(block):
            return None
        block = block.ins[0].source
        end = len(block.operations)
    return None


def reuse_surviving_aarch64_compares(function: MIFunction) -> None:
    """Drop a register compare whose flags an equal compare, in the block or
    a chain of single predecessors, left unchanged: a switch tree tests its
    pivot for less than in one block and for equality in the next, and
    selection compares again there. It runs last, before emission, so that
    no later pass puts a flag write or a second predecessor in between;
    x86 does the same after allocation (doc/x86_flags.md)."""
    entry = function.entry()
    for block in function.blocks:
        for op in reversed(block.operations.copy()):
            if op.name not in _COMPARE or len(op.results) != 2:
                continue
            if op.results[0].uses or not op.results[1].uses:
                continue
            flags = _surviving(op, entry)
            if flags is not None:
                replace_uses_with(op.results[1], flags)
                invalidate_operation(op)
