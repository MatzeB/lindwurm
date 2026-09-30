"""Demand-driven liveness for a small set of assigned registers.

Search forward to the first read or write of each requested register unit.
Cache block transfer summaries and completed queries, not SSA live sets.
Instruction queries retain a backward cursor, reset when blocks change.
Requires scheduled, correctly allocated MIR. Rebuild after mutation unless it
preserves the cached boundary and cursor facts for tracked units. See doc/regalloc.md.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Block, Operation
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from mir.mioperation import clobbered_register_units
from mir.registers import assigned_register, step_backward
from target.registers import Register, RegisterUnits


@dataclass(slots=True)
class RegisterLivenessQuery:
    function: MIFunction = field(repr=False)
    registers: frozenset[Register]
    _units: RegisterUnits = field(init=False, repr=False)
    _summaries: dict[Block, tuple[int, int]] = field(
        default_factory=dict, init=False, repr=False
    )
    _edges: dict[Block, int] = field(default_factory=dict, init=False, repr=False)
    _exits: dict[Block, int] = field(default_factory=dict, init=False, repr=False)
    _live_in: dict[Block, int] = field(default_factory=dict, init=False, repr=False)
    _dead_in: dict[Block, int] = field(default_factory=dict, init=False, repr=False)
    _cursor_block: Block | None = field(default=None, init=False, repr=False)
    _cursor_index: int = field(default=0, init=False, repr=False)
    _cursor_length: int = field(default=0, init=False, repr=False)
    _cursor_live: RegisterUnits = field(default=0, init=False, repr=False)

    def __post_init__(self) -> None:
        if not self.function.has_property(SCHEDULED) or not self.function.has_property(
            REGISTERS_ASSIGNED
        ):
            raise ValueError("Register liveness requires scheduled, allocated MIR")
        self.registers = frozenset(self.registers)
        self._units = 0
        for register in self.registers:
            self._units |= register.register_units

    def _edge_reads(self, block: Block) -> int:
        known = self._edges.get(block)
        if known is not None:
            return known
        reads = 0
        for edge in block.outs:
            for operand in edge.operands:
                register = assigned_register(operand.value)
                if register is not None:
                    reads |= register.register_units
        reads &= self._units
        self._edges[block] = reads
        return reads

    def _summary(self, block: Block) -> tuple[int, int]:
        """Units read before any write, and units untouched by this block."""
        known = self._summaries.get(block)
        if known is not None:
            return known
        pending = self._units
        reads = 0
        # Edge transfers read sources at predecessor exit, then define the
        # destination arguments. Their assignments need not be identical.
        for argument in block.arguments:
            register = assigned_register(argument)
            if register is not None:
                pending &= ~register.register_units
        for operation in block.operations:
            if not pending:
                break
            # Read before writes/clobbers, including tied inputs and call args.
            for operand in operation.operands:
                register = assigned_register(operand.value)
                if register is not None:
                    reads |= register.register_units & pending
            pending &= ~reads
            for result in operation.results:
                register = assigned_register(result)
                if register is not None:
                    pending &= ~register.register_units
            pending &= ~clobbered_register_units(operation)
        if pending:
            reads |= self._edge_reads(block) & pending
        pending &= ~reads
        result = reads, pending
        self._summaries[block] = result
        return result

    def _remember_live(
        self,
        pending: list[tuple[Block, int]],
        parents: dict[Block, list[tuple[Block, int]]],
    ) -> None:
        """Propagate witnesses back along the untouched paths just searched."""
        visited: dict[Block, int] = {}
        while pending:
            block, units = pending.pop()
            units &= ~visited.get(block, 0)
            if not units:
                continue
            visited[block] = visited.get(block, 0) | units
            self._live_in[block] = self._live_in.get(block, 0) | units
            for parent, passed in parents.get(block, ()):
                if inherited := units & passed:
                    pending.append((parent, inherited))

    def live_out(self, block: Block) -> RegisterUnits:
        """Requested units needed after the terminator, including edge reads.

        A read on any path proves liveness. Writes stop that path; cycles with
        no reads prove nothing. Stop all searching for a unit once it is live.
        Aliases use the same whole-assignment units as registers.step_backward.
        """
        known = self._exits.get(block)
        if known is not None:
            return known
        live = self._edge_reads(block)
        remaining = self._units & ~live
        pending = [(edge.dest, remaining) for edge in block.outs] if remaining else []
        visited: dict[Block, int] = {}
        parents: dict[Block, list[tuple[Block, int]]] = {}
        witnesses: list[tuple[Block, int]] = []
        while pending and live != self._units:
            current, units = pending.pop()
            units &= ~live & ~visited.get(current, 0)
            if not units:
                continue
            visited[current] = visited.get(current, 0) | units
            found = self._live_in.get(current, 0) & units
            units &= ~found & ~self._dead_in.get(current, 0)
            if found:
                live |= found
                witnesses.append((current, found))
            if not units:
                continue
            reads, passthrough = self._summary(current)
            if found := reads & units:
                live |= found
                witnesses.append((current, found))
            units &= passthrough
            if units:
                for edge in current.outs:
                    parents.setdefault(edge.dest, []).append((current, units))
                    pending.append((edge.dest, units))
        self._remember_live(witnesses, parents)
        # Only exhausted searches prove deadness. Finding a read on another
        # branch says nothing about units skipped by the global early exit.
        dead = self._units & ~live
        for current, units in visited.items():
            if proven := units & dead:
                self._dead_in[current] = self._dead_in.get(current, 0) | proven
        self._exits[block] = live
        return live

    def reset_cursor(self) -> None:
        """Forget local scan progress, retaining cached block-boundary facts."""
        self._cursor_block = None

    def _start_cursor(self, block: Block) -> None:
        self._cursor_block = block
        self._cursor_index = self._cursor_length = len(block.operations)
        self._cursor_live = self.live_out(block)

    def _scan_to(self, operation: Operation) -> RegisterUnits | None:
        operations = operation.block.operations
        while self._cursor_index:
            current = operations[self._cursor_index - 1]
            if current is operation:
                # Keep the cursor after this operation: the next query must
                # step across its replacement if the caller rewrites it.
                return self._cursor_live
            self._cursor_live = step_backward(current, self._cursor_live) & self._units
            self._cursor_index -= 1
        return None

    def live_after(self, operation: Operation) -> RegisterUnits:
        """Requested units live immediately after an instruction.

        Reverse-order queries share one backward scan; repeated queries at
        the same point do no work. Changing blocks or their instruction count
        restarts from live_out. Queries within one block must follow reverse
        schedule order; call reset_cursor to explicitly start another scan.

        Boundary facts and liveness at the cached cursor must survive edits.
        Earlier instructions may be replaced in place: the scan reads the
        current list. Call reset_cursor after other local reorderings/edits
        that preserve boundary facts, or rebuild if those facts changed too.
        """
        block = operation.block
        if (
            block is not self._cursor_block
            or len(block.operations) != self._cursor_length
        ):
            self._start_cursor(block)
        live = self._scan_to(operation)
        if live is None:
            raise ValueError(
                "Instruction queries require reverse schedule order within "
                "a block; call reset_cursor() to start a fresh scan"
            )
        return live
