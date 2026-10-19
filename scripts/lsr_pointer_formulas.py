"""Narrow, reviewed pointer-formula projections for comparison graphs only.

No production IR uses these rewrites. Callers require a complete graph match
after the projection and retain execution evidence for each reviewed family.
"""


def plain_byte_gep(module, inst):
    from llvm_ir.data_layout import DataLayout
    from llvm_ir.instructions import GetElementPtr
    from llvm_ir.types import IntegerType, PointerType

    if not isinstance(inst, GetElementPtr) or len(inst.operands) != 2:
        return False
    layout = DataLayout(module.data_layout)
    return (inst.source_element_type == IntegerType(8) and inst.flags == 0
            and not (inst.inbounds or inst.nusw or inst.nuw or inst.metadata)
            and isinstance(inst.type, PointerType) and inst.type.address_space_id == 0
            and inst.operands[1].type == IntegerType(64)
            and layout.pointer_size_bits(0) == layout.index_size_bits(0) == 64
            and 0 not in layout.non_integral_address_spaces)


def commute_constant_byte_offsets(module, selected):
    """(base + constant) + variable -> (base + variable) + constant.

    The inner GEP must have exactly the outer GEP as its sole user, so no
    intermediate pointer's observable value is changed. Keep every instruction.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.basic_block import Instruction
    from llvm_ir.transform import set_operand

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for block in function:
        for outer in list(block):
            if not plain_byte_gep(module, outer):
                continue
            inner = outer.operands[0]
            if not plain_byte_gep(module, inner) or inner.parent is not block:
                continue
            constant, variable = inner.operands[1], outer.operands[1]
            if not isinstance(constant, ConstantInt) or isinstance(variable, ConstantInt):
                continue
            if len(inner.uses) != 1 or inner.uses[0].user is not outer:
                continue
            if isinstance(variable, Instruction) and variable.parent is block and list(block).index(variable) >= list(block).index(inner):
                continue
            set_operand(inner, 1, variable)
            set_operand(outer, 1, constant)
            changed += 1
    return changed


def associate_single_use_byte_geps(module, selected):
    """(opaque_base+X)+Y -> opaque_base+(X+Y), without cloning choices.

    Both byte GEPs are plain integral 64-bit operations in one block; the
    inner result has exactly the outer base as its sole use. Stable offsets
    retain their exact input reads, including any strict poison dependencies.
    The opaque pointer has one read through the old chain and one after it;
    never make it a globally stable value or share the resulting pointers.
    Keep the outer instruction/observers and erase only the now-unused inner.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add
    from llvm_ir.transform import erase_instruction, insert_before, set_operand
    from llvm_ir.types import IntegerType
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for block in function:
        for outer in list(block):
            if outer.parent is not block or not plain_byte_gep(module, outer):
                continue
            while True:
                inner = outer.operands[0]
                if (not plain_byte_gep(module, inner) or inner.parent is not block
                        or len(inner.uses) != 1 or inner.uses[0].user is not outer or inner.uses[0].index != 0
                        or not all(stable(value) for value in (inner.operands[1], outer.operands[1]))):
                    break
                left, right = inner.operands[1], outer.operands[1]
                if isinstance(left, ConstantInt) and isinstance(right, ConstantInt):
                    offset = ConstantInt(type=IntegerType(64), value=(left.value + right.value + (1 << 63)) % (1 << 64) - (1 << 63))
                else:
                    offset = Add(None, IntegerType(64), left, right)
                    insert_before(outer, offset)
                set_operand(outer, 0, inner.operands[0])
                set_operand(outer, 1, offset)
                erase_instruction(inner)
                changed += 1
    return changed


def retime_private_update_loads(module, selected):
    """[start,C+s], load(C+s) -> [start+s,D+s], load(D).

    The current pointer has only the update use; the update has exactly its
    backedge and one load. Adjust a private plain constant-offset initializer
    in place, retaining its single opaque seed read. Every observed pointer is
    identical; this does not establish global stability for C or its seed.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Br, Load, Phi
    from llvm_ir.transform import set_operand

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    changes = []
    for header in dominance.preorder:
        for phi in list(header):
            if (not isinstance(phi, Phi) or phi.flags or phi.metadata
                    or len(phi.operands) != 4 or len(phi.uses) != 1):
                continue
            use = phi.uses[0]
            update = use.user
            if (use.index != 0 or not plain_byte_gep(module, update)
                    or not isinstance(update.operands[1], ConstantInt) or len(update.uses) != 2):
                continue
            backs = [i for i in (0, 2) if phi.operands[i] is update]
            if len(backs) != 1:
                continue
            back = backs[0]
            start, entry, latch = phi.operands[2 - back], phi.operands[3 - back], phi.operands[back + 1]
            if (entry is latch or len(header.predecessors()) != 2 or set(header.predecessors()) != {entry, latch}
                    or not dominance.is_reachable(entry) or not dominance.is_reachable(latch)
                    or not dominance.dominates(header, latch) or dominance.dominates(header, entry)
                    or entry.successors() != [header] or not plain_byte_gep(module, start)
                    or start.parent is not entry or not isinstance(start.operands[1], ConstantInt)
                    or len(start.uses) != 1 or start.uses[0].user is not phi or start.uses[0].index != 2 - back):
                continue
            readers = [u for u in update.uses if u.user is not phi]
            branch = latch.terminator()
            if (len(readers) != 1 or not isinstance(readers[0].user, Load) or readers[0].index != 0
                    or readers[0].user.parent is not latch or update.parent is not latch
                    or not isinstance(branch, Br) or latch.successors().count(header) != 1
                    or not any(u.user is phi and u.index == back for u in update.uses)):
                continue
            step = update.operands[1].value
            if step % (1 << 64) == 0:
                continue
            offset = start.operands[1]
            set_operand(start, 1, ConstantInt(type=offset.type, value=(offset.value + step + (1 << 63)) % (1 << 64) - (1 << 63)))
            set_operand(readers[0].user, 0, phi)
            changes.append({'header': list(function).index(header), 'step': step})
    return changes


def rebase_load_pointer_counters(module, selected):
    """Rebase C=[base+K,C+K] to D=[base,D+K] and read memory at D+K.

    Restrict the old PHI's uses to one load and its plain, constant-step update.
    Relocate the old initialization GEP to supply the adjusted load address;
    instruction count and all effects/flags remain unchanged.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.globals import GlobalValue
    from llvm_ir.instructions import Load, Phi
    from llvm_ir.transform import set_operand

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for header in function:
        for phi in list(header):
            if not isinstance(phi, Phi) or len(phi.operands) != 4 or phi.flags or phi.metadata:
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            starts = [(i, value, pred) for i, (value, pred) in enumerate(pairs)
                      if plain_byte_gep(module, value) and value.operands[0] is not phi]
            if len(starts) != 1:
                continue
            start_index, start, preheader = starts[0]
            update, latch = pairs[1 - start_index]
            if not plain_byte_gep(module, update) or update.operands[0] is not phi:
                continue
            step = start.operands[1]
            if not isinstance(step, ConstantInt) or step.value != 4 or not isinstance(update.operands[1], ConstantInt):
                continue
            if update.operands[1].value != step.value:
                continue
            if start.parent is not preheader or update.parent is not latch or len(start.uses) != 1 or start.uses[0].user is not phi:
                continue
            if not isinstance(start.operands[0], GlobalValue) or len(update.uses) != 1 or update.uses[0].user is not phi:
                continue
            # A unique latch/entry and no pointer live-outs delimit the phase.
            if len(set(header.predecessors())) != 2 or set(header.predecessors()) != {preheader, latch}:
                continue
            if header not in latch.successors() or preheader.successors() != [header]:
                continue
            uses = list(phi.uses)
            loads = [use.user for use in uses if isinstance(use.user, Load) and use.index == 0]
            if len(uses) != 2 or len(loads) != 1 or not any(use.user is update and use.index == 0 for use in uses):
                continue
            load = loads[0]
            if load.parent is not latch or list(latch).index(load) >= list(latch).index(update):
                continue
            # Only address computation moves; the load and all other effects
            # keep their original execution order and properties.
            base = start.operands[0]
            set_operand(phi, 2 * start_index, base)
            set_operand(start, 0, phi)
            preheader.instructions.remove(start)
            latch.instructions.insert(latch.instructions.index(load), start)
            start._parent = latch
            set_operand(load, 0, start)
            changed += 1
    return changed


def _plain_pointer_cycle(module, phi, *, initializer_dominance=None):
    """Two incoming edges and a private update; optionally invariant starts.

    The default requires a private initializer in the preheader. An explicit
    dominance tree permits a shared initializer from a dominating block.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Phi

    if not isinstance(phi, Phi) or len(phi.operands) != 4 or phi.flags or phi.metadata:
        return None
    pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
    backedges = [i for i, (value, _) in enumerate(pairs)
                 if plain_byte_gep(module, value) and value.operands[0] is phi]
    if len(backedges) != 1:
        return None
    backedge = backedges[0]
    start, preheader = pairs[1 - backedge]
    update, latch = pairs[backedge]
    if (not plain_byte_gep(module, start)
            or update.parent is not latch or not isinstance(update.operands[1], ConstantInt)
            or len(update.uses) != 1 or update.uses[0].user is not phi):
        return None
    if initializer_dominance is None:
        if start.parent is not preheader or len(start.uses) != 1 or start.uses[0].user is not phi:
            return None
    elif (not initializer_dominance.is_reachable(start.parent) or not initializer_dominance.is_reachable(preheader)
          or not initializer_dominance.dominates(start.parent, preheader)):
        return None
    header = phi.parent
    if (preheader is latch or set(header.predecessors()) != {preheader, latch}
            or preheader.successors() != [header] or header not in latch.successors()):
        return None
    return 2 * (1 - backedge), start, preheader, update, latch


def rebase_global_pointer_origins(module, selected):
    """C=[global+K,C+S] -> D=[global,D+S], compensate every read by K.

    Only plain constant GEPs and at most one direct load may read C. Reuse the
    private initialization GEP for that load's compensated address, or erase it
    if no direct load exists. No changed intermediate pointer can escape.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.globals import GlobalValue
    from llvm_ir.instructions import Load
    from llvm_ir.transform import erase_instruction, set_operand

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for header in function:
        for phi in list(header):
            cycle = _plain_pointer_cycle(module, phi)
            if cycle is None:
                continue
            index, start, preheader, update, _ = cycle
            base, offset = start.operands
            if not isinstance(base, GlobalValue) or not isinstance(offset, ConstantInt) or offset.value == 0:
                continue
            geps, loads = [], []
            for use in list(phi.uses):
                if use.user is update and use.index == 0:
                    continue
                if (use.index == 0 and plain_byte_gep(module, use.user)
                        and isinstance(use.user.operands[1], ConstantInt)):
                    geps.append(use.user)
                elif isinstance(use.user, Load) and use.index == 0:
                    loads.append(use.user)
                else:
                    break
            else:
                if len(loads) > 1:
                    continue
                set_operand(phi, index, base)
                for gep in geps:
                    value = (gep.operands[1].value + offset.value + (1 << 63)) % (1 << 64) - (1 << 63)
                    set_operand(gep, 1, ConstantInt(type=offset.type, value=value))
                if loads:
                    load = loads[0]
                    set_operand(start, 0, phi)
                    preheader.instructions.remove(start)
                    load.parent.instructions.insert(load.parent.instructions.index(load), start)
                    start._parent = load.parent
                    set_operand(load, 0, start)
                else:
                    erase_instruction(start)
                changed += 1
    return changed


def move_initial_byte_offset_to_load(module, selected):
    """C=[(base-8)+index,C-8] -> D=[base+index,D-8], load at D-8.

    Both initial GEPs and the update are private to this recurrence. Move the
    initial constant GEP to the single load, preserving the number of base and
    index operand occurrences. The arbitrary base is neither cloned nor shared.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Load
    from llvm_ir.transform import set_operand

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for header in function:
        for phi in list(header):
            cycle = _plain_pointer_cycle(module, phi)
            if cycle is None:
                continue
            _, start, preheader, update, latch = cycle
            inner = start.operands[0]
            if (not plain_byte_gep(module, inner) or inner.parent is not preheader
                    or not isinstance(inner.operands[1], ConstantInt)
                    or inner.operands[1].value != -8 or update.operands[1].value != -8
                    or len(inner.uses) != 1 or inner.uses[0].user is not start):
                continue
            uses = list(phi.uses)
            loads = [use.user for use in uses if isinstance(use.user, Load) and use.index == 0]
            if (len(uses) != 2 or len(loads) != 1
                    or not any(use.user is update and use.index == 0 for use in uses)):
                continue
            load = loads[0]
            if load.parent is not latch or list(latch).index(load) >= list(latch).index(update):
                continue
            set_operand(start, 0, inner.operands[0])
            set_operand(inner, 0, phi)
            preheader.instructions.remove(inner)
            latch.instructions.insert(latch.instructions.index(load), inner)
            inner._parent = latch
            set_operand(load, 0, inner)
            changed += 1
    return changed


def _constant_gep_reads(module, value):
    """Address users whose existing result can keep the compensated value."""
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Load

    geps, loads = [], []
    for use in value.uses:
        if (use.index == 0 and plain_byte_gep(module, use.user)
                and isinstance(use.user.operands[1], ConstantInt)):
            geps.append(use.user)
        elif isinstance(use.user, Load) and use.index == 0:
            loads.append(use.user)
        else:
            return None
    return geps, loads


def _add_gep_offset(gep, offset):
    from llvm_ir.constants import ConstantInt
    from llvm_ir.transform import set_operand

    old = gep.operands[1]
    value = (old.value + offset + (1 << 63)) % (1 << 64) - (1 << 63)
    set_operand(gep, 1, ConstantInt(type=old.type, value=value))


def fold_global_byte_bases(module, selected):
    """(global+K)+index+O -> global+index+(K+O), compensating every use.

    A private global+K GEP supplies at most one formerly direct load after
    relocation. All other users must be plain constant GEPs. No CSE is done.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.globals import GlobalValue
    from llvm_ir.transform import erase_instruction, set_operand

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for block in function:
        for indexed in list(block):
            if not plain_byte_gep(module, indexed) or isinstance(indexed.operands[1], ConstantInt):
                continue
            base = indexed.operands[0]
            if (not plain_byte_gep(module, base) or not isinstance(base.operands[0], GlobalValue)
                    or not isinstance(base.operands[1], ConstantInt)
                    or len(base.uses) != 1 or base.uses[0].user is not indexed):
                continue
            reads = _constant_gep_reads(module, indexed)
            if reads is None or len(reads[1]) > 1:
                continue
            geps, loads = reads
            offset = base.operands[1].value
            set_operand(indexed, 0, base.operands[0])
            for gep in geps:
                _add_gep_offset(gep, offset)
            if loads:
                load = loads[0]
                set_operand(base, 0, indexed)
                base.parent.instructions.remove(base)
                load.parent.instructions.insert(load.parent.instructions.index(load), base)
                base._parent = load.parent
                set_operand(load, 0, base)
            else:
                erase_instruction(base)
            changed += 1
    return changed


def rebase_constant_address_indices(module, selected, *, allow_eq_tests=False):
    """I=[K,I+S] -> J=[0,J+S], add K to all constant GEP read offsets.

    Restrict the integer PHI/update to plain i64 operations. Every current read
    must index a global byte address whose only users are constant-offset GEPs.
    There are no scalar live-outs or unadjusted direct pointer reads. Optional
    EQ/NE tests shift their literal bound by -K, preserving every current/update
    predicate modulo 64 bits. Ordered predicates are never treated this way.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.globals import GlobalValue
    from llvm_ir.instructions import Add, ICmp, Phi, Predicate
    from llvm_ir.transform import set_operand
    from llvm_ir.types import IntegerType

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for header in function:
        for phi in list(header):
            if (not isinstance(phi, Phi) or phi.type != IntegerType(64)
                    or len(phi.operands) != 4 or phi.flags or phi.metadata):
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            starts = [i for i, (value, _) in enumerate(pairs) if isinstance(value, ConstantInt)]
            if len(starts) != 1:
                continue
            index = starts[0]
            start, preheader = pairs[index]
            update, latch = pairs[1 - index]
            if (start.value == 0 or not isinstance(update, Add) or update.flags or update.metadata
                    or update.operands[0] is not phi or not isinstance(update.operands[1], ConstantInt)
                    or update.parent is not latch
                    or (not allow_eq_tests and (len(update.uses) != 1 or update.uses[0].user is not phi))
                    or preheader is latch or set(header.predecessors()) != {preheader, latch}
                    or preheader.successors() != [header] or header not in latch.successors()):
                continue
            indexed, offsets, tests = set(), set(), {}

            def inspect_use(value, use):
                if allow_eq_tests and isinstance(use.user, ICmp):
                    test = use.user
                    if (test.flags or test.metadata or test.pred not in (Predicate.EQ, Predicate.NE)
                            or use.index not in (0, 1) or not isinstance(test.operands[1 - use.index], ConstantInt)):
                        return False
                    tests[test] = 1 - use.index
                    return True
                gep = use.user
                if (use.index != 1 or not plain_byte_gep(module, gep)
                        or not isinstance(gep.operands[0], GlobalValue) or gep.operands[1] is not value):
                    return False
                reads = _constant_gep_reads(module, gep)
                if reads is None or reads[1]:
                    return False
                indexed.add(gep)
                offsets.update(reads[0])
                return True

            if not all(inspect_use(phi, use) for use in phi.uses if not (use.user is update and use.index == 0)):
                continue
            if allow_eq_tests and not all(inspect_use(update, use) for use in update.uses
                                         if not (use.user is phi and use.index == 2 * (1 - index))):
                continue
            if not indexed:
                continue
            set_operand(phi, 2 * index, ConstantInt(type=start.type, value=0))
            for gep in offsets:
                _add_gep_offset(gep, start.value)
            for test, bound_index in tests.items():
                old = test.operands[bound_index]
                value = (old.value - start.value + (1 << 63)) % (1 << 64) - (1 << 63)
                set_operand(test, bound_index, ConstantInt(type=old.type, value=value))
            changed += 1
    return changed


def consumed_loaded_pointer(base, before, dominance):
    """A direct nonempty scalar load already required this loaded pointer defined.

    Keep the exact load result: a new load, derived address or freeze would not
    establish the same choice. The consuming access must strictly precede the
    initialization, either in its block or in a dominating block.
    """
    from llvm_ir.instructions import Load
    from llvm_ir.types import IntegerType, PointerType

    if not isinstance(base, Load) or not isinstance(base.type, PointerType):
        return False
    for use in base.uses:
        access = use.user
        if (not isinstance(access, Load) or use.index != 0
                or not isinstance(access.type, IntegerType) or access.type.bits < 1):
            continue
        if access.parent is before.parent:
            instructions = before.parent.instructions
            if instructions.index(access) < instructions.index(before):
                return True
        elif dominance.dominates(access.parent, before.parent):
            return True
    return False


def reuse_pointer_increment_for_reads(module, selected, *, allow_consumed_loads=False):
    """C=[base+S,C+S] -> D=[base,D+S], read the existing D+S update.

    Require stable inputs, private initial/update GEPs and every current read
    in the latch. The plain constant-step update can move before those reads;
    all their pointer values, including stored/called pointers, stay unchanged.
    No effect moves, and no unadjusted PHI or edge use may escape the latch.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Phi
    from llvm_ir.transform import erase_instruction, set_operand
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function) if allow_consumed_loads else None
    changed = 0
    for header in function:
        for phi in list(header):
            cycle = _plain_pointer_cycle(module, phi)
            if cycle is None:
                continue
            index, start, _, update, latch = cycle
            offset = start.operands[1]
            if not isinstance(offset, ConstantInt) or offset.value != update.operands[1].value:
                continue
            established = set()
            base = start.operands[0]
            if allow_consumed_loads and consumed_loaded_pointer(base, start, dominance):
                established.add(base)
            if not stable(phi, well_defined=established):
                continue
            reads = [use for use in phi.uses if use.user is not update]
            if (not reads or any(use.user.parent is not latch or isinstance(use.user, Phi)
                                 for use in reads)):
                continue
            first = min((use.user for use in reads), key=latch.instructions.index)
            set_operand(phi, index, start.operands[0])
            latch.instructions.remove(update)
            latch.instructions.insert(latch.instructions.index(first), update)
            for use in reads:
                set_operand(use.user, use.index, update)
            erase_instruction(start)
            changed += 1
    return changed


def hoist_plain_pointer_updates(module, selected):
    """Place a stable plain constant pointer update after its header PHIs.

    This changes only placement of an existing total GEP. Operands are available
    in the header; any new execution on an early-exit path has no observable use.
    Preserve effects and every original read, including incoming edge uses.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import CatchPad, CatchSwitch, CleanupPad, LandingPad, Phi
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    changed = 0
    for header in function:
        for phi in list(header):
            if not isinstance(phi, Phi) or len(phi.operands) != 4 or phi.flags or phi.metadata:
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            backs = [i for i, (value, _) in enumerate(pairs)
                     if plain_byte_gep(module, value) and value.operands[0] is phi
                     and isinstance(value.operands[1], ConstantInt)]
            if len(backs) != 1:
                continue
            update, latch = pairs[backs[0]]
            base, preheader = pairs[1 - backs[0]]
            if (header is latch or update.parent is not latch or preheader is latch
                    or set(header.predecessors()) != {preheader, latch}
                    or preheader.successors() != [header] or header not in latch.successors()
                    or not dominance.dominates(header, latch)):
                continue
            established = {base} if consumed_loaded_pointer(base, preheader.terminator(), dominance) else set()
            if not stable(phi, well_defined=established):
                continue
            position = next((i for i, inst in enumerate(header) if not isinstance(inst, Phi)), len(header.instructions))
            if position < len(header.instructions) and isinstance(header.instructions[position], (CatchPad, CatchSwitch, CleanupPad, LandingPad)):
                continue
            latch.instructions.remove(update)
            header.instructions.insert(position, update)
            update._parent = header
            changed += 1
    return changed


def fold_stable_constant_byte_offsets(module, selected):
    """(stable_base+K)+C -> stable_base+(K+C), keeping other inner uses.

    Both GEPs are plain integral 64-bit byte operations. Repeating the base
    operand cannot introduce independent undef choices. Only the outer address
    changes representation; any still-observed inner pointer is retained.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.transform import set_operand
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for block in function:
        for outer in block:
            if not plain_byte_gep(module, outer) or not isinstance(outer.operands[1], ConstantInt):
                continue
            seen = {outer}
            while True:
                inner = outer.operands[0]
                if (inner in seen or not plain_byte_gep(module, inner)
                        or not isinstance(inner.operands[1], ConstantInt) or not stable(inner.operands[0])):
                    break
                seen.add(inner)
                set_operand(outer, 0, inner.operands[0])
                _add_gep_offset(outer, inner.operands[1].value)
                changed += 1
    return changed


def advance_inverse_pointer_origins(module, selected):
    """C=[base-S,C+S], observe only C+S -> D=[base,D+S], observe D.

    Every current read must be a plain constant +S GEP. Its observed value is
    the rebased PHI, including live-outs. Only the recurrence edge advances by
    another step. Reuse the private initializer as that new latch update.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Phi
    from llvm_ir.transform import erase_instruction, replace_all_uses_with, set_operand
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for header in function:
        for phi in list(header):
            if not isinstance(phi, Phi) or len(phi.operands) != 4 or phi.flags or phi.metadata:
                continue
            pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
            backs = [i for i, (v, b) in enumerate(pairs) if plain_byte_gep(module, v)
                     and v.operands[0] is phi and v.parent is b]
            if len(backs) != 1:
                continue
            back = backs[0]
            update, latch = pairs[back]
            start, preheader = pairs[1 - back]
            if (not plain_byte_gep(module, start) or start.parent is not preheader
                    or not isinstance(start.operands[1], ConstantInt)
                    or not isinstance(update.operands[1], ConstantInt)
                    or update.operands[1].value == 0
                    or (start.operands[1].value + update.operands[1].value) % (1 << 64)
                    or len(start.uses) != 1 or start.uses[0].user is not phi
                    or preheader is latch or set(header.predecessors()) != {preheader, latch}
                    or preheader.successors() != [header] or header not in latch.successors()
                    or not stable(phi)):
                continue
            step = update.operands[1]
            readers = set()
            for use in phi.uses:
                gep = use.user
                if (use.index != 0 or not plain_byte_gep(module, gep)
                        or not isinstance(gep.operands[1], ConstantInt)
                        or (gep.operands[1].value - step.value) % (1 << 64)):
                    break
                readers.add(gep)
            else:
                set_operand(phi, 2 * (1 - back), start.operands[0])
                set_operand(phi, 2 * back, start)
                set_operand(start, 0, phi)
                set_operand(start, 1, step)
                preheader.instructions.remove(start)
                latch.instructions.insert(latch.instructions.index(update), start)
                start._parent = latch
                for gep in readers:
                    replace_all_uses_with(gep, phi)
                    erase_instruction(gep)
                changed += 1
    return changed


def split_shared_global_byte_bases(module, selected, *, allow_stable_roots=False):
    """(global+K)+I -> (global+I)+K, preserving the indexed value and its uses.

    Create one unshifted address at the original insertion point. A shared
    global+K value remains for its other users until ordinary dead cleanup.
    Optional stable roots include the compensated view of a pointer recurrence.
    Stable operands prevent new independent undef choices during association.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.globals import GlobalValue
    from llvm_ir.instructions import GetElementPtr
    from llvm_ir.transform import insert_before, set_operand
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for block in function:
        for indexed in list(block):
            if not plain_byte_gep(module, indexed) or isinstance(indexed.operands[1], ConstantInt):
                continue
            base = indexed.operands[0]
            if (not plain_byte_gep(module, base)
                    or (not allow_stable_roots and not isinstance(base.operands[0], GlobalValue))
                    or not isinstance(base.operands[1], ConstantInt) or base.operands[1].value == 0
                    or not stable(indexed)):
                continue
            root = GetElementPtr(type=indexed.type, _parent=None,
                                 operands=[base.operands[0], indexed.operands[1]],
                                 source_element_type=indexed.source_element_type, inbounds=False)
            insert_before(indexed, root)
            set_operand(indexed, 0, root)
            set_operand(indexed, 1, base.operands[1])
            changed += 1
    return changed


def rebase_stable_pointer_origins(module, selected):
    """C=[base+K,C+S] -> D=[base,D+S], retain C as a D+K view.

    A private preheader initializer becomes a view for every old current use.
    A shared/dominating initializer stays intact and gets a fresh header view.
    The private update alone consumes D directly. This preserves arbitrary
    indexed, escaping and incoming-edge reads without guessing their phase.
    """
    from isel.strength_reduction import dominator_tree
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import CatchPad, CatchSwitch, CleanupPad, GetElementPtr, LandingPad, Phi
    from llvm_ir.transform import set_operand
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    changed = 0
    for header in function:
        for phi in list(header):
            cycle = _plain_pointer_cycle(module, phi, initializer_dominance=dominance)
            if cycle is None:
                continue
            index, start, preheader, update, _ = cycle
            base, offset = start.operands
            if (not isinstance(offset, ConstantInt) or offset.value % (1 << 64) == 0 or not stable(phi)):
                continue
            position = next((i for i, inst in enumerate(header) if not isinstance(inst, Phi)), len(header.instructions))
            if position < len(header.instructions) and isinstance(header.instructions[position], (CatchPad, CatchSwitch, CleanupPad, LandingPad)):
                continue
            readers = [use for use in phi.uses if not (use.user is update and use.index == 0)]
            reuse_start = start.parent is preheader and len(start.uses) == 1
            set_operand(phi, index, base)
            if reuse_start:
                view = start
                set_operand(view, 0, phi)
                preheader.instructions.remove(view)
            else:
                view = GetElementPtr(type=phi.type, _parent=None, operands=[phi, offset],
                                     source_element_type=start.source_element_type, inbounds=False)
            header.instructions.insert(position, view)
            view._parent = header
            for use in readers:
                set_operand(use.user, use.index, view)
            changed += 1
    return changed


def share_stable_pointer_counters(module, selected):
    """Coalesce [base, GEP(self,S)] pointer recurrences in the same header.

    Equal initial values, incoming edges and literal byte steps prove equal
    values inductively. Update users remain valid; no update is moved. Stable
    roots exclude independent undef choices. Cleanup may expose further equal
    initializer identities after an outer recurrence is shared.
    """
    from collections import Counter
    from isel.strength_reduction import dominator_tree
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Phi
    from llvm_ir.transform import erase_instruction, replace_all_uses_with
    from llvm_ir.types import PointerType
    from lsr_cleanup_review import delete_unused_pure, share_stable_pure, stable

    function = next(f for f in module.functions if f.name == selected)
    dominance = dominator_tree(function)
    shared, rounds, dead, common = 0, 0, Counter(), Counter()
    while True:
        current = 0
        for header in function:
            if not dominance.is_reachable(header):
                continue
            available = {}
            for phi in list(header):
                if (not isinstance(phi, Phi) or not isinstance(phi.type, PointerType)
                        or len(phi.operands) != 4 or phi.flags or phi.metadata):
                    continue
                pairs = list(zip(phi.operands[::2], phi.operands[1::2], strict=True))
                backs = [i for i, (v, _) in enumerate(pairs) if plain_byte_gep(module, v) and v.operands[0] is phi
                         and isinstance(v.operands[1], ConstantInt)]
                if len(backs) != 1 or not stable(phi):
                    continue
                index = backs[0]
                update, latch = pairs[index]
                base, preheader = pairs[1 - index]
                if (preheader is latch or set(header.predecessors()) != {preheader, latch}
                        or preheader.successors() != [header] or header not in latch.successors()
                        or not dominance.is_reachable(latch) or not dominance.is_reachable(update.parent)
                        or not dominance.dominates(header, latch) or not dominance.dominates(update.parent, latch)):
                    continue
                key = (phi.type, base, preheader, latch, update.operands[1].value % (1 << 64))
                if key in available:
                    replace_all_uses_with(phi, available[key])
                    erase_instruction(phi)
                    current += 1
                else:
                    available[key] = phi
        if not current:
            break
        rounds += 1
        shared += current
        dead.update(delete_unused_pure(module, selected))
        common.update(share_stable_pure(module, selected))
    return {'phis': shared, 'rounds': rounds, 'dead': dict(dead), 'shared': dict(common)}


def remove_stable_zero_byte_offsets(module, selected):
    """A stable plain byte GEP by zero is its original base value."""
    from llvm_ir.constants import ConstantInt
    from llvm_ir.transform import erase_instruction, replace_all_uses_with
    from lsr_cleanup_review import stable

    function = next(f for f in module.functions if f.name == selected)
    changed = 0
    for block in function:
        for inst in list(block):
            if (plain_byte_gep(module, inst) and isinstance(inst.operands[1], ConstantInt)
                    and inst.operands[1].value % (1 << 64) == 0 and stable(inst.operands[0])):
                replace_all_uses_with(inst, inst.operands[0])
                erase_instruction(inst)
                changed += 1
    return changed
