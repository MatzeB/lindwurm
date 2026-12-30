"""The MIR verifier asks `mir/verify_quick.py` first whether a piece of MIR is
certainly right. These tests damage real MIR after every pass and compare its
errors with those of the checks alone: a check without its question, or a
question that lets too much pass, makes them differ."""

from __future__ import annotations

import copy
import random
from collections import Counter
from collections.abc import Callable
from io import StringIO
from pathlib import Path

import pytest

import mir.verify
import mir.verify_registers
import passes.driver
from ir.ir import (
    INVALID_BLOCK,
    INVALID_VALUE,
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
)
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterResult,
    MIOperationProperties,
    RegisterClassResult,
)
from mir.registers import Register
from mir.verify import MIVerifyContext, check_function
from passes.driver import cg_function
from x86.available_registers import missing_register_units
from x86.driver import context as x86_context
from x86.gen import registers
from x86.policy import function_policy
from x86.regalloc import UNSPILLABLE_REGISTERS

TESTS = Path(__file__).parents[1]
REGISTERS = [value for value in vars(registers).values() if isinstance(value, Register)]
QUESTIONS = (
    (mir.verify, "operation_holds"),
    (mir.verify, "edges_hold"),
    (mir.verify, "branch_holds"),
    (mir.verify, "uses_hold"),
    (mir.verify, "says_nothing"),
    (mir.verify_registers, "lifetimes_hold"),
)

type Undo = Callable[[], None]
type Damage = Callable[[MIFunction, random.Random], Undo | None]


def _unsure(*_args: object) -> bool:
    return False


def _errors(function: MIFunction) -> tuple[bool, tuple[str, ...]]:
    """Whether the verifier came to its end, which some damage prevents, and
    its errors, an exception last."""
    # A value gets its name when it is first printed: start from the same.
    names = copy.copy(function.value_names), copy.copy(function.numbered_values)
    context = MIVerifyContext(unspillable=UNSPILLABLE_REGISTERS)
    if function.policy is not None:
        features = function_policy(function).features
        context.unavailable = missing_register_units(features)
    finished = True
    try:
        check_function(context, function)
    except Exception as error:
        finished = False
        context.errors.append(f"{type(error).__name__}: {error}")
    function.value_names, function.numbered_values = names
    return finished, tuple(context.errors)


def _assign(target: object, field: str, value: object) -> Undo:
    old = getattr(target, field)
    setattr(target, field, value)
    return lambda: setattr(target, field, old)


def _change(items: list, change: Callable[[list], object]) -> Undo:
    old = list(items)
    change(items)

    def undo() -> None:
        items[:] = old

    return undo


def _operations(function: MIFunction) -> list[Operation]:
    return [op for block in function.blocks for op in block.operations]


def _operand(function: MIFunction, rng: random.Random) -> OpOperand | BlockEdgeOperand:
    operands: list[OpOperand | BlockEdgeOperand] = [
        x for op in _operations(function) for x in op.operands
    ]
    return rng.choice(
        operands + [x for edge in _edges(function) for x in edge.operands]
    )


def _edges(function: MIFunction) -> list[BlockEdge]:
    return [edge for block in function.blocks for edge in block.outs]


def _values(function: MIFunction) -> list[Value]:
    values = [value for op in _operations(function) for value in op.results]
    return values + [value for block in function.blocks for value in block.arguments]


def _block(function: MIFunction, rng: random.Random) -> Block:
    return rng.choice([block for block in function.blocks if block.operations])


def _read_another_value(function: MIFunction, rng: random.Random) -> Undo:
    operand, value = _operand(function, rng), rng.choice(_values(function))
    old = operand.value
    uses, old_uses = list(value.uses), list(old.uses)
    operand.set(value)

    def undo() -> None:
        operand.value = old
        value.uses[:] = uses
        old.uses[:] = old_uses

    return undo


def _break_operand(function: MIFunction, rng: random.Random) -> Undo:
    operand = _operand(function, rng)
    field, value = rng.choice(
        [
            ("value", INVALID_VALUE),
            ("value", rng.choice(_values(function))),
            ("number", operand.number + 1),
            ("owner", _operand(function, rng).owner),
        ]
    )
    return _assign(operand, field, value)


def _break_value(function: MIFunction, rng: random.Random) -> Undo:
    value, other = rng.choice(_values(function)), rng.choice(_values(function))
    field, replacement = rng.choice(
        [("number", value.number + 1), ("owner", other.owner), ("type", other.type)]
    )
    return _assign(value, field, replacement)


def _drop_use(function: MIFunction, rng: random.Random) -> Undo:
    value = rng.choice([value for value in _values(function) if value.uses])
    return _change(value.uses, lambda uses: uses.pop(rng.randrange(len(uses))))


def _change_register(function: MIFunction, rng: random.Random) -> Undo | None:
    typ = rng.choice(_values(function)).type
    if isinstance(typ, RegisterClassResult):
        register = rng.choice([None, *typ.register_class, rng.choice(REGISTERS)])
        return _assign(typ, "_register", register)
    if isinstance(typ, FixedRegisterResult):
        return _assign(typ, "register", rng.choice(REGISTERS))
    return None


def _remove_operation(function: MIFunction, rng: random.Random) -> Undo:
    operations = _block(function, rng).operations
    return _change(operations, lambda ops: ops.pop(rng.randrange(len(ops))))


def _move_operation(function: MIFunction, rng: random.Random) -> Undo:
    operations = _block(function, rng).operations
    return _change(operations, rng.shuffle)


def _break_operation(function: MIFunction, rng: random.Random) -> Undo:
    operations = _operations(function)
    operation, other = rng.choice(operations), rng.choice(operations)
    field, value = rng.choice(
        [
            ("name", other.name),
            ("properties", other.properties),
            ("block", other.block),
            ("block", INVALID_BLOCK),
        ]
    )
    return _assign(operation, field, value)


def _change_constraints(function: MIFunction, rng: random.Random) -> Undo | None:
    lists = [
        op.properties.operand_constraints
        for op in _operations(function)
        if isinstance(op.properties, MIOperationProperties)
        and op.properties.operand_constraints
    ]
    if not lists:
        return None
    constraint = rng.choice(rng.choice(lists))
    return _change(
        rng.choice(lists),
        rng.choice(
            [
                lambda items: items.pop(),
                lambda items: items.__setitem__(rng.randrange(len(items)), constraint),
            ]
        ),
    )


def _change_operands(function: MIFunction, rng: random.Random) -> Undo:
    operation = rng.choice(_operations(function))
    items = rng.choice([operation.operands, operation.results])
    return _change(
        items, rng.choice([list.reverse, lambda items: items and items.pop()])
    )


def _change_edge(function: MIFunction, rng: random.Random) -> Undo | None:
    edges = _edges(function)
    if not edges:
        return None
    edge = rng.choice(edges)
    block = rng.choice(function.blocks)
    return rng.choice(
        [
            lambda: _assign(edge, "dest", block),
            lambda: _assign(edge, "source", block),
            lambda: _change(edge.source.outs, lambda outs: outs.append(edge)),
            lambda: _change(edge.dest.ins, lambda ins: ins.remove(edge)),
            lambda: _change(edge.operands, lambda items: items and items.pop()),
        ]
    )()


def _list_twice(function: MIFunction, rng: random.Random) -> Undo:
    operation = rng.choice(_operations(function))
    return _change(
        operation.block.operations,
        lambda items: items.insert(rng.randrange(len(items)), operation),
    )


DAMAGES: tuple[Damage, ...] = (
    _break_operand,
    _break_operation,
    _break_value,
    _change_constraints,
    _change_edge,
    _change_operands,
    _change_register,
    _drop_use,
    _list_twice,
    _move_operation,
    _read_another_value,
    _remove_operation,
)


@pytest.mark.parametrize(
    "path",
    [
        "x86/regalloc/spill.ll",
        "x86/calls/invoke.ll",
        "x86/conditions/indirectbr.ll",
        "x86/memory/copy_after_stores.ll",
    ],
)
def test_same_errors_as_the_checks_alone(
    path: str, monkeypatch: pytest.MonkeyPatch
) -> None:
    rng = random.Random(0)  # noqa: S311
    found: Counter[Damage] = Counter()

    def compare(
        _context: MIVerifyContext, function: MIFunction, **_options: object
    ) -> None:
        assert _errors(function) == (True, ())
        for damage in DAMAGES * 6:
            undo = damage(function, rng)
            if undo is None:
                continue
            _, quick = _errors(function)
            with monkeypatch.context() as patch:
                for module, question in QUESTIONS:
                    patch.setattr(module, question, _unsure)
                finished, checked = _errors(function)
            undo()
            where = f"{damage} in {function.name}"
            if finished:
                assert quick == checked, where
            else:
                # The checks stumble over the damage at the first place that
                # meets it, where a question may pass; it is found later.
                assert quick, where
            found[damage] += bool(checked)

    monkeypatch.setattr(passes.driver, "check_function", compare)
    module = parse(StringIO((TESTS / path).read_text()))
    assert module is not None
    for function in module.functions:
        if function.basic_blocks:
            cg_function(x86_context(StringIO(), {}), function, 0)
    assert all(found[damage] for damage in DAMAGES)


def test_right_mir_needs_no_check(monkeypatch: pytest.MonkeyPatch) -> None:
    """Ordinary code gets its answer from the questions: the checks of
    operations and edges would otherwise make verification slow unnoticed."""
    asked: Counter[str] = Counter()
    unsure: Counter[str] = Counter()
    for module, question in QUESTIONS:
        ask = getattr(module, question)

        def count(
            *args: object,
            ask: Callable[..., bool] = ask,
            question: str = question,
        ) -> bool:
            answer = ask(*args)
            asked[question] += 1
            unsure[question] += not answer
            return answer

        monkeypatch.setattr(module, question, count)
    source = (TESTS / "x86/regalloc/spill.ll").read_text()
    module = parse(StringIO(source))
    assert module is not None
    for function in module.functions:
        if function.basic_blocks:
            cg_function(x86_context(StringIO(), {}), function, 0)
    for question in ("operation_holds", "edges_hold", "uses_hold", "lifetimes_hold"):
        assert asked[question] > 0
        assert unsure[question] <= asked[question] / 5, question
