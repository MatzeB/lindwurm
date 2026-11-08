"""Plans for shuffles of 256-bit vectors in YMM registers.

`plan_shuffle()` takes the mask of a shuffle of two 256-bit vectors `a` and
`b` (indices below the lane count pick from `a`, the others from `b`,
`None` for an undefined lane) and the lane width, and returns the cheapest
plan it finds out of these steps, or `None`:

- `Halves`: `vperm2i128`/`vperm2f128`, each result half a whole half of
  either input, or zero.
- `Permute`: `vpermq`/`vpermpd` of qword lanes by an immediate, or
  `vpermd`/`vpermps` of dword lanes by a vector of indices, all from one
  input.
- `InLane`: one instruction (or two shuffles and a blend) that keeps every
  lane in its 128-bit half: `vshufpd`, `vpshufd`, `vshufps`, the unpacks,
  `vpalignr` and `vpblendd`, and for byte and word lanes `vpshufb` (of
  each input and `vpor` for two).

Two steps cover the shuffles that move lanes across halves, as in LLVM's
x86 lowering (`lowerShuffleAsLanePermuteAndShuffle()`, `lowerV4F64Shuffle()`
and the rest): first put the right halves together and then shuffle within
the halves, or shuffle within the halves and then move qwords across them.
Two permutes and a blend take any shuffle of 32- or 64-bit lanes. Byte and
word lanes take the plans of the coarsest lanes their mask moves together,
or `vpshufb` within the halves, after a `vperm2i128` or before a `vpermq`.
Vector legalization asks for a plan to decide whether a shuffle stays in
YMM registers and what it costs (x86/isel/vector_legalize.py); selection
emits it (`_ymm_shuffle()` in x86/isel/_isel_vectors.py).
Complementary outputs share their within-lane producers through the earlier
R_SHARED_YMM_INTERLEAVES rule; this per-output planner need not price a DAG.
"""

from __future__ import annotations

import itertools
from collections.abc import Sequence
from dataclasses import dataclass

type Mask = tuple[int | None, ...]


@dataclass(frozen=True, slots=True)
class Source:
    """Input `index`: 0 for `a`, 1 for `b`."""

    index: int


@dataclass(frozen=True, slots=True)
class Halves:
    """`vperm2i128 first, second`: result half i is half `halves[i]` of the
    concatenation of `first` and `second` (0 to 3), or zero for `None`."""

    first: Plan
    second: Plan
    halves: tuple[int | None, int | None]


@dataclass(frozen=True, slots=True)
class Permute:
    """Lane i of the result is lane `lanes[i]` of `source`: `vpermq` by an
    immediate for qword lanes, `vpermd` by a vector of indices for dwords."""

    source: Plan
    width: int
    lanes: Mask


@dataclass(frozen=True, slots=True)
class InLane:
    """One instruction `op` of `first` and `second` with `immediate`, which
    keeps every lane in its 128-bit half: "shufpd", "pshufd" (of `first`
    alone), "shufps", "punpckldq", "punpckhdq", "palignr" (`first` the
    upper, `second` the lower part of the bytes it shifts), "blend" (dword
    lanes of `second` where `immediate` has a bit), or "shuffled_blend":
    `pshufd` of each by `extra` and the blend. Byte and word lanes:
    "pshufb" of `first` by the 32 control bytes in `immediate`, or
    "pshufb_or": `pshufb` of `first` by `immediate` and of `second` by
    `extra[0]`, then `por`."""

    op: str
    first: Plan
    second: Plan
    immediate: int
    extra: tuple[int, int] = (0, 0)


type Plan = Source | Halves | Permute | InLane


def cost(plan: Plan) -> int:
    """The instructions `plan` takes, each value computed once."""
    return len(_steps(plan, set()))


def _steps(plan: Plan, seen: set[Plan]) -> list[Plan]:
    if isinstance(plan, Source) or plan in seen:
        return []
    seen.add(plan)
    if isinstance(plan, Permute):
        return [*_steps(plan.source, seen), plan]
    own = (
        3
        if isinstance(plan, InLane) and plan.op in ("shuffled_blend", "pshufb_or")
        else 1
    )
    return [*_steps(plan.first, seen), *_steps(plan.second, seen), *[plan] * own]


def plan_shuffle(mask: Sequence[int | None], width: int) -> Plan | None:
    """The cheapest plan for `mask` over two 256-bit inputs of `width`-bit
    lanes, or `None` where none of the steps fit."""
    mask = tuple(mask)
    lanes = 256 // width
    assert len(mask) == lanes
    candidates: list[Plan] = []
    for coarse_width in (128, 64, 32, 16):
        if coarse_width <= width:
            continue
        coarse = _coarsen(mask, width, coarse_width)
        if coarse is not None:
            plan = _plan(coarse, coarse_width)
            if plan is not None:
                candidates.append(plan)
    plan = _plan(mask, width)
    if plan is not None:
        candidates.append(plan)
    if not candidates:
        return None
    return min(candidates, key=cost)


def _coarsen(mask: Mask, width: int, coarse: int) -> Mask | None:
    """`mask` as one of `coarse`-bit lanes, where it moves groups of lanes
    that fill such a lane in order."""
    group = coarse // width
    result: list[int | None] = []
    for start in range(0, len(mask), group):
        chunk = mask[start : start + group]
        defined = [(i, lane) for i, lane in enumerate(chunk) if lane is not None]
        if not defined:
            result.append(None)
            continue
        base = defined[0][1] - defined[0][0]
        if base % group or any(lane != base + i for i, lane in defined):
            return None
        result.append(base // group)
    return tuple(result)


def _plan(mask: Mask, width: int) -> Plan | None:
    lanes = len(mask)
    if all(lane is None for lane in mask):
        return Source(0)
    for index in (0, 1):
        if all(
            lane is None or lane == i + index * lanes for i, lane in enumerate(mask)
        ):
            return Source(index)
    if width == 128:
        return Halves(Source(0), Source(1), (mask[0], mask[1]))
    candidates: list[Plan] = []
    # In order of preference among plans of the same cost: no index vector.
    step = _in_lane(mask, width, Source(0), Source(1))
    if step is not None:
        candidates.append(step)
    sources = {lane // lanes for lane in mask if lane is not None}
    if len(sources) == 1 and width >= 32:
        # One input: a permute of its lanes.
        (index,) = sources
        candidates.append(
            Permute(
                Source(index),
                width,
                tuple(None if lane is None else lane % lanes for lane in mask),
            )
        )
    candidates.extend(_halves_then_in_lane(mask, width))
    candidates.extend(_in_lane_then_qwords(mask, width))
    if len(sources) == 2 and width >= 32:
        candidates.append(_permutes_and_blend(mask, width))
    if not candidates:
        return None
    return min(candidates, key=cost)


def _half_node(halves: tuple[int | None, int | None]) -> Plan:
    """The input whose halves `halves` are, or a `vperm2i128` of both;
    an undefined half takes whatever makes it an input."""
    low, high = halves
    for index in (0, 1):
        if low in (None, 2 * index) and high in (None, 2 * index + 1):
            return Source(index)
    return Halves(Source(0), Source(1), halves)


def _halves_then_in_lane(mask: Mask, width: int) -> list[Plan]:
    """Plans that put the input halves each result half reads into two
    registers by `vperm2i128`, and then shuffle within the halves."""
    lanes = len(mask)
    half = lanes // 2
    used: list[list[int]] = [[], []]
    for i, lane in enumerate(mask):
        if lane is None:
            continue
        source_half = lane // half
        if source_half not in used[i // half]:
            used[i // half].append(source_half)
    if any(len(halves) > 2 for halves in used):
        return []
    orders: list[list[tuple[int | None, int | None]]] = []
    for halves in used:
        if len(halves) == 2:
            orders.append([(halves[0], halves[1]), (halves[1], halves[0])])
        elif len(halves) == 1:
            orders.append([(halves[0], None), (None, halves[0])])
        else:
            orders.append([(None, None)])
    plans: list[Plan] = []
    for low, high in itertools.product(*orders):
        first = _half_node((low[0], high[0]))
        second = _half_node((low[1], high[1]))
        selected = [low, high]
        relative: list[int | None] = []
        for i, lane in enumerate(mask):
            if lane is None:
                relative.append(None)
                continue
            position = i // half
            offset = (i // half) * half + lane % half
            source_half = lane // half
            from_first = selected[position][0] == source_half
            relative.append(offset if from_first else lanes + offset)
        step = _in_lane(tuple(relative), width, first, second)
        if step is not None and not isinstance(step, Source):
            plans.append(step)
    return plans


def _in_lane_then_qwords(mask: Mask, width: int) -> list[Plan]:
    """Plans that shuffle within the halves first, so that each qword of the
    result is a qword of that shuffle, and then put the qwords in place
    with `vpermq`."""
    lanes = len(mask)
    half = lanes // 2
    group = 64 // width
    chunks: list[Mask] = [
        mask[start : start + group] for start in range(0, lanes, group)
    ]
    options: list[list[int | None]] = []
    for chunk in chunks:
        positions = {(lane % lanes) // half for lane in chunk if lane is not None}
        if not positions:
            options.append([None])
        elif len(positions) == 1:
            (position,) = positions
            options.append([2 * position, 2 * position + 1])
        else:
            return []
    plans: list[Plan] = []
    for slots in itertools.product(*options):
        if all(slot is None or slot == k for k, slot in enumerate(slots)):
            continue  # In place: a shuffle within the halves alone.
        inner: list[int | None] = [None] * lanes
        fits = True
        for chunk, slot in zip(chunks, slots, strict=True):
            if slot is None:
                continue
            for i, lane in enumerate(chunk):
                place = slot * group + i
                if lane is None:
                    continue
                if inner[place] not in (None, lane):
                    fits = False
                inner[place] = lane
        if not fits:
            continue
        # Each lane of the inner shuffle stays at its own position in its
        # half: an index into `a` or `b` of the same half.
        relative: list[int | None] = []
        for place, lane in enumerate(inner):
            if lane is None:
                relative.append(None)
                continue
            offset = (place // half) * half + lane % half
            relative.append(offset + (lanes if lane >= lanes else 0))
        step = _in_lane(tuple(relative), width, Source(0), Source(1))
        if step is None:
            continue
        plans.append(Permute(step, 64, slots))
    return plans


def _permutes_and_blend(mask: Mask, width: int) -> Plan:
    """Each input permuted into place, and the two blended."""
    lanes = len(mask)
    from_a = tuple(None if lane is None or lane >= lanes else lane for lane in mask)
    from_b = tuple(
        None if lane is None or lane < lanes else lane - lanes for lane in mask
    )
    group = width // 32
    immediate = 0
    for i, lane in enumerate(mask):
        if lane is not None and lane >= lanes:
            immediate |= ((1 << group) - 1) << (i * group)
    return InLane(
        "blend",
        _permute(Source(0), width, from_a),
        _permute(Source(1), width, from_b),
        immediate,
    )


def _permute(source: Plan, width: int, lanes: Mask) -> Plan:
    """`Permute`, or `source` itself where every lane stays in place."""
    if all(lane is None or lane == i for i, lane in enumerate(lanes)):
        return source
    return Permute(source, width, lanes)


def _in_lane(mask: Mask, width: int, x: Plan, y: Plan) -> Plan | None:
    """A step that keeps every lane in its half, for `mask` over `x` and
    `y`, or `None`. The identity of either is that input itself."""
    lanes = len(mask)
    half = lanes // 2
    for i, lane in enumerate(mask):
        if lane is not None and (lane % lanes) // half != i // half:
            return None
    for index, plan in ((0, x), (1, y)):
        if all(
            lane is None or lane == i + index * lanes for i, lane in enumerate(mask)
        ):
            return plan
    if width == 64:
        return _in_lane_qwords(mask, x, y)
    if width == 32:
        return _in_lane_dwords(mask, x, y)
    return _in_lane_bytes(mask, width, x, y)


def _in_lane_bytes(mask: Mask, width: int, x: Plan, y: Plan) -> Plan:
    """`vpshufb` by a vector of byte indices into the same half, of one
    input, or of each and an or of the two, where an index with bit 7
    zeroes the byte the other input supplies."""
    group = width // 8
    lanes = len(mask)
    controls = [0, 0]
    for i, lane in enumerate(mask):
        for byte in range(group):
            position = i * group + byte
            for index in (0, 1):
                if lane is None or lane // lanes != index:
                    selector = 0x80
                else:
                    selector = (lane % (lanes // 2)) * group + byte
                controls[index] |= selector << (8 * position)
    sources = {lane // lanes for lane in mask if lane is not None}
    if len(sources) == 1:
        (index,) = sources
        return InLane("pshufb", (x, y)[index], (x, y)[index], controls[index])
    return InLane("pshufb_or", x, y, controls[0], (controls[1], 0))


def _in_lane_qwords(mask: Mask, x: Plan, y: Plan) -> Plan | None:
    """`vshufpd`: the low qword of each half from its first operand, the
    high one from its second, each either qword of that half."""
    inputs = (x, y)
    for first, second in ((0, 1), (1, 0), (0, 0), (1, 1)):
        immediate = 0
        fits = True
        for i, lane in enumerate(mask):
            if lane is None:
                continue
            if lane // 4 != (first, second)[i % 2]:
                fits = False
                break
            immediate |= (lane % 2) << i
        if fits:
            return InLane("shufpd", inputs[first], inputs[second], immediate)
    return None


def _in_lane_dwords(mask: Mask, x: Plan, y: Plan) -> Plan | None:
    inputs = (x, y)
    if all(lane is None or lane % 8 == i for i, lane in enumerate(mask)):
        immediate = sum(
            1 << i for i, lane in enumerate(mask) if lane is not None and lane >= 8
        )
        return InLane("blend", x, y, immediate)
    # The same choice in both halves: (input, dword of its half) per lane.
    pattern: list[tuple[int, int] | None] = [None] * 4
    for i, lane in enumerate(mask):
        if lane is None:
            continue
        choice = (lane // 8, lane % 4)
        if pattern[i % 4] not in (None, choice):
            return None
        pattern[i % 4] = choice
    used = {choice[0] for choice in pattern if choice is not None}
    picks = [k if choice is None else choice[1] for k, choice in enumerate(pattern)]
    immediate = sum(pick << (2 * k) for k, pick in enumerate(picks))
    if len(used) == 1:
        (index,) = used
        return InLane("pshufd", inputs[index], inputs[index], immediate)
    for first, second in ((0, 1), (1, 0)):
        if all(
            choice is None or choice[0] == (first, first, second, second)[k]
            for k, choice in enumerate(pattern)
        ):
            return InLane("shufps", inputs[first], inputs[second], immediate)
        for op, base in (("punpckldq", 0), ("punpckhdq", 2)):
            if all(
                choice is None or choice == ((first, second)[k % 2], base + k // 2)
                for k, choice in enumerate(pattern)
            ):
                return InLane(op, inputs[first], inputs[second], 0)
        for shift in (1, 2, 3):
            # The lower part's dwords from `shift` on, then the upper one's.
            if all(
                choice is None
                or choice
                == ((second, k + shift) if k + shift < 4 else (first, k + shift - 4))
                for k, choice in enumerate(pattern)
            ):
                return InLane("palignr", inputs[first], inputs[second], 4 * shift)
    picks_x = [k if c is None or c[0] != 0 else c[1] for k, c in enumerate(pattern)]
    picks_y = [k if c is None or c[0] != 1 else c[1] for k, c in enumerate(pattern)]
    blend = sum(
        1 << (k + 4 * h)
        for h in (0, 1)
        for k, c in enumerate(pattern)
        if c is not None and c[0] == 1
    )
    return InLane(
        "shuffled_blend",
        x,
        y,
        blend,
        (
            sum(p << (2 * k) for k, p in enumerate(picks_x)),
            sum(p << (2 * k) for k, p in enumerate(picks_y)),
        ),
    )


def lane_splat(mask: Sequence[int | None], width: int, lanes: int) -> int | None:
    """The lane of the first input, `lanes` lanes of `width` bits and at most
    128 bits in all, that a shuffle repeats in all lanes: lane 0, which
    `vpbroadcast` takes from the XMM register, or another one, which a
    shuffle or byte shift moves down first, or `vpermq` repeats."""
    used = {lane for lane in mask if lane is not None}
    if len(used) != 1 or width * lanes > 128:
        return None
    (lane,) = used
    return lane if lane < lanes else None
