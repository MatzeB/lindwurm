"""Checked diagnostic scaling of private, bounded integer counter units."""


def guarded_ranges(function, target, dominance):
    """Unsigned intervals from dominating, uniquely entered branch arms.

    A dominating successor alone is insufficient: the other arm could also
    enter it. Require that arm's only incoming edge to be the tested branch.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Br, ICmp, Predicate as P
    from llvm_ir.types import IntegerType

    if not dominance.is_reachable(target):
        return None
    ranges = {}
    inverse = {P.EQ: P.NE, P.NE: P.EQ, P.ULT: P.UGE, P.ULE: P.UGT,
               P.UGT: P.ULE, P.UGE: P.ULT, P.SLT: P.SGE, P.SLE: P.SGT, P.SGT: P.SLE, P.SGE: P.SLT}
    swapped = {P.EQ: P.EQ, P.NE: P.NE, P.ULT: P.UGT, P.ULE: P.UGE,
               P.UGT: P.ULT, P.UGE: P.ULE, P.SLT: P.SGT, P.SLE: P.SGE, P.SGT: P.SLT, P.SGE: P.SLE}
    for block in function:
        branch = block.terminator()
        if (not dominance.is_reachable(block) or not dominance.dominates(block, target)
                or not isinstance(branch, Br) or len(branch.operands) != 3):
            continue
        test, yes, no = branch.operands
        if (yes is no or not isinstance(test, ICmp) or test.flags or test.metadata
                or test.pred not in inverse):
            continue
        choices = [(arm, truth) for arm, truth in ((yes, True), (no, False))
                   if dominance.dominates(arm, target) and arm.predecessors() == [block]]
        if len(choices) != 1:
            continue
        value, constant = test.operands
        predicate = test.pred if choices[0][1] else inverse[test.pred]
        if isinstance(value, ConstantInt):
            value, constant = constant, value
            predicate = swapped[predicate]
        if not isinstance(constant, ConstantInt) or not isinstance(value.type, IntegerType):
            continue
        bits = value.type.bits
        size, sign = 1 << bits, 1 << (bits - 1)
        c = constant.value % size
        if predicate == P.EQ:
            allowed = [(c, c)]
        elif predicate == P.NE:
            allowed = [(0, c - 1), (c + 1, size - 1)]
        elif predicate in (P.ULT, P.ULE, P.UGT, P.UGE):
            allowed = {P.ULT: [(0, c - 1)], P.ULE: [(0, c)],
                       P.UGT: [(c + 1, size - 1)], P.UGE: [(c, size - 1)]}[predicate]
        else:
            c = c if c < sign else c - size
            lo, hi = {P.SLT: (-sign, c - 1), P.SLE: (-sign, c),
                      P.SGT: (c + 1, sign - 1), P.SGE: (c, sign - 1)}[predicate]
            allowed = [(max(lo, 0), hi), (lo + size, min(hi, -1) + size)]
        lo, hi = ranges.get(value, (0, size - 1))
        intersections = [(max(lo, a), min(hi, b)) for a, b in allowed if a <= b and max(lo, a) <= min(hi, b)]
        if not intersections:
            return None  # Inconsistent/unreachable guards are outside this proof.
        ranges[value] = (min(a for a, _ in intersections), max(b for _, b in intersections))
    return ranges


def unsigned_range(value, guards, active=frozenset()):
    """Conservative scalar ranges without assuming an arithmetic promise true."""
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import And, LShr, Shl, Trunc, ZExt
    from llvm_ir.types import IntegerType

    if not isinstance(value.type, IntegerType):
        return None
    bits, operands = value.type.bits, getattr(value, 'operands', ())
    size = 1 << bits
    result = (0, size - 1)
    if isinstance(value, ConstantInt):
        result = (value.value % size,) * 2
    elif value not in active:
        active = active | {value}
        if isinstance(value, (ZExt, Trunc)):
            inner = unsigned_range(operands[0], guards, active)
            if inner is not None and inner[1] < size:
                result = inner
        elif isinstance(value, (Shl, LShr)) and isinstance(operands[1], ConstantInt):
            shift = operands[1].value
            inner = unsigned_range(operands[0], guards, active)
            if inner is not None and 0 <= shift < bits:
                if isinstance(value, LShr):
                    result = (inner[0] >> shift, inner[1] >> shift)
                elif inner[1] << shift < size:
                    result = (inner[0] << shift, inner[1] << shift)
        elif isinstance(value, And) and isinstance(operands[1], ConstantInt):
            mask = operands[1].value % size
            inner = unsigned_range(operands[0], guards, active)
            result = (0, mask)
            # Clearing only low bits is monotone if higher mask-zero bits were
            # already zero throughout the input range.
            zeros = (mask & -mask).bit_length() - 1 if mask else bits
            if inner is not None and mask and mask | ((1 << zeros) - 1) == (1 << mask.bit_length()) - 1:
                if inner[1] <= mask | ((1 << zeros) - 1):
                    result = (inner[0] & mask, inner[1] & mask)
    lo, hi = guards.get(value, result)
    intersection = (max(lo, result[0]), min(hi, result[1]))
    return intersection if intersection[0] <= intersection[1] else None


def low_zero_bits(value, active=frozenset()):
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import And, Shl, Trunc, ZExt

    if value in active:
        return 0
    width = value.type.bits
    if isinstance(value, ConstantInt):
        v = value.value % (1 << width)
        return (v & -v).bit_length() - 1 if v else width
    active = active | {value}
    if isinstance(value, (ZExt, Trunc)):
        return min(width, low_zero_bits(value.operands[0], active))
    if isinstance(value, Shl) and isinstance(value.operands[1], ConstantInt):
        shift = value.operands[1].value
        return min(width, low_zero_bits(value.operands[0], active) + shift) if 0 <= shift < width else 0
    if isinstance(value, And):
        return max(low_zero_bits(v, active) for v in value.operands)
    return 0


def scale_private_counters(module, selected):
    """I=[0,I+S], every current read I<<K -> D=[0,D+(S<<K)].

    The private update's sole observer is a latch EQ/NE exit against B. Prove
    B>0, B divisible by positive power-of-two S, and B<<K fits the width. Thus
    the first exit is B/S, before either counter wraps. Preserve all shifted
    reads as D, and scale the tested bound by exactly the same factor.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.basic_block import Instruction
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Br, CatchSwitch, ICmp, Phi, Predicate, Shl
    from llvm_ir.transform import erase_instruction, insert_before, replace_all_uses_with, set_operand
    from llvm_ir.types import IntegerType
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    changes = []
    for header in function:
        if not dominance.is_reachable(header):
            continue
        for phi in list(header):
            if (not isinstance(phi, Phi) or not isinstance(phi.type, IntegerType)
                    or not 2 <= phi.type.bits <= 64 or phi.flags or phi.metadata or len(phi.operands) != 4):
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            starts = [i for i, (v, _) in enumerate(pairs) if isinstance(v, ConstantInt) and v.value == 0]
            if len(starts) != 1:
                continue
            start, preheader = pairs[starts[0]]
            update, latch = pairs[1 - starts[0]]
            if (not isinstance(update, Add) or update.flags or update.metadata or update.operands[0] is not phi
                    or not isinstance(update.operands[1], ConstantInt) or update.parent is not latch
                    or preheader is latch or set(header.predecessors()) != {preheader, latch}
                    or preheader.successors() != [header] or isinstance(preheader.terminator(), CatchSwitch)
                    or not dominance.is_reachable(preheader) or not dominance.is_reachable(latch)
                    or not dominance.dominates(header, latch)):
                continue
            step = update.operands[1].value
            width = phi.type.bits
            if step <= 0 or step & (step - 1):
                continue
            branch = latch.terminator()
            if not isinstance(branch, Br) or len(branch.operands) != 3:
                continue
            test = branch.operands[0]
            if (not isinstance(test, ICmp) or test.parent is not latch or test.flags or test.metadata
                    or test.pred not in (Predicate.EQ, Predicate.NE) or update not in test.operands
                    or len(test.uses) != 1 or test.uses[0].user is not branch
                    or branch.operands[2 if test.pred == Predicate.EQ else 1] is not header
                    or branch.operands[1 if test.pred == Predicate.EQ else 2] is header
                    or len(update.uses) != 2
                    or not any(u.user is phi and u.index == 2 * (1 - starts[0]) for u in update.uses)):
                continue
            bound_index = 1 - test.operands.index(update)
            bound = test.operands[bound_index]
            if (not stable(bound) or isinstance(bound, Instruction)
                    and (not dominance.is_reachable(bound.parent) or not dominance.dominates(bound.parent, preheader))):
                continue
            reads = [u.user for u in phi.uses if not (u.user is update and u.index == 0)]
            if not reads or any(not isinstance(r, Shl) or r.flags or r.metadata or r.operands[0] is not phi
                                or not isinstance(r.operands[1], ConstantInt) for r in reads):
                continue
            shift = reads[0].operands[1].value
            if not 0 < shift < width or any(r.operands[1].value != shift for r in reads):
                continue
            guards = guarded_ranges(function, preheader, dominance)
            bounds = unsigned_range(bound, guards) if guards is not None else None
            if (bounds is None or bounds[0] <= 0 or bounds[1] << shift >= 1 << width
                    or low_zero_bits(bound) < step.bit_length() - 1 or step << shift >= 1 << width):
                continue
            root, amount = bound, shift
            if (isinstance(bound, Shl) and not (bound.flags or bound.metadata)
                    and isinstance(bound.operands[1], ConstantInt)
                    and 0 <= bound.operands[1].value < width
                    and 0 <= bound.operands[1].value + shift < width):
                root, amount = bound.operands[0], bound.operands[1].value + shift
            if isinstance(bound, ConstantInt):
                scaled_bound = ConstantInt(type=phi.type, value=bound.value << shift)
            else:
                scaled_bound = Shl(None, phi.type, root, ConstantInt(type=phi.type, value=amount))
                insert_before(preheader.terminator(), scaled_bound)
            set_operand(test, bound_index, scaled_bound)
            set_operand(update, 1, ConstantInt(type=phi.type, value=step << shift))
            for read in set(reads):
                replace_all_uses_with(read, phi)
                erase_instruction(read)
            changes.append({'header': list(function).index(header), 'bits': width, 'step': step,
                            'shift': shift, 'bound_unsigned_range': list(bounds), 'reads': len(set(reads))})
    return changes
