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
