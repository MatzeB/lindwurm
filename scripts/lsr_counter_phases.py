"""Exact private counter-test and inverse-offset views for comparison graphs."""


def retime_private_update_tests(module, selected):
    """C=[seed-step,C+step], test(C+step) -> D=[seed,D+step], test(D).

    Both observed values agree modulo the scalar width on every iteration.
    Only the update may use C; only the backedge and one latch comparison may
    use its update. Plain operations and stable seeds preserve poison/choices.
    No signed range, trip count or changed comparison predicate is assumed.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Br, ICmp, Phi, Sub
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
            if root.type != phi.type or not stable(root):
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
            if (test.parent is not latch or test.flags or test.metadata or len(test.uses) != 1
                    or not isinstance(branch, Br) or len(branch.operands) != 3
                    or branch.operands[0] is not test or latch.successors().count(header) != 1):
                continue
            # Every update use has been accounted for, including its PHI edge;
            # metadata/live-out consumers would increase these native use counts.
            if not any(use.user is phi and use.index == 2 * index for use in update.uses):
                continue
            set_operand(phi, 2 * (1 - index), root)
            set_operand(test, tests[0].index, phi)
            changed.append({'header': list(function).index(header), 'bits': phi.type.bits, 'step': step})
    return changed


def fold_inverse_integer_offsets(module, selected):
    """Plain (X+A)+B -> X only when A+B is zero at the exact scalar width.

    Add/Sub literals, including alternate signed spellings, qualify. Preserve
    source promises/attachments and reject unstable roots; keep any other
    observers of the inner operation intact.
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
            if (a + b) % (1 << outer.type.bits) or not stable(root):
                continue
            replace_all_uses_with(outer, root)
            erase_instruction(outer)
            changed += 1
    return changed
