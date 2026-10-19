"""Exact modular recurrence views for private comparison graphs only.

Expose every selected observation as seed + (iteration - 1) * stride.
This does not select production formulas or erase promises on source operations.
"""


def normalize_affine_cycles(module, selected):
    """Plain i64/integral-byte-pointer cycles share a defined local iteration.

    Equal entry/latch edges establish iteration correspondence. Seed choices
    must be stable and available before the loop, and all old current/update
    uses receive the corresponding view. Scalar arithmetic and byte addresses
    wrap modulo 2**64, including early exits and observed final updates.
    The shared iteration starts at one: current=seed+(I-1)*stride and
    updated=seed+I*stride. Its own update stays distinct from consuming adds.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.basic_block import Instruction
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, CatchPad, CatchSwitch, CleanupPad, GetElementPtr, LandingPad, Mul, Phi, Sub
    from llvm_ir.transform import erase_instruction, insert_before, replace_all_uses_with, set_operand
    from llvm_ir.types import IntegerType
    from lsr_cleanup_review import stable
    from lsr_pointer_formulas import plain_byte_gep

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    i64 = IntegerType(64)
    changed, loops = 0, 0

    def literal(n):
        return ConstantInt(type=i64, value=(n + (1 << 63)) % (1 << 64) - (1 << 63))

    for header in dominance.preorder:
        anchor = next((i for i in header if not isinstance(i, Phi)), None)
        if anchor is None or isinstance(anchor, (CatchPad, CatchSwitch, CleanupPad, LandingPad)):
            continue
        candidates = []
        for phi in list(header):
            if not isinstance(phi, Phi) or phi.flags or phi.metadata or len(phi.operands) != 4:
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            for index, (update, latch) in enumerate(pairs):
                if not isinstance(update, Instruction) or update.flags or update.metadata:
                    continue
                if (phi.type == i64 and isinstance(update, (Add, Sub))
                        and update.operands[0] is phi and isinstance(update.operands[1], ConstantInt)):
                    step = update.operands[1].value * (-1 if isinstance(update, Sub) else 1)
                    pointer = False
                elif plain_byte_gep(module, update) and update.operands[0] is phi and isinstance(update.operands[1], ConstantInt):
                    step = update.operands[1].value
                    pointer = True
                else:
                    continue
                seed, entry = pairs[1 - index]
                if (entry is latch or len(header.predecessors()) != 2 or set(header.predecessors()) != {entry, latch}
                        or not dominance.is_reachable(entry) or not dominance.is_reachable(latch)
                        or not dominance.dominates(header, latch)
                        or not dominance.dominates(update.parent, latch) or not stable(seed)):
                    continue
                if isinstance(seed, Instruction) and (dominance.dominates(header, seed.parent)
                        or not dominance.dominates(seed.parent, entry)):
                    continue
                candidates.append((phi, update, seed, entry, latch, step, pointer))
        if not candidates:
            continue
        if len(candidates) == 1:
            _, update, seed, _, _, step, pointer = candidates[0]
            if (not pointer and isinstance(seed, ConstantInt) and seed.value % (1 << 64) == 1
                    and step % (1 << 64) == 1 and update.parent is header):
                continue
        entry, latch = candidates[0][3:5]
        assert all(c[3] is entry and c[4] is latch for c in candidates)
        updates = {candidate[1] for candidate in candidates}
        anchor = next(i for i in header if not isinstance(i, Phi) and i not in updates)
        iteration = Phi(None, i64, [literal(1), entry, literal(0), latch])
        insert_before(anchor, iteration)
        next_iteration = Add(None, i64, iteration, literal(1))
        insert_before(anchor, next_iteration)
        set_operand(iteration, 2, next_iteration)

        def view(seed, step, pointer, index):
            offset = index
            if step % (1 << 64) != 1:
                offset = Mul(None, i64, index, literal(step))
                insert_before(anchor, offset)
            adjusted = seed
            if not pointer and isinstance(seed, ConstantInt):
                adjusted = literal(seed.value - step)
            elif step % (1 << 64):
                offset = Add(None, i64, offset, literal(-step))
                insert_before(anchor, offset)
            if pointer:
                value = GetElementPtr(type=seed.type, _parent=None, operands=[seed, offset],
                                      source_element_type=IntegerType(8), inbounds=False)
            elif isinstance(adjusted, ConstantInt) and adjusted.value % (1 << 64) == 0:
                return offset
            else:
                value = Add(None, i64, adjusted, offset)
            insert_before(anchor, value)
            return value

        for phi, update, seed, _, _, step, pointer in candidates:
            current = view(seed, step, pointer, iteration)
            updated = view(seed, step, pointer, next_iteration)
            replace_all_uses_with(phi, current)
            replace_all_uses_with(update, updated)
            erase_instruction(phi)
            erase_instruction(update)
            changed += 1
        loops += 1
    return {'cycles': changed, 'headers': loops}


def iteration_updates(module, selected):
    """Keep canonical recurrence updates distinct from consuming calculations.

    This preserves one corresponding state update on both sides even when a
    retained promised consuming Add has the same operands as that update.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Phi
    from llvm_ir.types import IntegerType

    function = next(f for f in module.functions if f.name == selected)
    result = set()
    for block in function:
        for phi in block:
            if not isinstance(phi, Phi) or phi.type != IntegerType(64) or len(phi.operands) != 4:
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            for i, (update, _) in enumerate(pairs):
                seed = pairs[1 - i][0]
                if (isinstance(seed, ConstantInt) and seed.value % (1 << 64) == 1
                        and isinstance(update, Add) and not (update.flags or update.metadata)
                        and update.parent is block and update.operands[0] is phi
                        and isinstance(update.operands[1], ConstantInt) and update.operands[1].value % (1 << 64) == 1):
                    result.add(update)
    return result


def normalize_affine_observations(module, selected):
    """Expose plain i64/byte-GEP affine trees at their original observations.

    Reassociate only total wrapping arithmetic with stable choices. Preserve
    every opaque dependency, even a zero coefficient, so cancellation cannot
    erase poison. Promised/attached operations remain opaque values. Address
    composition preserves the original pointer base and uses integral 64-bit
    byte indices. Memory, calls, predicates and CFG keep their instructions.
    """
    from functools import cache
    from isel.strength_reduction import dominator_tree
    from llvm_ir.basic_block import Instruction
    from llvm_ir.constants import Constant, ConstantInt
    from llvm_ir.function import Argument
    from llvm_ir.globals import GlobalValue
    from llvm_ir.instructions import Add, CatchPad, CatchSwitch, CleanupPad, GetElementPtr, LandingPad, Mul, Phi, Shl, Sub
    from llvm_ir.transform import insert_before, set_operand
    from llvm_ir.types import IntegerType
    from lsr_cleanup_review import stable
    from lsr_pointer_formulas import plain_byte_gep

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    blocks = {block: i for i, block in enumerate(dominance.preorder)}
    phis = {inst: i for block in function for i, inst in enumerate(x for x in block if isinstance(x, Phi))}
    arguments = {arg: i for i, arg in enumerate(function.arguments)}
    i64, modulus = IntegerType(64), 1 << 64
    is_stable = cache(stable)

    def literal(n):
        return ConstantInt(type=i64, value=(n + (1 << 63)) % modulus - (1 << 63))

    def expandable(value):
        if not isinstance(value, Instruction) or value.flags or value.metadata or not is_stable(value):
            return False
        if plain_byte_gep(module, value):
            return True
        if value.type != i64:
            return False
        if isinstance(value, (Add, Sub)):
            return True
        if isinstance(value, Mul):
            return any(isinstance(v, ConstantInt) for v in value.operands)
        return isinstance(value, Shl) and isinstance(value.operands[1], ConstantInt) and value.operands[1].value % modulus < 64

    @cache
    def order(value):
        # This chooses only a deterministic expression spelling. Equality still
        # requires the full graph bijection, including every opaque property.
        if isinstance(value, Argument):
            return ('argument', arguments[value])
        if isinstance(value, GlobalValue):
            return ('global', value.name or '')
        if isinstance(value, Constant):
            return ('constant', repr(value.type), str(value))
        if isinstance(value, Phi):
            return ('phi', blocks[value.parent], repr(value.type), phis[value])
        return ('instruction', blocks[value.parent], type(value).__name__, repr(value.type),
                tuple(order(v) for v in value.operands if not hasattr(v, 'successors')))

    def combine(left, right, factor=1):
        constant, terms = left[0] + factor * right[0], dict(left[1])
        for root, coefficient in right[1].items():
            terms[root] = terms.get(root, 0) + factor * coefficient
        return constant % modulus, {root: coefficient % modulus for root, coefficient in terms.items()}

    @cache
    def integer_form(value):
        if isinstance(value, ConstantInt):
            return value.value % modulus, {}
        if not expandable(value) or value.type != i64:
            return 0, {value: 1}
        a, b = value.operands
        if isinstance(value, (Add, Sub)):
            return combine(integer_form(a), integer_form(b), -1 if isinstance(value, Sub) else 1)
        if isinstance(value, Mul):
            scalar, variable = (a, b) if isinstance(a, ConstantInt) else (b, a)
            return combine((0, {}), integer_form(variable), scalar.value)
        assert isinstance(value, Shl)
        return combine((0, {}), integer_form(a), 1 << (b.value % modulus))

    @cache
    def pointer_form(value):
        if not plain_byte_gep(module, value) or not expandable(value):
            return value, (0, {})
        base, offset = value.operands
        root, previous = pointer_form(base)
        return root, combine(previous, integer_form(offset))

    def emit_integer(form, anchor):
        constant, terms = form
        result = None
        for root in sorted(terms, key=order):
            coefficient = terms[root]
            term = root
            if coefficient != 1:
                term = Mul(None, i64, root, literal(coefficient))
                insert_before(anchor, term)
            if result is None:
                result = term
            else:
                result = Add(None, i64, result, term)
                insert_before(anchor, result)
        if result is None:
            return literal(constant)
        if constant:
            result = Add(None, i64, result, literal(constant))
            insert_before(anchor, result)
        return result

    # Snapshot all boundary forms before rewriting any input. Generated nodes
    # cannot become accidental opaque representatives during this invocation.
    boundaries = []
    updates = iteration_updates(module, selected)
    for block in function:
        if block not in blocks:
            continue
        for inst in list(block):
            if expandable(inst):
                continue
            for index, value in enumerate(inst.operands):
                if not expandable(value) or isinstance(inst, Phi) and value in updates:
                    continue
                anchor = inst.operands[index + 1].instructions[-1] if isinstance(inst, Phi) else inst
                if isinstance(anchor, (CatchPad, CatchSwitch, CleanupPad, LandingPad)):
                    continue
                if plain_byte_gep(module, value):
                    root, form = pointer_form(value)
                else:
                    root, form = None, integer_form(value)
                for leaf in form[1]:
                    order(leaf)
                boundaries.append((inst, index, anchor, root, form))
    for inst, index, anchor, root, form in boundaries:
        offset = emit_integer(form, anchor)
        if root is None:
            result = offset
        else:
            result = GetElementPtr(type=root.type, _parent=None, operands=[root, offset],
                                   source_element_type=IntegerType(8), inbounds=False)
            insert_before(anchor, result)
        set_operand(inst, index, result)
    return len(boundaries)


def normalize_bounded_scaled_tests(module, selected):
    """Cancel equal powers of two only before a proved first loop exit.

    For I=[1,I+1], compare I*K and B*K only with stable invariant
    1 <= B < 2**64/K. The first match is B, before either multiplication
    wraps. Ordinary modular equality alone does not permit cancellation.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.basic_block import Instruction
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Br, ICmp, Mul, Phi, Predicate
    from llvm_ir.transform import set_operand
    from lsr_cleanup_review import stable
    from lsr_counter_units import guarded_ranges, unsigned_range

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    updates = iteration_updates(module, selected)
    changes = []
    for header in dominance.preorder:
        branch = header.terminator()
        if not isinstance(branch, Br) or len(branch.operands) != 3:
            continue
        test, yes, no = branch.operands
        if (not isinstance(test, ICmp) or test.parent is not header or test.flags or test.metadata
                or test.pred not in (Predicate.EQ, Predicate.NE) or len(test.uses) != 1
                or (no if test.pred == Predicate.EQ else yes) is not header
                or (yes if test.pred == Predicate.EQ else no) is header):
            continue
        products = []
        for value in test.operands:
            if not isinstance(value, Mul) or value.flags or value.metadata:
                break
            literals = [i for i, v in enumerate(value.operands) if isinstance(v, ConstantInt)]
            if len(literals) != 1:
                break
            i = literals[0]
            products.append((value.operands[1 - i], value.operands[i].value % (1 << 64)))
        if len(products) != 2 or products[0][1] != products[1][1]:
            continue
        factor = products[0][1]
        if factor <= 1 or factor & (factor - 1):
            continue
        for side, (counter, _) in enumerate(products):
            if not isinstance(counter, Phi) or counter.parent is not header or counter.flags or counter.metadata:
                continue
            pairs = list(zip(counter.operands[::2], counter.operands[1::2], strict=True))
            backs = [i for i, (value, pred) in enumerate(pairs)
                     if value in updates and pred is header and value.operands[0] is counter]
            if len(backs) != 1:
                continue
            seed, entry = pairs[1 - backs[0]]
            if (not isinstance(seed, ConstantInt) or seed.value % (1 << 64) != 1
                    or len(header.predecessors()) != 2 or set(header.predecessors()) != {entry, header}):
                continue
            bound = products[1 - side][0]
            if not stable(bound) or isinstance(bound, Instruction) and not dominance.dominates(bound.parent, entry):
                continue
            guards = guarded_ranges(function, entry, dominance)
            interval = unsigned_range(bound, guards) if guards is not None else None
            if interval is None or interval[0] < 1 or interval[1] * factor >= 1 << 64:
                continue
            set_operand(test, side, counter)
            set_operand(test, 1 - side, bound)
            changes.append({'header': list(function).index(header), 'factor': factor, 'bound_unsigned_range': list(interval)})
            break
    return changes
