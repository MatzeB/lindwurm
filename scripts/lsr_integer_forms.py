"""Exact integer spellings and independently proved comparison-only promises."""


def canonicalize_literal_shifts(module, selected):
    """Shl(x,k) -> Mul(x,2**k), retaining the exact promise domain.

    One operand read stays one read, even for undef. A constant in-range
    shift is required. With nsw, the multiplier must be positive as a signed
    integer: the sign-bit power has a different multiplication poison domain.
    Preserve all flags and decline attachments/unknown properties.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import FLAG_NSW, FLAG_NUW, Mul, Shl
    from llvm_ir.transform import erase_instruction, insert_before, replace_all_uses_with
    from llvm_ir.types import IntegerType

    function = next(f for f in module.functions if f.name == selected)
    changes = []
    for bi, block in enumerate(function):
        for ii, inst in enumerate(list(block)):
            if (not isinstance(inst, Shl) or not isinstance(inst.type, IntegerType)
                    or inst.flags & ~(FLAG_NSW | FLAG_NUW) or inst.metadata
                    or not isinstance(inst.operands[1], ConstantInt)):
                continue
            bits = inst.type.bits
            shift = inst.operands[1].value % (1 << bits)
            if shift >= bits or inst.flags & FLAG_NSW and shift == bits - 1:
                continue
            replacement = Mul(None, inst.type, inst.operands[0], ConstantInt(type=inst.type, value=1 << shift))
            replacement.flags = inst.flags
            insert_before(inst, replacement)
            replace_all_uses_with(inst, replacement)
            erase_instruction(inst)
            changes.append({'block': bi, 'position': ii, 'bits': bits, 'shift': shift, 'flags': replacement.flags})
    return changes


def prove_bounded_integer_promises(module, selected, *, discharge=False):
    """Audit plain scalar Add/Mul/Shl overflow bits without assuming them.

    Type/mask/extension bounds are unconditional for every nonpoison operand.
    Poison inputs still propagate through these strict operations. Clear bits
    only in the explicit comparison model; executable witnesses retain them.
    No branch/range metadata, wrap flag, or loop iteration is an assumption.
    """
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, FLAG_NSW, FLAG_NUW, Mul, Shl
    from llvm_ir.types import IntegerType
    from lsr_counter_units import unsigned_range

    function = next(f for f in module.functions if f.name == selected)
    proofs = []
    for bi, block in enumerate(function):
        for ii, inst in enumerate(block):
            if (not isinstance(inst, (Add, Mul, Shl)) or not isinstance(inst.type, IntegerType)
                    or not inst.flags or inst.flags & ~(FLAG_NSW | FLAG_NUW) or inst.metadata):
                continue
            bits = inst.type.bits
            size, sign = 1 << bits, 1 << (bits - 1)
            left, right = [unsigned_range(value, {}) for value in inst.operands]
            if left is None or right is None:
                continue
            if isinstance(inst, Shl) and (not isinstance(inst.operands[1], ConstantInt)
                                         or right[0] != right[1] or right[1] >= bits):
                continue

            def operation(a, b):
                if isinstance(inst, Add):
                    return a + b
                return a * b if isinstance(inst, Mul) else a * (1 << b)

            def signed(interval):
                if interval[1] < sign:
                    return interval
                if interval[0] >= sign:
                    return interval[0] - size, interval[1] - size
                return -sign, sign - 1

            unsigned_results = [operation(a, b) for a in left for b in right]
            signed_results = [operation(a, b) for a in signed(left)
                              for b in (right if isinstance(inst, Shl) else signed(right))]
            if inst.flags & FLAG_NUW and not (0 <= min(unsigned_results) <= max(unsigned_results) < size):
                continue
            if inst.flags & FLAG_NSW and not (-sign <= min(signed_results) <= max(signed_results) < sign):
                continue
            proofs.append({'block': bi, 'position': ii, 'opcode': type(inst).__name__, 'bits': bits,
                           'flags': inst.flags, 'left_unsigned': list(left), 'right_unsigned': list(right),
                           'unsigned_result': [min(unsigned_results), max(unsigned_results)],
                           'signed_result': [min(signed_results), max(signed_results)]})
            if discharge:
                inst.flags = 0
    return proofs
