"""Drop a zero move into a register that a CBZ or CBNZ has proven zero.

`drop_known_zeros()` runs after register allocation, before
`expand_aarch64_moves()` writes the MOVi32imm and MOVi64imm pseudos out.
On the zero side of a CBZ or CBNZ the tested register holds zero until an
instruction writes it. Where every way into a block brings that fact for
the same tested value, a zero move into the register rewrites what it
already holds: the move goes, and its readers take the tested value, in
the same register. This is what llc's AArch64RedundantCopyElimination
does. A zero move that stays proves its register zero in the same way.
No value lives longer in a register than allocation made it, so neither
copies nor spills change; an edge block left with only its branch goes
away with block merging.

A fact ends at any instruction that writes the register or part of it,
calls and inline assembly by their clobber masks, and at a block argument
in the register. No fact crosses an edge that a call or inline assembly
ends in (an invoke's landing pad, a callbr's targets) or arrives at a
loop header, whose back edge comes from a block visited after it.

A W test proves only the low half. It removes a W zero move only where
an instruction wrote the tested value's W register, which clears the
upper half (`_writes_w()`); not a block argument, a reload or an output of
inline assembly, which may hold a dirty upper half. An X move needs an X
test.
See doc/aarch64_isel.md, "Zeros a branch proves".
"""

from __future__ import annotations

from graph.dfs import postorder
from ir.ir import (
    Block,
    BlockEdge,
    Operation,
    OperationName,
    Value,
    successor_blocks,
)
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import MIFunction
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    FixedRegisterResult,
    MIOperationName,
    RegisterClassResult,
    clobbered_register_units,
)
from mir.registers import assigned_register

from .gen import instructions as i
from .gen import registers as r
from .moves import MoveImmediateProperties, MOVi32imm, MOVi64imm

# A register's units -> the tested value it holds and whether the test
# read all 64 bits.
type _Facts = dict[int, tuple[Value, bool]]

# The outgoing edge on which the tested register is zero.
_ZERO_SIDE: dict[OperationName, int] = {
    i.I_CBZW: 0,
    i.I_CBZX: 0,
    i.I_CBNZW: 1,
    i.I_CBNZX: 1,
}


def drop_known_zeros(function: MIFunction) -> None:
    order = postorder((function.entry(),), successors=successor_blocks)
    order.reverse()
    done: dict[Block, _Facts] = {}
    for block in order:
        facts = _entry_facts(block, done)
        for op in list(block.operations):
            if _drop(op, facts):
                continue
            written = _written_units(op)
            if written:
                facts = {u: f for u, f in facts.items() if not u & written}
            if _is_zero_move(op):
                register = assigned_register(op.results[0])
                if register is not None:
                    facts[register.register_units] = (
                        op.results[0],
                        op.name is MOVi64imm,
                    )
        done[block] = facts


def _entry_facts(block: Block, done: dict[Block, _Facts]) -> _Facts:
    """The facts every way into `block` brings; none across an edge from a
    block not visited yet (a back edge) or into a join argument's register."""
    facts: _Facts | None = None
    for edge in block.ins:
        if edge.source not in done or _leaves_code(edge.source):
            return {}
        arrived = _edge_facts(edge, done[edge.source])
        if facts is None:
            facts = arrived
        else:
            facts = {
                u: f for u, f in facts.items() if u in arrived and arrived[u][0] is f[0]
            }
    if not facts:
        return {}
    for argument in block.arguments:
        register = assigned_register(argument)
        if register is not None:
            units = register.register_units
            facts = {u: f for u, f in facts.items() if not u & units}
    return facts


def _edge_facts(edge: BlockEdge, facts: _Facts) -> _Facts:
    branch = edge.source.operations[-1] if edge.source.operations else None
    if branch is None or branch.name not in _ZERO_SIDE:
        return facts
    if edge.source.outs[_ZERO_SIDE[branch.name]] is not edge:
        return facts
    tested = branch.operands[0].value
    register = assigned_register(tested)
    if register is None or register is r.R_XZR:
        return facts
    wide = branch.name in (i.I_CBZX, i.I_CBNZX)
    units = register.register_units
    out = {u: f for u, f in facts.items() if not u & units}
    out[units] = (tested, wide)
    return out


def _leaves_code(block: Block) -> bool:
    """Whether `block` ends in a call or inline assembly, whose edges (an
    invoke's landing pad, the targets of a callbr) the callee enters."""
    branch = block.operations[-1] if block.operations else None
    return branch is not None and (
        branch.has_trait(IS_CALL) or branch.has_trait(MI_CLOBBERS)
    )


def _is_zero_move(op: Operation) -> bool:
    return (
        op.name in (MOVi32imm, MOVi64imm) and not op.props(MoveImmediateProperties).imm
    )


def _drop(op: Operation, facts: _Facts) -> bool:
    """Remove `op` if it moves zero into a register that holds a value
    proven zero at its width."""
    if not _is_zero_move(op):
        return False
    register = assigned_register(op.results[0])
    if register is None:
        return False
    fact = facts.get(register.register_units)
    if fact is None:
        return False
    tested, wide = fact
    if not _proves(op, tested, wide):
        return False
    replace_uses_with(op.results[0], tested)
    invalidate_operation(op)
    return True


def _proves(op: Operation, tested: Value, wide: bool) -> bool:
    """Whether a zero test of `tested`, of all 64 bits if `wide`, proves
    its register holds what the zero move `op` writes."""
    if op.name is MOVi64imm:
        return wide and _bits(tested) == 64
    return not wide and _bits(tested) == 32 and _writes_w(tested.owner)


def _writes_w(owner: object) -> bool:
    """Whether an instruction wrote the W register of the value `owner`
    defines, which clears its upper half. Every AArch64 instruction that
    writes W does, and so does the expansion of MOVi32imm. Other pseudos do
    not count: a reload from the stack, inline assembly (which may write X
    or nothing), and a block argument, which may hold what a truncation of
    an X value named without an instruction."""
    if not isinstance(owner, Operation):
        return False
    name = owner.name
    return name is MOVi32imm or (
        isinstance(name, MIOperationName) and name.asmstring is not None
    )


def _bits(value: Value) -> int | None:
    """The width of a register class value: 64 for an X register, 32 for a
    W register, whose writer cleared the upper half."""
    typ = value.type
    if isinstance(typ, FixedRegisterResult):
        # An argument or result at a call: all of an X register, or an
        # upper half nobody cleared.
        if typ.subregister_index is None and typ.register in r.CLS_GPR64:
            return 64
        return None
    if not isinstance(typ, RegisterClassResult):
        return None
    if typ.subregister_index is r.AArch64SubReg.sub_32:
        return 32
    cls = typ.register_class
    return cls.size_bits if cls is not None else None


def _written_units(op: Operation) -> int:
    units = clobbered_register_units(op)
    for result in op.results:
        register = assigned_register(result)
        if register is not None:
            units |= register.register_units
    return units
