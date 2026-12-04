"""Plan switch lowering from generic MIR without mutating it.

`plan_switch` returns an immutable decision tree. Targets supply capabilities
and heuristic costs, then materialize the chosen tree. Integer and floating
constants in result expressions are exact unsigned bit patterns; case bounds
use signed order. Typed tables carry the target's ABI stride and alignment.
Index subtraction wraps at the selector width, *before* extension to a machine
index. Indexed nodes perform their range check before indexing or shifting and
take `miss` on failure. ComputeValues additionally tests `valid_mask`, if any,
before evaluating its expressions. An omitted check applies only on that node's
path, not to arbitrary inputs to the original switch.

Transfers retain block-argument bindings and predecessor provenance. Constant-result
recognition bypasses only a single empty branch block, or uses an existing
direct edge to a common join block. Plans borrow IR objects and must be discarded
if the inspected IR or target data layout changes.

See doc/switch_lowering.md for the design and future backend integration.
"""

from __future__ import annotations

import math
from collections.abc import Mapping
from dataclasses import dataclass, field
from enum import Enum, auto

from ir.ir import Block, BlockEdge, Operation, Value
from isel import generic_ops
from isel import matchers as g
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import (
    IntegerType,
    Type,
    is_floating_point_type,
    typ_double,
    typ_float,
)
from mir.arbitrary import ARBITRARY, ARBITRARY_STATE
from mir.mifunction import MIFunction, get_value_name


@dataclass(slots=True, frozen=True)
class SwitchLoweringPolicy:
    """Target capabilities and costs; defaults describe a generic 64-bit target.

    Costs are estimates, not cycles. `size_weight` trades execution cost against
    instruction units plus value-table bytes. A jump table is weighed by its
    dispatch alone, as LLVM does: its entries only have to fit the table limits
    and be at least `min_table_density` of its range (LLVM's generic density,
    10%; 40% when optimizing for size). Search is bounded by `max_search_states`
    and `max_split_candidates`. Where it ends early, the cases are cut into
    the fewest parts that can each be a jump table, as LLVM's
    findJumpTables() does, and what is between them is searched part by
    part; a part the search does not get to is a balanced tree of
    comparisons whose subtrees are tables or bit tests where they are dense
    enough.
    Table limits apply before allocating entries. No backend capabilities are
    implied by these defaults: a consumer must explicitly disable unsupported
    strategies before materializing a plan.
    """

    allow_jump_tables: bool = True
    allow_bit_tests: bool = True
    allow_value_tables: bool = True
    allow_packed_values: bool = True
    allow_affine_values: bool = True
    allow_constant_results: bool = True
    keep_range_checks: bool = False
    word_bits: int = 64
    result_widths: tuple[int, ...] = tuple(range(1, 65))
    # Integer entries may be narrower than their result and are zero-extended.
    # Floating-point entries retain their result type and exact encoding.
    storage_types: tuple[Type, ...] = (
        IntegerType(8),
        IntegerType(16),
        IntegerType(32),
        IntegerType(64),
        typ_float,
        typ_double,
    )
    # Counted in clusters, as LLVM's getMinimumJumpTableEntries().
    min_jump_table_cases: int = 4
    min_table_density: float = 0.1
    max_table_entries: int = 4096
    max_table_bytes: int = 16384
    jump_table_entry_bytes: int = 4
    max_bit_test_destinations: int = 3
    # Bit tests need a destination that takes this many comparisons, a single
    # value counting one and a run two (LLVM's getMinimumBitTestCmps()).
    min_bit_test_comparisons: int = 2
    max_peel_cases: int = 2
    max_search_states: int = 256
    max_split_candidates: int = 4
    # Clusters compared one after another rather than split by an ordered
    # comparison, as SelectionDAGBuilder::visitSwitch does up to three.
    max_chain_clusters: int = 3
    branch_cost: float = 1.0
    jump_table_cost: float = 2.0
    bit_test_cost: float = 0.5
    lookup_cost: float = 1.5
    constant_cost: float = 0.1
    affine_cost: float = 0.5
    packed_cost: float = 0.75
    size_weight: float = 0.01

    def __post_init__(self) -> None:
        positive = (
            self.word_bits,
            self.min_jump_table_cases,
            self.max_table_entries,
            self.max_table_bytes,
            self.jump_table_entry_bytes,
            self.max_bit_test_destinations,
            self.min_bit_test_comparisons,
            self.max_split_candidates,
        )
        if any(value <= 0 for value in positive):
            raise ValueError("Switch policy limits must be positive")
        if self.max_search_states < 0 or not 0 <= self.max_peel_cases <= 2:
            raise ValueError("Invalid switch search or peeling limit")
        if not 0 <= self.min_table_density <= 1:
            raise ValueError("Table density must be between zero and one")
        if any(bits <= 0 for bits in self.result_widths) or any(
            (typ.bits <= 0 or typ.bits % 8)
            if isinstance(typ, IntegerType)
            else not is_floating_point_type(typ)
            for typ in self.storage_types
        ):
            raise ValueError("Invalid result widths or table storage types")
        costs = (
            self.branch_cost,
            self.jump_table_cost,
            self.bit_test_cost,
            self.lookup_cost,
            self.constant_cost,
            self.affine_cost,
            self.packed_cost,
            self.size_weight,
        )
        if any(not math.isfinite(cost) or cost < 0 for cost in costs):
            raise ValueError("Switch costs must be finite and nonnegative")


@dataclass(slots=True, frozen=True)
class SwitchFacts:
    """Trusted inclusive signed bounds and optional relative execution weights.

    Case-weight keys may use signed or unsigned spellings of N-bit values.
    Missing weights default to one. The default weight is distributed uniformly
    over unmatched input values for costing only; it is never a reachability
    proof. Metadata is not read automatically.
    """

    lower_bound: int | None = None
    upper_bound: int | None = None
    case_weights: Mapping[int, float] = field(default_factory=dict)
    default_weight: float = 1.0


class RangeCheck(Enum):
    REQUIRED = auto()
    PATH_BOUNDS = auto()
    FULL_DOMAIN = auto()
    UNREACHABLE_MISS = auto()

    @property
    def required(self) -> bool:
        return self is RangeCheck.REQUIRED


@dataclass(slots=True, frozen=True)
class Index:
    bits: int
    base: int
    size: int


@dataclass(slots=True, frozen=True)
class Equal:
    value: int


@dataclass(slots=True, frozen=True)
class LessThan:
    """Signed comparison at the switch selector width."""

    value: int


@dataclass(slots=True, frozen=True)
class InRange:
    index: Index


@dataclass(slots=True, frozen=True)
class Transfer:
    destination: Block = field(repr=False)
    predecessor: Block = field(repr=False)
    incoming: tuple[tuple[Value, Value], ...] = field(repr=False)

    def __repr__(self) -> str:
        return (
            f"Transfer({get_value_name(self.destination)!r}, phis={len(self.incoming)})"
        )


@dataclass(slots=True, frozen=True)
class Unreachable:
    pass


type Action = Transfer | Unreachable


@dataclass(slots=True, frozen=True)
class If:
    test: Equal | LessThan | InRange
    yes: Strategy = field(repr=False)
    no: Strategy = field(repr=False)


@dataclass(slots=True, frozen=True)
class JumpTable:
    index: Index
    entries: tuple[Action, ...] = field(repr=False)
    miss: Strategy = field(repr=False)
    range_check: RangeCheck

    @property
    def requires_range_check(self) -> bool:
        return self.range_check.required


@dataclass(slots=True, frozen=True)
class BitTests:
    """Test masks in order after the range check.

    If `exhaustive`, the last action is an unconditional fallback: no defined
    input inside the index range can miss every mask. `miss` still handles a
    failed range check. Undefined or path-excluded holes may take any action.
    """

    index: Index
    masks: tuple[tuple[int, Action], ...] = field(repr=False)
    miss: Strategy = field(repr=False)
    range_check: RangeCheck
    exhaustive: bool = False

    @property
    def requires_range_check(self) -> bool:
        return self.range_check.required


@dataclass(slots=True, frozen=True)
class ConstantResult:
    """Exact integer or floating-point encoding in `result_type`."""

    result_type: Type
    value: int


@dataclass(slots=True, frozen=True)
class AffineResult:
    """(multiplier * index + offset) modulo 2**bits, without overflow flags."""

    bits: int
    multiplier: int
    offset: int


@dataclass(slots=True, frozen=True)
class PackedLookup:
    bits: int
    element_bits: int
    word_bits: int
    data: int


@dataclass(slots=True, frozen=True)
class SelectResult:
    """Choose between two integer constants using bit `index` of `mask`."""

    bits: int
    word_bits: int
    mask: int
    if_set: int
    if_clear: int


@dataclass(slots=True, frozen=True)
class TableLookup:
    """Load a typed entry and convert its integer width to `result_type`.

    Entries are exact bit patterns, not serialized bytes. Stride and alignment
    come from the module's DataLayout; emission must also respect its byte order.
    Zero-extend narrower storage and truncate wider storage for odd-width types.
    Floating-point entries keep their original type, including NaN payloads.
    """

    result_type: Type
    storage_type: Type
    stride: int
    alignment: int
    entries: tuple[int, ...] = field(repr=False)


type ResultExpression = (
    ConstantResult | AffineResult | PackedLookup | SelectResult | TableLookup
)


@dataclass(slots=True, frozen=True)
class ComputeValues:
    index: Index
    destination: Block = field(repr=False)
    phis: tuple[Value, ...] = field(repr=False)
    expressions: tuple[ResultExpression, ...]
    miss: Strategy = field(repr=False)
    range_check: RangeCheck
    # After the range check, a zero bit takes miss before evaluating expressions.
    valid_mask: int | None = None

    @property
    def requires_range_check(self) -> bool:
        return self.range_check.required


type Strategy = Action | If | JumpTable | BitTests | ComputeValues


@dataclass(slots=True, frozen=True)
class SwitchPlan:
    selector: Value = field(repr=False)
    bits: int
    root: Strategy = field(repr=False)


@dataclass(slots=True, frozen=True)
class _Outcome:
    destination: Block = field(repr=False)
    phis: tuple[Value, ...] = field(repr=False)
    values: tuple[int, ...]


@dataclass(slots=True, frozen=True)
class _Case:
    value: int
    action: Action
    outcome: _Outcome | None
    weight: float


@dataclass(slots=True, frozen=True)
class _Domain:
    low: int
    high: int
    excluded: frozenset[int] = frozenset()

    def __post_init__(self) -> None:
        # Canonicalize after every split so irrelevant ancestor exclusions do
        # not make equivalent subproblems consume separate search states.
        object.__setattr__(
            self,
            "excluded",
            frozenset(
                value for value in self.excluded if self.low <= value <= self.high
            ),
        )

    def contains(self, value: int) -> bool:
        return self.low <= value <= self.high and value not in self.excluded

    def size(self) -> int:
        return self.high - self.low + 1 - len(self.excluded)


@dataclass(slots=True, frozen=True)
class _Choice:
    node: Strategy
    time: float = 0.0
    size: int = 0

    def score(self, policy: SwitchLoweringPolicy) -> float:
        return self.time + self.size * policy.size_weight


def _signed(value: int, bits: int) -> int:
    value %= 1 << bits
    return value - (1 << bits) if value >= 1 << (bits - 1) else value


def _nonconstant_operations(block: Block) -> list[Operation]:
    return [
        operation
        for operation in block
        if operation.name
        not in (
            generic_ops.I_Constant,
            generic_ops.I_FConst,
            generic_ops.I_IConst,
            generic_ops.I_Global,
            generic_ops.I_ThreadLocal,
            generic_ops.I_UndefValue,
            generic_ops.I_PoisonValue,
            ARBITRARY,
            ARBITRARY_STATE,
        )
    ]


def _transfer(edge: BlockEdge) -> Action:
    destination = edge.dest
    instructions = _nonconstant_operations(destination)
    if len(instructions) == 1 and instructions[0].name is generic_ops.I_Unreachable:
        return Unreachable()
    incoming = tuple(
        (argument, edge.operands[argument.number].value)
        for argument in destination.arguments[1:]
    )
    return Transfer(destination, edge.source, incoming)


def _outcome(action: Action, policy: SwitchLoweringPolicy) -> _Outcome | None:
    if not policy.allow_constant_results or not isinstance(action, Transfer):
        return None
    block = action.destination
    instructions = _nonconstant_operations(block)
    if (
        len(instructions) == 1
        and instructions[0].name is generic_ops.I_Br
        and len(block.outs) == 1
    ):
        action = _transfer(block.outs[0])
    if not isinstance(action, Transfer) or not action.incoming:
        return None
    values = []
    for phi, value in action.incoming:
        phi_type = g.value_type(phi)
        value_type = g.value_type(value)
        if value_type != phi_type:
            return None
        integer = g.int_constant(value)
        floating = g.float_constant_bits(value)
        if (
            integer is not None
            and isinstance(phi_type, IntegerType)
            and phi_type.bits in policy.result_widths
        ):
            values.append(integer % (1 << phi_type.bits))
        elif (
            floating is not None
            and is_floating_point_type(phi_type)
            and phi_type in policy.storage_types
        ):
            values.append(floating)
        else:
            return None
    return _Outcome(
        action.destination, tuple(p for p, _ in action.incoming), tuple(values)
    )


def _same_continuation(a: _Outcome, b: _Outcome) -> bool:
    return a.destination is b.destination and a.phis == b.phis


@dataclass(slots=True)
class _Planner:
    bits: int
    default: Action
    default_outcome: _Outcome | None
    policy: SwitchLoweringPolicy
    layout: DataLayout
    default_weight: float
    default_inputs: int
    remaining: int
    cache: dict[tuple[tuple[int, ...], _Domain, bool], _Choice] = field(
        default_factory=dict
    )

    def mass(self, cases: tuple[_Case, ...], domain: _Domain) -> float:
        default_inputs = max(0, domain.size() - len(cases))
        return sum(c.weight for c in cases) + self.default_weight * (
            default_inputs / self.default_inputs if self.default_inputs else 0.0
        )

    def branch(
        self,
        test: Equal | LessThan | InRange,
        yes: _Choice,
        no: _Choice,
        yes_mass: float,
        total_mass: float,
    ) -> _Choice:
        probability = yes_mass / total_mass if total_mass else 0.5
        return _Choice(
            If(test, yes.node, no.node),
            self.policy.branch_cost
            + probability * yes.time
            + (1 - probability) * no.time,
            1 + yes.size + no.size,
        )

    def check(self, index: Index, domain: _Domain) -> RangeCheck:
        if self.policy.keep_range_checks:
            return RangeCheck.REQUIRED
        if index.size == 1 << self.bits:
            return RangeCheck.FULL_DOMAIN
        if index.base <= domain.low and domain.high < index.base + index.size:
            return RangeCheck.PATH_BOUNDS
        # Every remaining case of this subproblem is inside index. Other cases
        # were excluded by ancestor tests; the original default alone is not
        # sufficient if a caller constructs a table for only part of the cases.
        if isinstance(self.default, Unreachable):
            return RangeCheck.UNREACHABLE_MISS
        return RangeCheck.REQUIRED

    def baseline(self, cases: tuple[_Case, ...], domain: _Domain) -> _Choice:
        if not cases:
            return _Choice(self.default)
        if all(c.action == cases[0].action for c in cases) and (
            cases[-1].value - cases[0].value + 1 == len(cases)
        ):
            index = Index(self.bits, cases[0].value, len(cases))
            if not self.check(index, domain).required:
                return _Choice(cases[0].action)
            test = Equal(index.base) if len(cases) == 1 else InRange(index)
            return self.branch(
                test,
                _Choice(cases[0].action),
                _Choice(self.default),
                sum(c.weight for c in cases),
                self.mass(cases, domain),
            )
        middle = len(cases) // 2
        best = self.split(cases, domain, middle, search=False)
        size = cases[-1].value - cases[0].value + 1
        if (
            size <= self.policy.word_bits
            or len(cases) >= size * self.policy.min_table_density
        ):
            # Dense enough for a table or bit tests: where the search ends,
            # the halves of a large switch still get those.
            best = min(
                (best, *self.indexed_candidates(cases, domain)),
                key=lambda choice: choice.score(self.policy),
            )
        return best

    def split(
        self,
        cases: tuple[_Case, ...],
        domain: _Domain,
        middle: int,
        *,
        search: bool,
    ) -> _Choice:
        pivot = cases[middle].value
        left = _Domain(domain.low, pivot - 1, domain.excluded)
        right = _Domain(pivot, domain.high, domain.excluded)
        if search:
            yes = self.solve(cases[:middle], left, peel=True)
            no = self.solve(cases[middle:], right, peel=True)
        else:
            yes = self.baseline(cases[:middle], left)
            no = self.baseline(cases[middle:], right)
        return self.branch(
            LessThan(pivot),
            yes,
            no,
            self.mass(cases[:middle], left),
            self.mass(cases, domain),
        )

    def runs(self, cases: tuple[_Case, ...]) -> list[tuple[_Case, ...]]:
        """The cases of each cluster: runs of consecutive values that share
        an action."""
        result = []
        start = 0
        for end in range(1, len(cases) + 1):
            if (
                end == len(cases)
                or cases[end].action != cases[start].action
                or cases[end].value != cases[end - 1].value + 1
            ):
                result.append(cases[start:end])
                start = end
        return result

    def table_parts(self, cases: tuple[_Case, ...]) -> list[tuple[_Case, ...]]:
        """The cases in the fewest parts that are each one cluster or dense
        enough for a jump table, as LLVM's findJumpTables() cuts them before
        it builds its tree; consecutive parts too small for a table come
        back as one."""
        policy = self.policy
        runs = self.runs(cases)
        count = len(runs)
        # The cases in front of each run.
        before = [0]
        for run in runs:
            before.append(before[-1] + len(run))
        limit = min(
            policy.max_table_entries,
            policy.max_table_bytes // policy.jump_table_entry_bytes,
        )
        few = policy.min_jump_table_cases // 2
        parts = [0] * (count + 1)
        score = [0] * (count + 1)
        last = list(range(count))
        for first in range(count - 1, -1, -1):
            parts[first] = parts[first + 1] + 1
            score[first] = score[first + 1] + 8
            base = runs[first][0].value
            for end in range(first + 1, count):
                size = runs[end][-1].value - base + 1
                if size > limit:
                    break
                if before[end + 1] - before[first] < size * policy.min_table_density:
                    continue
                clusters = end - first + 1
                points = score[end + 1]
                if clusters <= few:
                    points += 4
                elif clusters >= policy.min_jump_table_cases:
                    points += 2
                if parts[end + 1] + 1 < parts[first] or (
                    parts[end + 1] + 1 == parts[first] and points > score[first]
                ):
                    parts[first] = parts[end + 1] + 1
                    score[first] = points
                    last[first] = end
        result: list[tuple[_Case, ...]] = []
        loose = -1
        first = 0
        while first < count:
            end = last[first]
            if end - first + 1 >= policy.min_jump_table_cases:
                if loose >= 0:
                    result.append(cases[before[loose] : before[first]])
                    loose = -1
                result.append(cases[before[first] : before[end + 1]])
            elif loose < 0:
                loose = first
            first = end + 1
        if loose >= 0:
            result.append(cases[before[loose] :])
        return result

    def partitioned(self, parts: list[tuple[_Case, ...]], domain: _Domain) -> _Choice:
        """A balanced tree of comparisons over `parts`, each searched by
        itself."""
        if len(parts) == 1:
            return self.solve(parts[0], domain, peel=True)
        middle = len(parts) // 2
        pivot = parts[middle][0].value
        left = _Domain(domain.low, pivot - 1, domain.excluded)
        right = _Domain(pivot, domain.high, domain.excluded)
        below = tuple(case for part in parts[:middle] for case in part)
        above = tuple(case for part in parts[middle:] for case in part)
        return self.branch(
            LessThan(pivot),
            self.partitioned(parts[:middle], left),
            self.partitioned(parts[middle:], right),
            self.mass(below, left),
            self.mass(below + above, domain),
        )

    def chain(self, runs: list[tuple[_Case, ...]], domain: _Domain) -> _Choice:
        """Each cluster tested in turn, the heaviest first, as LLVM lowers a
        work item of at most three clusters: an equality for a single value,
        a range check for a run, none for the last when the default is
        unreachable, and no ordered comparison of the selector, so it needs
        no sign extension."""
        ordered = sorted(runs, key=lambda run: -sum(c.weight for c in run))
        choice = _Choice(self.default)
        last = len(ordered) - 1
        if isinstance(self.default, Unreachable):
            # The last cluster takes what is left without a comparison, as
            # LLVM's lowerWorkItem() folds it when the default is unreachable.
            choice = _Choice(ordered[last][0].action)
            last -= 1
        for position in range(last, -1, -1):
            run = ordered[position]
            index = Index(self.bits, run[0].value, len(run))
            test = Equal(index.base) if len(run) == 1 else InRange(index)
            remaining = tuple(
                sorted(
                    (c for later in ordered[position:] for c in later),
                    key=lambda c: c.value,
                )
            )
            choice = self.branch(
                test,
                _Choice(run[0].action),
                choice,
                sum(c.weight for c in run),
                self.mass(remaining, domain),
            )
        return choice

    def clusters(self, cases: tuple[_Case, ...]) -> list[tuple[Action, int]]:
        """LLVM's case clusters: runs of consecutive values that share an
        action, each with the comparisons it takes, one for a single value
        and two for a range."""
        result = []
        start = 0
        for end in range(1, len(cases) + 1):
            if (
                end == len(cases)
                or cases[end].action != cases[start].action
                or cases[end].value != cases[end - 1].value + 1
            ):
                result.append((cases[start].action, 1 if end - start == 1 else 2))
                start = end
        return result

    def prefers_bit_tests(
        self, clusters: list[tuple[Action, int]], index: Index
    ) -> bool:
        """Whether LLVM's isSuitableForBitTests() holds, which makes its
        buildJumpTable() leave the range to bit tests: the range fits a word,
        one destination takes `min_bit_test_comparisons`, and one destination
        takes three or more in all, two take five, or three take six."""
        if not self.policy.allow_bit_tests or index.size > self.policy.word_bits:
            return False
        comparisons: dict[Action, int] = {}
        for action, count in clusters:
            comparisons[action] = comparisons.get(action, 0) + count
        total = sum(comparisons.values())
        return max(comparisons.values()) >= self.policy.min_bit_test_comparisons and (
            (len(comparisons) == 1 and total >= 3)
            or (len(comparisons) == 2 and total >= 5)
            or (len(comparisons) == 3 and total >= 6)
        )

    def suited_bit_tests(
        self, cases: tuple[_Case, ...], indexed: list[_Choice]
    ) -> _Choice | None:
        """The bit tests among `indexed` where `prefers_bit_tests()` holds
        for `cases`: LLVM's findBitTestClusters() forms them whatever the
        case weights, before comparison chains and trees are built. The
        estimated time weighs each comparison by how often it runs, not by
        how well it predicts. A chain of data-dependent branches for a
        character class (`c == ' ' || c == '\\t' || ...`) looks cheaper
        when its cases are the hot loop-continue edge, yet mispredicts on
        every mixed input, where one range check and one `bt` do not."""
        if not cases:
            return None
        index = Index(self.bits, cases[0].value, cases[-1].value - cases[0].value + 1)
        if not self.prefers_bit_tests(self.clusters(cases), index):
            return None
        return next(
            (choice for choice in indexed if isinstance(choice.node, BitTests)), None
        )

    def indexed_candidates(
        self,
        cases: tuple[_Case, ...],
        domain: _Domain,
    ) -> list[_Choice]:
        policy = self.policy
        index = Index(self.bits, cases[0].value, cases[-1].value - cases[0].value + 1)
        check = self.check(index, domain)
        guard_cost = policy.branch_cost if check.required else 0.0
        guard_size = int(check.required)
        choices = []
        # Results computed from the index come first: LLVM's SimplifyCFG
        # replaces such a switch (switchToLookupTable()) before instruction
        # selection could make it a jump table.
        value_choice = self.values(cases, domain, index, check)
        clusters = self.clusters(cases)
        if (
            value_choice is None
            and policy.allow_jump_tables
            and len(clusters) >= policy.min_jump_table_cases
            and not self.prefers_bit_tests(clusters, index)
            and index.size <= policy.max_table_entries
            and index.size * policy.jump_table_entry_bytes <= policy.max_table_bytes
            and len(cases) / index.size >= policy.min_table_density
        ):
            filler = (
                cases[0].action
                if isinstance(self.default, Unreachable)
                else self.default
            )
            entries = [filler] * index.size
            for case in cases:
                entries[case.value - index.base] = case.action
            choices.append(
                _Choice(
                    JumpTable(index, tuple(entries), self.default, check),
                    guard_cost + policy.jump_table_cost,
                    guard_size + 1,
                )
            )
        if policy.allow_bit_tests and index.size <= policy.word_bits:
            bits_index, bits_check, bits_guard = index, check, guard_cost
            if check.required and index.base > 0 and cases[-1].value < policy.word_bits:
                # As LLVM's lowering of bit tests: where every case fits a
                # word from zero, the mask is shifted by the value itself
                # and the range check compares it, without the subtraction.
                bits_index = Index(self.bits, 0, cases[-1].value + 1)
                bits_check = self.check(bits_index, domain)
            masks: dict[Action, int] = {}
            weights: dict[Action, float] = {}
            for case in cases:
                masks[case.action] = masks.get(case.action, 0) | (
                    1 << (case.value - bits_index.base)
                )
                weights[case.action] = weights.get(case.action, 0.0) + case.weight
            comparisons: dict[Action, int] = {}
            for action, count in clusters:
                comparisons[action] = comparisons.get(action, 0) + count
            # A mask of one value is an equality comparison that needs the
            # index and the mask besides, so as LLVM, test masks only where
            # one destination saves comparisons.
            if (
                len(masks) <= policy.max_bit_test_destinations
                and max(comparisons.values()) >= policy.min_bit_test_comparisons
            ):
                ordered = sorted(masks, key=lambda action: -weights[action])
                in_range = _Domain(
                    bits_index.base,
                    bits_index.base + bits_index.size - 1,
                    domain.excluded,
                )
                exhaustive = isinstance(
                    self.default, Unreachable
                ) or in_range.size() == len(cases)
                tested = ordered[:-1] if exhaustive else ordered
                mass = self.mass(cases, domain)
                remaining = mass
                cost = 0.0
                for action in tested:
                    cost += (remaining / mass if mass else 1.0) * (
                        policy.bit_test_cost + policy.branch_cost
                    )
                    remaining -= weights[action]
                choices.append(
                    _Choice(
                        BitTests(
                            bits_index,
                            tuple((masks[a], a) for a in ordered),
                            self.default,
                            bits_check,
                            exhaustive,
                        ),
                        bits_guard + cost,
                        guard_size + 2 * len(tested),
                    )
                )
        if value_choice is not None:
            choices.append(value_choice)
        return choices

    def expression(
        self, typ: Type, entries: tuple[int, ...], required: tuple[bool, ...]
    ) -> tuple[ResultExpression, float, int] | None:
        policy = self.policy
        choices: list[tuple[ResultExpression, float, int]] = []
        known = [(i, value) for i, value in enumerate(entries) if required[i]]
        first_index, first = known[0]
        if all(value == first for _, value in known):
            return ConstantResult(typ, first), policy.constant_cost, 1
        if not isinstance(typ, IntegerType):
            if not policy.allow_value_tables or typ not in policy.storage_types:
                return None
            expression = self.table(typ, typ, entries)
            size = len(entries) * expression.stride
            if size > policy.max_table_bytes:
                return None
            return expression, policy.lookup_cost, size + 1
        bits = typ.bits
        if policy.allow_affine_values:
            # Excluded/undefined holes must not constrain the affine pattern.
            modulus = 1 << bits
            # With a power-of-two modulus, the smallest gcd gives the strongest
            # constraint on the multiplier. Its other solutions are equivalent
            # on all known indices, so one representative suffices to validate.
            reference_index, reference = min(
                known[1:], key=lambda pair: math.gcd(pair[0] - first_index, modulus)
            )
            distance = reference_index - first_index
            delta = (reference - first) % modulus
            divisor = math.gcd(distance, modulus)
            if delta % divisor == 0:
                multiplier = (
                    (delta // divisor)
                    * pow(distance // divisor, -1, modulus // divisor)
                ) % (modulus // divisor)
                offset = (first - multiplier * first_index) % modulus
                if all(
                    value == (offset + i * multiplier) % modulus for i, value in known
                ):
                    choices.append(
                        (AffineResult(bits, multiplier, offset), policy.affine_cost, 2)
                    )
        element_bits = max(1, max(entries).bit_length())
        if (
            policy.allow_packed_values
            and len(entries) * element_bits <= policy.word_bits
        ):
            data = sum(value << (i * element_bits) for i, value in enumerate(entries))
            choices.append(
                (
                    PackedLookup(bits, element_bits, policy.word_bits, data),
                    policy.packed_cost,
                    3,
                )
            )
        distinct = sorted({value for _, value in known})
        if (
            policy.allow_packed_values
            and len(entries) <= policy.word_bits
            and len(distinct) == 2
        ):
            low, high = distinct
            mask = sum(1 << i for i, value in known if value == high)
            choices.append(
                (
                    SelectResult(bits, policy.word_bits, mask, high, low),
                    policy.packed_cost + 2 * policy.constant_cost,
                    4,
                )
            )
        if policy.allow_value_tables:
            storage = min(
                (
                    t
                    for t in policy.storage_types
                    if isinstance(t, IntegerType) and t.bits >= element_bits
                ),
                key=lambda t: (self.layout.alloc_size(t), t.bits),
                default=None,
            )
            if storage is not None:
                expression = self.table(typ, storage, entries)
                size = len(entries) * expression.stride
                if size <= policy.max_table_bytes:
                    choices.append((expression, policy.lookup_cost, size + 1))
        if not choices:
            return None
        return min(choices, key=lambda c: c[1] + policy.size_weight * c[2])

    def table(
        self, result: Type, storage: Type, entries: tuple[int, ...]
    ) -> TableLookup:
        return TableLookup(
            result,
            storage,
            self.layout.alloc_size(storage),
            self.layout.abi_alignment(storage),
            entries,
        )

    def values(
        self,
        cases: tuple[_Case, ...],
        domain: _Domain,
        index: Index,
        check: RangeCheck,
    ) -> _Choice | None:
        first = cases[0].outcome
        if first is None or index.size > self.policy.max_table_entries:
            return None
        if any(
            c.outcome is None or not _same_continuation(first, c.outcome) for c in cases
        ):
            return None
        default = self.default_outcome
        known_default = default is not None and _same_continuation(first, default)
        rows = {c.value: c.outcome.values for c in cases if c.outcome is not None}
        valid_mask = None
        contents = []
        required = []
        for value in range(index.base, index.base + index.size):
            if value in rows:
                contents.append(rows[value])
                required.append(True)
            elif not domain.contains(value) or isinstance(self.default, Unreachable):
                contents.append(first.values)
                required.append(False)
            elif known_default:
                assert default is not None
                contents.append(default.values)
                required.append(True)
            else:
                if (
                    not self.policy.allow_bit_tests
                    or index.size > self.policy.word_bits
                ):
                    return None
                valid_mask = sum(1 << (value - index.base) for value in rows)
                contents.append(first.values)
                required.append(False)
        expressions = []
        time = self.policy.branch_cost if check.required else 0.0
        size = int(check.required)
        table_bytes = 0
        for column, phi in enumerate(first.phis):
            choice = self.expression(
                g.value_type(phi),
                tuple(row[column] for row in contents),
                tuple(required),
            )
            if choice is None:
                return None
            expression, expr_time, expr_size = choice
            if isinstance(expression, TableLookup):
                table_bytes += len(expression.entries) * expression.stride
            expressions.append(expression)
            time += expr_time
            size += expr_size
        if table_bytes > self.policy.max_table_bytes:
            return None
        if valid_mask is not None:
            time += self.policy.bit_test_cost + self.policy.branch_cost
            size += 2
        return _Choice(
            ComputeValues(
                index,
                first.destination,
                first.phis,
                tuple(expressions),
                self.default,
                check,
                valid_mask,
            ),
            time,
            size,
        )

    def peeled(self, cases: tuple[_Case, ...], domain: _Domain) -> list[_Choice]:
        groups: dict[tuple[Block, tuple[Value, ...]], list[_Case]] = {}
        for case in cases:
            if case.outcome is not None:
                key = case.outcome.destination, case.outcome.phis
                groups.setdefault(key, []).append(case)
        exceptions = []
        for group in sorted(groups.values(), key=len, reverse=True):
            if 0 < len(cases) - len(group) <= self.policy.max_peel_cases:
                members = {c.value for c in group}
                exceptions.append(tuple(c for c in cases if c.value not in members))
                break  # One largest compatible result group, not arbitrary subsets.
        mass = self.mass(cases, domain)
        hot = max(cases, key=lambda c: c.weight)
        if len(cases) > 1 and hot.weight > mass * 0.66:
            exceptions.append((hot,))
        choices = []
        for peeled in exceptions:
            removed = frozenset(c.value for c in peeled)
            rest = tuple(c for c in cases if c.value not in removed)
            reduced = _Domain(domain.low, domain.high, domain.excluded | removed)
            choice = self.solve(rest, reduced, peel=False)
            total = self.mass(rest, reduced)
            for case in sorted(peeled, key=lambda c: (c.weight, -c.value)):
                total += case.weight
                choice = self.branch(
                    Equal(case.value), _Choice(case.action), choice, case.weight, total
                )
            choices.append(choice)
        return choices

    def solve(
        self,
        cases: tuple[_Case, ...],
        domain: _Domain,
        *,
        peel: bool,
        root: bool = False,
    ) -> _Choice:
        key = tuple(c.value for c in cases), domain, peel
        cached = self.cache.get(key)
        if cached is not None:
            return cached
        best = self.baseline(cases, domain)
        if not cases or not self.remaining:
            return best
        self.remaining -= 1
        runs = self.runs(cases)
        indexed = self.indexed_candidates(cases, domain)
        suited = self.suited_bit_tests(cases, indexed)
        if suited is not None:
            self.cache[key] = suited
            return suited
        if root and 1 < len(runs) <= self.policy.max_chain_clusters:
            # LLVM splits a switch only above three clusters; fewer are
            # compared one after another. Parts of a larger switch keep the
            # search, as LLVM's clustering into tables comes first.
            choices = [self.chain(runs, domain), *indexed]
            best = min(choices, key=lambda choice: choice.score(self.policy))
            self.cache[key] = best
            return best
        choices = [best, *indexed]
        if peel and self.policy.max_peel_cases:
            choices.extend(self.peeled(cases, domain))
        if len(cases) > 1:
            # Median guarantees progress; large gaps isolate dense islands.
            pivots = [len(cases) // 2]
            gaps = sorted(
                range(1, len(cases)),
                key=lambda i: (-(cases[i].value - cases[i - 1].value), i),
            )
            pivots.extend(i for i in gaps if i != pivots[0])
            for middle in pivots[: self.policy.max_split_candidates]:
                choices.append(self.split(cases, domain, middle, search=True))
        best = min(choices, key=lambda choice: choice.score(self.policy))
        self.cache[key] = best
        return best


def plan_switch(
    switch: Operation,
    policy: SwitchLoweringPolicy,
    *,
    facts: SwitchFacts | None = None,
    layout: DataLayout,
) -> SwitchPlan:
    """Plan all defined switch executions; malformed cases/facts raise ValueError.

    The I_Switch terminator must belong to a MIR function. The caller supplies
    the target data layout. Known bounds are
    caller-provided proofs. Inputs outside those bounds are
    outside the plan's contract. Unsupported result patterns retain ordinary
    dispatch; selector widths are arbitrary positive integers in the planner.
    """
    assert switch.name is generic_ops.I_Switch
    predecessor = switch.block
    assert switch is predecessor.terminator()
    if not switch.operands or len(switch.operands) != len(predecessor.outs):
        raise ValueError("Malformed switch operands or edges")
    selector = switch.operands[0].value
    selector_type = g.value_type(selector)
    if not isinstance(selector_type, IntegerType) or selector_type.bits <= 0:
        raise ValueError("Switch selector must have a positive integer width")
    function = predecessor.parent
    assert isinstance(function, MIFunction)
    bits = selector_type.bits
    facts = facts or SwitchFacts()
    low, high = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    domain = _Domain(
        low if facts.lower_bound is None else facts.lower_bound,
        high if facts.upper_bound is None else facts.upper_bound,
    )
    if not low <= domain.low <= domain.high <= high:
        raise ValueError("Switch facts must describe a nonempty signed input range")
    weights = {}
    for value, weight in facts.case_weights.items():
        if not low <= value < 1 << bits:
            raise ValueError(
                "Case weight key is not a signed or unsigned selector value"
            )
        key = _signed(value, bits)
        if key in weights or not math.isfinite(weight) or weight < 0:
            raise ValueError("Invalid or duplicate case weight")
        weights[key] = weight
    if not math.isfinite(facts.default_weight) or facts.default_weight < 0:
        raise ValueError("Invalid default weight")
    scale = max(1.0, facts.default_weight, *weights.values())
    outcomes: dict[Action, _Outcome | None] = {}

    def outcome(target: Action) -> _Outcome | None:
        if target not in outcomes:
            outcomes[target] = _outcome(target, policy)
        return outcomes[target]

    default = _transfer(predecessor.outs[0])
    cases = []
    seen = set()
    undefined = set()
    for operand, edge in zip(switch.operands[1:], predecessor.outs[1:], strict=True):
        value = operand.value
        integer = g.int_constant(value)
        if integer is None or g.value_type(value) != selector_type:
            raise ValueError("Switch cases must be constants of the selector type")
        number = _signed(integer, bits)
        if number in seen:
            raise ValueError("Duplicate switch case")
        seen.add(number)
        target = _transfer(edge)
        # Only identical transfers are redundant with the default. MIR edges
        # to the same block can pass different block-argument values.
        if target == default:
            continue
        if domain.contains(number):
            if isinstance(target, Unreachable):
                undefined.add(number)
                continue
            cases.append(
                _Case(number, target, outcome(target), weights.get(number, 1.0) / scale)
            )
    if weights.keys() - seen:
        raise ValueError("Weight supplied for a nonexistent switch case")
    domain = _Domain(domain.low, domain.high, frozenset(undefined))
    ordered = tuple(sorted(cases, key=lambda c: c.value))
    if (integer := g.int_constant(selector)) is not None:
        value = _signed(integer, bits)
        if not domain.low <= value <= domain.high:
            raise ValueError("Constant selector contradicts switch facts")
        root = (
            Unreachable()
            if value in undefined
            else next((c.action for c in ordered if c.value == value), default)
        )
    else:
        planner = _Planner(
            bits,
            default,
            outcome(default),
            policy,
            layout,
            0.0 if isinstance(default, Unreachable) else facts.default_weight / scale,
            domain.size() - len(ordered),
            policy.max_search_states,
        )
        choice = planner.solve(ordered, domain, peel=True, root=True)
        if not planner.remaining and policy.allow_jump_tables:
            # The search ended early, and the parts it did not get to are
            # trees of comparisons. Cut the cases into tables first, as
            # LLVM does, and search what is between them.
            parts = planner.table_parts(ordered)
            if len(parts) > 1:
                planner.remaining = policy.max_search_states
                choice = min(
                    choice,
                    planner.partitioned(parts, domain),
                    key=lambda choice: choice.score(policy),
                )
        root = choice.node
    return SwitchPlan(selector, bits, root)


def format_switch_plan(plan: SwitchPlan) -> str:
    """Stable readable tree dump; never follows IR use lists or parent links."""
    lines = [f"switch i{plan.bits}"]
    work: list[tuple[str, Strategy]] = [("  ", plan.root)]
    while work:
        indent, node = work.pop()
        lines.append(indent + repr(node))
        if isinstance(node, If):
            work.extend(((indent + "  no: ", node.no), (indent + "  yes: ", node.yes)))
        elif isinstance(node, (JumpTable, BitTests, ComputeValues)):
            if isinstance(node, JumpTable):
                lines.append(
                    indent + "  entries: " + ", ".join(map(repr, node.entries))
                )
            elif isinstance(node, BitTests):
                lines.extend(
                    f"{indent}  {mask:#x}: {action!r}" for mask, action in node.masks
                )
            else:
                lines.append(
                    f"{indent}  destination: {get_value_name(node.destination)!r}"
                )
                for expression in node.expressions:
                    if isinstance(expression, TableLookup):
                        lines.append(f"{indent}  data: {expression.entries!r}")
            work.append((indent + "  miss: ", node.miss))
    return "\n".join(lines) + "\n"
