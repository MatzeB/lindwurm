"""Plan integer moves in the order of LLVM's AArch64ExpandImm.cpp.

The first instruction defines the value (ORR reads the zero register).
Each subsequent instruction reads the preceding result, twice for a shifted
register form (only its shift field is used). Logical immediates
are encoded as in LLVM MIR.
"""

from __future__ import annotations

from dataclasses import dataclass

from mir.mioperation import MIOperationName

from .gen import instructions as i
from .operands import element_size, encode_logical

_MASK = (1 << 64) - 1
_WORD = 0xFFFF


@dataclass(slots=True, frozen=True)
class Move:
    opcode: MIOperationName
    imm: int
    shift: int = 0


type Sequence = tuple[Move, ...]


def _wide(words: tuple[int, ...], invert: bool) -> Sequence:
    """Start with the lowest word that differs from the initial fill."""
    fill = _WORD if invert else 0
    if len(words) == 2:
        start, keep = (i.I_MOVNWi if invert else i.I_MOVZWi), i.I_MOVKWi
    else:
        start, keep = (i.I_MOVNXi if invert else i.I_MOVZXi), i.I_MOVKXi
    first = next((k for k, word in enumerate(words) if word != fill), 0)
    return (
        Move(start, words[first] ^ fill, first * 16),
        *(
            Move(keep, word, k * 16)
            for k, word in enumerate(words)
            if k > first and word != fill
        ),
    )


def _patch(value: int, base: int) -> Sequence | None:
    encoding = encode_logical(base, 64)
    if encoding is None:
        return None
    return (
        Move(i.I_ORRXri, encoding),
        *(
            Move(i.I_MOVKXi, (value >> shift) & _WORD, shift)
            for shift in range(0, 64, 16)
            if (value ^ base) >> shift & _WORD
        ),
    )


def _one_patch(value: int) -> Sequence | None:
    """The missing word is uniform or repeats in the opposite half."""
    for shift in range(0, 64, 16):
        mask = _WORD << shift
        cleared = value & ~mask
        opposite = (value >> (shift ^ 32)) & _WORD
        for base in (cleared, value | mask, cleared | (opposite << shift)):
            if result := _patch(value, base):
                return result
    return None


def _repeated_words(words: tuple[int, ...]) -> list[int]:
    """LLVM 23 visits equal-count candidates in DenseMap bucket order.

    Only two different words can occur twice each. Emulate the tie with
    the low six bits of DenseMapInfo<uint64_t> and one linear probe.
    """
    candidates = [word for word in dict.fromkeys(words) if words.count(word) >= 2]
    if len(candidates) == 2:
        buckets = []
        for word in candidates:
            product = word * 0xBF58476D1CE4E5B9 & _MASK
            bucket = (product ^ (product >> 31)) & 63
            if bucket in buckets:
                bucket = (bucket + 1) & 63
            buckets.append(bucket)
        if buckets[0] > buckets[1]:
            candidates.reverse()
    return candidates


def _two_patches(value: int, words: tuple[int, ...]) -> Sequence | None:
    """Replicate a word, or join the ends of a circular run of ones."""
    for word in _repeated_words(words):
        if result := _patch(value, word * 0x0001000100010001):
            return result
    start = end = None
    for k, word in enumerate(words):
        if word | (word - 1) == _WORD:
            start = k
        elif word & (word + 1) == 0:
            end = k
    if start is None or end is None:
        return None
    base = value
    for k in range(4):
        if k not in (start, end):
            mask = _WORD << (k * 16)
            if (k - start) % 4 < (end - start) % 4:
                base |= mask
            else:
                base &= ~mask
    return _patch(value, base)


def _rotate(value: int, amount: int) -> int:
    """Rotate left in 64 bits."""
    amount %= 64
    return ((value << amount) | (value >> (64 - amount))) & _MASK


def _ones(value: int) -> int:
    """Length of the run of ones starting at bit zero."""
    return (value ^ (value + 1)).bit_length() - 1


def _maximal_run(bits: int, remaining: int) -> int:
    """Repeat the first remaining run at each period that fits in bits."""
    start = (remaining & -remaining).bit_length() - 1
    mask = ((1 << _ones(bits >> start)) - 1) << start
    for distance in (32, 16, 8, 4, 2):
        more = _rotate(mask, distance)
        if more & ~bits:
            break
        mask |= more
    return mask


def _logical_pair(first: int, second: int, op: MIOperationName) -> Sequence | None:
    a = encode_logical(first, 64)
    b = encode_logical(second, 64)
    if a is None or b is None:
        return None
    return Move(i.I_ORRXri, a), Move(op, b)


def _union(value: int, complement: bool) -> Sequence | None:
    """Cover the ones with two masks, or the zeros for AND."""
    invert = _MASK if complement else 0
    bits = value ^ invert
    rotation = _ones(bits)
    bits = _rotate(bits, -rotation)
    first = _maximal_run(bits, bits)
    remaining = bits & ~first
    if not remaining:
        return None
    second = _maximal_run(bits, remaining)
    if remaining & ~second:
        return None
    return _logical_pair(
        _rotate(first, rotation) ^ invert,
        _rotate(second, rotation) ^ invert,
        i.I_ANDXri if complement else i.I_ORRXri,
    )


def _xor(value: int) -> Sequence | None:
    """Try the first three runs as the repeated smaller XOR mask."""
    size = element_size(value, 64)
    starts = value & ~_rotate(value, 1)
    count = (starts & ((1 << size) - 1)).bit_count()
    # The larger mask can add or remove one run per period.
    if count == 2:
        repeats = 1
    elif count == 3:
        repeats = 2
    else:
        repeats = 1 << ((count + 1).bit_length() - 1)
        if abs(count - repeats) > 1:
            return None
    period = size // repeats
    stride = _MASK // ((1 << period) - 1)
    for _ in range(3):
        if not starts:
            break
        start = (starts & -starts).bit_length() - 1
        length = _ones(_rotate(value, -start))
        small = _rotate(((stride << length) - stride) & _MASK, start)
        if pair := _logical_pair(small, value ^ small, i.I_EORXri):
            return pair
        starts &= starts - 1
    return None


def _shifted_copy(value: int, allow_keep: bool) -> Sequence | None:
    """Recover a MOVN base from the low bits of a shifted XOR or EON."""
    for shift in range(17, 48):
        for op, source in ((i.I_EORXrs, value), (i.I_EONXrs, ~value)):
            base = (source ^ (source << shift)) | 0xFFFFFFFF00000000
            result = (base ^ (base << shift)) & _MASK
            if result != source & _MASK:
                continue
            words = (base & _WORD, (base >> 16) & _WORD, _WORD, _WORD)
            if allow_keep or _WORD in words[:2]:
                return (*_wide(words, True), Move(op, 0, shift))
    return None


def materialize(value: int, width: int) -> Sequence:
    """Expand an integer of the given width to at most four instructions."""
    if width not in (32, 64):
        raise ValueError(f"unsupported integer width {width}")
    value &= (1 << width) - 1
    words = tuple((value >> shift) & _WORD for shift in range(0, width, 16))
    zeros, ones = words.count(0), words.count(_WORD)
    cost = len(words) - max(zeros, ones)
    # Prefer a single MOVZ or MOVN even for a logical immediate.
    if cost <= 1:
        return _wide(words, ones > zeros)
    encoding = encode_logical(value, width)
    if encoding is not None:
        return (Move(i.I_ORRWri if width == 32 else i.I_ORRXri, encoding),)
    if cost == 2:
        return _wide(words, ones > zeros)
    if pair := _one_patch(value):
        return pair
    pair = (
        _union(value, False)
        or _union(value, True)
        or _xor(value)
        or _shifted_copy(value, False)
    )
    if pair:
        return pair
    if cost == 3:
        return _wide(words, ones > zeros)
    triple = _two_patches(value, words) or _shifted_copy(value, True)
    if triple:
        return triple
    wide = _wide(words, False)
    if words[:2] == words[2:]:
        return (*wide[:2], Move(i.I_ORRXrs, 0, 32))
    return wide
