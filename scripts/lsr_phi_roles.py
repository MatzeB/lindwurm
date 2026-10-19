"""Choose PHI correspondences by graph roles, never by equivalence guesses.

This only prepares a candidate ordering. The existing full printed-graph
bijection must still validate all values, properties, edges and effects.
"""
from collections import Counter


def align_phi_roles(expected, actual):
    from llvm_ir.instructions import (
        Add, And, AShr, GetElementPtr, ICmp, LShr, Mul, Or, Phi, Predicate,
        SExt, Shl, Sub, Trunc, Xor, ZExt,
    )

    movable = (Add, Sub, Mul, And, Or, Xor, Shl, LShr, AShr, Trunc, ZExt, SExt, ICmp, GetElementPtr)
    changed = False
    if len(expected.functions) != len(actual.functions):
        return False
    for left, right in zip(expected.functions, actual.functions, strict=True):
        if len(left.arguments) != len(right.arguments):
            return False
        ordered = []
        for function in (left, right):
            pending, seen, blocks = list(function.basic_blocks[:1]), set(), []
            while pending:
                block = pending.pop()
                if block in seen:
                    continue
                seen.add(block)
                blocks.append(block)
                pending.extend(reversed(block.successors()))
            if len(blocks) != len(function.basic_blocks):
                return False
            ordered.append(blocks)
        if len(ordered[0]) != len(ordered[1]):
            return False
        ambiguous = False
        for a, b in zip(*ordered, strict=True):
            counts = [Counter(repr(i.type) for i in block if isinstance(i, Phi)) for block in (a, b)]
            if counts[0] != counts[1]:
                return False
            ambiguous |= any(n > 1 for n in counts[0].values())
        if not ambiguous:
            continue
        nodes, bases, block_ids, argument_ids = [], {}, [], []
        for side, (function, blocks) in enumerate(zip((left, right), ordered, strict=True)):
            block_ids.append({b: i for i, b in enumerate(blocks)})
            argument_ids.append({arg: i for i, arg in enumerate(function.arguments)})
            for i, arg in enumerate(function.arguments):
                arg.name = f'argument{i}'
            for bi, block in enumerate(blocks):
                block.name = f'block{bi}'
                anchor = 0
                for inst in block:
                    if isinstance(inst, Phi):
                        base = ('phi', bi, repr(inst.type))
                    elif isinstance(inst, movable):
                        base = ('pure', bi, type(inst).__name__, repr(inst.type))
                    else:
                        base = ('anchor', bi, anchor, type(inst).__name__, repr(inst.type))
                        anchor += 1
                    nodes.append((side, inst))
                    bases[inst] = base

        def classify(keys):
            labels = {key: i for i, key in enumerate(sorted(set(keys.values()), key=repr))}
            return {inst: labels[key] for inst, key in keys.items()}

        colors = classify(bases)

        def leaf(value, side):
            if value in colors:
                return ('node', colors[value])
            if value in block_ids[side]:
                return ('block', block_ids[side][value])
            if value in argument_ids[side]:
                return ('argument', argument_ids[side][value], repr(value.type))
            return ('leaf', type(value).__name__, repr(value.type), str(value))

        def symmetric(inst):
            return isinstance(inst, ICmp) and inst.pred in (Predicate.EQ, Predicate.NE)

        # Including the previous color prevents merging partitions. Equal class
        # counts therefore prove a fixed partition, even if labels renumber.
        for _ in range(len(nodes) + 1):
            keys = {}
            for side, inst in nodes:
                if isinstance(inst, Phi):
                    operands = tuple(sorted(((block_ids[side][pred], leaf(value, side))
                                     for value, pred in zip(inst.operands[::2], inst.operands[1::2], strict=True)), key=repr))
                else:
                    operands = tuple(leaf(value, side) for value in inst.operands)
                    if symmetric(inst):
                        operands = tuple(sorted(operands, key=repr))
                users = []
                for use in inst.uses:
                    if use.user not in colors:
                        continue
                    if isinstance(use.user, Phi):
                        role = ('incoming', block_ids[side][use.user.operands[use.index + 1]])
                    else:
                        role = ('symmetric',) if symmetric(use.user) else ('operand', use.index)
                    users.append((colors[use.user], role))
                keys[inst] = (colors[inst], operands, tuple(sorted(users, key=repr)))
            refined = classify(keys)
            complete = len(set(refined.values())) == len(set(colors.values()))
            colors = refined
            if complete:
                break
        if Counter(colors[i] for side, i in nodes if side == 0) != Counter(colors[i] for side, i in nodes if side == 1):
            return False
        for blocks in ordered:
            for block in blocks:
                phis = [i for i in block if isinstance(i, Phi)]
                rest = [i for i in block if not isinstance(i, Phi)]
                ordered_phis = sorted(phis, key=lambda i: (repr(i.type), colors[i]))
                changed |= ordered_phis != phis
                block.instructions[:] = ordered_phis + rest
    return changed
