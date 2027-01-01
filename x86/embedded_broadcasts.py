"""Embedded broadcasts: an AVX-512 instruction reading one 32- or 64-bit
element from memory and repeating it in every lane (`{1to2}` to `{1to16}`).

`broadcast_form()` gives, for the memory form of an instruction, its EVEX
form of that kind where the subtarget has it. Two folds use it: that of a
broadcast from memory into its only reader before allocation
(`fold_broadcast_loads()`, after placement), and that of a repeated
constant's pool entry after it (x86/constant_broadcasts.py).
doc/x86_vectors.md, "Embedded broadcasts", has the reasoning.
"""

from __future__ import annotations

from typing import Protocol, cast

from ir.ir import Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import MIFunction
from mir.mioperation import (
    AntiDependencyState,
    MIOperationName,
    ReadRegister,
    ReadState,
    RegisterClassOperand,
    WriteRegister,
    operand_constraints,
)
from regalloc.context import CommutationInfo

from .gen import instructions as ins
from .gen.features import X86Feature
from .gen.instructions import RELOAD_VECTOR_FORMS
from .instruction_lists import NATURALLY_COMMUTATIVE, RELOAD_FOLDS
from .mutate import can_commute, fold_operand_from
from .operands import AddressOperand, AddressProperties
from .policy import function_policy

# Broadcasts from memory, by the width of the element they repeat.
BROADCAST_LOADS: dict[MIOperationName, int] = {
    **{
        getattr(ins, f"I_{stem}{width}rm"): bits
        for stem, bits in (
            ("VPBROADCASTD", 32),
            ("VPBROADCASTQ", 64),
            ("VBROADCASTSS", 32),
        )
        for width in ("", "Y", "Z", "Z128", "Z256")
    },
    **{getattr(ins, f"I_VBROADCASTSD{width}rm"): 64 for width in ("Y", "Z", "Z256")},
    ins.I_VMOVDDUPrm: 64,
    ins.I_VMOVDDUPZ128rm: 64,
}

_Bitwise = tuple[tuple[MIOperationName, ...], tuple[X86Feature, ...]]


def _bitwise_forms() -> dict[MIOperationName, _Bitwise]:
    """The memory forms of the bitwise operations, whose EVEX forms name a
    lane width that does not matter: both EVEX forms, of which the one of
    the broadcast's width serves, and the features they need."""
    forms: dict[MIOperationName, _Bitwise] = {}
    for width, evex, required in (
        ("", "Z128", (X86Feature.FeatureVLX,)),
        ("Y", "Z256", (X86Feature.FeatureVLX,)),
        ("Z", "Z", ()),
    ):
        for stem in ("PAND", "PANDN", "POR", "PXOR"):
            lanes = tuple(getattr(ins, f"I_V{stem}{lane}{evex}rm") for lane in "DQ")
            # The 512-bit integer forms are those EVEX forms themselves.
            vex = getattr(ins, f"I_V{stem}{width}rm", None)
            for form in (*lanes, *([vex] if vex is not None else [])):
                forms[form] = (lanes, required)
        for stem in ("AND", "ANDN", "OR", "XOR"):
            lanes = tuple(
                getattr(ins, f"I_V{stem}{lane}{evex}rm") for lane in ("PS", "PD")
            )
            for lane in ("PS", "PD"):
                forms[getattr(ins, f"I_V{stem}{lane}{width}rm")] = (
                    lanes,
                    (*required, X86Feature.FeatureDQI),
                )
    return forms


_BITWISE = _bitwise_forms()

# The packed operations that commute: those the allocator may swap, in all
# their VEX, 256- and 512-bit forms.
_COMMUTATIVE = frozenset(
    form
    for op in NATURALLY_COMMUTATIVE
    for bits in (128, 256, 512)
    if (form := RELOAD_VECTOR_FORMS.get((op, bits))) is not None
)

# The compares into a mask register, and the predicate that compares the
# operands the other way round: less than for greater, not less than for
# less or equal, equal and not equal for themselves.
_MASK_COMPARES = frozenset(
    getattr(ins, f"I_VPCMP{unsigned}{lane}{width}rri")
    for unsigned in ("", "U")
    for lane in "DQ"
    for width in ("Z128", "Z256", "Z")
)
_SWAPPED_PREDICATES = {0: 0, 1: 6, 2: 5, 3: 3, 4: 4, 5: 2, 6: 1, 7: 7}


class _Predicate(Protocol):
    cc: int


class _CommuteMaskCompare(CommutationInfo):
    def commute(self, operation: Operation) -> None:
        super().commute(operation)
        properties = cast(_Predicate, operation.properties)
        properties.cc = _SWAPPED_PREDICATES[properties.cc]


# The operand kinds at the end of a memory form's name and those of its
# broadcast form.
_BROADCAST_KINDS = (("rmi", "rmbi"), ("rm", "rmb"), ("m", "mb"))


def broadcast_form(
    memory: MIOperationName, bits: int, features: X86Feature
) -> MIOperationName | None:
    """The form of the memory form `memory` that reads one `bits`-bit element
    and repeats it, where the subtarget has it: of its EVEX form, of the
    element's width for a bitwise operation, `rmb`, `mb` or `rmbi` for
    `rm`, `m` or `rmi`."""
    if memory in _BITWISE:
        candidates, required = _BITWISE[memory]
        if X86Feature.FeatureAVX512 not in features or not all(
            feature in features for feature in required
        ):
            return None
    elif memory in ins.EVEX_FORMS:
        evex, required = ins.EVEX_FORMS[memory]
        if not all(feature in features for feature in required):
            return None
        candidates = (evex,)
    else:
        candidates = (memory,)
    for evex in candidates:
        kinds = next(
            (pair for pair in _BROADCAST_KINDS if evex.name.endswith(pair[0])), None
        )
        if kinds is None:
            continue
        name = evex.name.removesuffix(kinds[0]) + kinds[1]
        form = getattr(ins, f"I_{name}", None)
        if not isinstance(form, MIOperationName):
            continue
        address = next(
            spec for spec in form.operands_results if isinstance(spec, AddressOperand)
        )
        if address.size == bits:
            return form
    return None


def fold_broadcast_loads(function: MIFunction) -> bool:
    """Read a broadcast from memory in its only reader, in its block, as an
    embedded broadcast: `vaddps (%rdi){1to4}, %xmm1, %xmm0` in place of a
    `vbroadcastss` and a `vaddps`. The reader may take its other operand
    from memory where it commutes. It takes the load's place in the state
    chain, which it may unless what else it reads depends on the load. A
    broadcast that several instructions read, or that placement hoisted out
    of the loop of its reader, stays in its register."""
    features = function_policy(function).features
    if X86Feature.FeatureAVX512 not in features:
        return False
    changed = False
    for block in function.blocks:
        for load in list(block.operations):
            if load.block is block and load.name in BROADCAST_LOADS:
                changed |= _fold_broadcast_load(load, features)
    return changed


def _fold_broadcast_load(load: Operation, features: X86Feature) -> bool:
    opcode = cast(MIOperationName, load.name)
    loaded = load.results[cast(WriteRegister, opcode.RES_dst).result_index]
    if len(loaded.uses) != 1:
        return False
    (use,) = loaded.uses
    if not isinstance(use, OpOperand):
        return False
    reader = use.owner
    if (
        reader.block is not load.block
        or sum(operand.value is loaded for operand in reader.operands) != 1
    ):
        return False
    address = getattr(load.properties, cast(AddressOperand, opcode.OP_src).name or "")
    if not isinstance(address, AddressProperties):
        return False
    others = [
        operand.value for operand in reader.operands if operand.value is not loaded
    ]
    if _depends_on(others, load):
        return False
    if _fold_into(load, reader, use.number, features):
        return True
    commutations = can_commute(reader)
    if commutations:
        swap = commutations[0]
    elif reader.name in _COMMUTATIVE or reader.name in _MASK_COMPARES:
        opcode = cast(MIOperationName, reader.name)
        kind = _CommuteMaskCompare if opcode in _MASK_COMPARES else CommutationInfo
        swap = kind(
            cast(ReadRegister, opcode.OP_src1).operand_index,
            cast(ReadRegister, opcode.OP_src2).operand_index,
        )
    else:
        return False
    if use.number not in (swap.index0, swap.index1):
        return False
    swap.commute(reader)
    other = swap.index1 if use.number == swap.index0 else swap.index0
    if _fold_into(load, reader, other, features):
        return True
    swap.commute(reader)
    return False


def _fold_into(
    load: Operation, reader: Operation, index: int, features: X86Feature
) -> bool:
    """Fold `load` into operand `index` of `reader`, if that has a broadcast
    form and reads the whole register."""
    opcode = reader.name
    if not isinstance(opcode, MIOperationName):
        return False
    spec = next(
        (
            spec
            for spec in opcode.operands_results
            if isinstance(spec, ReadRegister) and spec.operand_index == index
        ),
        None,
    )
    if spec is None or spec.name is None:
        return False
    entry = RELOAD_FOLDS.get((opcode, spec.name))
    if entry is None:
        return False
    memory, renames = entry
    load_opcode = cast(MIOperationName, load.name)
    form = broadcast_form(memory, BROADCAST_LOADS[load_opcode], features)
    read = operand_constraints(reader)[index]
    if (
        form is None
        or not isinstance(read, RegisterClassOperand)
        or read.subregister_index is not None
        or read.outer_class is not None
    ):
        return False
    state = load.operands[cast(ReadState, load_opcode.OP_state).operand_index].value
    replacement = fold_operand_from(reader, index, load, form, renames, state)
    if replacement is None:
        return False
    old_state = load.results[
        cast(AntiDependencyState, load_opcode.RES_state).result_index
    ]
    new_state = replacement.results[
        cast(AntiDependencyState, form.RES_state).result_index
    ]
    replace_uses_with(old_state, new_state)
    for operand in load.operands:
        operand.clear()
    invalidate_operation(load)
    return True


def _depends_on(values: list[Value], operation: Operation) -> bool:
    """Whether one of `values` is computed from a result of `operation` in
    its block, through data or state."""
    block = operation.block
    seen: set[Operation] = set()
    work = [value.owner for value in values]
    while work:
        owner = work.pop()
        if not isinstance(owner, Operation) or owner.block is not block:
            continue
        if owner is operation:
            return True
        if owner in seen:
            continue
        seen.add(owner)
        work.extend(operand.value.owner for operand in owner.operands)
    return False
