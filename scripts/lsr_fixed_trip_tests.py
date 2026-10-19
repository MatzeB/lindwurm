"""Diagnostic normalization of bounded constant-recurrence exit predicates."""


def normalize_fixed_trip_tests(module, selected):
    """Use the narrowest existing counter for a proved small fixed-trip exit.

    The sole backedge is controlled by eq/ne on a direct constant-step update.
    Solve its first exiting iteration exactly modulo the source width, then
    check every compared/candidate update through that iteration for poison
    flags. Early exits are allowed. No counter value or computation changes.
    """
    from math import gcd
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Br, ICmp, Phi, Predicate, FLAG_NSW, FLAG_NUW
    from llvm_ir.transform import set_operand
    from llvm_ir.types import IntegerType
    from lsr_counter_negation import signed

    function = next(f for f in module.functions if f.name == selected)
    changed = []
    for header in function:
        counters = []
        for phi in header:
            if (not isinstance(phi, Phi) or not isinstance(phi.type, IntegerType)
                    or not 1 <= phi.type.bits <= 64 or phi.flags or phi.metadata or len(phi.operands) != 4):
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            starts = [i for i, (v, _) in enumerate(pairs) if isinstance(v, ConstantInt)]
            if len(starts) != 1:
                continue
            start, preheader = pairs[starts[0]]
            update, latch = pairs[1 - starts[0]]
            if (not isinstance(update, Add) or update.operands[0] is not phi
                    or not isinstance(update.operands[1], ConstantInt) or update.metadata
                    or update.flags & ~(FLAG_NSW | FLAG_NUW) or update.parent is not latch
                    or preheader is latch or set(header.predecessors()) != {preheader, latch}
                    or preheader.successors() != [header]):
                continue
            counters.append((phi, start, update, latch))
        for current in counters:
            phi, start, update, latch = current
            branch = latch.terminator()
            if not isinstance(branch, Br) or len(branch.operands) != 3:
                continue
            test = branch.operands[0]
            if (not isinstance(test, ICmp) or test.parent is not latch or test.flags or test.metadata
                    or len(test.uses) != 1 or test.uses[0].user is not branch
                    or test.pred not in (Predicate.EQ, Predicate.NE) or update not in test.operands):
                continue
            which = test.operands.index(update)
            bound = test.operands[1 - which]
            if not isinstance(bound, ConstantInt):
                continue
            backedge = branch.operands[2 if test.pred == Predicate.EQ else 1]
            exit_edge = branch.operands[1 if test.pred == Predicate.EQ else 2]
            if backedge is not header or exit_edge is header:
                continue
            bits, step = phi.type.bits, signed(update.operands[1])
            modulus = 1 << bits
            divisor = gcd(step, modulus)
            delta = (bound.value - start.value) % modulus
            if step == 0 or delta % divisor:
                continue
            period = modulus // divisor
            trips = ((delta // divisor) * pow(step // divisor, -1, period)) % period
            trips = trips or period
            if trips > 256:
                continue

            def defined(counter):
                p, initial, increment, tail = counter
                if tail is not latch or list(latch).index(increment) >= list(latch).index(test):
                    return False
                width = p.type.bits
                size = 1 << width
                value, stride = signed(initial), signed(increment.operands[1])
                for _ in range(trips):
                    if increment.flags & FLAG_NSW and not -(size // 2) <= value + stride < size // 2:
                        return False
                    if increment.flags & FLAG_NUW and value % size + stride % size >= size:
                        return False
                    value = (value + stride + size // 2) % size - size // 2
                return True

            if not defined(current):
                continue
            candidates = [c for c in counters if defined(c) and c[0].type.bits <= bits]
            candidates.sort(key=lambda c: c[0].type.bits)
            for canonical in candidates:
                p, initial, increment, _ = canonical
                width = p.type.bits
                size = 1 << width
                value = (initial.value + trips * signed(increment.operands[1])) % size
                # The candidate predicate must first become true at the same
                # iteration, even if its narrower arithmetic wraps earlier.
                if any((initial.value + n * signed(increment.operands[1])) % size == value
                       for n in range(1, trips)):
                    continue
                value = (value + size // 2) % size - size // 2
                if increment is update and (bound.value - value) % size == 0:
                    break
                set_operand(test, which, increment)
                set_operand(test, 1 - which, ConstantInt(type=p.type, value=value))
                changed.append({"header": list(function).index(header), "source_bits": bits,
                                "canonical_bits": width, "trips": trips})
                break
    return changed
