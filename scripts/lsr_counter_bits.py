"""Checked bitvector recurrence views for private comparison graphs only."""


def share_constant_integer_counters(module, selected, *, updated_views=False):
    """Equal constant seeds/steps imply equal low bits at every header visit.

    Only plain scalar additions and PHIs qualify. Wider recurrences must have
    no overflow promises: borrowing a potentially poison wide value would be
    unsound even when the narrow recurrence remains defined. Constant seeds
    avoid correlating independent undef/freeze choices. Preserve all current
    and updated observations, including early exits, via an explicit truncation.
    Optional updated views also match a seed one literal step ahead. That
    existing plain update can move after the PHIs without trapping or adding
    poison; matching incoming edges aligns every iteration's current value.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, CatchPad, CatchSwitch, CleanupPad, LandingPad, Phi, Trunc
    from llvm_ir.transform import erase_instruction, insert_before, replace_all_uses_with
    from llvm_ir.types import IntegerType

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    shared, narrowed, phased = 0, 0, 0
    for header in function:
        if not dominance.is_reachable(header):
            continue
        anchor = next((i for i in header if not isinstance(i, Phi)), None)
        if anchor is None or isinstance(anchor, (CatchPad, CatchSwitch, CleanupPad, LandingPad)):
            continue
        available = []
        for phi in sorted(list(header), key=lambda i: -i.type.bits if isinstance(i, Phi) and isinstance(i.type, IntegerType) else 0):
            if (not isinstance(phi, Phi) or not isinstance(phi.type, IntegerType)
                    or len(phi.operands) != 4 or phi.flags or phi.metadata):
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            backs = [i for i, (v, _) in enumerate(pairs) if isinstance(v, Add) and v.operands[0] is phi
                     and not (v.flags or v.metadata) and isinstance(v.operands[1], ConstantInt)]
            if len(backs) != 1:
                continue
            index = backs[0]
            update, latch = pairs[index]
            seed, entry = pairs[1 - index]
            if (not isinstance(seed, ConstantInt) or entry is latch
                    or set(header.predecessors()) != {entry, latch}
                    or not dominance.is_reachable(latch) or not dominance.is_reachable(update.parent)
                    or not dominance.dominates(header, latch) or not dominance.dominates(update.parent, latch)):
                continue
            modulus = 1 << phi.type.bits
            step = update.operands[1].value
            source = next((other for other, initial, stride, pre, back, _ in available
                           if pre is entry and back is latch
                           and (initial - seed.value) % modulus == 0 and (stride - step) % modulus == 0), None)
            if source is None:
                if updated_views:
                    source = next((increment for other, initial, stride, pre, back, increment in available
                                   if pre is entry and back is latch
                                   and (initial + stride - seed.value) % modulus == 0
                                   and (stride - step) % modulus == 0), None)
                    if source is not None:
                        if source is not anchor:
                            source.parent.instructions.remove(source)
                            source._parent = None
                            insert_before(anchor, source)
                        phased += 1
                if source is None:
                    available.append((phi, seed.value, step, entry, latch, update))
                    continue
            replacement = source
            if source.type != phi.type:
                replacement = Trunc(phi.type, None, source)
                view_anchor = header.instructions[header.instructions.index(anchor) + 1] if source is anchor else anchor
                insert_before(view_anchor, replacement)
                narrowed += 1
            replace_all_uses_with(phi, replacement)
            erase_instruction(phi)
            shared += 1
    result = {'phis': shared, 'truncated_views': narrowed}
    if updated_views:
        result['updated_views'] = phased
    return result


def normalize_low_bit_views(module, selected):
    """zext(trunc(X,k)) back to X's width equals X & (2**k-1).

    Casts must have no promises/attachments. Reuse only identical plain masks
    already available from a dominator, with stable inputs. No operation moves.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import And, Trunc, ZExt
    from llvm_ir.transform import erase_instruction, insert_before, replace_all_uses_with
    from llvm_ir.types import IntegerType
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    folded, shared = 0, 0
    available = {}
    for block in function:
        if not dominance.is_reachable(block):
            continue
        for inst in list(block):
            if isinstance(inst, ZExt) and isinstance(inst.operands[0], Trunc):
                trunc = inst.operands[0]
                root = trunc.operands[0]
                if (isinstance(root.type, IntegerType) and root.type == inst.type
                        and isinstance(trunc.type, IntegerType) and 0 < trunc.type.bits < root.type.bits
                        and not (inst.flags or inst.metadata or trunc.flags or trunc.metadata) and stable(root)):
                    mask = ConstantInt(type=root.type, value=(1 << trunc.type.bits) - 1)
                    replacement = And(None, root.type, root, mask)
                    insert_before(inst, replacement)
                    replace_all_uses_with(inst, replacement)
                    erase_instruction(inst)
                    inst = replacement
                    folded += 1
            if (not isinstance(inst, And) or not isinstance(inst.type, IntegerType)
                    or inst.flags or inst.metadata):
                continue
            constants = [i for i, v in enumerate(inst.operands) if isinstance(v, ConstantInt)]
            if len(constants) != 1:
                continue
            index = constants[0]
            root, mask = inst.operands[1 - index], inst.operands[index].value % (1 << inst.type.bits)
            if not mask or mask & (mask + 1) or not stable(root):
                continue
            key = (root, inst.type, mask)
            candidates = available.setdefault(key, [])
            source = next((value for value in candidates if value.parent is block
                           or dominance.dominates(value.parent, block)), None)
            if source is None:
                candidates.append(inst)
            else:
                replace_all_uses_with(inst, source)
                erase_instruction(inst)
                shared += 1
    return {'casts': folded, 'shared_masks': shared}
