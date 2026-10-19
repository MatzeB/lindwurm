"""Conservative dead-pure and stable duplicate projections for private graphs.

These diagnostic projections never remove memory operations, trapping integer
operations, freezes or general calls. A caller must compare the entire resulting
graphs; matching instruction inventories alone does not account for a case.
"""
import re
from collections import Counter


def pure(inst):
    from llvm_ir.function import Function
    from llvm_ir.instructions import (
        Add, And, AShr, Call, GetElementPtr, ICmp, LShr, Mul, Or,
        SExt, Shl, Sub, Trunc, Xor, ZExt,
    )
    from llvm_ir.types import IntegerType

    if isinstance(inst, (Add, Sub, Mul, And, Or, Xor, Shl, LShr, AShr,
                         Trunc, ZExt, SExt, ICmp, GetElementPtr)):
        return True
    is_minmax = (isinstance(inst, Call) and isinstance(inst.operands[0], Function)
            and re.fullmatch(r"llvm\.[su](?:min|max)\.i[1-9][0-9]*", inst.operands[0].name or "") is not None
            and isinstance(inst.type, IntegerType) and len(inst.arguments) == 2
            and all(value.type == inst.type for value in inst.arguments)
            and not inst.bundles and inst.calling_convention == 0)
    if not is_minmax:
        return False
    callee = inst.operands[0]
    if (any(inst.argument_attributes) or inst.return_attributes or callee.return_attributes
            or any(argument.attributes for argument in callee.arguments)):
        return False  # Do not erase operand/result contracts such as noundef.
    for owner in (inst, inst.operands[0]):
        attributes = [*owner.attributes, *(attribute for group in owner.attribute_groups for attribute in group.attributes)]
        if any(attribute.name in {"convergent", "noduplicate", "noreturn", "returns_twice", "strictfp"} for attribute in attributes):
            return False
    return True


def delete_unused_pure(module, selected):
    from llvm_ir.transform import erase_instruction

    function = next(f for f in module.functions if f.name == selected)
    removed = Counter()
    while True:
        dead = [inst for block in function for inst in block if pure(inst) and not inst.uses]
        if not dead:
            return dict(sorted(removed.items()))
        for inst in dead:
            removed[type(inst).__name__] += 1
            erase_instruction(inst)


def stable(root, *, well_defined=frozenset()):
    """No undef choices; optional instruction leaves need a caller's local proof.

    Default CSE callers supply no extra leaves. A contextual phase projection
    may establish a particular load result before its own initialization.
    Explicit call-site/direct-callee noundef returns define each returned
    instance; they never make the call pure or equate separate invocations.
    """
    from llvm_ir.basic_block import Instruction
    from llvm_ir.constants import Constant, ConstantInt, UndefValue
    from llvm_ir.function import Argument, Function
    from llvm_ir.globals import GlobalValue
    from llvm_ir.instructions import Alloca, Call, Freeze, Phi

    pending, seen = [root], set()
    leaves = 0
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        if isinstance(value, Instruction) and value in well_defined:
            leaves += 1
        elif isinstance(value, UndefValue):  # Includes poison: conservative here.
            return False
        elif isinstance(value, Argument):
            if not any(attribute.name == "noundef" and not attribute.is_string for attribute in value.attributes):
                return False
            leaves += 1
        elif isinstance(value, (GlobalValue, Freeze)):
            leaves += 1
        elif isinstance(value, Call) and any(
            attr.name == 'noundef' and not attr.is_string
            for attr in [*value.return_attributes,
                         *(value.operands[0].return_attributes if isinstance(value.operands[0], Function) else [])]
        ):
            # A returned instance is defined by its explicit call-site or
            # direct-callee contract. The call stays effectful and distinct;
            # never recurse into its arguments or share calls by spelling.
            leaves += 1
        elif (isinstance(value, Alloca) and value.type.address_space_id == 0
              and not (value.inalloca or value.swifterror)
              and len(value.operands) == 1 and isinstance(value.operands[0], ConstantInt)
              and value.operands[0].value >= 0):
            leaves += 1  # A fixed allocation's pointer is stable; its memory is not.
        elif isinstance(value, Constant):
            leaves += 1
            pending.extend(value.operands)
        elif isinstance(value, Phi):
            if not value.operands:
                return False
            pending.extend(value.operands[::2])
        elif isinstance(value, Instruction) and pure(value):
            pending.extend(value.operands)
        else:
            return False
    return leaves > 0


def share_stable_pure(module, selected, *, excluded=frozenset()):
    """Share exact stable operations; optional exclusions keep state witnesses."""
    from llvm_ir.transform import erase_instruction, replace_all_uses_with
    from llvm_print.print import setup_dunder_str
    from llvm_ir.instructions import GetElementPtr
    from lsr_pointer_formulas import plain_byte_gep

    setup_dunder_str()
    function = next(f for f in module.functions if f.name == selected)
    for i, value in enumerate([*function.arguments, *function, *(inst for block in function for inst in block)]):
        value.name = f"source{i}"
    shared = Counter()
    for block in function:
        available = {}
        for inst in list(block):
            if inst in excluded or not pure(inst) or inst.metadata or not stable(inst):
                continue
            if isinstance(inst, GetElementPtr) and not plain_byte_gep(module, inst):
                continue
            original_name = inst.name
            inst.name = "result"
            key = (type(inst), str(inst))
            inst.name = original_name
            if key in available:
                replace_all_uses_with(inst, available[key])
                shared[type(inst).__name__] += 1
                erase_instruction(inst)
            else:
                available[key] = inst
    return dict(sorted(shared.items()))


def share_noundef_call_arithmetic(module, selected):
    """Share exact scalar arithmetic after a direct current-PHI noundef use.

    The target block has only one predecessor, whose ordinary call consumes
    PHIs defined there as explicit noundef arguments. Reaching the target on
    a defined execution proves those current PHI instances have no choices or
    poison. The proof is local to that successor; do not make a loop-wide or
    function-wide stable-value assumption. Calls/attributes stay untouched.
    """
    from llvm_ir.instructions import Add, Br, Call, Mul, Phi, Sub
    from llvm_ir.constants import ConstantInt
    from llvm_ir.types import IntegerType
    from llvm_ir.transform import erase_instruction, replace_all_uses_with

    function = next(f for f in module.functions if f.name == selected)
    blocks = {b: i for i, b in enumerate(function)}
    shared, witnesses = Counter(), []
    for block in function:
        predecessors = set(block.predecessors())
        if len(predecessors) != 1:
            continue
        predecessor = next(iter(predecessors))
        if predecessor is block or not isinstance(predecessor.terminator(), Br):
            continue
        defined, consumers = set(), []
        for position, call in enumerate(predecessor):
            if not isinstance(call, Call):
                continue
            attributes = [*call.attributes, *(a for g in call.attribute_groups for a in g.attributes)]
            callee = call.operands[0]
            if hasattr(callee, 'attribute_groups'):
                attributes += [*callee.attributes, *(a for g in callee.attribute_groups for a in g.attributes)]
            if any(a.name == 'returns_twice' and not a.is_string for a in attributes):
                continue
            for index, (value, attrs) in enumerate(zip(call.arguments, call.argument_attributes)):
                if (isinstance(value, Phi) and value.parent is predecessor and isinstance(value.type, IntegerType)
                        and any(a.name == 'noundef' and not a.is_string for a in attrs)):
                    defined.add(value)
                    consumers.append({'position': position, 'argument': index})
        if not defined:
            continue

        def operand_key(value):
            if isinstance(value, ConstantInt) and isinstance(value.type, IntegerType):
                return ('literal', value.type.bits, value.value % (1 << value.type.bits))
            return ('value', value)

        available, removed = {}, Counter()
        for inst in list(block):
            if (not isinstance(inst, (Add, Sub, Mul)) or not isinstance(inst.type, IntegerType)
                    or inst.flags or inst.metadata or not stable(inst, well_defined=defined)):
                continue
            key = (type(inst), inst.type.bits, tuple(operand_key(value) for value in inst.operands))
            if key in available:
                replace_all_uses_with(inst, available[key])
                erase_instruction(inst)
                removed[type(inst).__name__] += 1
            else:
                available[key] = inst
        if removed:
            shared.update(removed)
            witnesses.append({'block': blocks[block], 'predecessor': blocks[predecessor],
                              'noundef_arguments': consumers, 'shared': dict(sorted(removed.items()))})
    return {'shared': dict(sorted(shared.items())), 'witnesses': witnesses}


def collapse_empty_forwarders(module, selected):
    """Remove only unobservable, single-predecessor, metadata-free branches."""
    from llvm_ir.instructions import Br, Phi, Switch
    from llvm_ir.transform import erase_instruction, set_operand

    function = next(f for f in module.functions if f.name == selected)
    removed = 0
    while True:
        for block in list(function)[1:]:
            if len(block.instructions) != 1:
                continue
            branch = block.instructions[0]
            if not isinstance(branch, Br) or len(branch.operands) != 1 or branch.metadata or branch.flags:
                continue
            predecessors = block.predecessors()
            if len(set(predecessors)) != 1:
                continue
            predecessor, successor = predecessors[0], branch.operands[0]
            if successor is block:
                continue
            if any(isinstance(inst, Phi) for inst in successor) and (
                len(predecessors) != 1 or successor in predecessor.successors()
            ):
                continue  # Parallel edges need no associations only without PHIs.
            uses = list(block.uses)
            if any(not (isinstance(use.user, (Br, Switch)) and use.user.parent is predecessor
                        or isinstance(use.user, Phi) and use.index % 2 == 1 and use.user.parent is successor)
                   for use in uses):
                continue  # Includes blockaddress and metadata references.
            for use in uses:
                set_operand(use.user, use.index, predecessor if isinstance(use.user, Phi) else successor)
            erase_instruction(branch)
            assert not block.uses
            function.basic_blocks.remove(block)
            block._parent = None
            removed += 1
            break
        else:
            return removed


def share_dominating_integer_casts(module, selected):
    """Share exact stable integer casts already available from a dominator.

    Preserve opcode, both types, input identity, flags and attachment boundaries.
    No instruction moves, and casts from independent undef/freeze choices cannot
    match. A non-dominating cast in a sibling block is never a representative.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.instructions import SExt, Trunc, ZExt
    from llvm_ir.transform import erase_instruction, replace_all_uses_with
    from llvm_ir.types import IntegerType

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    available, shared = {}, Counter()
    for block in function:
        for inst in list(block):
            if (not isinstance(inst, (SExt, Trunc, ZExt)) or inst.metadata
                    or not isinstance(inst.type, IntegerType)
                    or not isinstance(inst.operands[0].type, IntegerType) or not stable(inst)):
                continue
            key = (type(inst), inst.type, inst.operands[0], inst.flags)
            candidates = available.setdefault(key, [])
            source = next((value for value in candidates if value.parent is block
                           or dominance.dominates(value.parent, block)), None)
            if source is None:
                candidates.append(inst)
                continue
            replace_all_uses_with(inst, source)
            shared[type(inst).__name__] += 1
            erase_instruction(inst)
    return dict(sorted(shared.items()))


def share_dominating_integer_arithmetic(module, selected, *, excluded=frozenset()):
    """Share exact plain stable scalar arithmetic already in a dominator.

    Preserve ordered operands; compare integer literals by their typed bits.
    No operation moves, no promises/attachments qualify, and traversal follows
    dominance rather than requiring the original block layout to be ordered.
    Optional exclusions preserve distinct recurrence-state witnesses.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Sub, Mul, Shl, LShr, UDiv
    from llvm_ir.transform import erase_instruction, replace_all_uses_with
    from llvm_ir.types import IntegerType

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    available, shared = {}, Counter()
    for block in dominance.preorder:
        for inst in list(block):
            if (inst in excluded or not isinstance(inst, (Add, Sub, Mul, Shl, LShr, UDiv))
                    or not isinstance(inst.type, IntegerType) or inst.flags or inst.metadata
                    or not all(stable(value) for value in inst.operands)):
                continue
            operands = tuple(('literal', value.type, value.value % (1 << value.type.bits))
                             if isinstance(value, ConstantInt) else value for value in inst.operands)
            key = (type(inst), inst.type, operands)
            candidates = available.setdefault(key, [])
            source = next((value for value in candidates if value.parent is block
                           or dominance.dominates(value.parent, block)), None)
            if source is None:
                candidates.append(inst)
            else:
                replace_all_uses_with(inst, source)
                erase_instruction(inst)
                shared[type(inst).__name__] += 1
    return dict(sorted(shared.items()))
