"""Plans for shuffles of vectors in XMM, YMM and ZMM registers.

`plan_shuffle()` takes the mask of a shuffle of two vectors `a` and `b` of
128, 256 or 512 bits (indices below the lane count pick from `a`, the others
from `b`, `None` for an undefined lane), the lane width and the target's
features, and returns the cheapest plan it finds out of these steps, or
`None`:

- `Halves`: `vperm2i128`/`vperm2f128` of YMM registers, each result half a
  whole half of either input, or zero.
- `Permute`: `vpermq`/`vpermpd` of qword lanes by an immediate, or
  `vpermd`/`vpermps` of dword lanes by a vector of indices, all from one
  input.
- `Table`: with AVX-512 lanes from anywhere by a vector of indices:
  `vpermb` to `vpermq` from one input, `vpermt2b` to `vpermt2q` from two.
- `Splat`: lane 0 in all lanes, `vpbroadcastb` to `vpbroadcastq`.
- `Step`: one instruction, most of them within the 128-bit parts of the
  register, like the unpacks, `vshufps` and `vpalignr`.

Most masks are one step. Compositions cover others, as in LLVM's x86
lowering (`lowerShuffleAsLanePermuteAndShuffle()`, `lowerV4F64Shuffle()`,
`lowerShuffleAsDecomposedShuffleMerge()` and the rest): put the right halves
together and shuffle within them, shuffle within the halves and move qwords
across them, shuffle each input and blend, or blend and shuffle the result.
Lanes also take the plans of the coarsest lanes their mask moves together.

For example, `<0, 8, 1, 9, 4, 12, 5, 13>` of two `<8 x i32>` is the step
`punpckldq` of both, and `<4, 12, 5, 13, 6, 14, 7, 15>` that step and its
high counterpart's halves put together.

Vector legalization asks for a plan to decide whether a shuffle stays in
the register and what it costs (x86/isel/vector_legalize.py); selection
emits it (`_emit_plan()` in x86/isel/_isel_vectors.py).
Complementary outputs share their within-lane producers through the earlier
R_SHARED_YMM_INTERLEAVES rule; this per-output planner need not price a DAG.
"""

from __future__ import annotations

import itertools
from collections.abc import Iterator, Sequence
from dataclasses import dataclass
from functools import lru_cache

from x86.gen.features import X86Feature

type Mask = tuple[int | None, ...]


@dataclass(frozen=True, slots=True)
class Source:
    """Input `index`: 0 for `a`, 1 for `b`."""

    index: int


@dataclass(frozen=True, slots=True)
class Halves:
    """`vperm2i128 first, second`: result half i is half `halves[i]` of the
    concatenation of `first` and `second` (0 to 3), or zero for `None`. It
    reads both: halves of one input are a `Permute` (`_take_halves()`)."""

    first: Plan
    second: Plan
    halves: tuple[int | None, int | None]


@dataclass(frozen=True, slots=True)
class Permute:
    """Lane i of the result is lane `lanes[i]` of `source`: `vpermq` by an
    immediate for qword lanes, within each 256 bits, `vpermd` by a vector of
    indices for the dwords of a YMM register."""

    source: Plan
    width: int
    lanes: Mask


@dataclass(frozen=True, slots=True)
class Table:
    """Lane i of the result is lane `lanes[i]` of `first` and `second`
    together, or of `first` alone where `second` is None."""

    first: Plan
    second: Plan | None
    width: int
    lanes: Mask


@dataclass(frozen=True, slots=True)
class Splat:
    """Lane 0 of `source`, of `width` bits, in every lane."""

    source: Plan
    width: int


@dataclass(frozen=True, slots=True)
class Step:
    """One instruction `op` of `first` and `second`. Within each 128 bits,
    the same in all of them:

    - "pshufd" (of `first` alone), "shufps": `immediate` as in x86;
    - "pshuflw", "pshufhw": of `first` alone;
    - "punpcklbw" to "punpcklqdq" and "punpckhbw" to "punpckhqdq";
    - "palignr": the bytes from `immediate` on of `first` (the upper part)
      and `second` (the lower one) together;
    - "pblendw": words of `second` where `immediate` has a bit.

    Within each 128 bits, but not the same: "shufpd"; "blend", dwords of
    `second` where `immediate` has a bit; and by the vector `control`:
    "permilps", dword lanes of `first` by their index, "pshufb", bytes of
    `first` by their index or zero, "pshufb_or", three instructions: a
    `pshufb` of `first` by `control` and one of `second` by `immediate`,
    or-ed together; "select", the bits of `second` where `control` has them
    set.

    Of XMM registers alone, "insertps": a dword of `second` into `first`.

    Across them: "align", the dwords from `immediate` on of `first` (the
    upper part) and `second` together, and "shuf128", the lower two 128-bit
    lanes of a ZMM register from `first`, the upper two from `second`."""

    op: str
    first: Plan
    second: Plan
    immediate: int = 0
    control: int = 0


type Plan = Source | Halves | Permute | Table | Splat | Step

# Steps that read `first` alone.
_UNARY = frozenset(("pshufd", "pshuflw", "pshufhw", "permilps", "pshufb"))

# Steps that read a vector from the constant pool, and how many.
_CONTROLS = {"permilps": 1, "pshufb": 1, "pshufb_or": 2, "select": 1}


def operands(plan: Plan) -> tuple[Plan, ...]:
    """What the instructions of the last step of `plan` read, one entry per
    register operand."""
    if isinstance(plan, Source):
        return ()
    if isinstance(plan, (Permute, Splat)):
        return (plan.source,)
    if isinstance(plan, Table):
        return (plan.first,) if plan.second is None else (plan.first, plan.second)
    if isinstance(plan, Step) and plan.op in _UNARY:
        return (plan.first,)
    return plan.first, plan.second


def dword_permutation(step: Step) -> int | None:
    """The immediate of the `pshufd` that does the same as a step reading one
    register twice, or None. Unlike the step, `pshufd` can read it from
    memory."""
    if step.first != step.second or step.op in _UNARY:
        return None
    immediate = step.immediate
    if step.op == "shufps":
        return immediate
    if step.op == "palignr" and immediate % 4 == 0:
        return _dword_immediate([immediate // 4 + i for i in range(4)])
    return {
        "punpckldq": 0b01010000,
        "punpckhdq": 0b11111010,
        "punpcklqdq": 0b01000100,
        "punpckhqdq": 0b11101110,
    }.get(step.op)


def cost(plan: Plan) -> int:
    """The instructions `plan` takes, each value computed once."""
    return _weight(plan, set(), 1, 0)


def price(plan: Plan) -> int:
    """What the cheapest plan is chosen by: an instruction counts two, a
    vector from the constant pool one."""
    return _weight(plan, set(), 2, 1)


def _weight(plan: Plan, seen: set[Plan], instruction: int, constant: int) -> int:
    if isinstance(plan, Source) or plan in seen:
        return 0
    seen.add(plan)
    own = instruction
    if isinstance(plan, Table) or (isinstance(plan, Permute) and plan.width == 32):
        own += constant
    elif isinstance(plan, Step):
        own += constant * _CONTROLS.get(plan.op, 0)
        if plan.op == "pshufb_or":
            own += 2 * instruction
    return own + sum(_weight(p, seen, instruction, constant) for p in operands(plan))


@dataclass(frozen=True, slots=True)
class _Target:
    """What the features allow on registers of `bits` bits."""

    bits: int
    features: X86Feature

    def has(self, feature: X86Feature) -> bool:
        return feature in self.features

    def evex(self, feature: X86Feature) -> bool:
        """`feature` of AVX-512 in registers of this width."""
        return feature in self.features and (
            self.bits == 512 or X86Feature.FeatureVLX in self.features
        )

    def table(self, width: int) -> bool:
        """`vpermt2*` and `vperm*` of `width`-bit lanes."""
        return self.evex(
            X86Feature.FeatureVBMI
            if width == 8
            else X86Feature.FeatureBWI
            if width == 16
            else X86Feature.FeatureAVX512
        )

    def bytes(self) -> bool:
        """`vpshufb`, `vpalignr`, the unpacks of bytes and words."""
        return self.bits < 512 or self.has(X86Feature.FeatureBWI)


def plan_shuffle(
    mask: Sequence[int | None], width: int, features: X86Feature
) -> Plan | None:
    """The cheapest plan for `mask` over two inputs of as many `width`-bit
    lanes, or `None` where none of the steps fit. 256 bits need AVX2, 512
    AVX-512F."""
    return _plan_shuffle(tuple(mask), width, features)


@lru_cache(maxsize=4096)
def _plan_shuffle(mask: Mask, width: int, features: X86Feature) -> Plan | None:
    bits = len(mask) * width
    assert bits in (128, 256, 512)
    target = _Target(bits, features)
    best: Plan | None = None
    for coarse_width in (128, 64, 32, 16, 8):
        if coarse_width < width or coarse_width >= bits:
            continue
        coarse = mask if coarse_width == width else _coarsen(mask, width, coarse_width)
        if coarse is None:
            continue
        plan = _plan(coarse, coarse_width, target)
        if plan is not None and (best is None or price(plan) < price(best)):
            best = plan
        if best is not None and price(best) <= 2:
            break
    return best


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


def _plan(mask: Mask, width: int, target: _Target) -> Plan | None:
    best = _direct(mask, width, Source(0), Source(1), target)
    # A composition takes two instructions at least.
    if best is not None and price(best) < 4:
        return best
    for plan in _compositions(mask, width, target):
        if best is None or price(plan) < price(best):
            best = plan
    return best


def _direct(mask: Mask, width: int, x: Plan, y: Plan, target: _Target) -> Plan | None:
    """The cheapest single step for `mask` over `x` and `y`, the first of
    those that cost the same; an input itself where the mask is it."""
    best: Plan | None = None
    for plan in _direct_steps(mask, width, x, y, target):
        if best is None or price(plan) < price(best):
            best = plan
            if isinstance(plan, Source):
                break
    return best


def _direct_steps(
    mask: Mask, width: int, x: Plan, y: Plan, target: _Target
) -> Iterator[Plan]:
    lanes = len(mask)
    sources = {lane // lanes for lane in mask if lane is not None}
    if not sources:
        yield Source(0)
        return
    if sources == {1}:
        mask = tuple(None if lane is None else lane - lanes for lane in mask)
        x, sources = y, {0}
    one = sources == {0}
    if one and all(lane is None or lane == i for i, lane in enumerate(mask)):
        yield x
        return
    if width == 128:
        yield from _whole_lanes(mask, x, y)
        return
    blend = _blend(mask, width, x, y, target)
    if blend is not None:
        yield blend
    part = 128 // width
    if one and all(lane in (None, 0) for lane in mask) and _broadcasts(width, target):
        yield Splat(x, width)
    if all(
        lane is None or (lane % lanes) // part == i // part
        for i, lane in enumerate(mask)
    ):
        yield from _in_lane(mask, width, x, y, target)
    if one and width >= 32 and target.bits == 256:
        yield Permute(x, width, mask)
    if width == 64 and one and target.bits == 512:
        pattern = _repeated(mask, 4, lanes)
        if pattern is not None:
            yield Permute(
                x,
                64,
                tuple(
                    None if lane is None else 4 * quarter + lane
                    for quarter in (0, 1)
                    for lane in pattern
                ),
            )
    if width >= 32 and target.bits > 128 and target.evex(X86Feature.FeatureAVX512):
        shift = _rotation(mask, lanes, one)
        if shift is not None:
            upper, lower, amount = shift
            inputs = (x, x if one else y)
            yield Step("align", inputs[upper], inputs[lower], amount * width // 32)
    if target.table(width) and (target.bits > 128 or not one):
        yield Table(x, None if one else y, width, mask)


def _broadcasts(width: int, target: _Target) -> bool:
    if target.bits == 512:
        return width >= 32 or target.has(X86Feature.FeatureBWI)
    return target.has(X86Feature.FeatureAVX2)


def _repeated(mask: Mask, size: int, lanes: int) -> Mask | None:
    """The pattern of `size` lanes that every group of them repeats, as
    indices into the group of the first input, or from `size` on of the
    second; None where they differ or a lane leaves its group."""
    pattern: list[int | None] = [None] * size
    for i, lane in enumerate(mask):
        if lane is None:
            continue
        if (lane % lanes) // size != i // size:
            return None
        choice = lane % lanes % size + (size if lane >= lanes else 0)
        if pattern[i % size] not in (None, choice):
            return None
        pattern[i % size] = choice
    return tuple(pattern)


def _rotation(mask: Mask, size: int, one: bool) -> tuple[int, int, int] | None:
    """(upper input, lower input, shift) where `mask`, of `size` lanes, is the
    lanes from `shift` on of the lower input and then those of the upper
    one, of one input rotated where `one` is set."""
    for upper, lower in ((0, 0),) if one else ((1, 0), (0, 1)):
        shifts = {
            (lane % size - i) % size for i, lane in enumerate(mask) if lane is not None
        }
        if len(shifts) != 1:
            return None
        (shift,) = shifts
        if shift and all(
            lane is None or lane // size == (lower if i + shift < size else upper)
            for i, lane in enumerate(mask)
        ):
            return upper, lower, shift
    return None


def _whole_lanes(mask: Mask, x: Plan, y: Plan) -> Iterator[Plan]:
    """128-bit lanes: `vperm2i128`, or of ZMM registers `vshufi64x2`."""
    if len(mask) == 2:
        yield _take_halves(x, y, (mask[0], mask[1]))
        return
    if len(mask) != 4:
        return
    halves = []
    for start in (0, 2):
        used = {lane // 4 for lane in mask[start : start + 2] if lane is not None}
        if len(used) > 1:
            return
        halves.append(used.pop() if used else None)
    first = halves[0] if halves[0] is not None else halves[1]
    second = halves[1] if halves[1] is not None else halves[0]
    assert first is not None and second is not None
    immediate = sum(
        (i if lane is None else lane % 4) << (2 * i) for i, lane in enumerate(mask)
    )
    yield Step("shuf128", (x, y)[first], (x, y)[second], immediate)


def _blend(mask: Mask, width: int, x: Plan, y: Plan, target: _Target) -> Plan | None:
    """Every lane in its place, of either input."""
    lanes = len(mask)
    if any(lane is not None and lane % lanes != i for i, lane in enumerate(mask)):
        return None
    taken = [None if lane is None else lane >= lanes for lane in mask]
    if width >= 32 and target.bits <= 256 and target.has(X86Feature.FeatureAVX2):
        group = width // 32
        immediate = sum(
            ((1 << group) - 1) << (i * group) for i in range(lanes) if taken[i]
        )
        return Step("blend", x, y, immediate)
    if target.bits <= 256 and width >= 16 and target.has(X86Feature.FeatureSSE41):
        pattern = _repeated(mask, 128 // width, lanes)
        if pattern is not None:
            group = width // 16
            immediate = sum(
                ((1 << group) - 1) << (i * group)
                for i, lane in enumerate(pattern)
                if lane is not None and lane >= len(pattern)
            )
            return Step("pblendw", x, y, immediate)
    if target.evex(X86Feature.FeatureAVX512) or (
        target.bits <= 256 and target.has(X86Feature.FeatureAVX2)
    ):
        control = sum(
            ((1 << width) - 1) << (i * width) for i in range(lanes) if taken[i]
        )
        return Step("select", x, y, control=control)
    return None


_UNPACKS = {8: "bw", 16: "wd", 32: "dq"}


def _in_lane(
    mask: Mask, width: int, x: Plan, y: Plan, target: _Target
) -> Iterator[Plan]:
    """The steps that keep every lane in its 128 bits."""
    lanes = len(mask)
    part = 128 // width
    one = all(lane is None or lane < lanes for lane in mask)
    inputs = (x, x if one else y)
    if width == 64:
        yield from _qword_unpacks(mask, inputs, one)
        pair = _repeated(mask, 2, lanes) if one else None
        if pair is not None:
            low, high = (i if lane is None else lane for i, lane in enumerate(pair))
            dwords = (2 * low, 2 * low + 1, 2 * high, 2 * high + 1)
            yield Step("pshufd", x, x, _dword_immediate(dwords))
        for first, second in ((0, 0),) if one else ((0, 1), (1, 0)):
            if all(
                lane is None or lane // lanes == (first, second)[i % 2]
                for i, lane in enumerate(mask)
            ):
                immediate = sum(
                    (i if lane is None else lane) % 2 << i
                    for i, lane in enumerate(mask)
                )
                yield Step("shufpd", inputs[first], inputs[second], immediate)
        return
    pattern = _repeated(mask, part, lanes)
    if pattern is not None:
        yield from _repeated_steps(pattern, width, inputs, one, target)
    if width == 32 and one and X86Feature.FeatureAVX in target.features:
        control = sum(
            (i if lane is None else lane) % 4 << (32 * i) for i, lane in enumerate(mask)
        )
        yield Step("permilps", x, x, control=control)
    if not target.bytes() or not target.has(X86Feature.FeatureSSSE3):
        return
    controls = [0, 0]
    group = width // 8
    for i, lane in enumerate(mask):
        for byte in range(group):
            for index in (0, 1):
                if lane is None or lane // lanes != index:
                    selector = 0x80
                else:
                    selector = (lane % part) * group + byte
                controls[index] |= selector << (8 * (i * group + byte))
    if one:
        yield Step("pshufb", x, x, control=controls[0])
    else:
        yield Step("pshufb_or", x, y, controls[1], controls[0])


def _qword_unpacks(mask: Mask, inputs: tuple[Plan, Plan], one: bool) -> Iterator[Plan]:
    for first, second in ((0, 0),) if one else ((0, 1), (1, 0)):
        for op, odd in (("punpcklqdq", 0), ("punpckhqdq", 1)):
            if all(
                lane is None
                or (lane // len(mask), lane % 2) == ((first, second)[i % 2], odd)
                for i, lane in enumerate(mask)
            ):
                yield Step(op, inputs[first], inputs[second])


def _insertion(mask: Mask, inputs: tuple[Plan, Plan], one: bool) -> Iterator[Plan]:
    """`insertps` of one dword into a vector otherwise in place."""
    for kept in (0,) if one else (0, 1):
        moved = [
            (i, lane)
            for i, lane in enumerate(mask)
            if lane is not None and lane != 4 * kept + i
        ]
        if len(moved) == 1:
            ((place, lane),) = moved
            yield Step(
                "insertps", inputs[kept], inputs[lane // 4], lane % 4 << 6 | place << 4
            )


def _repeated_steps(
    pattern: Mask, width: int, inputs: tuple[Plan, Plan], one: bool, target: _Target
) -> Iterator[Plan]:
    """The steps that do the same in each 128 bits, by an immediate or
    none; `pattern` is that of one of them (`_repeated()`)."""
    part = len(pattern)
    if width == 32:
        immediate = _dword_immediate(pattern)
        if one:
            yield Step("pshufd", inputs[0], inputs[0], immediate)
        else:
            for first, second in ((0, 1), (1, 0)):
                if all(
                    lane is None or lane // 4 == (first, second)[i // 2]
                    for i, lane in enumerate(pattern)
                ):
                    yield Step("shufps", inputs[first], inputs[second], immediate)
        if target.bits == 128 and target.has(X86Feature.FeatureSSE41):
            yield from _insertion(pattern, inputs, one)
    if width < 32 and not target.bytes():
        return
    for first, second in ((0, 0),) if one else ((0, 1), (1, 0)):
        for letter, base in (("l", 0), ("h", part // 2)):
            if all(
                lane is None or lane == (first, second)[i % 2] * part + base + i // 2
                for i, lane in enumerate(pattern)
            ):
                yield Step(
                    f"punpck{letter}{_UNPACKS[width]}", inputs[first], inputs[second]
                )
    if width == 16 and one:
        # Before `palignr`, whose first operand SSE ties to the result.
        for op, start in (("pshuflw", 0), ("pshufhw", 4)):
            if all(
                lane is None
                or (start <= lane < start + 4 if start <= i < start + 4 else lane == i)
                for i, lane in enumerate(pattern)
            ):
                yield Step(
                    op,
                    inputs[0],
                    inputs[0],
                    _dword_immediate(pattern[start : start + 4]),
                )
    if target.has(X86Feature.FeatureSSSE3) and target.bytes():
        rotation = _rotation(pattern, part, one)
        if rotation is not None:
            upper, lower, amount = rotation
            yield Step("palignr", inputs[upper], inputs[lower], amount * width // 8)


def _dword_immediate(lanes: Sequence[int | None]) -> int:
    return sum(
        (i if lane is None else lane % 4) << (2 * i) for i, lane in enumerate(lanes)
    )


def _compositions(mask: Mask, width: int, target: _Target) -> Iterator[Plan]:
    lanes = len(mask)
    if width == 128:
        return
    a, b = Source(0), Source(1)
    two = len({lane // lanes for lane in mask if lane is not None}) == 2
    if target.bits == 256:
        yield from _halves_then_in_lane(mask, width, target)
        yield from _in_lane_then_qwords(mask, width, target)
    if target.bits == 512 and width < 32 and target.bytes():
        yield from _wide_rotation(mask, width, two)
        yield from _blocks_then_in_lane(mask, width, target)
        yield from _in_lane_then_table(mask, width, target)
    if two:
        yield from _shuffles_and_blend(mask, width, target)
        yield from _blend_and_shuffle(mask, width, target)
        if width == 32:
            pattern = _repeated(mask, 4, lanes)
            if pattern is not None:
                yield from _two_shufps(pattern, (a, b))
    if width == 8 and target.table(16):
        yield _words_then_bytes(mask, target)


def _wide_rotation(mask: Mask, width: int, two: bool) -> Iterator[Plan]:
    """A rotation of bytes or words over the ZMM register: `valignq` by whole
    128-bit lanes, and `vpalignr` of the registers of two such steps."""
    lanes = len(mask)
    base = 0
    if not two:
        # Both parts from the one input read.
        base = int(any(lane is not None and lane >= lanes for lane in mask))
        mask = tuple(None if lane is None else lane % lanes for lane in mask)
    rotation = _rotation(mask, lanes, not two)
    if rotation is None:
        return
    upper, lower, shift = rotation
    upper, lower = upper + base, lower + base
    blocks, rest = divmod(shift * width // 8, 16)
    steps: list[Plan] = [Source(lower)]
    for amount in range(1, 4):
        steps.append(Step("align", Source(upper), Source(lower), 4 * amount))
    steps.append(Source(upper))
    yield Step("palignr", steps[blocks + 1], steps[blocks], rest)


def _blocks_then_in_lane(mask: Mask, width: int, target: _Target) -> Iterator[Plan]:
    """The 128-bit lanes of one or two registers that each such lane of the
    result reads put in place by `vshufi64x2`, and a step within them."""
    lanes = len(mask)
    part = 128 // width
    orders: list[list[tuple[int | None, int | None]]] = []
    for start in range(0, lanes, part):
        used = dict.fromkeys(
            lane // part for lane in mask[start : start + part] if lane is not None
        )
        if len(used) > 2:
            return
        low, high = (*used, None, None)[:2]
        orders.append([(low, high)] if low is None else [(low, high), (high, low)])
    for order in itertools.product(*orders):
        nodes: list[Plan] = []
        for k in (0, 1):
            blocks = tuple(pair[k] for pair in order)
            node = _direct(blocks, 128, Source(0), Source(1), target)
            if node is None:
                break
            nodes.append(node)
        if len(nodes) < 2:
            continue
        relative: list[int | None] = []
        for i, lane in enumerate(mask):
            if lane is None:
                relative.append(None)
                continue
            second = order[i // part][0] != lane // part
            relative.append(i // part * part + lane % part + (lanes if second else 0))
        step = _direct(tuple(relative), width, nodes[0], nodes[1], target)
        if step is not None and not isinstance(step, Source):
            yield step


def _in_lane_then_table(mask: Mask, width: int, target: _Target) -> Iterator[Plan]:
    """Each input shuffled within its 128-bit lanes so that every qword of
    the result is a qword of one of them, and those put in place."""
    lanes = len(mask)
    part = 128 // width
    group = 64 // width
    inner: list[list[int | None]] = [[None] * lanes, [None] * lanes]
    taken: dict[int, list[Mask]] = {}
    places: list[int | None] = []
    for start in range(0, lanes, group):
        chunk = mask[start : start + group]
        blocks = {lane // part for lane in chunk if lane is not None}
        if not blocks:
            places.append(None)
            continue
        if len(blocks) > 1:
            return
        (block,) = blocks
        chunks = taken.setdefault(block, [])
        if chunk not in chunks:
            chunks.append(chunk)
            if len(chunks) > 2:
                return
        slot = chunks.index(chunk)
        places.append(2 * block + slot)
        index, start_lane = divmod(block * part + slot * group, lanes)
        for i, lane in enumerate(chunk):
            inner[index][start_lane + i] = None if lane is None else lane % lanes
    steps = [
        _direct(tuple(lanes_), width, Source(k), Source(k), target)
        for k, lanes_ in enumerate(inner)
    ]
    if steps[0] is None or steps[1] is None:
        return
    outer = _direct(tuple(places), 64, steps[0], steps[1], target)
    if outer is not None and not isinstance(outer, Source):
        yield outer


def _half_node(halves: tuple[int | None, int | None]) -> Plan:
    """The input whose halves `halves` are, or a `vperm2i128` of both;
    an undefined half takes whatever makes it an input."""
    low, high = halves
    for index in (0, 1):
        if low in (None, 2 * index) and high in (None, 2 * index + 1):
            return Source(index)
    return _take_halves(Source(0), Source(1), halves)


def _take_halves(x: Plan, y: Plan, halves: tuple[int | None, int | None]) -> Plan:
    """Each half of the result from a half of `x` (0, 1) or `y` (2, 3)."""
    used = {half // 2 for half in halves if half is not None}
    if used == {0, 1}:
        return Halves(x, y, halves)
    lanes: list[int | None] = []
    for half in halves:
        lanes += [None, None] if half is None else [half % 2 * 2, half % 2 * 2 + 1]
    return Permute(y if used == {1} else x, 64, tuple(lanes))


def _halves_then_in_lane(mask: Mask, width: int, target: _Target) -> Iterator[Plan]:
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
        return
    orders: list[list[tuple[int | None, int | None]]] = []
    for halves in used:
        if len(halves) == 2:
            orders.append([(halves[0], halves[1]), (halves[1], halves[0])])
        elif len(halves) == 1:
            orders.append([(halves[0], None), (None, halves[0])])
        else:
            orders.append([(None, None)])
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
            offset = position * half + lane % half
            from_first = selected[position][0] == lane // half
            relative.append(offset if from_first else lanes + offset)
        step = _direct(tuple(relative), width, first, second, target)
        if step is not None and not isinstance(step, Source):
            yield step


def _in_lane_then_qwords(mask: Mask, width: int, target: _Target) -> Iterator[Plan]:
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
            return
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
        step = _direct(tuple(relative), width, Source(0), Source(1), target)
        if step is not None:
            yield Permute(step, 64, slots)


def _shuffles_and_blend(mask: Mask, width: int, target: _Target) -> Iterator[Plan]:
    """Each input shuffled into place, and the two blended."""
    lanes = len(mask)
    in_place = tuple(
        None if lane is None else i + lanes * (lane // lanes)
        for i, lane in enumerate(mask)
    )
    inputs: list[Plan] = []
    for index in (0, 1):
        own = tuple(
            None if lane is None or lane // lanes != index else lane for lane in mask
        )
        # Bytes and words that leave their half take more than one step.
        shuffled = (
            _plan(own, width, target)
            if width < 32
            else _direct(own, width, Source(0), Source(1), target)
        )
        if shuffled is None:
            return
        inputs.append(shuffled)
    blend = _blend(in_place, width, inputs[0], inputs[1], target)
    if blend is not None:
        yield blend


def _blend_and_shuffle(mask: Mask, width: int, target: _Target) -> Iterator[Plan]:
    """The inputs blended, where no place of both is read, and the result
    shuffled."""
    lanes = len(mask)
    places: list[int | None] = [None] * lanes
    for lane in mask:
        if lane is None:
            continue
        if places[lane % lanes] not in (None, lane):
            return
        places[lane % lanes] = lane
    blend = _blend(tuple(places), width, Source(0), Source(1), target)
    if blend is None:
        return
    one = tuple(None if lane is None else lane % lanes for lane in mask)
    shuffled = _direct(one, width, blend, blend, target)
    if shuffled is not None:
        yield shuffled


def _two_shufps(pattern: Mask, inputs: tuple[Plan, Plan]) -> Iterator[Plan]:
    """Four dwords of two inputs, the same in each 128 bits, by two steps:
    up to two lanes of each by `shufps`, put in place by `pshufd`; or as
    LLVM's `lowerShuffleWithSHUFPS()`, where one half of the result takes
    lanes of both inputs and the other half those of one, a `shufps` for
    the lanes of the mixed half, and one of it and the other's input."""
    reads = [
        list(
            dict.fromkeys(
                lane for lane in pattern if lane is not None and lane // 4 == i
            )
        )
        for i in (0, 1)
    ]
    if all(len(lanes) <= 2 for lanes in reads):
        picked = [*(lanes[k % len(lanes)] for lanes in reads for k in (0, 1))]
        both = Step("shufps", inputs[0], inputs[1], _dword_immediate(picked))
        placed = [None if lane is None else picked.index(lane) for lane in pattern]
        yield Step("pshufd", both, both, _dword_immediate(placed))
        return
    halves = (pattern[:2], pattern[2:])
    for mixed in (0, 1):
        pure = {lane // 4 for lane in halves[1 - mixed] if lane is not None}
        low, high = halves[mixed]
        if len(pure) != 1 or low is None or high is None or low // 4 == high // 4:
            continue
        (index,) = pure
        pair = Step(
            "shufps",
            inputs[low // 4],
            inputs[high // 4],
            _dword_immediate((low, low, high, high)),
        )
        other = halves[1 - mixed]
        if mixed:
            yield Step("shufps", inputs[index], pair, _dword_immediate((*other, 0, 2)))
        else:
            yield Step("shufps", pair, inputs[index], _dword_immediate((0, 2, *other)))


def _words_then_bytes(mask: Mask, target: _Target) -> Plan:
    """Any shuffle of bytes without `vpermb`: the words that hold the even
    bytes of the result put in their places (`vpermw`, `vpermt2w`), those
    that hold the odd ones in another register, and from both the right
    byte of each word."""
    lanes = len(mask)
    words: list[Plan] = []
    controls = [0, 0]
    for index in (0, 1):
        places: list[int | None] = []
        for i in range(0, lanes, 2):
            lane = mask[i + index]
            places.append(None if lane is None else lane // 2)
            for byte in (0, 1):
                selector = (
                    (i % 16) + lane % 2 if byte == index and lane is not None else 0x80
                )
                controls[index] |= selector << (8 * (i + byte))
        plan = _direct(tuple(places), 16, Source(0), Source(1), target)
        assert plan is not None
        words.append(plan)
    return Step("pshufb_or", words[0], words[1], controls[1], controls[0])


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
