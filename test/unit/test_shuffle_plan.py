"""The plans of `plan_shuffle()` compute their masks: each plan runs on
labelled bytes with the semantics of the instructions selection emits for
its steps, for every mask of qword lanes and random masks of the others, in
registers of every width and with the features of several targets."""

from __future__ import annotations

import itertools
import random
from collections.abc import Iterator

import pytest

from x86.gen.features import X86Feature
from x86.isel.shuffle_plan import (
    Halves,
    Permute,
    Plan,
    Source,
    Splat,
    Step,
    Table,
    cost,
    plan_shuffle,
)

type Bytes = list[object]
type Mask = tuple[int | None, ...]

ZERO = "zero"

SSE2 = X86Feature.FeatureSSE2
SSSE3 = SSE2 | X86Feature.FeatureSSSE3
SSE41 = SSSE3 | X86Feature.FeatureSSE41
AVX2 = SSE41 | X86Feature.FeatureAVX | X86Feature.FeatureAVX2
AVX512F = AVX2 | X86Feature.FeatureAVX512
SKX = AVX512F | X86Feature.FeatureVLX | X86Feature.FeatureBWI
VBMI = SKX | X86Feature.FeatureVBMI

# Register bits and features.
TARGETS = [
    *((128, features) for features in (SSE2, SSSE3, SSE41, AVX2, SKX, VBMI)),
    *((256, features) for features in (AVX2, AVX512F, SKX, VBMI)),
    *((512, features) for features in (AVX512F, SKX, VBMI)),
]


def _split(value: Bytes, size: int) -> list[Bytes]:
    return [value[i : i + size] for i in range(0, len(value), size)]


def _join(parts: list[Bytes]) -> Bytes:
    return [byte for part in parts for byte in part]


def _pick(value: Bytes, size: int, lanes: Mask) -> Bytes:
    """The lanes of `size` bytes `lanes` names, lane 0 for an undefined one,
    which may hold anything."""
    parts = _split(value, size)
    return _join([parts[lane or 0] for lane in lanes])


def _pshufb(value: Bytes, control: int) -> Bytes:
    result: Bytes = []
    for position in range(len(value)):
        selector = control >> (8 * position) & 0xFF
        part = position // 16 * 16
        result.append(ZERO if selector & 0x80 else value[part + (selector & 15)])
    return result


def _in_part(op: str, x: Bytes, y: Bytes, immediate: int) -> Bytes:
    """`op` of 128 bits of each register."""
    picks = [(immediate >> (2 * k)) & 3 for k in range(4)]
    if op == "pshufd":
        return _pick(x, 4, tuple(picks))
    if op == "shufps":
        return _pick(x, 4, tuple(picks[:2])) + _pick(y, 4, tuple(picks[2:]))
    if op == "pshuflw":
        return _pick(x[:8], 2, tuple(picks)) + x[8:]
    if op == "pshufhw":
        return x[:8] + _pick(x[8:], 2, tuple(picks))
    if op == "palignr":
        return (y + x)[immediate : immediate + 16]
    if op == "pblendw":
        words = zip(_split(x, 2), _split(y, 2), strict=True)
        return _join([b if immediate >> k & 1 else a for k, (a, b) in enumerate(words)])
    if op == "insertps":
        dwords = _split(x, 4)
        dwords[immediate >> 4 & 3] = _split(y, 4)[immediate >> 6]
        return _join(dwords)
    size = {"bw": 1, "wd": 2, "dq": 4, "qdq": 8}[op[len("punpckl") :]]
    start = 0 if op.startswith("punpckl") else 8
    pairs = zip(
        _split(x[start : start + 8], size),
        _split(y[start : start + 8], size),
        strict=True,
    )
    return _join([lane for pair in pairs for lane in pair])


def _run(plan: Plan, a: Bytes, b: Bytes) -> Bytes:
    if isinstance(plan, Source):
        return (a, b)[plan.index]
    if isinstance(plan, Halves):
        both = _split(_run(plan.first, a, b) + _run(plan.second, a, b), 16)
        return _join([[ZERO] * 16 if h is None else both[h] for h in plan.halves])
    if isinstance(plan, Permute):
        source = _run(plan.source, a, b)
        if plan.width == 64:
            # The immediate is the same for each 256 bits.
            for i, lane in enumerate(plan.lanes[4:]):
                low = plan.lanes[i]
                assert lane is None if low is None else lane == low + 4
        return _pick(source, plan.width // 8, plan.lanes)
    if isinstance(plan, Table):
        source = _run(plan.first, a, b)
        if plan.second is not None:
            source = source + _run(plan.second, a, b)
        return _pick(source, plan.width // 8, plan.lanes)
    if isinstance(plan, Splat):
        source = _run(plan.source, a, b)
        size = plan.width // 8
        return source[:size] * (len(source) // size)
    assert isinstance(plan, Step)
    x, y = _run(plan.first, a, b), _run(plan.second, a, b)
    immediate = plan.immediate
    if plan.op == "pshufb":
        return _pshufb(x, plan.control)
    if plan.op == "pshufb_or":
        # An or: each byte is a zero in one of the two.
        pairs = zip(_pshufb(x, plan.control), _pshufb(y, immediate), strict=True)
        result: Bytes = []
        for first, second in pairs:
            assert ZERO in (first, second)
            result.append(second if first == ZERO else first)
        return result
    if plan.op == "select":
        result = []
        for k, (first, second) in enumerate(zip(x, y, strict=True)):
            bits = plan.control >> (8 * k) & 0xFF
            assert bits in (0, 0xFF)
            result.append(second if bits else first)
        return result
    if plan.op == "permilps":
        lanes = [
            k // 4 * 4 + (plan.control >> (32 * k) & 3) for k in range(len(x) // 4)
        ]
        return _pick(x, 4, tuple(lanes))
    if plan.op == "blend":
        dwords = zip(_split(x, 4), _split(y, 4), strict=True)
        return _join(
            [q if immediate >> k & 1 else p for k, (p, q) in enumerate(dwords)]
        )
    if plan.op == "align":
        return (y + x)[4 * immediate : 4 * immediate + len(x)]
    if plan.op == "shuf128":
        picks = [(immediate >> (2 * k)) & 3 for k in range(4)]
        return _pick(x, 16, tuple(picks[:2])) + _pick(y, 16, tuple(picks[2:]))
    if plan.op == "shufpd":
        qwords = _split(x, 8), _split(y, 8)
        return _join(
            [
                qwords[k % 2][k // 2 * 2 + (immediate >> k & 1)]
                for k in range(len(x) // 8)
            ]
        )
    return _join(
        [
            _in_part(plan.op, p, q, immediate)
            for p, q in zip(_split(x, 16), _split(y, 16), strict=True)
        ]
    )


def _check(mask: Mask, width: int, features: X86Feature = AVX2) -> Plan | None:
    size = width // 8
    a: Bytes = [("a", i) for i in range(len(mask) * size)]
    b: Bytes = [("b", i) for i in range(len(mask) * size)]
    plan = plan_shuffle(mask, width, features)
    if plan is None:
        return None
    result = _run(plan, a, b)
    assert len(result) == len(a)
    for i, lane in enumerate(mask):
        if lane is None:
            continue
        expected = (a + b)[lane * size : lane * size + size]
        assert result[i * size : i * size + size] == expected, (mask, plan)
    return plan


def _masks(generator: random.Random, lanes: int, part: int) -> Iterator[Mask]:
    """Masks of several shapes: from anywhere, within each `part` lanes, the
    same in each part, lanes in place, and rotations, of one or two inputs,
    some of their lanes undefined."""
    for _ in range(60):
        undefined = generator.choice((0, 0, 0.2, 0.6))
        inputs = generator.choice(((0,), (1,), (0, 1)))
        pattern = [generator.randrange(part) for _ in range(part)]
        sources = [generator.choice(inputs) for _ in range(part)]
        shift = generator.randrange(part)
        starts = [i // part * part for i in range(lanes)]
        shapes: list[list[int]] = [
            [
                generator.choice(inputs) * lanes + generator.randrange(lanes)
                for _ in starts
            ],
            [
                generator.choice(inputs) * lanes + start + generator.randrange(part)
                for start in starts
            ],
            [
                sources[i % part] * lanes + start + pattern[i % part]
                for i, start in enumerate(starts)
            ],
            [generator.choice(inputs) * lanes + i for i in range(lanes)],
            [
                start
                + (i % part + shift) % part
                + (lanes if i % part + shift >= part and len(inputs) == 2 else 0)
                for i, start in enumerate(starts)
            ],
            [(i + shift) % (len(inputs) * lanes) for i in range(lanes)],
        ]
        for shape in shapes:
            yield tuple(
                None if generator.random() < undefined else lane for lane in shape
            )


@pytest.mark.parametrize(("bits", "features"), TARGETS)
def test_random_masks(bits: int, features: X86Feature) -> None:
    generator = random.Random(bits)  # noqa: S311
    for width in (8, 16, 32, 64):
        for mask in _masks(generator, bits // width, 128 // width):
            plan = _check(mask, width, features)
            if features & X86Feature.FeatureSSSE3 and (
                bits == 128 or width >= 32 or features & X86Feature.FeatureBWI
            ):
                assert plan is not None, mask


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


@pytest.mark.parametrize("bits", (128, 256, 512))
@pytest.mark.parametrize("width", (8, 16, 32, 64))
def test_single_steps(bits: int, width: int) -> None:
    """Every unpack, rotation within 128 bits and over the register, and
    repeated immediate shuffle is one instruction, with AVX-512BW."""
    lanes = bits // width
    part = 128 // width
    starts = [i // part * part for i in range(lanes)]
    masks = []
    for first, second in ((0, lanes), (lanes, 0), (0, 0), (lanes, lanes)):
        for base in (0, part // 2):
            masks.append(
                [
                    start + base + i % part // 2 + (second if i % 2 else first)
                    for i, start in enumerate(starts)
                ]
            )
        for shift in range(1, part):
            masks.append(
                [
                    start
                    + (i % part + shift) % part
                    + (second if i % part + shift >= part else first)
                    for i, start in enumerate(starts)
                ]
            )
    if width >= 32:
        for shift in range(1, lanes):
            masks.append([i + shift for i in range(lanes)])
    for mask in masks:
        plan = _check(tuple(mask), width, SKX)
        assert plan is not None and cost(plan) == 1, (mask, plan)


def test_lanes_of_128_bits() -> None:
    """`vshufi64x2` takes two lanes of one register, two of another."""
    for low, high in itertools.product((0, 4), repeat=2):
        for picks in itertools.product(range(4), repeat=4):
            blocks = [low + picks[0], low + picks[1], high + picks[2], high + picks[3]]
            mask = tuple(2 * block + i for block in blocks for i in (0, 1))
            plan = _check(mask, 64, AVX512F)
            assert plan is not None and cost(plan) <= 1, mask


def test_narrow_lanes_take_coarse_plans() -> None:
    generator = random.Random(2)  # noqa: S311
    for width in (8, 16):
        for _ in range(500):
            # Qwords of the narrow lanes moved together.
            qwords = [generator.randrange(8) for _ in range(4)]
            group = 64 // width
            mask = tuple(q * group + i for q in qwords for i in range(group))
            plan = _check(mask, width)
            assert plan is not None and cost(plan) <= 3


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
