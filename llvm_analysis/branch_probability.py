"""LLVM's static branch probabilities for an LLVM IR function.

`llvm_branch_probabilities(function)` runs `analysis.branch_probability`
over the function's blocks with what LLVM's BranchProbabilityInfo reads
from the IR: `!prof` branch weights, `unreachable`, calls of `noreturn` and
`cold` functions, exception pads, and the comparison that decides a
conditional branch. The result maps each block with several successors to
one numerator over `DENOMINATOR` per successor, in the order of
`BasicBlock.successors()`. doc/branch_probability.md describes the
heuristics and what differs from LLVM.
"""

from __future__ import annotations

from collections.abc import Callable, Collection, Iterable, Sequence

from analysis.branch_probability import (
    FPH_NONTAKEN_WEIGHT,
    FPH_ORD_WEIGHT,
    FPH_TAKEN_WEIGHT,
    FPH_UNO_WEIGHT,
    PH_NONTAKEN_WEIGHT,
    PH_TAKEN_WEIGHT,
    UINT32_MAX,
    WEIGHT_COLD,
    WEIGHT_NORETURN,
    WEIGHT_UNREACHABLE,
    WEIGHT_UNWIND,
    ZH_NONTAKEN_WEIGHT,
    ZH_TAKEN_WEIGHT,
    BranchFacts,
    compute_successor_probabilities,
    probabilities_from_weights,
    taken_probabilities,
)
from llvm_ir import instructions as ins
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.instructions import Predicate
from llvm_ir.intrinsics import function_attributes
from llvm_ir.metadata import (
    MDString,
    MDTuple,
    Metadata,
    MetadataAttachment,
    ValueAsMetadata,
)
from llvm_ir.metadata_kinds import MD_IRR_LOOP, MD_PROF
from llvm_ir.types import IntegerType, PointerType
from llvm_ir.values import Value

_EH_PADS = (ins.LandingPad, ins.CatchPad, ins.CleanupPad, ins.CatchSwitch)
_WEIGHTED_TERMINATORS = (ins.Br, ins.Switch, ins.IndirectBr, ins.Invoke, ins.CallBr)
# Library functions returning zero for equal operands, and something else
# otherwise (`calcZeroHeuristics`).
_COMPARISON_LIBRARY_FUNCTIONS = frozenset(
    ("strcmp", "strcasecmp", "strncmp", "strncasecmp", "memcmp", "bcmp")
)

_POINTER_LIKELY = taken_probabilities(PH_TAKEN_WEIGHT, PH_NONTAKEN_WEIGHT)
_ZERO_LIKELY = taken_probabilities(ZH_TAKEN_WEIGHT, ZH_NONTAKEN_WEIGHT)
_FLOAT_LIKELY = taken_probabilities(FPH_TAKEN_WEIGHT, FPH_NONTAKEN_WEIGHT)
_ORDERED_LIKELY = taken_probabilities(FPH_ORD_WEIGHT, FPH_UNO_WEIGHT)


def _swap(probabilities: tuple[int, int]) -> tuple[int, int]:
    return probabilities[1], probabilities[0]


def has_function_attribute(call: ins.CallBase, name: str) -> bool:
    """`CallBase::hasFnAttr()`: on the call or on the function it calls,
    an intrinsic's those LLVM gives it by its name (llvm_ir/intrinsics.py).
    The function's attributes count whatever the call's type, as LLVM
    reads them through `dyn_cast<Function>(getCalledOperand())`."""
    attributes = [*call.attributes]
    for group in call.attribute_groups:
        attributes.extend(group.attributes)
    target = call.operands[ins.CallBase.OP_target]
    if isinstance(target, Function):
        attributes.extend(function_attributes(target))
    return any(
        attribute.name == name and not attribute.is_string for attribute in attributes
    )


def branch_weights(metadata: Iterable[MetadataAttachment]) -> list[int] | None:
    """The `!prof !{!"branch_weights", [!"expected",] i32 ...}` among an
    instruction's metadata attachments, as 32-bit weights. An explicit
    `!"unknown"` profile has no branch weights."""
    for kind, node in metadata:
        if kind != MD_PROF or not isinstance(node, MDTuple) or not node.operands:
            continue
        name = node.operands[0]
        if not isinstance(name, MDString) or name.value != b"branch_weights":
            continue
        operands = node.operands[1:]
        if operands and isinstance(operands[0], MDString):
            operands = operands[1:]  # The origin, `!"expected"`.
        weights = []
        for operand in operands:
            if not isinstance(operand, ValueAsMetadata) or not isinstance(
                operand.value, ConstantInt
            ):
                return None
            weights.append(operand.value.value & UINT32_MAX)
        return weights
    return None


def function_entry_count(metadata: Iterable[MetadataAttachment]) -> int | None:
    """The `!prof !{!"function_entry_count", i64 N}` among a function's
    metadata attachments, as `Function::getEntryCount()` reads it: None
    without one, and for the count -1 by which sample profiles say they saw
    nothing. A synthetic count is no profile."""
    for kind, node in metadata:
        if kind != MD_PROF or not isinstance(node, MDTuple) or len(node.operands) < 2:
            continue
        name, count = node.operands[:2]
        if not isinstance(name, MDString) or name.value != b"function_entry_count":
            continue
        if not isinstance(count, ValueAsMetadata) or not isinstance(
            count.value, ConstantInt
        ):
            return None
        value = count.value.value & ((1 << 64) - 1)
        return None if value == (1 << 64) - 1 else value
    return None


# `ProfileSummaryCutoffHot`: a count is hot when the counts at least as
# large make up 99% of all counted executions.
HOT_CUTOFF = 990000
COLD_CUTOFF = 999999


def _metadata_int(node: Metadata | None) -> int | None:
    if isinstance(node, ValueAsMetadata) and isinstance(node.value, ConstantInt):
        return node.value.value
    return None


def profile_hot_count(flags: Iterable[Metadata | None]) -> int | None:
    """The smallest count that the module's instrumentation profile calls hot."""
    summary = profile_summary(flags)
    return profile_count_at_cutoff(summary, HOT_CUTOFF) if summary is not None else None


def profile_summary(
    flags: Iterable[Metadata | None], key_name: bytes = b"ProfileSummary"
) -> MDTuple | None:
    """The requested summary among the operands of `!llvm.module.flags`."""
    for flag in flags:
        if not isinstance(flag, MDTuple) or len(flag.operands) != 3:
            continue
        key, summary = flag.operands[1:]
        if isinstance(key, MDString) and key.value == key_name:
            return summary if isinstance(summary, MDTuple) else None
    return None


def profile_count_at_cutoff(summary: MDTuple, percentile: int) -> int | None:
    """The lowest count of the first detailed entry reaching the percentile."""
    for field in summary.operands:
        if not isinstance(field, MDTuple) or len(field.operands) != 2:
            continue
        name, entries = field.operands
        if not isinstance(name, MDString) or name.value != b"DetailedSummary":
            continue
        if not isinstance(entries, MDTuple):
            return None
        for entry in entries.operands:
            if not isinstance(entry, MDTuple) or len(entry.operands) != 3:
                continue
            cutoff = _metadata_int(entry.operands[0])
            count = _metadata_int(entry.operands[1])
            if cutoff is not None and count is not None and cutoff >= percentile:
                return count & ((1 << 64) - 1)
    return None


def profile_total_count(summary: MDTuple) -> int | None:
    """The sum of all counts, the summary's `TotalCount`."""
    for field in summary.operands:
        if not isinstance(field, MDTuple) or len(field.operands) != 2:
            continue
        name, value = field.operands
        if isinstance(name, MDString) and name.value == b"TotalCount":
            total = _metadata_int(value)
            return total & ((1 << 64) - 1) if total is not None else None
    return None


def irr_loop_header_weight(metadata: Iterable[MetadataAttachment]) -> int | None:
    """The `!irr_loop !{!"loop_header_weight", i64 N}` among a terminator's
    metadata attachments: how often a profile saw control enter the block
    as a header of an irreducible loop, as LLVM's
    BasicBlock::getIrrLoopHeaderWeight() reads it."""
    for kind, node in metadata:
        if kind != MD_IRR_LOOP or not isinstance(node, MDTuple):
            continue
        if len(node.operands) != 2:
            continue
        name, weight = node.operands
        if (
            isinstance(name, MDString)
            and name.value == b"loop_header_weight"
            and isinstance(weight, ValueAsMetadata)
            and isinstance(weight.value, ConstantInt)
        ):
            return weight.value.value & ((1 << 64) - 1)
    return None


def _fold_binary(operation: ins.BinOp, left: int, right: int, bits: int) -> int | None:
    """Constant folding of the integer operations, modulo 2^bits; None
    where the result is not a plain constant."""
    mask = (1 << bits) - 1
    left &= mask
    right &= mask

    def signed(value: int) -> int:
        return value - (1 << bits) if value >> (bits - 1) else value

    match operation:
        case ins.Add():
            result = left + right
        case ins.Sub():
            result = left - right
        case ins.Mul():
            result = left * right
        case ins.And():
            result = left & right
        case ins.Or():
            result = left | right
        case ins.Xor():
            result = left ^ right
        case ins.Shl():
            if right >= bits:
                return None
            result = left << right
        case ins.LShr():
            if right >= bits:
                return None
            result = left >> right
        case ins.AShr():
            if right >= bits:
                return None
            result = signed(left) >> right
        case ins.UDiv() | ins.URem() if right:
            result = left // right if isinstance(operation, ins.UDiv) else left % right
        case _:
            return None
    return result & mask


def _compare(predicate: Predicate, left: int, right: int, bits: int) -> bool | None:
    mask = (1 << bits) - 1
    left &= mask
    right &= mask
    sign = 1 << (bits - 1)
    signed_left = left - (left & sign) * 2
    signed_right = right - (right & sign) * 2
    match predicate:
        case Predicate.EQ:
            return left == right
        case Predicate.NE:
            return left != right
        case Predicate.ULT:
            return left < right
        case Predicate.ULE:
            return left <= right
        case Predicate.UGT:
            return left > right
        case Predicate.UGE:
            return left >= right
        case Predicate.SLT:
            return signed_left < signed_right
        case Predicate.SLE:
            return signed_left <= signed_right
        case Predicate.SGT:
            return signed_left > signed_right
        case Predicate.SGE:
            return signed_left >= signed_right
    return None


def _phi_inputs(phi: ins.Phi) -> list[tuple[Value, BasicBlock]]:
    operands = phi.operands
    result = []
    for index in range(0, len(operands), 2):
        block = operands[index + 1]
        assert isinstance(block, BasicBlock)
        result.append((operands[index], block))
    return result


class LLVMBranchFacts(BranchFacts[BasicBlock]):
    """What LLVM's BranchProbabilityInfo reads from LLVM IR."""

    def block_weight(self, node: BasicBlock) -> int | None:
        """`getInitialEstimatedBlockWeight()`, in its order: lowest weight
        first."""
        if isinstance(node.terminator(), ins.Unreachable):
            noreturn = any(
                isinstance(instruction, ins.Call)
                and has_function_attribute(instruction, "noreturn")
                for instruction in node
            )
            return WEIGHT_NORETURN if noreturn else WEIGHT_UNREACHABLE
        first = next(
            (
                instruction
                for instruction in node
                if not isinstance(instruction, (ins.Phi, ins.DbgRecord))
            ),
            None,
        )
        if isinstance(first, _EH_PADS):
            return WEIGHT_UNWIND
        if any(
            isinstance(instruction, ins.Call)
            and has_function_attribute(instruction, "cold")
            for instruction in node
        ):
            return WEIGHT_COLD
        return None

    def metadata_weights(self, node: BasicBlock) -> Sequence[int] | None:
        terminator = node.terminator()
        if not isinstance(terminator, _WEIGHTED_TERMINATORS):
            return None
        return branch_weights(terminator.metadata)

    def condition_probabilities(self, node: BasicBlock) -> tuple[int, ...] | None:
        terminator = node.terminator()
        if not isinstance(terminator, ins.Br) or len(terminator.operands) != 3:
            return None
        return condition_probabilities(terminator.operands[0])

    def unlikely_successors(
        self, node: BasicBlock, in_loop: Callable[[BasicBlock], bool]
    ) -> Collection[BasicBlock]:
        return _unlikely_successors(node, in_loop)


def condition_probabilities(condition: Value) -> tuple[int, int] | None:
    """The pointer, zero and floating point heuristics for a branch on
    `condition`: true first."""
    if isinstance(condition, ins.ICmp):
        return _pointer_heuristic(condition) or _zero_heuristic(condition)
    if isinstance(condition, ins.FCmp):
        return _float_heuristic(condition)
    return None


def select_probabilities(select: ins.Select) -> tuple[int, ...] | None:
    """For a branch made of a select, true first: its `!prof` weights, as
    CodeGenPrepare copies them onto the branch, or what the heuristics say
    of a branch on its condition."""
    weights = branch_weights(select.metadata)
    if weights is not None and len(weights) == 2:
        return probabilities_from_weights(weights)
    return condition_probabilities(select.operands[0])


def _pointer_heuristic(compare: ins.ICmp) -> tuple[int, int] | None:
    """`calcPointerHeuristics()`: pointers are rarely equal."""
    if not isinstance(compare.operands[0].type, PointerType):
        return None
    if compare.pred is Predicate.NE:
        return _POINTER_LIKELY
    if compare.pred is Predicate.EQ:
        return _swap(_POINTER_LIKELY)
    return None


def _comparison_library_call(value: Value) -> bool:
    """A call of `strcmp` or the like as `calcZeroHeuristics()` finds it: a
    call of the function `getCalledFunction()` names, one of the type the
    call has, by that function's name. LLVM ignores whether `getLibFunc()`
    accepts the prototype (it sets the function before it checks), so the
    arguments, the result and the linkage do not matter."""
    if not isinstance(value, ins.Call):
        return False
    target = value.operands[ins.CallBase.OP_target]
    return (
        isinstance(target, Function)
        and target.value_type == value.function_type
        and not target.isIntrinsic()
        and target.name in _COMPARISON_LIBRARY_FUNCTIONS
    )


def _zero_heuristic(compare: ins.ICmp) -> tuple[int, int] | None:
    """`calcZeroHeuristics()`: comparisons with 0, 1 and -1, and of what
    `strcmp` and the like return. LLVM asks for 1 before -1, so the i1
    `true`, which is both, counts as 1, as ConstantInt holds it."""
    left, right = compare.operands
    if isinstance(right, ins.BitCast):
        right = right.operands[0]
    if not isinstance(right, ConstantInt):
        return None
    if isinstance(left, ins.And):
        mask = left.operands[1]
        if isinstance(mask, ins.BitCast):
            mask = mask.operands[0]
        if isinstance(mask, ConstantInt):
            bits = left.type.bits if isinstance(left.type, IntegerType) else 64
            value = mask.value & ((1 << bits) - 1)
            if value and not value & (value - 1):
                return None  # A single bit says nothing about its value.
    predicate = compare.pred
    likely: bool | None = None
    if _comparison_library_call(left):
        likely = {Predicate.EQ: False, Predicate.NE: True}.get(predicate)
    elif right.value == 0:
        likely = {
            Predicate.EQ: False,
            Predicate.NE: True,
            Predicate.SLT: False,
            Predicate.SGT: True,
        }.get(predicate)
    elif right.value == 1:
        likely = {Predicate.SLT: False}.get(predicate)
    elif right.value == -1:
        # InstCombine canonicalizes x >= 0 into x > -1.
        likely = {
            Predicate.EQ: False,
            Predicate.NE: True,
            Predicate.SGT: True,
        }.get(predicate)
    if likely is None:
        return None
    return _ZERO_LIKELY if likely else _swap(_ZERO_LIKELY)


def _float_heuristic(compare: ins.FCmp) -> tuple[int, int] | None:
    """`calcFloatingPointHeuristics()`: floats are rarely equal, and NaN is
    rare.

    LLVM means an equality to be unlikely, but tests it with
    `isTrueWhenEqual()`, which holds only for the unordered predicates
    (NaN is not equal to itself): of the equalities only `ueq` is predicted
    false, `oeq` true like `one` and `une`. We do as LLVM does."""
    match compare.pred:
        case Predicate.OEQ | Predicate.ONE | Predicate.UNE:
            return _FLOAT_LIKELY
        case Predicate.UEQ:
            return _swap(_FLOAT_LIKELY)
        case Predicate.ORD:
            return _ORDERED_LIKELY
        case Predicate.UNO:
            return _swap(_ORDERED_LIKELY)
    return None


def _unlikely_successors(
    node: BasicBlock, in_loop: Callable[[BasicBlock], bool]
) -> set[BasicBlock]:
    """`computeUnlikelySuccessors()`: in a loop, a branch on a value
    compared with a constant, where the value is a phi (through operations
    with constants) that a successor sets to a constant, is unlikely to go
    to that successor when that constant makes the comparison send control
    elsewhere: `if (++n >= MAX) n = 0;`."""
    terminator = node.terminator()
    if not isinstance(terminator, ins.Br) or len(terminator.operands) != 3:
        return set()
    compare = terminator.operands[0]
    if not isinstance(compare, ins.ICmp):
        return set()
    left, constant = compare.operands
    if not isinstance(left, Instruction) or not isinstance(constant, ConstantInt):
        return set()
    if not isinstance(left.type, IntegerType):
        return set()
    chain: list[ins.BinOp] = []
    value: Value | None = left
    while (
        not isinstance(value, ins.Phi)
        and isinstance(value, ins.BinOp)
        and isinstance(value.operands[1], ConstantInt)
    ):
        if not in_loop(value.parent):
            return set()
        chain.append(value)
        value = value.operands[0]
    if not isinstance(value, ins.Phi) or not in_loop(value.parent):
        return set()
    successors = node.successors()
    true_block, false_block = successors
    result: set[BasicBlock] = set()
    seen = {value}
    worklist = [value]
    while worklist:
        phi = worklist.pop()
        for incoming, block in _phi_inputs(phi):
            if not in_loop(block):
                continue
            if isinstance(incoming, ins.Phi):
                if incoming not in seen:
                    seen.add(incoming)
                    worklist.append(incoming)
                continue
            if not isinstance(incoming, ConstantInt) or block not in successors:
                continue
            folded: int | None = incoming.value
            for operation in reversed(chain):
                operand = operation.operands[1]
                assert isinstance(operand, ConstantInt)
                assert isinstance(operation.type, IntegerType)
                folded = _fold_binary(
                    operation, folded, operand.value, operation.type.bits
                )
                if folded is None:
                    break
            if folded is None:
                continue
            taken = _compare(compare.pred, folded, constant.value, left.type.bits)
            if (taken is False and block is true_block) or (
                taken is True and block is false_block
            ):
                result.add(block)
    return result


def llvm_branch_probabilities(
    function: Function, weighted: set[BasicBlock] | None = None
) -> dict[BasicBlock, tuple[int, ...]]:
    """Each reachable block with several successors, and the probability
    of each of its successor slots out of DENOMINATOR. `weighted`, if
    given, receives the blocks whose probabilities are their terminator's
    `!prof` weights."""
    return compute_successor_probabilities(
        function.basic_blocks[0],
        BasicBlock.predecessors,
        BasicBlock.successors,
        LLVMBranchFacts(),
        weighted=weighted,
    )
