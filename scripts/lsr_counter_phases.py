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


def normalize_private_unit_tests(module, selected):
    """Private +/-1 counter equalities use a zero-based increasing counter.

    At header visit k (starting at one), a current read is S+(k-1)*s
    and an updated read is S+k*s. For s=+/-1, comparison with B equals
    k == s*(B-S)+(1 for a current read), modulo the exact scalar width.
    S and B must be stable invariant values. No counter value may escape
    its update/comparison cycle; keep every strict seed/bound dependency.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_analysis.loops import function_loops
    from llvm_ir.basic_block import Instruction
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Br, CatchPad, CatchSwitch, CleanupPad, ICmp, LandingPad, Phi, Predicate, Sub
    from llvm_ir.transform import erase_instruction, insert_before, replace_all_uses_with, set_operand
    from llvm_ir.types import IntegerType
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    changes = []
    for loop in function_loops(function):
        header = loop.header
        if any(not dominance.dominates(header, b) for b in loop.blocks if dominance.is_reachable(b)):
            continue
        first = next((i for i in header if not isinstance(i, Phi)), None)
        if isinstance(first, (CatchPad, CatchSwitch, CleanupPad, LandingPad)):
            continue
        for phi in list(header):
            if (not isinstance(phi, Phi) or not isinstance(phi.type, IntegerType)
                    or phi.flags or phi.metadata or len(phi.operands) != 4):
                continue
            modulus = 1 << phi.type.bits
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            backs = [i for i, (_, pred) in enumerate(pairs) if pred in loop.blocks]
            if len(backs) != 1:
                continue
            back = backs[0]
            update, latch = pairs[back]
            seed, entry = pairs[1 - back]
            if (entry in loop.blocks or set(header.predecessors()) != {entry, latch}
                    or not isinstance(update, (Add, Sub)) or update.flags or update.metadata
                    or update.parent not in loop.blocks or update.operands[0] is not phi
                    or not isinstance(update.operands[1], ConstantInt)):
                continue
            if isinstance(entry.terminator(), (CatchPad, CatchSwitch, CleanupPad, LandingPad)):
                continue
            stride = update.operands[1].value * (-1 if isinstance(update, Sub) else 1) % modulus
            if stride not in (1, modulus - 1):
                continue
            # Both interpretations coincide in i1; choose +1 there.
            direction = 1 if stride == 1 else -1
            ordinary = [u for value in (phi, update) for u in value.uses
                        if not (u.user is update and u.index == 0)
                        and not (u.user is phi and u.index == 2 * back)]
            if len(ordinary) != 1 or not isinstance(ordinary[0].user, ICmp):
                continue
            use = ordinary[0]
            test, observed = use.user, use.user.operands[use.index]
            if test.flags or test.metadata or test.pred not in (Predicate.EQ, Predicate.NE) or len(test.uses) != 1:
                continue
            branch = test.parent.terminator()
            if (not isinstance(branch, Br) or len(branch.operands) != 3 or branch.operands[0] is not test
                    or not dominance.dominates(test.parent, latch)
                    or (branch.operands[2] if test.pred == Predicate.EQ else branch.operands[1]) not in loop.blocks
                    or (branch.operands[1] if test.pred == Predicate.EQ else branch.operands[2]) in loop.blocks):
                continue
            bound = test.operands[1 - use.index]
            if any(value.type != phi.type or not stable(value)
                   or isinstance(value, Instruction) and (value.parent in loop.blocks
                       or not dominance.dominates(value.parent, entry)) for value in (seed, bound)):
                continue
            if (direction == 1 and isinstance(seed, ConstantInt) and seed.value % modulus == 0
                    and observed is update and isinstance(update, Add)):
                continue

            def literal(n):
                return ConstantInt(type=phi.type, value=(n + modulus // 2) % modulus - modulus // 2)

            anchor = entry.terminator()
            left, right = (bound, seed) if direction == 1 else (seed, bound)
            if isinstance(left, ConstantInt) and isinstance(right, ConstantInt):
                distance = literal(left.value - right.value)
            elif isinstance(right, ConstantInt) and right.value % modulus == 0:
                distance = left
            else:
                distance = Sub(None, phi.type, left, right)
                insert_before(anchor, distance)
            if observed is phi:
                if isinstance(distance, ConstantInt):
                    distance = literal(distance.value + 1)
                else:
                    distance = Add(None, phi.type, distance, literal(1))
                    insert_before(anchor, distance)
            # This fresh plain update supplies both the comparison and every
            # backedge. The comparison's block dominates the unique latch.
            next_value = Add(None, phi.type, phi, literal(1))
            insert_before(test, next_value)
            set_operand(phi, 2 * (1 - back), literal(0))
            replace_all_uses_with(update, next_value)
            set_operand(test, 0, next_value)
            set_operand(test, 1, distance)
            erase_instruction(update)
            changes.append({'header': list(function).index(header), 'bits': phi.type.bits,
                            'direction': direction, 'observed': 'current' if observed is phi else 'updated'})
    return changes


def hoist_integer_counter_updates(module, selected):
    """Place existing literal-step Add/Sub updates after their header PHIs.

    These operations are total or produce poison, so earlier computation
    without new consumers cannot introduce immediate UB. Preserve all flags,
    values and users. Require natural loops, stable Phi choices, available
    Phi/literal operands and no attachments/EH-pad conflict. Never move a
    trapping operation or collapse independent undef choices.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_analysis.loops import function_loops
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, CatchPad, CatchSwitch, CleanupPad, LandingPad, Phi, Sub, FLAG_NSW, FLAG_NUW
    from llvm_ir.transform import insert_before
    from llvm_ir.types import IntegerType
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    changed = 0
    for loop in function_loops(function):
        header = loop.header
        if any(not dominance.dominates(header, b) for b in loop.blocks if dominance.is_reachable(b)):
            continue
        first = next((i for i in header if not isinstance(i, Phi)), None)
        if first is None or isinstance(first, (CatchPad, CatchSwitch, CleanupPad, LandingPad)):
            continue
        updates = []
        for phi in header:
            if (not isinstance(phi, Phi) or not isinstance(phi.type, IntegerType)
                    or phi.flags or phi.metadata or len(phi.operands) != 4 or not stable(phi)):
                continue
            for update, latch in zip(phi.operands[::2], phi.operands[1::2], strict=True):
                if (latch not in loop.blocks or not isinstance(update, (Add, Sub))
                        or update.flags & ~(FLAG_NSW | FLAG_NUW) or update.metadata
                        or update.parent not in loop.blocks or update.operands[0] is not phi
                        or not isinstance(update.operands[1], ConstantInt)):
                    continue
                updates.append(update)
        if not updates:
            continue
        anchor = next(i for i in header if not isinstance(i, Phi) and i not in updates)
        # Reverse insertion produces Phi order and an idempotent prefix.
        for update in reversed(updates):
            if update.parent is header and list(header).index(update) + 1 == list(header).index(anchor):
                anchor = update
                continue
            update.parent.instructions.remove(update)
            update._parent = None
            insert_before(anchor, update)
            anchor = update
            changed += 1
    return changed


def retime_stored_current_counters(module, selected):
    """[seed+s,C+s], store C -> [seed,D+s], store D+s, modulo width.

    One store observes the current value; the old update only feeds the PHI.
    Move that plain update before the store in the same unconditional latch,
    retaining the entire stored stream and the seed's one initialization read.
    Reject additional observations, promises, attachments and nonlocal motion.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_analysis.loops import function_loops
    from llvm_ir.basic_block import Instruction
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Br, Phi, Store, Sub
    from llvm_ir.transform import insert_before, set_operand
    from llvm_ir.types import IntegerType
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    changes = []
    for loop in function_loops(function):
        header = loop.header
        if any(not dominance.dominates(header, b) for b in loop.blocks if dominance.is_reachable(b)):
            continue
        for phi in list(header):
            if (not isinstance(phi, Phi) or not isinstance(phi.type, IntegerType)
                    or phi.flags or phi.metadata or len(phi.operands) != 4 or len(phi.uses) != 2):
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            backs = [i for i, (_, pred) in enumerate(pairs) if pred in loop.blocks]
            if len(backs) != 1:
                continue
            back = backs[0]
            update, latch = pairs[back]
            start, entry = pairs[1 - back]
            if (entry in loop.blocks or len(header.predecessors()) != 2
                    or set(header.predecessors()) != {entry, latch}
                    or not isinstance(update, (Add, Sub)) or update.flags or update.metadata
                    or update.parent is not latch or update.operands[0] is not phi
                    or not isinstance(update.operands[1], ConstantInt)
                    or len(update.uses) != 1 or update.uses[0].user is not phi
                    or update.uses[0].index != 2 * back
                    or not isinstance(start, (Add, Sub)) or start.flags or start.metadata
                    or not isinstance(start.operands[1], ConstantInt)):
                continue
            branch = latch.terminator()
            if not isinstance(branch, Br) or branch.operands != [header]:
                continue
            stores = [use for use in phi.uses if isinstance(use.user, Store) and use.index == 0]
            if len(stores) != 1 or not any(use.user is update and use.index == 0 for use in phi.uses):
                continue
            store = stores[0].user
            if store.parent is not latch or any(kind not in ('tbaa', 'dbg') for kind, _ in store.metadata):
                continue
            seed = start.operands[0]
            if (seed.type != phi.type or isinstance(seed, Instruction)
                    and (seed.parent in loop.blocks or not dominance.dominates(seed.parent, entry))):
                continue
            stable_seed = stable(seed)
            private_seed = (len(start.uses) == 1 and start.uses[0].user is phi
                            and start.uses[0].index == 2 * (1 - back))
            if not stable_seed and not private_seed:
                continue
            modulus = 1 << phi.type.bits
            step = update.operands[1].value * (-1 if isinstance(update, Sub) else 1) % modulus
            offset = start.operands[1].value * (-1 if isinstance(start, Sub) else 1) % modulus
            if step == 0 or offset != step:
                continue
            set_operand(phi, 2 * (1 - back), seed)
            # Only a plain total computation moves; the store's identity,
            # volatile/atomic properties, address and order are untouched.
            if list(latch).index(update) > list(latch).index(store):
                latch.instructions.remove(update)
                update._parent = None
                insert_before(store, update)
            set_operand(store, 0, update)
            changes.append({'header': list(function).index(header), 'bits': phi.type.bits,
                            'step': step, 'seed_choices': 'stable' if stable_seed else 'single_read'})
    return changes
