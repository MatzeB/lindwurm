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
from x86.operands import AddressOperand, AddressProperties

# REX + opcode + ModRM, including the two-byte sign-extension opcode.
_REGISTER_BOUNDS = {
    "INC32r": (2, 3),
    "INC64r": (3, 3),
    "DEC32r": (2, 3),
    "DEC64r": (3, 3),
    "MOV32rr": (2, 3),
    "MOV64rr": (3, 3),
    "ADD32rr": (2, 3),
    "ADD64rr": (3, 3),
    "SUB32rr": (2, 3),
    "SUB64rr": (3, 3),
    "CMP32rr": (2, 3),
    "CMP64rr": (3, 3),
}
# Prefix + opcode + ModRM; memory adds a possible SIB and displacement.
_MEMORY_BOUNDS = {
    "MOVSX64rm32": (3, 3),
    "MOVSX64rm8": (4, 4),
    "MOVSX64rm16": (4, 4),
    "MOV32rm": (2, 3),
    "MOV64rm": (3, 3),
    "VMOVSDrm": (4, 6),
    "VMOVSDrm_alt": (4, 6),
    "VMOVSDmr": (4, 6),
    "VMOVSSrm": (4, 6),
    "VMOVSSmr": (4, 6),
    "VFMADD231SDm": (5, 6),
    "VFMADD213SDm": (5, 6),
    "VFMADD132SDm": (5, 6),
    "VFMADD231SSm": (5, 6),
    "VFMADD213SSm": (5, 6),
    "VFMADD132SSm": (5, 6),
}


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
        if name.name in ("JCC_1", "JCC_2", "JCC_4"):
            bounds = (2, 2)
        elif name.name in _REGISTER_BOUNDS:
            bounds = _REGISTER_BOUNDS[name.name]
        elif name.name in _MEMORY_BOUNDS:
            bounds = _MEMORY_BOUNDS[name.name]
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
