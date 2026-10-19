"""Exact private counter-test and inverse-offset views for comparison graphs."""


def retime_private_update_tests(module, selected):
    """C=[seed-step,C+step], test(C+step) -> D=[seed,D+step], test(D).

    Both observed values agree modulo the scalar width on every iteration.
    Only the update may use C; only the backedge and one latch comparison may
    use its update. Plain operations preserve poison. An unstable seed must
    have exactly its initialization read, so retiming translates that one read
    through a modular bijection without duplicating it. Shared seeds still
    need stability.
    No signed range, trip count or changed comparison predicate is assumed.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Br, ICmp, Phi, Sub, FLAG_SAMESIGN
    from llvm_ir.transform import set_operand
    from llvm_ir.types import IntegerType
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    changed = []
    for header in dominance.preorder:
        for phi in list(header):
            if (not isinstance(phi, Phi) or not isinstance(phi.type, IntegerType)
                    or phi.flags or phi.metadata or len(phi.operands) != 4 or len(phi.uses) != 1):
                continue
            use = phi.uses[0]
            update = use.user
            if (not isinstance(update, (Add, Sub)) or update.flags or update.metadata
                    or use.index != 0 or not isinstance(update.operands[1], ConstantInt)):
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            backs = [i for i, (value, _) in enumerate(pairs) if value is update]
            if len(backs) != 1 or len(update.uses) != 2:
                continue
            index = backs[0]
            start, entry = pairs[1 - index]
            latch = pairs[index][1]
            if (entry is latch or update.parent is not latch or len(header.predecessors()) != 2
                    or set(header.predecessors()) != {entry, latch}
                    or not dominance.is_reachable(entry) or not dominance.is_reachable(latch)
                    or not dominance.dominates(header, latch)
                    or not isinstance(start, (Add, Sub)) or start.flags or start.metadata
                    or not isinstance(start.operands[1], ConstantInt)):
                continue
            root = start.operands[0]
            if root.type != phi.type:
                continue
            stable_seed = stable(root)
            private_seed = (len(start.uses) == 1 and start.uses[0].user is phi
                            and start.uses[0].index == 2 * (1 - index))
            if not stable_seed and not private_seed:
                continue
            modulus = 1 << phi.type.bits
            step = update.operands[1].value * (-1 if isinstance(update, Sub) else 1)
            offset = start.operands[1].value * (-1 if isinstance(start, Sub) else 1)
            if step % modulus == 0 or (offset + step) % modulus:
                continue
            tests = [use for use in update.uses if use.user is not phi]
            if len(tests) != 1 or not isinstance(tests[0].user, ICmp):
                continue
            test = tests[0].user
            branch = latch.terminator()
            if (test.parent is not latch or test.flags & ~FLAG_SAMESIGN or test.metadata or len(test.uses) != 1
                    or not isinstance(branch, Br) or len(branch.operands) != 3
                    or branch.operands[0] is not test or latch.successors().count(header) != 1):
                continue
            # Every update use has been accounted for, including its PHI edge;
            # metadata/live-out consumers would increase these native use counts.
            if not any(use.user is phi and use.index == 2 * index for use in update.uses):
                continue
            set_operand(phi, 2 * (1 - index), root)
            set_operand(test, tests[0].index, phi)
            # samesign is preserved: the old update and the new current value
            # have identical bits, including the sign tested by that promise.
            changed.append({'header': list(function).index(header), 'bits': phi.type.bits,
                            'step': step, 'seed_choices': 'stable' if stable_seed else 'single_read'})
    return changed


def fold_inverse_integer_offsets(module, selected):
    """Plain (X+A)+B -> X only when A+B is zero at the exact scalar width.

    Add/Sub literals, including alternate signed spellings, qualify. Preserve
    source promises/attachments and any other inner observers. An unstable
    root requires exactly one outer read; it substitutes that read without
    cloning the root or changing the number of independent choices. Poison
    still reaches the same observer through the strict root dependency.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Sub
    from llvm_ir.transform import erase_instruction, replace_all_uses_with
    from llvm_ir.types import IntegerType
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for block in function:
        for outer in list(block):
            if (not isinstance(outer, (Add, Sub)) or not isinstance(outer.type, IntegerType)
                    or outer.flags or outer.metadata or not isinstance(outer.operands[1], ConstantInt)):
                continue
            inner = outer.operands[0]
            if (not isinstance(inner, (Add, Sub)) or inner.type != outer.type
                    or inner.flags or inner.metadata or not isinstance(inner.operands[1], ConstantInt)):
                continue
            root = inner.operands[0]
            a = inner.operands[1].value * (-1 if isinstance(inner, Sub) else 1)
            b = outer.operands[1].value * (-1 if isinstance(outer, Sub) else 1)
            if (a + b) % (1 << outer.type.bits) or not stable(root) and len(outer.uses) != 1:
                continue
            replace_all_uses_with(outer, root)
            erase_instruction(outer)
            changed += 1
    return changed


def normalize_fixed_iteration_tests(module, selected):
    """Solve a natural loop's header equality on I=[1,I+1] at its first exit.

    For plain a*I+b == c modulo 2**width, solve the linear congruence,
    choosing its first positive solution T. I==T has the same first exit,
    although the predicates need not agree after that mandatory exit.
    Other observers keep their exact arithmetic; never cancel even scales
    in an ordinary equality or flatten promises/opaque dependencies.
    """
    from functools import cache
    from math import gcd
    from isel.strength_reduction import dominator_tree
    from llvm_analysis.loops import function_loops
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Br, ICmp, Mul, Phi, Predicate, Shl, Sub
    from llvm_ir.transform import set_operand
    from llvm_ir.types import IntegerType

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    changes = []
    for loop in function_loops(function):
        header = loop.header
        if any(not dominance.dominates(header, b) for b in loop.blocks if dominance.is_reachable(b)):
            continue
        branch = header.terminator()
        if not isinstance(branch, Br) or len(branch.operands) != 3:
            continue
        test, yes, no = branch.operands
        if (not isinstance(test, ICmp) or test.parent is not header or test.flags or test.metadata
                or len(test.uses) != 1 or test.pred not in (Predicate.EQ, Predicate.NE)
                or (no if test.pred == Predicate.EQ else yes) not in loop.blocks
                or (yes if test.pred == Predicate.EQ else no) in loop.blocks):
            continue
        for counter in header:
            if (not isinstance(counter, Phi) or not isinstance(counter.type, IntegerType)
                    or counter.flags or counter.metadata or len(counter.operands) != 4):
                continue
            bits = counter.type.bits
            modulus = 1 << bits
            pairs = list(zip(counter.operands[::2], counter.operands[1::2], strict=True))
            starts = [i for i, (value, pred) in enumerate(pairs)
                      if isinstance(value, ConstantInt) and value.value % modulus == 1 and pred not in loop.blocks]
            if len(starts) != 1:
                continue
            entry = pairs[starts[0]][1]
            update, latch = pairs[1 - starts[0]]
            if (latch not in loop.blocks or set(header.predecessors()) != {entry, latch}
                    or not isinstance(update, Add) or update.flags or update.metadata
                    or update.operands[0] is not counter or update.parent not in loop.blocks
                    or not isinstance(update.operands[1], ConstantInt)
                    or update.operands[1].value % modulus != 1):
                continue

            @cache
            def form(value):
                if value.type != counter.type:
                    return None
                if value is counter:
                    return 1, 0
                if isinstance(value, ConstantInt):
                    return 0, value.value % modulus
                if (not isinstance(value, (Add, Sub, Mul, Shl)) or value.flags or value.metadata):
                    return None
                left, right = value.operands
                a = form(left)
                if a is None:
                    return None
                if isinstance(value, Shl):
                    if not isinstance(right, ConstantInt) or not 0 <= right.value % modulus < bits:
                        return None
                    scale = 1 << (right.value % modulus)
                    return a[0] * scale % modulus, a[1] * scale % modulus
                b = form(right)
                if b is None:
                    return None
                if isinstance(value, Mul):
                    if a[0] and b[0]:
                        return None
                    return ((a[0] * b[1] + b[0] * a[1]) % modulus, a[1] * b[1] % modulus)
                sign = -1 if isinstance(value, Sub) else 1
                return (a[0] + sign * b[0]) % modulus, (a[1] + sign * b[1]) % modulus

            left, right = map(form, test.operands)
            if left is None or right is None:
                continue
            coefficient, delta = (left[0] - right[0]) % modulus, (right[1] - left[1]) % modulus
            divisor = gcd(coefficient, modulus)
            if coefficient == 0 or delta % divisor:
                continue
            period = modulus // divisor
            first = (delta // divisor * pow(coefficient // divisor, -1, period)) % period
            first = first or period
            literal = first % modulus
            if (test.operands[0] is counter and isinstance(test.operands[1], ConstantInt)
                    and test.operands[1].value % modulus == literal):
                break
            set_operand(test, 0, counter)
            set_operand(test, 1, ConstantInt(type=counter.type, value=literal))
            changes.append({'header': list(function).index(header), 'bits': bits,
                            'coefficient': coefficient, 'delta': delta, 'first_exit': first})
            break
    return changes
