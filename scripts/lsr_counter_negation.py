"""Diagnostic sign projection for isolated, plain modular zero-test counters.

The counter and its update cannot escape. This never rewrites production IR.
Callers must check the entire projected graph and account for promises separately.
"""


def signed(constant):
    bits = constant.type.bits
    value = constant.value % (1 << bits)
    return value - (1 << bits) if value >= 1 << (bits - 1) else value


def rebase_countdowns(module, selected):
    """C=[start,C-K] -> R=[-start,R+K], preserving every zero-test phase.

    Only the update and a zero comparison may observe the recurrence. Folding
    -(X+c) into -c-X uses X once and requires the original add to be plain.
    Its other uses remain intact; no CSE or promise removal is performed here.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Br, ICmp, Phi, Predicate, Sub
    from llvm_ir.transform import insert_before, set_operand
    from llvm_ir.types import IntegerType

    function = next(f for f in module.functions if f.name == selected)
    positions = {inst: {"block": bi, "position": ii}
                 for bi, block in enumerate(function) for ii, inst in enumerate(block)}
    changes = []
    for header in function:
        for phi in list(header):
            if not isinstance(phi, Phi) or not isinstance(phi.type, IntegerType):
                continue
            if len(phi.operands) != 4 or phi.flags or phi.metadata or len(phi.uses) != 1:
                continue
            update = phi.uses[0].user
            if not isinstance(update, Add) or update.flags or update.metadata:
                continue
            if update.operands[0] is not phi or not isinstance(update.operands[1], ConstantInt):
                continue
            step = signed(update.operands[1])
            if step >= 0 or step == -(1 << (phi.type.bits - 1)):
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            backedges = [i for i, (value, _) in enumerate(pairs) if value is update]
            if len(backedges) != 1 or len(update.uses) != 2:
                continue
            backedge = backedges[0]
            start, preheader = pairs[1 - backedge]
            latch = pairs[backedge][1]
            if update.parent is not latch or set(header.predecessors()) != {preheader, latch}:
                continue
            # Negation is a total bitvector operation. On a bypass edge its
            # unused result (including poison) has no effect. Restrict entry
            # to a branch so an invoke/callbr result is never read too early.
            if (preheader is latch or not isinstance(preheader.terminator(), Br)
                    or preheader.successors().count(header) != 1):
                continue
            tests = [use.user for use in update.uses if use.user is not phi]
            if len(tests) != 1 or not isinstance(tests[0], ICmp):
                continue
            test = tests[0]
            if (test.parent is not latch or test.pred not in (Predicate.EQ, Predicate.NE)
                    or test.flags or test.metadata):
                continue
            other = test.operands[1] if test.operands[0] is update else test.operands[0]
            if not isinstance(other, ConstantInt) or other.value != 0:
                continue
            branch = latch.terminator()
            if not isinstance(branch, Br) or len(branch.operands) != 3 or branch.operands[0] is not test:
                continue
            if header not in latch.successors():
                continue
            root, constant = start, 0
            folded = False
            if isinstance(start, Add) and not start.flags and not start.metadata:
                operands = start.operands
                constants = [i for i, value in enumerate(operands) if isinstance(value, ConstantInt)]
                if len(constants) == 1:
                    index = constants[0]
                    root, constant = operands[1 - index], -signed(operands[index])
                    folded = True
            initial = Sub(None, phi.type, ConstantInt(type=phi.type, value=constant), root)
            insert_before(preheader.terminator(), initial)
            set_operand(phi, 2 * (1 - backedge), initial)
            set_operand(update, 1, ConstantInt(type=phi.type, value=-step))
            changes.append({"bits": phi.type.bits, "step": -step, "folded_plain_start_add": folded,
                            "phi": positions[phi], "update": positions[update]})
    return changes


def hoist_private_counter_negations(module, selected):
    """Place a private plain negation before a conditional loop-entry branch.

    A dedicated initializer block must contain only sub(0, X) and an ordinary
    branch, with its sole result use a PHI on that edge. X must already be
    available at the predecessor's branch. This preserves X's use count;
    evaluating unused poison on the bypass path does not consume it.
    Empty-block cleanup remains responsible for checking observable block uses.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.basic_block import Instruction
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Br, Phi, Sub

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    changed = 0
    for block in function:
        if len(block.instructions) != 2 or not dominance.is_reachable(block):
            continue
        value, branch = block.instructions
        if (not isinstance(value, Sub) or value.flags or value.metadata
                or not isinstance(value.operands[0], ConstantInt) or value.operands[0].value != 0
                or not isinstance(branch, Br) or len(branch.operands) != 1 or branch.flags or branch.metadata
                or len(value.uses) != 1):
            continue
        predecessors = block.predecessors()
        if len(predecessors) != 1:
            continue
        predecessor = predecessors[0]
        entry = predecessor.terminator()
        if (not isinstance(entry, Br) or len(entry.operands) != 3
                or predecessor.successors().count(block) != 1
                or not dominance.is_reachable(predecessor)):
            continue
        use = value.uses[0]
        if (not isinstance(use.user, Phi) or use.index % 2
                or use.user.parent is not branch.operands[0]
                or use.user.operands[use.index + 1] is not block):
            continue
        root = value.operands[1]
        if isinstance(root, Instruction) and (
                not dominance.is_reachable(root.parent)
                or not dominance.dominates(root.parent, predecessor)
                or root is root.parent.terminator()):
            continue
        block.instructions.remove(value)
        predecessor.instructions.insert(predecessor.instructions.index(entry), value)
        value._parent = predecessor
        changed += 1
    return changed


def nonnegative(value, active=None):
    """Acyclic constants/PHIs and signed-max with a nonnegative constant bound."""
    from llvm_ir.constants import ConstantInt
    from llvm_ir.function import Function
    from llvm_ir.instructions import Call, Phi
    from lsr_cleanup_review import pure

    active = set() if active is None else active
    if value in active:
        return False
    if isinstance(value, ConstantInt):
        return signed(value) >= 0
    active = active | {value}
    if isinstance(value, Phi):
        return bool(value.operands) and all(nonnegative(v, active) for v in value.operands[::2])
    if isinstance(value, Call) and isinstance(value.operands[0], Function) and pure(value):
        return (value.operands[0].name == f"llvm.smax.i{value.type.bits}"
                and any(isinstance(v, ConstantInt) and signed(v) >= 0 for v in value.arguments))
    return False


def discharge_nonnegative_extensions(module, selected):
    """Drop only diagnostic nneg bits whose operand range already proves them."""
    from llvm_ir.instructions import FLAG_NNEG, ZExt

    function = next(f for f in module.functions if f.name == selected)
    changes = []
    for bi, block in enumerate(function):
        for ii, inst in enumerate(block):
            if isinstance(inst, ZExt) and inst.flags == FLAG_NNEG and nonnegative(inst.operands[0]):
                changes.append({"block": bi, "position": ii, "operand_bits": inst.operands[0].type.bits})
                inst.flags = 0
    return changes
