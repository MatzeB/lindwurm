from __future__ import annotations

from dataclasses import dataclass

import pytest

from ir.ir import TERMINATOR, Block, Operation, OperationName, Type
from llvm_ir.types import FunctionType as LLVMFunctionType
from llvm_ir.types import typ_void as llvm_typ_void
from mir.mifunction import MIFunction
from mir.mioperation import MI_CLOBBERS, FixedRegisterResult
from mir.registers import Register
from scheduler.schedule import schedule_function
from x86.calling_convention import decide_calling_conv
from x86.gen.registers import R_EFLAGS

FLAG = Register("FLAGS", 1, "flags", {})
FLAG_ALIAS = Register("FLAGS_ALIAS", 1, "flags_alias", {})
UNSPILLABLE = frozenset({FLAG})


@dataclass(slots=True)
class ClobberProperties:
    clobbers: int


def _block() -> Block:
    function = MIFunction(container=None)
    block = Block(parent=function)
    function.blocks.append(block)
    return block


def _operation(block: Block, name: str) -> Operation:
    return Operation(OperationName(name), block)


def _names(block: Block) -> list[str]:
    return [operation.name.name for operation in block.operations]


def _schedule(block: Block) -> None:
    """Schedule the function of `block`, as the pipeline does."""
    function = block.parent
    assert isinstance(function, MIFunction)
    schedule_function(function, UNSPILLABLE)


def test_non_clobbering_instructions_may_remain_in_live_range() -> None:
    block = _block()
    definition = _operation(block, "definition")
    flags = definition.add_result(FixedRegisterResult(FLAG))
    data = definition.add_result(Type())

    use = _operation(block, "use")
    use.add_operand(flags)

    neutral = _operation(block, "neutral")
    neutral.add_operand(data)

    block.operations[:] = [definition, neutral, use]
    _schedule(block)

    assert _names(block) == ["definition", "neutral", "use"]


def test_dependent_clobber_moves_after_flag_use() -> None:
    block = _block()
    definition = _operation(block, "definition")
    flags = definition.add_result(FixedRegisterResult(FLAG))
    data = definition.add_result(Type())

    use = _operation(block, "use")
    use.add_operand(flags)

    clobber = _operation(block, "clobber")
    clobber.add_operand(data)
    clobber.add_result(FixedRegisterResult(FLAG))

    block.operations[:] = [definition, clobber, use]
    _schedule(block)

    assert _names(block) == ["definition", "use", "clobber"]


def test_implicit_clobber_moves_after_flag_use() -> None:
    block = _block()
    definition = _operation(block, "definition")
    flags = definition.add_result(FixedRegisterResult(FLAG))
    data = definition.add_result(Type())

    use = _operation(block, "use")
    use.add_operand(flags)

    clobber_name = OperationName("clobber")
    clobber_name.traits.add(MI_CLOBBERS)
    clobber = Operation(clobber_name, block, ClobberProperties(FLAG.register_units))
    clobber.add_operand(data)

    block.operations[:] = [definition, clobber, use]
    _schedule(block)

    assert _names(block) == ["definition", "use", "clobber"]


def test_register_unit_alias_counts_as_clobber() -> None:
    block = _block()
    definition = _operation(block, "definition")
    flags = definition.add_result(FixedRegisterResult(FLAG))
    data = definition.add_result(Type())

    use = _operation(block, "use")
    use.add_operand(flags)

    clobber = _operation(block, "alias_clobber")
    clobber.add_operand(data)
    clobber.add_result(FixedRegisterResult(FLAG_ALIAS))

    block.operations[:] = [definition, clobber, use]
    _schedule(block)

    assert _names(block) == ["definition", "use", "alias_clobber"]


def test_flag_lifetime_extends_through_every_use() -> None:
    block = _block()
    definition = _operation(block, "definition")
    flags = definition.add_result(FixedRegisterResult(FLAG))
    data = definition.add_result(Type())

    use1 = _operation(block, "use1")
    use1.add_operand(flags)
    use1_result = use1.add_result(Type())

    use2 = _operation(block, "use2")
    use2.add_operand(flags)
    use2.add_operand(use1_result)

    clobber = _operation(block, "clobber")
    clobber.add_operand(data)
    clobber.add_result(FixedRegisterResult(FLAG))

    block.operations[:] = [definition, use1, clobber, use2]
    _schedule(block)

    assert _names(block) == ["definition", "use1", "use2", "clobber"]


def test_flag_use_moves_before_dependent_flag_definition() -> None:
    block = _block()
    definition1 = _operation(block, "definition1")
    flags1 = definition1.add_result(FixedRegisterResult(FLAG))
    data1 = definition1.add_result(Type())

    definition2 = _operation(block, "definition2")
    definition2.add_operand(data1)
    flags2 = definition2.add_result(FixedRegisterResult(FLAG))

    use2 = _operation(block, "use2")
    use2.add_operand(flags2)

    use1 = _operation(block, "use1")
    use1.add_operand(flags1)

    block.operations[:] = [definition1, definition2, use2, use1]
    _schedule(block)

    assert _names(block) == ["definition1", "use1", "definition2", "use2"]


def test_flag_use_may_redefine_register() -> None:
    block = _block()
    definition = _operation(block, "definition")
    flags1 = definition.add_result(FixedRegisterResult(FLAG))

    use_and_definition = _operation(block, "use_and_definition")
    use_and_definition.add_operand(flags1)
    flags2 = use_and_definition.add_result(FixedRegisterResult(FLAG))

    use = _operation(block, "use")
    use.add_operand(flags2)

    block.operations[:] = [definition, use_and_definition, use]
    _schedule(block)

    assert _names(block) == ["definition", "use_and_definition", "use"]


def test_unschedulable_overlap_is_rejected() -> None:
    block = _block()
    definition = _operation(block, "definition")
    flags = definition.add_result(FixedRegisterResult(FLAG))
    data = definition.add_result(Type())

    clobber = _operation(block, "clobber")
    clobber.add_operand(data)
    clobber.add_result(FixedRegisterResult(FLAG))
    clobber_data = clobber.add_result(Type())

    use = _operation(block, "use")
    use.add_operand(flags)
    use.add_operand(clobber_data)

    block.operations[:] = [definition, clobber, use]

    with pytest.raises(Exception, match="clobber"):
        _schedule(block)


def test_unrepeatable_cross_block_flag_use_is_rejected() -> None:
    function = MIFunction(container=None)
    definition_block = Block(parent=function)
    use_block = Block(parent=function)
    function.blocks.extend((definition_block, use_block))

    definition = _operation(definition_block, "definition")
    flags = definition.add_result(FixedRegisterResult(FLAG))
    definition_block.operations.append(definition)

    use = _operation(use_block, "use")
    use.add_operand(flags)
    use_block.operations.append(use)

    # The repair restores flags read in another block at that block's
    # start; these stub operations cannot be repeated.
    with pytest.raises(Exception, match="cannot restore definition for use"):
        schedule_function(function, UNSPILLABLE)


def test_calls_clobber_eflags() -> None:
    function_type = LLVMFunctionType(llvm_typ_void, (), False)
    calling_convention = decide_calling_conv(function_type, for_call=True)

    assert calling_convention.clobbers & R_EFLAGS.register_units


def _terminator(block: Block, name: str) -> Operation:
    operation_name = OperationName(name)
    operation_name.traits.add(TERMINATOR)
    return Operation(operation_name, block)


def test_operand_needing_more_registers_goes_first() -> None:
    block = _block()
    leaf = _operation(block, "leaf")
    leaf_value = leaf.add_result(Type())
    left = _operation(block, "left")
    left_value = left.add_result(Type())
    right = _operation(block, "right")
    right_value = right.add_result(Type())
    combine = _operation(block, "combine")
    combine.add_operand(left_value)
    combine.add_operand(right_value)
    combined = combine.add_result(Type())
    user = _operation(block, "user")
    user.add_operand(leaf_value)
    user.add_operand(combined)
    user.add_result(Type())

    block.operations[:] = [leaf, left, right, combine, user]
    _schedule(block)

    # `combine` needs two registers, `leaf` one: computed first, `combine`
    # leaves one value waiting instead of two.
    assert _names(block) == ["left", "right", "combine", "leaf", "user"]


def test_flag_definition_goes_right_before_its_reader() -> None:
    block = _block()
    compare = _operation(block, "compare")
    flags = compare.add_result(FixedRegisterResult(FLAG))
    define = _operation(block, "define")
    value = define.add_result(Type())
    select = _operation(block, "select")
    select.add_operand(flags)
    select.add_operand(value)
    select.add_result(Type())

    block.operations[:] = [compare, define, select]
    _schedule(block)

    assert _names(block) == ["define", "compare", "select"]


def test_old_value_is_read_before_the_next_one_is_computed() -> None:
    function = MIFunction(container=None)
    loop = Block(parent=function)
    exit_block = Block(parent=function)
    function.blocks.extend((loop, exit_block))
    counter = loop.add_argument(Type())
    exit_block.add_argument(Type())

    increment = _operation(loop, "increment")
    increment.add_operand(counter)
    next_counter = increment.add_result(Type())
    check = _operation(loop, "check")
    check.add_operand(counter)
    checked = check.add_result(Type())
    branch = _terminator(loop, "branch")
    branch.add_operand(checked)
    loop.add_successor(loop, (next_counter,))
    loop.add_successor(exit_block, (checked,))

    loop.operations[:] = [increment, check, branch]
    _schedule(loop)

    # With `increment` first, the old and the next counter would both be live
    # across `check`, and the back edge would need a copy.
    assert _names(loop) == ["check", "increment", "branch"]


def test_old_value_reader_depending_on_the_next_value_keeps_its_place() -> None:
    function = MIFunction(container=None)
    loop = Block(parent=function)
    function.blocks.append(loop)
    counter = loop.add_argument(Type())

    increment = _operation(loop, "increment")
    increment.add_operand(counter)
    next_counter = increment.add_result(Type())
    check = _operation(loop, "check")
    check.add_operand(counter)
    check.add_operand(next_counter)
    checked = check.add_result(Type())
    branch = _terminator(loop, "branch")
    branch.add_operand(checked)
    loop.add_successor(loop, (next_counter,))

    loop.operations[:] = [check, increment, branch]
    _schedule(loop)

    assert _names(loop) == ["increment", "check", "branch"]


def test_old_value_is_read_first_through_a_split_edge() -> None:
    function = MIFunction(container=None)
    loop = Block(parent=function)
    back_edge = Block(parent=function)
    exit_block = Block(parent=function)
    function.blocks.extend((loop, back_edge, exit_block))
    counter = loop.add_argument(Type())
    exit_block.add_argument(Type())

    increment = _operation(loop, "increment")
    increment.add_operand(counter)
    next_counter = increment.add_result(Type())
    check = _operation(loop, "check")
    check.add_operand(counter)
    checked = check.add_result(Type())
    branch = _terminator(loop, "branch")
    branch.add_operand(checked)
    loop.add_successor(back_edge)
    loop.add_successor(exit_block, (checked,))
    _terminator(back_edge, "jump")
    back_edge.add_successor(loop, (next_counter,))

    loop.operations[:] = [increment, check, branch]
    _schedule(loop)

    assert _names(loop) == ["check", "increment", "branch"]
