"""Costed x87 stack and local spill homes over allocated, laid-out MIR.

The planner keeps one stack resident and can keep a second value in private
scratch until its next x87 read. Across CFG edges every predecessor must
provide the same resident value (or corresponding block argument). A register
copy can disappear only if every final SSA use reads the x87 stack or the
exact-width spill instead. Calls, inline assembly, opaque x87 operations and
deep programs end stack residency. The local spill cannot cross blocks.
No MIR, scheduling, frame, or register-allocation decision is changed here.
"""

from __future__ import annotations

from collections import Counter
from collections.abc import Sequence
from dataclasses import dataclass, field

from analysis.block_frequency import compute_block_frequencies
from graph.loops import compute_loopinfo
from ir.ir import (
    Block,
    BlockEdge,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import MIFunction
from mir.mioperation import (
    IS_CALL,
    ControlFlowShape,
    MIOperationName,
    ReadRegister,
    WriteRegister,
)
from x86 import fp80
from x86 import fp80_expression as expression
from x86.gen.instructions import X87_STACK_BARRIERS, I_MOVAPSrr, I_VMOVAPSrr
from x86.inline_asm import I_INLINEASM
from x86.operands import RelocationType
from x86.traits import MAY_STORE


@dataclass(slots=True)
class RegionPlan:
    templates: dict[Operation, str] = field(default_factory=dict)
    before: dict[Operation, str] = field(default_factory=dict)
    drops: set[BlockEdge] = field(default_factory=set)


def program(operation: Operation) -> expression.ExpressionProgram | None:
    name = operation.name
    if isinstance(operation.properties, expression.ExpressionProperties):
        code = operation.properties.program
        return None if code.code.endswith("outst0") else code
    for kind, opcode in fp80.BINARY.items():
        if name is opcode:
            mnemonic = kind.name.removeprefix("f")
            return expression.ExpressionProgram(f"f80:2 f80:1 {mnemonic} out80")
    for pred, opcode in fp80.COMPARE.items():
        if name is opcode:
            return expression.ExpressionProgram(f"f80:2 f80:1 cmp.{pred.name}")
    for typ, opcode in fp80.EXTEND.items():
        if name is opcode:
            return expression.ExpressionProgram(
                f"f{32 if typ is fp80.typ_float else 64}:1 out80"
            )
    for typ, opcode in fp80.TRUNCATE.items():
        if name is opcode:
            return expression.ExpressionProgram(
                f"f80:1 outf{32 if typ is fp80.typ_float else 64}"
            )
    for bits, opcode in fp80.FROM_INT.items():
        if name is opcode:
            return expression.ExpressionProgram(f"s{bits}:1 out80")
    if name is fp80.FROM_UINT64:
        return expression.ExpressionProgram("u64:1 out80")
    for collection, suffix in ((fp80.TO_INT, ""), (fp80.TO_INT_TRUNCATE, "t")):
        for bits, opcode in collection.items():
            if name is opcode:
                return expression.ExpressionProgram(f"f80:1 outi{bits}{suffix}")
    for truncate, opcode in fp80.TO_UINT64.items():
        if name is opcode:
            return expression.ExpressionProgram(
                "f80:1 outui64t" if truncate else "f80:1 outui64"
            )
    if name is fp80.SQRT80:
        return expression.ExpressionProgram("f80:1 sqrt out80")
    if name is fp80.LOAD80:
        return expression.ExpressionProgram("mem80 out80")
    if name is fp80.STORE80:
        return expression.ExpressionProgram("f80:1 outmem80")
    return None


def _root(value: Value) -> Value:
    while isinstance(value.owner, Operation) and value.owner.name in (
        I_MOVAPSrr,
        I_VMOVAPSrr,
    ):
        name = value.owner.name
        assert isinstance(name, MIOperationName)
        spec = name.OP_src
        assert isinstance(spec, ReadRegister)
        value = value.owner.operands[spec.operand_index].value
    return value


def _inputs(
    operation: Operation, code: expression.ExpressionProgram
) -> dict[str, Value]:
    return {
        word: _root(operation.operands[int(word.split(":")[1])].value)
        for word in code.code.split()
        if word.startswith("f80:")
    }


def _output(operation: Operation, code: expression.ExpressionProgram) -> Value | None:
    if not code.code.endswith("out80"):
        return None
    name = operation.name
    assert isinstance(name, MIOperationName)
    spec = name.RES_dst
    assert isinstance(spec, WriteRegister)
    return operation.results[spec.result_index]


def _barrier(operation: Operation) -> bool:
    name = operation.name
    return (
        (
            isinstance(name, MIOperationName)
            and name.control_flow
            not in (
                ControlFlowShape.NONE,
                ControlFlowShape.JUMP,
                ControlFlowShape.CONDITIONAL,
            )
        )
        or name.has_trait(IS_CALL)
        or name is I_INLINEASM
        or name in fp80.OPCODES
        or isinstance(operation.properties, expression.ExpressionProperties)
        or name in X87_STACK_BARRIERS
    )


def _peak(code: expression.ExpressionProgram) -> int:
    depth = peak = 0
    for word in code.code.split():
        if ":" in word or word == "mem80":
            depth += 1
            peak = max(peak, depth)
        elif word in ("add", "sub", "mul", "div"):
            depth -= 1
        elif word in ("outui64", "outui64t"):
            peak = max(peak, depth + 2)
    return peak


def _incoming(edge: BlockEdge, wanted: Value) -> Value:
    if wanted.owner is edge.dest:
        return _root(edge.operands[wanted.number].value)
    return _root(wanted)


def _provides(
    block: Block,
    wanted: Value,
    entry: Value | None,
    programs: dict[Operation, expression.ExpressionProgram],
) -> bool:
    present = entry is not None and _root(entry) is wanted
    for operation in block.operations:
        code = programs.get(operation)
        if code is not None:
            if _peak(code) == 8:
                present = False
            if _output(operation, code) is wanted:
                present = True
        elif _barrier(operation):
            present = False
    return present


def _entries(
    function: MIFunction, programs: dict[Operation, expression.ExpressionProgram]
) -> tuple[dict[Block, Value], dict[Block, Value]]:
    entries: dict[Block, Value] = {}
    for block in function.blocks[1:-1]:
        choices: Counter[Value] = Counter()
        for operation in block.operations:
            code = programs.get(operation)
            if (code is None and _barrier(operation)) or (
                code is not None and _peak(code) == 8
            ):
                break
            if code is not None:
                choices.update(
                    value
                    for value in _inputs(operation, code).values()
                    if value.owner is block
                    or (
                        isinstance(value.owner, Operation)
                        and value.owner.block is not block
                    )
                )
        for candidate, _ in choices.most_common():
            if block.ins and all(
                _provides(edge.source, _incoming(edge, candidate), None, programs)
                or _incoming(edge, candidate).owner is edge.source
                for edge in block.ins
            ):
                entries[block] = candidate
                break
    # Removing an unimplementable entry may invalidate a predecessor's own
    # incoming mirror. The monotone fixed point terminates after <= blocks.
    while True:
        remove: set[Block] = set()
        exits: dict[Block, Value] = {}
        for target, wanted in entries.items():
            for edge in target.ins:
                source_value = _incoming(edge, wanted)
                if not _provides(
                    edge.source, source_value, entries.get(edge.source), programs
                ):
                    remove.add(target)
                previous = exits.get(edge.source)
                if previous is not None and previous is not source_value:
                    remove.add(target)
                    remove.update(
                        other.dest
                        for other in edge.source.outs
                        if other.dest in entries
                    )
                exits[edge.source] = source_value
        if not remove:
            return entries, exits
        for block in remove:
            entries.pop(block, None)


def _next_use(
    operations: Sequence[Operation],
    start: int,
    value: Value | None,
    programs: dict[Operation, expression.ExpressionProgram],
    wanted: Value | None,
) -> int:
    if value is None:
        return len(operations) + 2
    for index in range(start, len(operations)):
        operation = operations[index]
        code = programs.get(operation)
        if code is not None:
            if value in _inputs(operation, code).values():
                return index
            if _peak(code) == 8:
                break
        elif _barrier(operation):
            break
    return len(operations) if value is wanted else len(operations) + 1


def _scratch_b(operation: Operation) -> tuple[int, Value] | None:
    """Recognize the layout of the local frame scratch area."""
    assert isinstance(operation.properties, fp80.ScratchProperties)
    props = operation.properties
    base = props.b.base
    address = props.b.address
    if base < 0 or address is None:
        return None
    value = operation.operands[base].value
    for scratch, offset in (
        (props.a, -16),
        (props.b, 0),
        (props.cw, 16),
        (props.trunc_cw, 18),
    ):
        addr = scratch.address
        if (
            scratch.index >= 0
            or scratch.segment is not None
            or scratch.base < 0
            or operation.operands[scratch.base].value is not value
            or addr is None
            or addr.relocation is not RelocationType.ABSOLUTE
            or addr.symbol_or_stackaddress is not None
            or addr.offset != address.offset + offset
        ):
            return None
    return address.offset, value


@dataclass(slots=True)
class _Expansion:
    code: expression.ExpressionProgram
    resident: str | None
    keep: bool
    consume: bool
    omit_copy: bool = False
    spill_input: str | None = None

    def assembly(self, xmm_reads: set[int] | None = None) -> str:
        return expression.assembly(
            self.code,
            self.resident,
            keep_result=self.keep,
            consume_resident=self.consume,
            materialize=not self.omit_copy,
            spill_input=self.spill_input,
            xmm_reads=xmm_reads,
        )


def _spill_homes(
    function: MIFunction,
    expansions: dict[Operation, _Expansion],
    x87_uses: set[OpOperand],
) -> None:
    # The second scratch slot can hold one otherwise nonresident value, local
    # to a block. A kept value whose register copy is already redundant does
    # not overwrite this slot. Unknown memory writes invalidate the home.
    spilled: dict[Value, _Expansion] = {}
    for block in function.blocks[:-1]:
        spill: Value | None = None
        address: tuple[int, Value] | None = None
        for operation in block.operations:
            expansion = expansions.get(operation)
            if expansion is None:
                if _barrier(operation) or operation.name.has_trait(MAY_STORE):
                    spill = None
                continue
            slot = _scratch_b(operation)
            if spill is not None and (slot is None or slot != address):
                spill = None
            if spill is not None:
                for word, value in _inputs(operation, expansion.code).items():
                    if value is spill:
                        expansion.spill_input = word
                        reads: set[int] = set()
                        expansion.assembly(reads)
                        index = int(word.split(":")[1])
                        if index not in reads:
                            x87_uses.add(operation.operands[index])
                        break
            output = _output(operation, expansion.code)
            if output is not None and not expansion.keep and slot is not None:
                spill, address = output, slot
                spilled[output] = expansion
            elif operation.name.has_trait(
                MAY_STORE
            ) or "$b" in expansion.assembly().replace("fldt\t$b", ""):
                spill = None
    for value, expansion in spilled.items():
        if all(use in x87_uses for use in value.uses):
            expansion.omit_copy = True


def _cost(template: str) -> int:
    return sum(
        fp80.expansion_counts(template, ("a", "b", "cw", "trunc_cw", "mem", "fp80_in"))
    )


def plan(function: MIFunction) -> RegionPlan:
    programs = {
        operation: code
        for block in function
        for operation in block.operations
        if (code := program(operation)) is not None
    }
    if not programs:
        return RegionPlan()
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    branches = mir_branch_probabilities(loops)
    frequencies = compute_block_frequencies(loops, branches)
    entries, exits = _entries(function, programs)
    result = RegionPlan()
    saving = 0.0
    x87_uses: set[OpOperand] = set()
    expansions: dict[Operation, _Expansion] = {}
    retained: dict[Value, _Expansion] = {}
    for block in function.blocks[:-1]:
        weight = frequencies.bounded_weight(block)
        cache = entries.get(block)
        wanted = exits.get(block)
        operations = block.operations
        for index, operation in enumerate(operations):
            code = programs.get(operation)
            if cache is not None and (
                (code is not None and _peak(code) == 8)
                or (code is None and _barrier(operation))
            ):
                result.before[operation] = "fstp\t%st(0)"
                saving -= weight
                cache = None
            if code is None:
                continue
            inputs = _inputs(operation, code)
            resident = next(
                (word for word, value in inputs.items() if value is cache),
                "__resident" if cache is not None else None,
            )
            next_cache = _next_use(operations, index + 1, cache, programs, wanted)
            words = code.code.split()
            if (
                resident is not None
                and len(words) == 4
                and words[1] == resident
                and ":" in words[0]
                and words[2] in ("add", "sub", "mul", "div")
            ):
                # Put the last use of the mirror first. Reversing subtraction
                # or division preserves operand order through the reverse op.
                words[0], words[1] = words[1], words[0]
                if words[2] in ("sub", "div"):
                    words[2] += "r"
                code = expression.ExpressionProgram(" ".join(words))
            consume = (
                resident is not None
                and code.code.split()[0] == resident
                and next_cache > len(operations)
            )
            output = _output(operation, code)
            next_output = _next_use(operations, index + 1, output, programs, wanted)
            keep = (
                output is not None
                and next_output <= len(operations)
                and (cache is not wanted or wanted is None or consume)
                and (next_output <= next_cache or output is wanted)
            )
            expansion = _Expansion(code, resident, keep, consume)
            expansions[operation] = expansion
            xmm_reads: set[int] = set()
            expansion.assembly(xmm_reads)
            for word in inputs:
                operand_index = int(word.split(":")[1])
                if operand_index not in xmm_reads:
                    x87_uses.add(operation.operands[operand_index])
            if keep:
                assert output is not None
                retained[output] = expansion
            if keep:
                cache = output
            elif consume:
                cache = None
        if wanted is not None:
            assert cache is wanted, "invalid x87 region exit"
        if cache is not None:
            dropping = [edge for edge in block.outs if edge.dest not in entries]
            result.drops.update(dropping)
            if len(dropping) == len(block.outs):
                saving -= weight
            else:
                for index, edge in enumerate(block.outs):
                    if edge in result.drops:
                        # Taken trampoline: pop + jump. Also conservatively
                        # charge a lost fallthrough to every branch execution.
                        saving -= 2 * weight * branches.probabilities[block][index]
                if dropping:
                    saving -= weight
            if not block.outs:
                raise AssertionError("resident x87 value at a return")
    for value, expansion in retained.items():
        # A surviving copy, spill, block argument, or opaque consumer still
        # reads the physical XMM register. Check exact SSA uses, not roots.
        if all(use in x87_uses for use in value.uses):
            expansion.omit_copy = True
    _spill_homes(function, expansions, x87_uses)
    for operation, expansion in expansions.items():
        assert isinstance(operation.name, MIOperationName)
        original = (
            expression.assembly(operation.properties.program)
            if isinstance(operation.properties, expression.ExpressionProperties)
            else operation.name.asmstring
        )
        assert original is not None
        template = expansion.assembly()
        result.templates[operation] = template
        saving += frequencies.bounded_weight(operation.block) * (
            _cost(original) - _cost(template)
        )
    # Count expanded instructions and memory accesses, including every exit.
    # A nonprofitable region falls back to the ordinary balanced templates.
    if saving <= 0:
        return RegionPlan()
    for block in function.blocks[:-1]:
        dropping = [edge for edge in block.outs if edge in result.drops]
        if dropping and len(dropping) == len(block.outs):
            result.before[block.terminator()] = "fstp\t%st(0)"
            result.drops.difference_update(dropping)
    return result
