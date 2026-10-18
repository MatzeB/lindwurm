"""The plans of `plan_shuffle()` compute their masks: each plan runs on
labelled bytes with the semantics of the instructions selection emits for
its steps, for every mask of qword lanes and random masks of the others."""

from __future__ import annotations

import itertools
import random

from x86.isel.ymm_shuffle import (
    Halves,
    InLane,
    Permute,
    Plan,
    Source,
    cost,
    plan_shuffle,
)

type Bytes = list[object]

ZERO = "zero"


def _dwords(value: Bytes) -> list[Bytes]:
    return [value[i : i + 4] for i in range(0, 32, 4)]


def _join(dwords: list[Bytes]) -> Bytes:
    return [byte for dword in dwords for byte in dword]


def _pshufd(value: Bytes, immediate: int) -> Bytes:
    dwords = _dwords(value)
    return _join(
        [dwords[h * 4 + ((immediate >> (2 * k)) & 3)] for h in (0, 1) for k in range(4)]
    )


def _pshufb(value: Bytes, control: int) -> Bytes:
    result: Bytes = []
    for position in range(32):
        selector = control >> (8 * position) & 0xFF
        half = position // 16 * 16
        result.append(ZERO if selector & 0x80 else value[half + (selector & 15)])
    return result


def _run(plan: Plan, a: Bytes, b: Bytes) -> Bytes:
    if isinstance(plan, Source):
        return (a, b)[plan.index]
    if isinstance(plan, Halves):
        both = _run(plan.first, a, b) + _run(plan.second, a, b)
        result: Bytes = []
        for half in plan.halves:
            result += [ZERO] * 16 if half is None else both[half * 16 : half * 16 + 16]
        return result
    if isinstance(plan, Permute):
        source = _run(plan.source, a, b)
        size = plan.width // 8
        result = []
        for lane in plan.lanes:
            # An undefined lane may hold anything: lane 0 here.
            lane = 0 if lane is None else lane
            result += source[lane * size : lane * size + size]
        return result
    assert isinstance(plan, InLane)
    first, second = _run(plan.first, a, b), _run(plan.second, a, b)
    if plan.op == "pshufb":
        return _pshufb(first, plan.immediate)
    if plan.op == "pshufb_or":
        # An or: each byte is a zero in one of the two.
        x_bytes = _pshufb(first, plan.immediate)
        y_bytes = _pshufb(second, plan.extra[0])
        return [y if x == ZERO else x for x, y in zip(x_bytes, y_bytes, strict=True)]
    x, y = _dwords(first), _dwords(second)
    immediate = plan.immediate
    if plan.op == "shufpd":
        result = []
        for h in (0, 1):
            low = (immediate >> (2 * h)) & 1
            high = (immediate >> (2 * h + 1)) & 1
            result += first[h * 16 + low * 8 : h * 16 + low * 8 + 8]
            result += second[h * 16 + high * 8 : h * 16 + high * 8 + 8]
        return result
    if plan.op == "pshufd":
        return _pshufd(first, immediate)
    if plan.op == "shufps":
        picks = [(immediate >> (2 * k)) & 3 for k in range(4)]
        return _join(
            [(x, x, y, y)[k][h * 4 + picks[k]] for h in (0, 1) for k in range(4)]
        )
    if plan.op in ("punpckldq", "punpckhdq"):
        base = 0 if plan.op == "punpckldq" else 2
        return _join(
            [(x, y)[k % 2][h * 4 + base + k // 2] for h in (0, 1) for k in range(4)]
        )
    if plan.op == "palignr":
        result = []
        for h in (0, 1):
            joined = second[h * 16 : h * 16 + 16] + first[h * 16 : h * 16 + 16]
            result += joined[immediate : immediate + 16]
        return result
    if plan.op == "shuffled_blend":
        x = _dwords(_pshufd(first, plan.extra[0]))
        y = _dwords(_pshufd(second, plan.extra[1]))
    else:
        assert plan.op == "blend"
    return _join([(y if immediate >> k & 1 else x)[k] for k in range(8)])


def _check(mask: tuple[int | None, ...], width: int) -> Plan | None:
    a: Bytes = [("a", i) for i in range(32)]
    b: Bytes = [("b", i) for i in range(32)]
    plan = plan_shuffle(mask, width)
    if plan is None:
        return None
    result = _run(plan, a, b)
    size = width // 8
    for i, lane in enumerate(mask):
        if lane is None:
            continue
        expected = (a + b)[lane * size : lane * size + size]
        assert result[i * size : i * size + size] == expected, (mask, plan)
    return plan


def test_every_qword_mask() -> None:
    choices = [None, *range(8)]
    for mask in itertools.product(choices, repeat=4):
        plan = _check(mask, 64)
        # Two permutes and a blend take any shuffle of qwords.
        assert plan is not None and cost(plan) <= 3, mask


def test_random_dword_masks() -> None:
    generator = random.Random(1)  # noqa: S311
    for _ in range(3000):
        mask = tuple(
            None if generator.random() < 0.2 else generator.randrange(16)
            for _ in range(8)
        )
        plan = _check(mask, 32)
        assert plan is not None and cost(plan) <= 3, mask


def test_narrow_lanes_take_coarse_plans() -> None:
    generator = random.Random(2)  # noqa: S311
    for width in (8, 16):
        lanes = 256 // width
        for _ in range(500):
            # Qwords of the narrow lanes moved together, or nothing fits.
            qwords = [generator.randrange(8) for _ in range(4)]
            group = 64 // width
            mask = tuple(q * group + i for q in qwords for i in range(group))
            assert _check(mask, width) is not None
            scattered = tuple(generator.randrange(2 * lanes) for _ in range(lanes))
            _check(scattered, width)


def test_narrow_lanes_within_halves() -> None:
    """Byte and word lanes that stay in their half are one `vpshufb` from
    one input, three instructions from two."""
    generator = random.Random(3)  # noqa: S311
    for width in (8, 16):
        lanes = 256 // width
        half = lanes // 2
        for _ in range(500):
            sources = generator.sample((0, 1), generator.randrange(1, 3))
            mask = tuple(
                None
                if generator.random() < 0.1
                else generator.choice(sources) * lanes
                + i // half * half
                + generator.randrange(half)
                for i in range(lanes)
            )
            plan = _check(mask, width)
            used = {lane // lanes for lane in mask if lane is not None}
            assert plan is not None and cost(plan) <= len(used) * 2 - 1, mask


def test_known_plans() -> None:
    """The shapes of the loops this was written for, and what they cost."""
    cases = {
        # s128: even doubles of two vectors, vshufpd + vpermpd.
        ((0, 2, 4, 6), 64): 2,
        # loop_unroll: even dwords, vshufps + vpermq.
        ((0, 2, 4, 6, 8, 10, 12, 14), 32): 2,
        # s254: vperm2f128 + vshufpd.
        ((3, 4, 5, 6), 64): 2,
        # The same for dwords: vperm2i128 + vpalignr.
        ((7, 8, 9, 10, 11, 12, 13, 14), 32): 2,
        # s116: vpermpd.
        ((None, 0, 1, 2), 64): 1,
        # ReedSolomon: vpermd.
        ((7, 6, 5, 4, 3, 2, 1, 0), 32): 1,
        # vpshufd.
        ((1, 0, 3, 2, 5, 4, 7, 6), 32): 1,
        # vperm2i128.
        ((0, 1, 4, 5), 64): 1,
        # Bytes reversed in each half: vpshufb.
        (tuple(h * 16 + 15 - i for h in (0, 1) for i in range(16)), 8): 1,
        # Bytes reversed as a whole: vperm2i128 + vpshufb.
        (tuple(range(31, -1, -1)), 8): 2,
        # The words of each dword swapped: vpshufb.
        (tuple(i ^ 1 for i in range(16)), 16): 1,
    }
    for (mask, width), expected in cases.items():
        plan = _check(mask, width)
        assert plan is not None and cost(plan) == expected, (mask, plan)
