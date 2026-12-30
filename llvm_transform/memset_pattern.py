"""Lower llvm.experimental.memset.pattern to a counted loop before LSR.

The length counts elements. Skip the loop on zero and advance the pointer
by the allocation size each iteration. Leave unsupported shapes to the
target's ordinary intrinsic refusal.
"""

from __future__ import annotations

from math import gcd

from analysis.branch_probability import (
    LBH_NONTAKEN_WEIGHT,
    LBH_TAKEN_WEIGHT,
    ZH_NONTAKEN_WEIGHT,
    ZH_TAKEN_WEIGHT,
)
from llvm_analysis.branch_probability import function_entry_count
from llvm_ir.basic_block import BasicBlock
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.instructions import Br, Call, ICmp, Phi, Predicate, PtrAdd, Store, Sub
from llvm_ir.metadata import MDString, MDTuple, ValueAsMetadata
from llvm_ir.metadata_kinds import MD_PROF
from llvm_ir.names import Namer
from llvm_ir.transform import erase_instruction, set_operand, split_after
from llvm_ir.types import IntegerType, PointerType, typ_void


def _weights(function: Function, branch: Br, taken: int, other: int) -> None:
    constants = function.parent.constants
    weights = [
        ValueAsMetadata(constants.integer(IntegerType(32), weight))
        for weight in (taken, other)
    ]
    branch.metadata.append(
        (MD_PROF, MDTuple(operands=[MDString(b"branch_weights"), *weights]))
    )


def _expand(function: Function, call: Call, namer: Namer) -> bool:
    if call.bundles or call.num_arguments != 4 or call.type != typ_void:
        return False
    dest, pattern, count, volatile = call.arguments
    word = IntegerType(64)
    element = pattern.type
    if (
        dest.type != PointerType(0)
        or count.type != word
        or not isinstance(volatile, ConstantInt)
        or not (
            element == PointerType(0)
            or (isinstance(element, IntegerType) and element.bits in (8, 16, 32, 64))
        )
    ):
        return False
    if isinstance(count, ConstantInt) and count.value == 0:
        erase_instruction(call)
        return True
    module = function.parent
    stride = module.data_layout.alloc_size(element)
    align = 1
    if call.argument_attributes:
        for attr in call.argument_attributes[0]:
            if attr.name == "align" and isinstance(attr.argument, int):
                align = gcd(attr.argument, stride)
    block = call.parent
    rest = split_after(function, call, namer, "end")
    erase_instruction(block.instructions[-1])
    erase_instruction(call)
    loop = BasicBlock()
    loop._parent = function
    loop.name = namer("pattern")
    function.basic_blocks.insert(function.basic_blocks.index(rest), loop)

    zero = module.constants.integer(word, 0)
    profiled = function_entry_count(function.metadata) is not None
    if isinstance(count, ConstantInt):
        block.instructions.append(Br(block, (loop,)))
    else:
        empty = ICmp(block, Predicate.EQ, count, zero)
        empty.name = namer("empty")
        enter = Br(block, (empty, rest, loop))
        block.instructions.extend((empty, enter))
        if profiled:
            _weights(function, enter, ZH_NONTAKEN_WEIGHT, ZH_TAKEN_WEIGHT)

    pointer = Phi(loop, dest.type, (dest, block, dest, loop))
    pointer.name = namer("dst")
    left = Phi(loop, word, (count, block, count, loop))
    left.name = namer("left")
    store = Store(loop, pattern, pointer, align)
    store.volatile = bool(volatile.value)
    following = PtrAdd(loop, pointer, module.constants.integer(word, stride))
    following.name = namer("next")
    remaining = Sub(loop, word, left, module.constants.integer(word, 1))
    remaining.name = namer("remaining")
    set_operand(pointer, 2, following)
    set_operand(left, 2, remaining)
    again = ICmp(loop, Predicate.NE, remaining, zero)
    again.name = namer("again")
    repeat = Br(loop, (again, loop, rest))
    loop.instructions.extend(
        (pointer, left, store, following, remaining, again, repeat)
    )
    if profiled:
        # The intrinsic has no edge counts. Use the ordinary static priors.
        _weights(function, repeat, LBH_TAKEN_WEIGHT, LBH_NONTAKEN_WEIGHT)
    return True


def expand_memset_pattern(function: Function) -> bool:
    """Expand ordinary integer and pointer fills in this function."""
    calls = [
        inst
        for block in function.basic_blocks
        for inst in block.instructions
        if isinstance(inst, Call)
        and isinstance(target := inst.operands[Call.OP_target], Function)
        and target.name
        and target.name.startswith("llvm.experimental.memset.pattern.p0.")
    ]
    if not calls:
        return False
    namer = Namer(function)
    changed = False
    for call in calls:
        changed |= _expand(function, call, namer)
    return changed
