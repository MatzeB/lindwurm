"""Account for block-local placement of total, side-effect-free instructions.

This constructs a bijection and compares the full printed graphs. Blocks,
arguments, PHIs and all non-whitelisted instructions keep their sequence.
Whitelisted instructions can move only within their original block; their
properties and mapped operands must match exactly. Divisions, memory operations,
calls, freeze and terminators are never movable. Optional layout matching pairs
reachable blocks by entry and ordered CFG edges. PHIs first pair by type and
order; ambiguous same-type PHIs can use operand/user roles to propose another
ordering. Every proposal still requires exact full-graph comparison, including
incoming edges, properties and effects. Failure means 'not accounted for', not
that the programs differ semantically.
"""

from collections import defaultdict


def equal_under_pure_placement(expected, actual, *, allow_layout=False) -> bool:
    """Consume two private parsed graphs; do not use them for another query."""
    original_order = {block: list(block) for module in (expected, actual)
                      for function in module.functions for block in function}
    if _equal_under_pure_placement(expected, actual, allow_layout=allow_layout):
        return True
    if not allow_layout:
        return False
    # A failed final printed comparison may have sorted pure operations after
    # anchors for serialization. Restore valid block order before reading CFG.
    for block, instructions in original_order.items():
        block.instructions[:] = instructions
    from lsr_phi_roles import align_phi_roles

    if not align_phi_roles(expected, actual):
        return False
    return _equal_under_pure_placement(expected, actual, allow_layout=True)


def _equal_under_pure_placement(expected, actual, *, allow_layout=False) -> bool:
    from llvm_ir.basic_block import Instruction
    from llvm_ir.instructions import (
        Add, And, AShr, GetElementPtr, ICmp, LShr, Mul, Or, Phi,
        Predicate, SExt, Shl, Sub, Trunc, Xor, ZExt,
    )
    from llvm_ir.transform import set_operand
    from llvm_print.print import setup_dunder_str
    from classify_lsr_differences import printed
    from compare_x86_strength_reduce import normalize_operand_order

    setup_dunder_str()
    if allow_layout:
        for module in (expected, actual):
            for function in module.functions:
                if not function.basic_blocks:
                    continue
                # Entry and ordered CFG edges determine correspondence. Never
                # infer a block mapping from instruction counts or names.
                ordered, seen = [], set()
                pending = [function.basic_blocks[0]]
                while pending:
                    block = pending.pop()
                    if block in seen:
                        continue
                    seen.add(block)
                    ordered.append(block)
                    pending.extend(reversed(block.successors()))
                if len(ordered) != len(function.basic_blocks):
                    return False  # Unreachable-region matching needs a separate rule.
                function.basic_blocks[:] = ordered
                for block in function:
                    phis = [inst for inst in block if isinstance(inst, Phi)]
                    rest = [inst for inst in block if not isinstance(inst, Phi)]
                    if list(block) != [*phis, *rest]:
                        return False
                    # Distinct result types give a deterministic PHI pairing.
                    # Equal-type ambiguities retain source order; the final
                    # full-graph check rejects any mismatched incoming edges.
                    block.instructions[:] = [*sorted(phis, key=lambda inst: repr(inst.type)), *rest]
    movable = (Add, Sub, Mul, And, Or, Xor, Shl, LShr, AShr,
               Trunc, ZExt, SExt, ICmp, GetElementPtr)
    if len(expected.functions) != len(actual.functions):
        return False
    for left, right in zip(expected.functions, actual.functions, strict=True):
        if len(left.arguments) != len(right.arguments) or len(left.basic_blocks) != len(right.basic_blocks):
            return False
        for index, (a, b) in enumerate(zip(left.arguments, right.arguments, strict=True)):
            a.name = b.name = f"argument{index}"
        pending = [[], []]
        assigned = [set(), set()]
        for index, (a, b) in enumerate(zip(left, right, strict=True)):
            a.name = b.name = f"block{index}"
            for side, block in enumerate((a, b)):
                anchors = []
                for inst in block:
                    if isinstance(inst, movable):
                        inst.name = "pending"
                        pending[side].append((index, inst))
                    else:
                        inst.name = f"anchor{index}_{len(anchors)}"
                        anchors.append(inst)
                        assigned[side].add(inst)
                if side == 0:
                    left_anchors = anchors
                elif len(left_anchors) != len(anchors) or any(
                    type(x) is not type(y) for x, y in zip(left_anchors, anchors, strict=True)
                ):
                    return False
                # Do not reorder PHIs past another instruction, even in this
                # diagnostic projection. Their identities are sequence-based.
                seen_non_phi = False
                for inst in block:
                    if isinstance(inst, Phi) and seen_non_phi:
                        return False
                    seen_non_phi |= not isinstance(inst, Phi)
        number = 0
        while pending[0] or pending[1]:
            ready = [defaultdict(list), defaultdict(list)]
            for side in (0, 1):
                for block, inst in pending[side]:
                    if all(not isinstance(value, Instruction) or value in assigned[side]
                           for value in inst.operands):
                        # Every local operand now has its paired name. The
                        # printer includes flags, types, attributes and metadata.
                        if isinstance(inst, ICmp) and inst.pred in (Predicate.EQ, Predicate.NE):
                            # Pair symmetric operands before choosing the ready
                            # key. A final-only normalization cannot match an
                            # equality whose operands arrived in reverse order.
                            original = str(inst)
                            a, b = inst.operands
                            set_operand(inst, 0, b)
                            set_operand(inst, 1, a)
                            if str(inst) > original:
                                set_operand(inst, 0, a)
                                set_operand(inst, 1, b)
                        ready[side][(block, str(inst))].append(inst)
            if not ready[0] or ready[0].keys() != ready[1].keys():
                return False
            for key in sorted(ready[0]):
                if len(ready[0][key]) != len(ready[1][key]):
                    return False
                for a, b in zip(ready[0][key], ready[1][key], strict=True):
                    a.name = b.name = f"pure{number:08}"
                    number += 1
                    assigned[0].add(a)
                    assigned[1].add(b)
            for side in (0, 1):
                pending[side] = [(block, inst) for block, inst in pending[side] if inst not in assigned[side]]
        # Equal names establish the candidate bijection. Sort only for a final
        # full-graph comparison, which checks anchor operands and all properties
        # too. The projection is never executed or used as production IR.
        for function in (left, right):
            for block in function:
                phis = [inst for inst in block if isinstance(inst, Phi)]
                rest = [inst for inst in block if not isinstance(inst, Phi)]
                block.instructions[:] = [*phis, *sorted(rest, key=lambda inst: inst.name)]
    normalize_operand_order(expected)
    normalize_operand_order(actual)
    return printed(expected) == printed(actual)
