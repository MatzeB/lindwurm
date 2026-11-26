"""Conservative byte bounds for small scalar loops at final block layout.

This is deliberately a partial encoding model, not an instruction-count
estimate. Unknown instructions decline the stronger alignment. Bounds allow
EVEX promotion after layout and the worst SIB/base-displacement encoding;
no selected instruction here gains a false-dependency breaker later.
"""

from __future__ import annotations

from ir.ir import Block
from mir.mioperation import MIOperationName
from mir.traits import NO_CODE
from x86.frozendict_compat import frozendict
from x86.gen.instructions import (
    I_JCC_1,
    I_JCC_2,
    I_JCC_4,
    I_ADD32rr,
    I_ADD64rr,
    I_CMP32rr,
    I_CMP64rr,
    I_DEC32r,
    I_DEC64r,
    I_INC32r,
    I_INC64r,
    I_MOV32rm,
    I_MOV32rr,
    I_MOV64rm,
    I_MOV64rr,
    I_MOVSX64rm8,
    I_MOVSX64rm16,
    I_MOVSX64rm32,
    I_SUB32rr,
    I_SUB64rr,
    I_VFMADD132SDm,
    I_VFMADD132SSm,
    I_VFMADD213SDm,
    I_VFMADD213SSm,
    I_VFMADD231SDm,
    I_VFMADD231SSm,
    I_VMOVSDmr,
    I_VMOVSDrm,
    I_VMOVSDrm_alt,
    I_VMOVSSmr,
    I_VMOVSSrm,
)
from x86.operands import AddressOperand, AddressProperties

# REX + opcode + ModRM, including the two-byte sign-extension opcode.
_REGISTER_BOUNDS: frozendict[MIOperationName, tuple[int, int]] = frozendict(
    {
        I_INC32r: (2, 3),
        I_INC64r: (3, 3),
        I_DEC32r: (2, 3),
        I_DEC64r: (3, 3),
        I_MOV32rr: (2, 3),
        I_MOV64rr: (3, 3),
        I_ADD32rr: (2, 3),
        I_ADD64rr: (3, 3),
        I_SUB32rr: (2, 3),
        I_SUB64rr: (3, 3),
        I_CMP32rr: (2, 3),
        I_CMP64rr: (3, 3),
    }
)
# Prefix + opcode + ModRM; memory adds a possible SIB and displacement.
_MEMORY_BOUNDS: frozendict[MIOperationName, tuple[int, int]] = frozendict(
    {
        I_MOVSX64rm32: (3, 3),
        I_MOVSX64rm8: (4, 4),
        I_MOVSX64rm16: (4, 4),
        I_MOV32rm: (2, 3),
        I_MOV64rm: (3, 3),
        I_VMOVSDrm: (4, 6),
        I_VMOVSDrm_alt: (4, 6),
        I_VMOVSDmr: (4, 6),
        I_VMOVSSrm: (4, 6),
        I_VMOVSSmr: (4, 6),
        I_VFMADD231SDm: (5, 6),
        I_VFMADD213SDm: (5, 6),
        I_VFMADD132SDm: (5, 6),
        I_VFMADD231SSm: (5, 6),
        I_VFMADD213SSm: (5, 6),
        I_VFMADD132SSm: (5, 6),
    }
)


def small_loop_size(block: Block) -> tuple[int, int] | None:
    """Bound one block with a short self-backedge and a fall-through exit.

    The caller checks that CFG shape. Zero-code state operations contribute
    nothing. Symbolic/displaced memory gets its full disp32 budget; even a
    zero displacement reserves disp8 for an RBP/R13 base. VEX instructions
    reserve a four-byte EVEX prefix for the final register-form pass.
    """
    lower = upper = 0
    for operation in block.operations:
        name = operation.name
        if not isinstance(name, MIOperationName):
            return None
        if name.has_trait(NO_CODE):
            continue
        if name in (I_JCC_1, I_JCC_2, I_JCC_4):
            bounds = (2, 2)
        elif name in _REGISTER_BOUNDS:
            bounds = _REGISTER_BOUNDS[name]
        elif name in _MEMORY_BOUNDS:
            bounds = _MEMORY_BOUNDS[name]
            addresses = [
                s for s in name.operands_results if isinstance(s, AddressOperand)
            ]
            if len(addresses) != 1:
                return None
            field = addresses[0].name
            assert isinstance(field, str)
            address = getattr(operation.properties, field)
            if not isinstance(address, AddressProperties):
                return None
            displacement = address.address
            extra = 1  # Worst-case SIB, even if this base needs none.
            if displacement is None:
                extra += 1
            elif displacement.symbol_or_stackaddress is not None:
                extra += 4
            else:
                extra += 1 if -128 <= displacement.offset <= 127 else 4
            if address.base < 0:
                extra = max(extra, 5)  # Absolute/relative disp32, possibly SIB.
            if address.segment is not None:
                extra += 1
            bounds = (bounds[0], bounds[1] + extra)
        else:
            return None
        lower += bounds[0]
        upper += bounds[1]
    return lower, upper
