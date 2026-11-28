"""The x86 analysis of facts about what a register holds above a value."""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Block, Operation, OperationName, Value
from isel.abi_extensions import ExtensionKind
from mir.mifunction import MIFunction
from mir.mistate import type_state
from x86.extension_analysis import (
    Extension,
    Extensions,
    KnownExtensions,
    implies_all,
    meet,
)

ZERO = ExtensionKind.ZERO
SIGN = ExtensionKind.SIGN


def test_implication() -> None:
    zero8 = Extension(8, ZERO)
    assert zero8.implies(8, ZERO, 64)
    assert zero8.implies(16, ZERO, 32)
    assert not zero8.implies(4, ZERO, 64)
    # Zero from 8 bits is sign from 9 on, not from 8.
    assert zero8.implies(9, SIGN, 64)
    assert not zero8.implies(8, SIGN, 64)
    sign8 = Extension(8, SIGN, 32)
    assert sign8.implies(16, SIGN, 32)
    assert not sign8.implies(8, SIGN, 64)
    assert not sign8.implies(8, ZERO, 32)


def test_meet() -> None:
    assert meet((Extension(8, ZERO),), (Extension(16, ZERO),)) == (Extension(16, ZERO),)
    # Zero from 8 and sign from 4 are both sign from 9.
    assert meet((Extension(8, ZERO),), (Extension(4, SIGN),)) == (Extension(9, SIGN),)
    assert meet((Extension(8, ZERO),), ()) == ()
    assert meet((Extension(8, ZERO, 32),), (Extension(8, ZERO),)) == (
        Extension(8, ZERO, 32),
    )


def test_implies_all() -> None:
    facts = (Extension(8, SIGN, 32), Extension(32, ZERO))
    assert implies_all(facts, (Extension(16, SIGN, 32), Extension(32, ZERO)))
    assert not implies_all(facts, (Extension(8, SIGN),))


DEFINE = OperationName("define")


@dataclass(slots=True)
class _ExtensionProperties:
    facts: Extensions


def _rule(result: Value, _known: KnownExtensions) -> Extensions:
    assert isinstance(result.owner, Operation)
    return result.owner.props(_ExtensionProperties).facts


def test_block_arguments_meet_their_edges_and_follow_anchored_cycles() -> None:
    function = MIFunction(container=None)
    entry, loop, exit_block = (Block(parent=function) for _ in range(3))
    function.blocks.extend((entry, loop, exit_block))
    narrow = Operation(DEFINE, entry, _ExtensionProperties((Extension(8, ZERO),)))
    entry.operations.append(narrow)
    narrow_value = narrow.add_result(type_state)
    wide = Operation(DEFINE, loop, _ExtensionProperties((Extension(16, ZERO),)))
    loop.operations.append(wide)
    wide_value = wide.add_result(type_state)
    argument = loop.add_argument(type_state)
    entry.add_successor(loop, [narrow_value])
    loop.add_successor(loop, [wide_value])
    known = KnownExtensions(_rule)
    assert known.facts(argument) == (Extension(16, ZERO),)
    assert known.is_extended(argument, 16, ZERO, 64)
    assert not known.is_extended(argument, 8, ZERO, 64)

    # Carrying a value unchanged preserves its entering definition's facts.
    function = MIFunction(container=None)
    entry, loop = Block(parent=function), Block(parent=function)
    function.blocks.extend((entry, loop))
    start = Operation(DEFINE, entry, _ExtensionProperties((Extension(8, ZERO),)))
    entry.operations.append(start)
    start_value = start.add_result(type_state)
    carried = loop.add_argument(type_state)
    entry.add_successor(loop, [start_value])
    loop.add_successor(loop, [carried])
    assert KnownExtensions(_rule).facts(carried) == ()
    assert KnownExtensions(_rule, infer_argument_cycles=True).facts(carried) == (
        Extension(8, ZERO),
    )


def test_mutually_carried_arguments_meet_all_entering_definitions() -> None:
    function = MIFunction(container=None)
    entry, first, second = (Block(parent=function) for _ in range(3))
    function.blocks.extend((entry, first, second))
    narrow = Operation(DEFINE, entry, _ExtensionProperties((Extension(8, ZERO),)))
    wide = Operation(DEFINE, entry, _ExtensionProperties((Extension(16, ZERO),)))
    entry.operations.extend((narrow, wide))
    a, b = first.add_argument(type_state), second.add_argument(type_state)
    entry.add_successor(first, [narrow.add_result(type_state)])
    entry.add_successor(second, [wide.add_result(type_state)])
    first.add_successor(second, [a])
    second.add_successor(first, [b])
    for order in ((a, b), (b, a)):
        known = KnownExtensions(_rule, infer_argument_cycles=True)
        assert known.facts(order[0]) == (Extension(16, ZERO),)
        assert known.facts(order[1]) == (Extension(16, ZERO),)


def test_unseeded_component_cannot_borrow_another_inputs_facts() -> None:
    function = MIFunction(container=None)
    entry, loop, join = (Block(parent=function) for _ in range(3))
    function.blocks.extend((entry, loop, join))
    seed = Operation(DEFINE, entry, _ExtensionProperties((Extension(8, ZERO),)))
    entry.operations.append(seed)
    carried, merged = loop.add_argument(type_state), join.add_argument(type_state)
    loop.add_successor(loop, [carried])
    loop.add_successor(join, [carried])
    entry.add_successor(join, [seed.add_result(type_state)])
    for order in ((carried, merged), (merged, carried)):
        known = KnownExtensions(_rule, infer_argument_cycles=True)
        assert known.facts(order[0]) == ()
        assert known.facts(order[1]) == ()


def test_carried_argument_does_not_extend_unknown_entry_bits() -> None:
    function = MIFunction(container=None)
    entry, loop = Block(parent=function), Block(parent=function)
    function.blocks.extend((entry, loop))
    unknown, carried = entry.add_argument(type_state), loop.add_argument(type_state)
    entry.add_successor(loop, [unknown])
    loop.add_successor(loop, [carried])
    assert KnownExtensions(_rule, infer_argument_cycles=True).facts(carried) == ()


def test_block_argument_inference_can_wait_for_complete_cfg() -> None:
    function = MIFunction(container=None)
    entry, loop = Block(parent=function), Block(parent=function)
    function.blocks.extend((entry, loop))
    start = Operation(DEFINE, entry, _ExtensionProperties((Extension(8, ZERO),)))
    entry.operations.append(start)
    argument = loop.add_argument(type_state)
    entry.add_successor(loop, [start.add_result(type_state)])

    selection = KnownExtensions(
        _rule, infer_block_arguments=False, infer_argument_cycles=True
    )
    assert selection.facts(argument) == ()

    # The backedge is not there yet, rather than an edge with unset operands.
    update = Operation(DEFINE, loop, _ExtensionProperties((Extension(16, ZERO),)))
    loop.operations.append(update)
    loop.add_successor(loop, [update.add_result(type_state)])
    assert selection.facts(argument) == ()
    # A new analysis after CFG construction can safely meet both inputs.
    assert KnownExtensions(_rule).facts(argument) == (Extension(16, ZERO),)
