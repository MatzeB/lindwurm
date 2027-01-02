#!/usr/bin/env python3
"""Fuzz calls against llc: do caller and callee agree on the ABI?

    python scripts/abi_fuzz.py [--seed N] [--cases N] [--jobs N] [--cpu CPU]...
        [--case N] [--keep DIR] [--emit-only] [--compiler COMMAND] [--llc LLC]

Neither the verifier nor a program compiled by one compiler alone sees a
caller and a callee that disagree. Each case is a function of a random
signature in two modules: the callee's checks every lane of its arguments
against a pattern and returns another one, the caller's passes the patterns
and checks the result, values live across the call, the memory it passed
`byval` and the x87 stack. Both modules are compiled by us and by llc and
linked in all four ways; llc with llc is the control, and a case that fails
there says nothing about us. Every case runs in a process of its own.

A compile that ends in a ValueError, a NotImplementedError, a
RefusedInputError or an exception that says TODO is a refusal, counted by
its message; any other failure to
compile is an error of the compiler, like a wrong value or a crash of the
program. The exit status is 1 if there was an error.

A case follows from its seed, its number and the CPU alone, so `--case N`
repeats one; `--keep DIR` keeps the modules of the cases that failed, or of
all with `--emit-only`, which writes them without compiling. `--compiler`
runs another compiler instead of this one, as `COMMAND INPUT.ll -o OUT.s`.
`--cpu neoverse-v2` makes AArch64 Linux cases of integer types, run under
QEMU inside the flake's `aarch64` shell (scripts/aarch64_run.py);
`--cpu neoverse-v2-float` adds float types and variadic calls to them,
`--cpu neoverse-v2-vector` D and Q vectors and aggregates of them besides.
doc/abi_fuzz.md describes the cases and what they do not cover.
"""

from __future__ import annotations

import argparse
import contextlib
import os
import random
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import traceback
from collections import Counter
from collections.abc import Iterator, Sequence
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass, field
from itertools import starmap
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

HEADER = (
    'target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128'
    '-f80:128-n8:16:32:64-S128"\n'
    'target triple = "x86_64-unknown-linux-gnu"\n'
)

# The widest vector register and a feature that tells whether this machine
# runs code for the CPU.
CPUS: dict[str, tuple[int, str]] = {
    "x86-64": (128, "sse2"),
    "haswell": (256, "avx2"),
    "skylake-avx512": (512, "avx512vl"),
    "znver5": (512, "avx512_vp2intersect"),
}
# AArch64 CPUs and their triples, whose code QEMU runs
# (scripts/aarch64_run.py): integer types and the C conventions only.
AARCH64_CPUS: dict[str, str] = {
    "neoverse-v2": "aarch64-unknown-linux-gnu",
    "neoverse-v2-float": "aarch64-unknown-linux-gnu",
    "neoverse-v2-vector": "aarch64-unknown-linux-gnu",
}
# Opt-in names for cases with float, double, homogeneous float aggregates
# and variadic calls mixing them with integers, and the CPU they compile for.
AARCH64_FLOAT_CPUS: dict[str, str] = {
    "neoverse-v2-float": "neoverse-v2",
    "neoverse-v2-vector": "neoverse-v2",
}
# Opt-in names for cases with D and Q vectors and homogeneous aggregates of
# them besides the float types.
AARCH64_VECTOR_CPUS = frozenset({"neoverse-v2-vector"})
AARCH64_LAYOUT = (
    "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128"
    "-n32:64-S128-Fn32"
)


def header(cpu: str) -> str:
    """The target lines of a module for `cpu`."""
    if cpu not in AARCH64_CPUS:
        return HEADER
    return (
        f'target datalayout = "{AARCH64_LAYOUT}"\n'
        f'target triple = "{AARCH64_CPUS[cpu]}"\n'
    )


COMPILE_SECONDS = 120
RUN_SECONDS = 20


# Types


@dataclass(slots=True, frozen=True)
class Type:
    """An LLVM type: `int` and `float` scalars, `ptr`, `vector`, `struct`
    and `array`. `bits` is a scalar's width."""

    kind: str
    text: str
    bits: int = 0
    members: tuple[Type, ...] = ()


@dataclass(slots=True, frozen=True)
class Leaf:
    """A scalar of a value: `path` leads to its register-sized part through
    structs and arrays, `lane` is its place in a vector there."""

    path: tuple[int, ...]
    lane: int | None
    part: Type
    scalar: Type


def integer(bits: int) -> Type:
    return Type("int", f"i{bits}", bits)


def vector(count: int, element: Type) -> Type:
    return Type("vector", f"<{count} x {element.text}>", members=(element,) * count)


def array(count: int, element: Type) -> Type:
    return Type("array", f"[{count} x {element.text}]", members=(element,) * count)


def struct(members: Sequence[Type], packed: bool = False) -> Type:
    text = "{ " + ", ".join(m.text for m in members) + " }"
    return Type("struct", f"<{text}>" if packed else text, members=tuple(members))


HALF = Type("float", "half", 16)
BFLOAT = Type("float", "bfloat", 16)
FLOAT = Type("float", "float", 32)
DOUBLE = Type("float", "double", 64)
FP80 = Type("float", "x86_fp80", 80)
FP128 = Type("float", "fp128", 128)
POINTER = Type("ptr", "ptr", 64)

COMMON_SCALARS = (
    *(integer(n) for n in (1, 8, 16, 32, 64)),
    integer(32),
    integer(64),
    FLOAT,
    DOUBLE,
    DOUBLE,
    POINTER,
)
ODD_SCALARS = (
    *(integer(n) for n in (2, 3, 7, 9, 17, 24, 31, 33, 48, 63, 65, 96, 127)),
    *(integer(n) for n in (128, 128, 129, 200, 256)),
    HALF,
    BFLOAT,
    FP80,
    FP80,
    FP128,
)
COMMON_ELEMENTS = (*(integer(n) for n in (8, 16, 32, 64)), FLOAT, DOUBLE)
ODD_ELEMENTS = (integer(1), integer(1), integer(1), HALF, BFLOAT, POINTER, integer(7))


def leaves(typ: Type, path: tuple[int, ...] = ()) -> Iterator[Leaf]:
    """The scalars of a value of `typ`, in order."""
    if typ.kind == "vector":
        for lane, element in enumerate(typ.members):
            yield Leaf(path, lane, typ, element)
    elif typ.members:
        for index, member in enumerate(typ.members):
            yield from leaves(member, (*path, index))
    else:
        yield Leaf(path, None, typ, typ)


def widest_vector(typ: Type) -> int:
    """The bits of the widest vector in `typ`, as its lanes are passed."""
    if typ.kind != "vector":
        return max((widest_vector(m) for m in typ.members), default=0)
    count, bits = len(typ.members), typ.members[0].bits
    if bits == 1:
        return max(128, count * 8)
    size = 128
    while size < count * bits:
        size *= 2
    return size


# Values


def pattern(rng: random.Random, typ: Type) -> int:
    """Random bits of a scalar; a floating-point one is a normal number, whose
    bits every move keeps, through x87 registers too."""
    bits = rng.getrandbits(typ.bits)
    if typ.kind != "float":
        return bits
    exponent_bits = {"half": 5, "bfloat": 8, "float": 8, "double": 11}.get(typ.text, 15)
    mantissa_bits = typ.bits - 1 - exponent_bits
    exponent = rng.randrange(1, (1 << exponent_bits) - 1)
    mantissa = bits & ((1 << mantissa_bits) - 1)
    if typ is FP80:
        mantissa |= 1 << 63
    return (
        (bits >> (typ.bits - 1)) << (typ.bits - 1)
        | exponent << mantissa_bits
        | mantissa
    )


def scalar_literal(typ: Type, bits: int) -> str:
    """The constant of a scalar type with these bits."""
    if typ.kind == "int":
        if typ.bits == 1:
            return "true" if bits else "false"
        return str(bits - (1 << typ.bits) if bits >> (typ.bits - 1) else bits)
    if typ is POINTER:
        return f"inttoptr (i64 {bits} to ptr)"
    if typ is FLOAT:
        # Written as the double of the same value.
        exponent = (bits >> 23 & 0xFF) - 127 + 1023
        return f"0x{(bits >> 31) << 63 | exponent << 52 | (bits & 0x7FFFFF) << 29:016X}"
    if typ is FP128:
        return f"0xL{bits & (1 << 64) - 1:016X}{bits >> 64:016X}"
    prefix = {"half": "0xH", "bfloat": "0xR", "double": "0x", "x86_fp80": "0xK"}
    return f"{prefix[typ.text]}{bits:0{typ.bits // 4}X}"


def literal(typ: Type, values: Iterator[int]) -> str:
    """The constant of `typ` whose scalars have the next bits of `values`."""
    if not typ.members:
        return scalar_literal(typ, next(values))
    inner = ", ".join(f"{m.text} {literal(m, values)}" for m in typ.members)
    if typ.kind == "vector":
        return f"<{inner}>"
    if typ.kind == "array":
        return f"[{inner}]"
    return f"<{{ {inner} }}>" if typ.text.startswith("<") else f"{{ {inner} }}"


# Cases


@dataclass(slots=True)
class Argument:
    """A parameter: `typ` is what a `byval` or `sret` pointer points to."""

    name: str
    typ: Type
    values: list[int]
    attributes: str = ""
    role: str = "value"  # or "byval", "sret"
    # How its sender makes it: const, folded, chosen (a constant by a select or
    # a block argument), load, truncated (with other bits above it), lanes
    # (one by one), compare.
    source: str = "const"
    in_memory: bool = False  # the callee reads its lanes from a copy in memory
    variadic: bool = False
    align: int = 0

    def parameter_type(self) -> str:
        if self.role == "value":
            return f"{self.typ.text}{self.attributes}"
        align = f" align {self.align}" if self.align else ""
        return f"ptr {self.role}({self.typ.text}){align}"

    def llvm_type(self) -> str:
        return self.typ.text if self.role == "value" else "ptr"


@dataclass(slots=True)
class Case:
    """One function and the calls of it."""

    number: int
    cpu: str
    convention: str
    result: Argument | None  # None: void
    arguments: list[Argument]
    call: str  # direct, pointer, invoke, tail, musttail
    wrapper_convention: str
    live: list[Argument]  # what the caller keeps across the call
    clobber: bool  # the callee overwrites the registers it has to save
    write_byval: bool
    function_attributes: str
    salt: int  # of the choices made while writing the modules
    # A `tail` case whose wrapper gets the function as an argument, passes
    # it to a call and then jumps through it.
    target_argument: bool = False

    @property
    def variadic(self) -> bool:
        return any(a.variadic for a in self.arguments)

    def describe(self) -> str:
        result = "void" if self.result is None else self.result.parameter_type()
        arguments = ", ".join(
            ("... " if a.variadic else "") + a.parameter_type() for a in self.arguments
        )
        call = "tail through argument" if self.target_argument else self.call
        return f"{call} {self.convention} {result} ({arguments})"


def random_type(rng: random.Random, odd: bool, *, limit: int) -> Type:
    """A type of a value; `odd` allows the rare ones, `limit` bounds the bits
    of a vector."""
    kind = rng.random()
    if kind < (0.45 if odd else 0.6):
        return rng.choice(ODD_SCALARS if odd and rng.random() < 0.6 else COMMON_SCALARS)
    if kind < 0.85:
        if not odd:
            element = rng.choice(COMMON_ELEMENTS)
            sizes = [s for s in (128, 256, 512) if s <= limit]
            return vector(rng.choice(sizes) // element.bits, element)
        element = rng.choice(ODD_ELEMENTS if rng.random() < 0.6 else COMMON_ELEMENTS)
        counts = (1, 2, 2, 3, 4, 4, 5, 6, 8, 8, 12, 16, 32, 64)
        return vector(
            rng.choice([n for n in counts if n * element.bits <= max(limit, 256)]),
            element,
        )
    members = COMMON_SCALARS if not odd else (*COMMON_SCALARS, *ODD_SCALARS)
    if rng.random() < 0.3:
        return array(rng.randint(1, 4), rng.choice(members))
    types = [rng.choice(members) for _ in range(rng.randint(1, 4))]
    if odd and rng.random() < 0.3:
        types[rng.randrange(len(types))] = random_type(rng, False, limit=128)
    return struct(types, packed=odd and rng.random() < 0.15)


def narrow_type(rng: random.Random) -> Type:
    """Mostly an integer below 32 bits, which `signext` and `zeroext` extend."""
    if rng.random() < 0.2:
        return rng.choice(COMMON_SCALARS)
    return integer(rng.choice((1, 1, 8, 8, 8, 16, 16, 16, 2, 7, 9, 17, 31)))


def member_type(rng: random.Random) -> Type:
    """Mostly a struct of up to five members that compete for the same few
    registers: small integers, floating-point values, vectors, or members of
    which each crosses in another form."""
    if rng.random() < 0.25:
        return rng.choice(COMMON_SCALARS)
    small = [integer(n) for n in (1, 8, 8, 16, 32, 64)]
    floating = [FLOAT, FLOAT, DOUBLE, DOUBLE, HALF, BFLOAT]
    vectors = [vector(128 // element.bits, element) for element in COMMON_ELEMENTS]
    # Members no register holds as they are, and scalars beside them.
    awkward = [
        *(
            vector(rng.choice((1, 2, 2, 3, 3, 4, 5, 6, 7, 8, 12, 16)), element)
            for element in (*COMMON_ELEMENTS, *ODD_ELEMENTS[:-1])
        ),
        *rng.sample(ODD_SCALARS, 4),
        *rng.sample(COMMON_SCALARS, 2),
    ]
    pools = (
        small,
        floating,
        [*floating, *vectors],
        [*small, *floating, POINTER, FP80],
        awkward,
        awkward,
    )
    pool = rng.choice(pools)
    members = [rng.choice(pool) for _ in range(rng.randint(1, 5))]
    if rng.random() < 0.15:
        return array(len(members), members[0])
    return struct(members, packed=rng.random() < 0.1)


def memory_type(rng: random.Random) -> Type:
    """What a `byval` or `sret` pointer points to."""
    scalars = (*(integer(n) for n in (8, 16, 32, 64)), FLOAT, DOUBLE, POINTER, FP80)
    if rng.random() < 0.3:
        return array(rng.randint(1, 20), rng.choice(scalars[:4]))
    return struct([rng.choice(scalars) for _ in range(rng.randint(1, 6))])


def make_argument(rng: random.Random, name: str, typ: Type) -> Argument:
    argument = Argument(name, typ, [pattern(rng, leaf.scalar) for leaf in leaves(typ)])
    sources = ["const", "load", "lanes"]
    if typ.kind in ("struct", "array"):
        # Our compiler refuses most struct constants: not too many of them.
        sources = ["const"] + ["load", "lanes"] * 6
    if typ.kind == "int":
        sources += ["folded", "chosen", "truncated", "truncated"]
    if typ.kind == "vector" and typ.members[0].bits == 1:
        sources += ["compare", "compare"]
    argument.source = rng.choice(sources)
    argument.in_memory = rng.random() < 0.2
    if typ.kind == "int" and typ.bits < 32 and rng.random() < 0.5:
        argument.attributes = rng.choice((" zeroext", " signext"))
    return argument


def make_case(seed: int, number: int, cpu: str) -> Case:
    """The case `number` of `seed`. Its signature is the same for every CPU
    but for the width of its vectors."""
    case = _make_case(seed, number, cpu)
    if case.call == "tail" and not case.variadic:
        side = random.Random(f"target/{case.salt}")  # noqa: S311
        case.target_argument = side.random() < 0.5
    return case


def _make_case(seed: int, number: int, cpu: str) -> Case:
    rng = random.Random(f"{seed}/{number}")  # noqa: S311
    if cpu in AARCH64_CPUS:
        return make_aarch64_case(rng, number, cpu)
    limit = CPUS[cpu][0]
    family = rng.random()
    narrow, members = family < 0.25, 0.25 <= family < 0.45
    odd = family >= 0.45 and rng.random() < 0.45
    convention = "ccc"
    if rng.random() < 0.4:
        convention = rng.choice(
            (
                "fastcc",
                "fastcc",
                "coldcc",
                "preserve_mostcc",
                "preserve_allcc",
                "tailcc",
                "preserve_nonecc",
                "x86_64_sysvcc",
            )
        )
    variadic = convention == "ccc" and rng.random() < (0.35 if narrow else 0.2)
    arguments = []
    count = rng.choice((0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 12, 14, 18))
    for index in range(count):
        if rng.random() < 0.08:
            argument = make_argument(rng, f"a{index}", memory_type(rng))
            argument.role, argument.attributes = "byval", ""
            argument.align = rng.choice((0, 1, 4, 8, 8, 16, 32, 64))
        else:
            # One odd type among plain ones, or any: a type we refuse hides
            # the rest of its case.
            typ = (
                narrow_type(rng)
                if narrow
                else member_type(rng)
                if members
                else random_type(rng, odd and rng.random() < 0.35, limit=limit)
            )
            argument = make_argument(rng, f"a{index}", typ)
        if rng.random() < 0.04 and argument.typ.kind in ("int", "ptr"):
            argument.attributes += " inreg"
        arguments.append(argument)
    result = None
    if rng.random() < 0.12:
        result_memory = make_argument(rng, "sret", memory_type(rng))
        result_memory.role, result_memory.attributes = "sret", ""
        result_memory.align = rng.choice((8, 16))
        arguments.insert(0, result_memory)
    elif rng.random() < 0.85:
        result = make_argument(
            rng,
            "result",
            narrow_type(rng)
            if narrow
            else member_type(rng)
            if members
            else random_type(rng, odd and rng.random() < 0.5, limit=limit),
        )
    call = rng.choice(("direct", "direct", "pointer", "invoke", "tail", "musttail"))
    if variadic:
        for index in range(rng.randint(1, 12)):
            typ = rng.choice((integer(32), integer(64), DOUBLE, DOUBLE, POINTER))
            argument = make_argument(rng, f"v{index}", typ)
            argument.variadic, argument.in_memory = True, False
            arguments.append(argument)
        if call == "tail":
            call = "direct"
    live = [
        make_argument(rng, f"live{i}", rng.choice((integer(64), integer(64), DOUBLE)))
        for i in range(rng.choice((0, 2, 5, 9)))
    ]
    widest = max(
        (
            widest_vector(a.typ)
            for a in (*arguments, *([result] if result else []))
            if a.role == "value"
        ),
        default=0,
    )
    width = "" if rng.random() < 0.2 else f' "min-legal-vector-width"="{widest}"'
    return Case(
        number,
        cpu,
        convention,
        result,
        arguments,
        call,
        convention if call == "musttail" or rng.random() < 0.5 else "ccc",
        live,
        rng.random() < 0.5,
        rng.random() < 0.5,
        f'noinline "target-cpu"="{cpu}"{width}',
        rng.getrandbits(32),
    )


AARCH64_SCALARS = (
    *(integer(n) for n in (1, 8, 16, 32, 64, 32, 64)),
    *(integer(n) for n in (2, 7, 9, 17, 24, 31, 33, 48, 63)),
    integer(128),
    integer(128),
    POINTER,
)


# Integers wider than 64 bits but i128, in one X register for each 64 bits
# begun, the first even on Linux, the rest free to continue on the stack.
AARCH64_WIDE = tuple(integer(n) for n in (65, 96, 127, 129, 192, 200, 256, 300))

AARCH64_FLOATS = (FLOAT, DOUBLE)


def aarch64_float_type(rng: random.Random) -> Type:
    """A float or double, a homogeneous aggregate of one to four of them,
    an aggregate of five, or one mixing them with integers."""
    kind = rng.random()
    scalar = rng.choice(AARCH64_FLOATS)
    if kind < 0.35:
        return scalar
    if kind < 0.55:
        return array(rng.randint(1, 4), scalar)
    if kind < 0.75:
        return struct([scalar] * rng.randint(1, 4))
    if kind < 0.8:
        return struct([scalar] * 5)
    if kind < 0.85:
        return struct([array(2, scalar), scalar])
    pool = [*AARCH64_FLOATS, *AARCH64_SCALARS[:7]]
    return struct([rng.choice(pool) for _ in range(rng.randint(2, 4))])


def aarch64_vector_type(rng: random.Random) -> Type:
    """A D or Q vector of integer, float or double lanes or one that fills
    no register (narrower, wider, an odd number of lanes or of pointers), a
    homogeneous aggregate of one to four of them, a struct of five, which is
    none, or a struct mixing one with a float or an integer."""
    element = rng.choice(COMMON_ELEMENTS)
    single = vector(rng.choice((64, 128, 128)) // element.bits, element)
    if rng.random() < 0.3:
        element = rng.choice((*COMMON_ELEMENTS, POINTER))
        single = vector(rng.choice((1, 2, 3, 4, 5, 6, 8, 16, 32)), element)
    kind = rng.random()
    if kind < 0.4:
        return single
    if kind < 0.6:
        return array(rng.randint(1, 4), single)
    if kind < 0.8:
        return struct([single] * rng.randint(1, 4))
    if kind < 0.85:
        return struct([single] * 5)
    pool = [single, *AARCH64_FLOATS, integer(32), integer(64), POINTER]
    return struct([single, *(rng.choice(pool) for _ in range(rng.randint(1, 3)))])


def aarch64_variadic_vector_type(rng: random.Random) -> Type:
    """A variadic argument of the vector mode: a D or Q vector, an array of
    one to four floats, doubles or such vectors (an HFA or HVA as Clang
    passes it), an i128 or a [2 x i64]."""
    element = rng.choice(COMMON_ELEMENTS)
    single = vector(rng.choice((64, 128)) // element.bits, element)
    kind = rng.random()
    if kind < 0.35:
        return single
    if kind < 0.8:
        member = rng.choice((single, FLOAT, DOUBLE))
        return array(rng.randint(1, 4), member)
    return rng.choice((integer(128), array(2, integer(64))))


def aarch64_type(
    rng: random.Random, *, floating: bool = False, vectors: bool = False
) -> Type:
    """A scalar, an i128 or a struct or array of them; with `floating`,
    half the time a float type of aarch64_float_type(); with `vectors`, a
    third of the time a vector type of aarch64_vector_type()."""
    if vectors and rng.random() < 1 / 3:
        return aarch64_vector_type(rng)
    if floating and rng.random() < 0.5:
        return aarch64_float_type(rng)
    kind = rng.random()
    if kind < 0.1:
        return rng.choice(AARCH64_WIDE)
    if kind < 0.55:
        return rng.choice(AARCH64_SCALARS)
    if kind < 0.75:
        return array(rng.randint(1, 4), rng.choice(AARCH64_SCALARS[:-3]))
    members = (*AARCH64_SCALARS, *AARCH64_WIDE[:2])
    return struct([rng.choice(members) for _ in range(rng.randint(1, 4))])


def _wide_members(rng: random.Random) -> list[Type]:
    """Members of a struct in nine to twelve registers."""
    members: list[Type] = []
    registers = 0
    goal = rng.randint(9, 12)
    while registers < goal:
        typ = rng.choice(AARCH64_SCALARS)
        members.append(typ)
        registers += 2 if typ.text == "i128" else 1
    return members


def make_aarch64_case(rng: random.Random, number: int, cpu: str) -> Case:
    """A case of the integer subset the AArch64 target compiles, or with an
    AARCH64_FLOAT_CPUS name of float types and variadic calls too."""
    floating = cpu in AARCH64_FLOAT_CPUS
    vectors = cpu in AARCH64_VECTOR_CPUS
    convention = rng.choice(("ccc", "ccc", "ccc", "fastcc"))
    arguments = []
    for index in range(rng.choice((0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 14))):
        argument = make_argument(
            rng, f"a{index}", aarch64_type(rng, floating=floating, vectors=vectors)
        )
        arguments.append(argument)
    result = None
    if rng.random() < 0.1:
        memory = struct(
            [rng.choice(AARCH64_SCALARS[:7]) for _ in range(rng.randint(1, 6))]
        )
        result_memory = make_argument(rng, "sret", memory)
        result_memory.role, result_memory.attributes = "sret", ""
        result_memory.align = 8
        arguments.insert(0, result_memory)
    elif rng.random() < 0.85:
        result = make_argument(
            rng, "result", aarch64_type(rng, floating=floating, vectors=vectors)
        )
        # A result for which X0 through X7 do not suffice returns in memory.
        # Its own generator leaves the cases of `rng` as they were.
        wide = random.Random(repr(rng.getstate()))  # noqa: S311
        if wide.random() < 0.1:
            result = make_argument(wide, "result", struct(_wide_members(wide)))
    call = rng.choice(("direct", "direct", "pointer", "tail"))
    if floating and convention == "ccc" and rng.random() < 0.3:
        for index in range(rng.randint(1, 12)):
            typ = rng.choice((integer(32), integer(64), DOUBLE, DOUBLE, POINTER))
            if vectors and rng.random() < 0.5:
                typ = aarch64_variadic_vector_type(rng)
            argument = make_argument(rng, f"v{index}", typ)
            argument.variadic, argument.in_memory = True, False
            arguments.append(argument)
        if call == "tail":
            call = "direct"
    live = [
        make_argument(
            rng,
            f"live{i}",
            rng.choice(
                (integer(64), integer(64), DOUBLE)
                + ((vector(4, FLOAT), vector(2, integer(64))) if vectors else ())
            )
            if floating
            else integer(64),
        )
        for i in range(rng.choice((0, 2, 5, 9)))
    ]
    return Case(
        number,
        cpu,
        convention,
        result,
        arguments,
        call,
        convention if rng.random() < 0.5 else "ccc",
        live,
        False,
        False,
        f'noinline "target-cpu"="{AARCH64_FLOAT_CPUS.get(cpu, cpu)}"',
        rng.getrandbits(32),
    )


# Modules


@dataclass(slots=True)
class Writer:
    """The text of a module: globals, and the body of the function being
    written."""

    prefix: str
    rng: random.Random
    globals: list[str] = field(default_factory=list)
    lines: list[str] = field(default_factory=list)
    names: int = 0

    def emit(self, text: str) -> None:
        self.lines.append(f"  {text}")

    def value(self, text: str) -> str:
        self.names += 1
        name = f"%t{self.names}"
        self.emit(f"{name} = {text}")
        return name

    def constant_global(self, typ: Type, text: str) -> str:
        """A variable with this initializer, which the compiler has to load:
        it may have been written."""
        name = f"@{self.prefix}.{len(self.globals)}"
        self.globals.append(f"{name} = global {typ.text} {text}, align 16")
        return name

    def text_global(self, text: str) -> str:
        name = f"@{self.prefix}.{len(self.globals)}"
        self.globals.append(
            f'{name} = private constant [{len(text) + 1} x i8] c"{text}\\00"'
        )
        return name


def make_value(w: Writer, argument: Argument) -> str:
    """The operand with the pattern of `argument`, made as it asks."""
    typ, values = argument.typ, argument.values
    if argument.source == "const":
        return literal(typ, iter(values))
    if argument.source == "load":
        name = w.constant_global(typ, literal(typ, iter(values)))
        return w.value(f"load {typ.text}, ptr {name}, align 16")
    if argument.source == "folded":
        # A constant only once it is computed, which llvm2mir does.
        added = w.rng.getrandbits(typ.bits)
        wrapped = (values[0] - added) & (1 << typ.bits) - 1
        left, right = scalar_literal(typ, wrapped), scalar_literal(typ, added)
        return w.value(f"add {typ.text} {left}, {right}")
    if argument.source == "chosen":
        name = w.constant_global(integer(8), "1")
        byte = w.value(f"load volatile i8, ptr {name}")
        condition = w.value(f"icmp ne i8 {byte}, 0")
        wanted = scalar_literal(typ, values[0])
        other = scalar_literal(typ, w.rng.getrandbits(typ.bits))
        return w.value(
            f"select i1 {condition}, {typ.text} {wanted}, {typ.text} {other}"
        )
    if argument.source == "truncated":
        wide = integer(64 if typ.bits < 64 else typ.bits + 64)
        bits = w.rng.getrandbits(wide.bits - typ.bits) << typ.bits | values[0]
        name = w.constant_global(wide, scalar_literal(wide, bits))
        operand = w.value(f"load {wide.text}, ptr {name}, align 16")
        return w.value(f"trunc {wide.text} {operand} to {typ.text}")
    if argument.source == "compare":
        lane = integer(w.rng.choice((8, 16, 32, 64)))
        wide = vector(len(typ.members), lane)
        compared = [0 if v else w.rng.randrange(1, 100) for v in values]
        name = w.constant_global(wide, literal(wide, iter(compared)))
        operand = w.value(f"load {wide.text}, ptr {name}, align 16")
        return w.value(f"icmp eq {wide.text} {operand}, zeroinitializer")
    result, part, part_path = "poison", "poison", None
    parts = [
        (leaf, scalar_literal(leaf.scalar, value))
        for leaf, value in zip(leaves(typ), values, strict=True)
    ]
    if not typ.members:
        if typ.kind != "int" or typ.bits in (8, 16, 32, 64, 128):
            name = w.constant_global(typ, parts[0][1])
            return w.value(f"load volatile {typ.text}, ptr {name}, align 16")
        # A volatile access of an odd width may be refused (AArch64 does);
        # a whole memory width, truncated, keeps the value just as opaque.
        wide = integer(next(b for b in (8, 16, 32, 64, 128, 256, 512) if b >= typ.bits))
        name = w.constant_global(wide, scalar_literal(wide, values[0]))
        loaded = w.value(f"load volatile {wide.text}, ptr {name}, align 16")
        if wide.bits == typ.bits:
            return loaded
        return w.value(f"trunc {wide.text} {loaded} to {typ.text}")
    for index, (leaf, text) in enumerate(parts):
        if w.rng.random() < 0.5:
            name = w.constant_global(leaf.scalar, text)
            text = w.value(f"load {leaf.scalar.text}, ptr {name}, align 16")
        if leaf.lane is not None:
            if part_path != leaf.path or leaf.lane == 0:
                part, part_path = "poison", leaf.path
            part = w.value(
                f"insertelement {leaf.part.text} {part}, {leaf.scalar.text} {text}, "
                f"i32 {leaf.lane}"
            )
            last = index + 1 == len(parts) or parts[index + 1][0].lane in (None, 0)
            if not last:
                continue
            text = part
        if not leaf.path:
            result = text
            continue
        path = ", ".join(map(str, leaf.path))
        result = w.value(
            f"insertvalue {typ.text} {result}, {leaf.part.text} {text}, {path}"
        )
    return result


def part_operands(
    w: Writer, argument: Argument, operand: str, pointer: bool
) -> Iterator[tuple[Leaf, int, str]]:
    """Each scalar of the value `operand`, or of the one it points to, with
    its pattern and an operand of its part."""
    typ = argument.typ
    part, part_path = operand, None
    for leaf, value in zip(leaves(typ), argument.values, strict=True):
        if leaf.path != part_path:
            part_path = leaf.path
            if pointer:
                indices = "".join(f", i32 {i}" for i in leaf.path)
                address = (
                    w.value(f"getelementptr {typ.text}, ptr {operand}, i32 0{indices}")
                    if leaf.path
                    else operand
                )
                part = w.value(f"load {leaf.part.text}, ptr {address}, align 1")
            elif leaf.path:
                path = ", ".join(map(str, leaf.path))
                part = w.value(f"extractvalue {typ.text} {operand}, {path}")
        yield leaf, value, part


def scalar_bits(w: Writer, typ: Type, operand: str) -> str:
    """The bits of a scalar as an integer of its width."""
    if typ is POINTER:
        return w.value(f"ptrtoint ptr {operand} to i64")
    if typ.kind == "float":
        return w.value(f"bitcast {typ.text} {operand} to i{typ.bits}")
    return operand


def check_words(
    w: Writer,
    name: str,
    lane: int,
    bits: int,
    operand: str,
    value: int,
    *,
    signed: bool,
) -> None:
    """Report unless the i`bits` `operand` is `value`, in words of 64 bits."""
    wanted = value
    if signed and value >> (bits - 1):
        wanted -= 1 << bits
    text = f"i{bits} {operand}"
    words = -(-bits // 64)
    if bits % 64:
        extend = "sext" if signed else "zext"
        operand = w.value(f"{extend} {text} to i{words * 64}")
        text = f"i{words * 64} {operand}"
    for word in range(words):
        part = operand
        if words > 1:
            part = operand
            if word:
                part = w.value(f"lshr {text}, {word * 64}")
            part = w.value(f"trunc i{words * 64} {part} to i64")
        expected = wanted >> (word * 64) & (1 << 64) - 1
        if expected >> 63:
            expected -= 1 << 64
        w.emit(
            f"call void @abi_check(ptr {name}, i32 {lane}, i64 {part}, i64 {expected})"
        )


def check_value(w: Writer, argument: Argument, operand: str, where: str) -> None:
    """Report every scalar of `operand` that is not the one of `argument`.
    A vector of more than eight lanes reports eight of them together."""
    name = w.text_global(f"{where} {argument.name}")
    pointer = argument.role != "value"
    if not pointer and argument.in_memory:
        typ = argument.typ
        if all(leaf.scalar.bits % 8 == 0 for leaf in leaves(typ)):
            slot = w.value(f"alloca {typ.text}, align 16")
            w.emit(f"store {typ.text} {operand}, ptr {slot}, align 16")
            operand, pointer = slot, True
    signed = argument.attributes.startswith(" signext")
    wrong: str | None = None
    for lane, (leaf, value, part) in enumerate(
        part_operands(w, argument, operand, pointer)
    ):
        scalar = leaf.scalar
        if leaf.lane is not None:
            part = w.value(f"extractelement {leaf.part.text} {part}, i32 {leaf.lane}")
        bits = scalar_bits(w, scalar, part)
        if leaf.lane is None or len(leaf.part.members) <= 8 or scalar.bits > 64:
            check_words(w, name, lane, scalar.bits, bits, value, signed=signed)
            continue
        wanted = scalar_literal(integer(scalar.bits), value)
        difference = w.value(f"xor i{scalar.bits} {bits}, {wanted}")
        if scalar.bits < 64:
            difference = w.value(f"zext i{scalar.bits} {difference} to i64")
        wrong = (
            difference if wrong is None else w.value(f"or i64 {wrong}, {difference}")
        )
        if leaf.lane % 8 == 7 or leaf.lane + 1 == len(leaf.part.members):
            w.emit(f"call void @abi_check(ptr {name}, i32 {lane}, i64 {wrong}, i64 0)")
            wrong = None


def store_value(w: Writer, argument: Argument, pointer: str) -> None:
    """Write the pattern of `argument` to memory."""
    for leaf, value in zip(leaves(argument.typ), argument.values, strict=True):
        indices = "".join(f", i32 {i}" for i in leaf.path)
        address = w.value(
            f"getelementptr {argument.typ.text}, ptr {pointer}, i32 0{indices}"
        )
        text = scalar_literal(leaf.scalar, value)
        w.emit(f"store {leaf.scalar.text} {text}, ptr {address}, align 1")


RUNTIME_DECLARATIONS = """\
declare void @abi_check(ptr, i32, i64, i64)
declare void @abi_aligned(ptr, ptr)
declare void @abi_touch(ptr)
declare void @abi_x87(ptr)
declare void @llvm.va_start.p0(ptr)
declare void @llvm.va_end.p0(ptr)
"""

CLOBBERED = ("rbx", "r12", "r13", "r14", "r15")


def _aapcs_fp_member(typ: Type) -> bool:
    return typ.kind == "float" or (
        typ.kind == "vector" and len(typ.members) * typ.members[0].bits in (64, 128)
    )


def _aapcs_bytes(typ: Type) -> tuple[int, int]:
    """Size and alignment in memory of the types aapcs_va_arg() reads."""
    if typ.kind in ("array", "struct"):
        size, align = _aapcs_bytes(typ.members[0])
        return size * len(typ.members), align
    if typ.kind == "vector":
        size = len(typ.members) * typ.members[0].bits // 8
        return size, size
    size = typ.bits // 8
    return size, size


def _aapcs_fp_member(typ: Type) -> bool:
    return typ.kind == "float" or (
        typ.kind == "vector" and len(typ.members) * typ.members[0].bits in (64, 128)
    )


def _aapcs_bytes(typ: Type) -> tuple[int, int]:
    """Size and alignment in memory of the types aapcs_va_arg() reads."""
    if typ.kind == "array":
        size, align = _aapcs_bytes(typ.members[0])
        return size * len(typ.members), align
    if typ.kind == "vector":
        size = len(typ.members) * typ.members[0].bits // 8
        return size, size
    size = typ.bits // 8
    return size, size


def aapcs_va_arg(w: Writer, va_list: str, typ: Type) -> str:
    """The next variadic `typ` read from an AAPCS64 va_list as Clang reads
    it (EmitAAPCSVAArg): from the general or the FP/SIMD register save area
    while the registers it needs fit, else from the stack. A scalar, an
    i128 or a [2 x i64] takes general registers, an i128 from an even one;
    a float, a D or Q vector or an array of up to four of one of those
    takes FP/SIMD registers, sixteen bytes apart in the save area. On the
    stack it starts at sixteen when its type is that aligned and takes a
    multiple of eight bytes. LLVM's own va_arg takes the list for a
    pointer."""
    members = list(typ.members) if typ.kind == "array" else [typ]
    floating = _aapcs_fp_member(members[0])
    size, align = _aapcs_bytes(typ)
    if floating:
        registers, step = len(members), 16
    else:
        registers, step = (size + 7) // 8, 8
    # __stack, __gr_top, __vr_top, __gr_offs, __vr_offs
    top = w.value(f"getelementptr i8, ptr {va_list}, i64 {16 if floating else 8}")
    offs = w.value(f"getelementptr i8, ptr {va_list}, i64 {28 if floating else 24}")
    offset = w.value(f"load i32, ptr {offs}")
    in_area = w.value(f"icmp slt i32 {offset}, 0")
    offset_in = offset
    if not floating and align > 8:
        rounded = w.value(f"add i32 {offset}, 15")
        offset_in = w.value(f"and i32 {rounded}, -16")
    after = w.value(f"add i32 {offset_in}, {registers * step}")
    fits = w.value(f"icmp sle i32 {after}, 0")
    from_area = w.value(f"and i1 {in_area}, {fits}")
    kept = w.value(f"select i1 {in_area}, i32 {after}, i32 {offset}")
    w.emit(f"store i32 {kept}, ptr {offs}")
    base = w.value(f"load ptr, ptr {top}")
    wide = w.value(f"sext i32 {offset_in} to i64")
    saved = w.value(f"getelementptr i8, ptr {base}, i64 {wide}")
    cursor = w.value(f"load ptr, ptr {va_list}")
    stack = cursor
    if align > 8:
        # Only a read from the stack aligns the cursor.
        address = w.value(f"ptrtoint ptr {cursor} to i64")
        up = w.value(f"add i64 {address}, 15")
        down = w.value(f"and i64 {up}, -16")
        stack = w.value(f"inttoptr i64 {down} to ptr")
    slot = max(8, (size + 7) // 8 * 8)
    following = w.value(f"getelementptr i8, ptr {stack}, i64 {slot}")
    next_stack = w.value(f"select i1 {from_area}, ptr {cursor}, ptr {following}")
    w.emit(f"store ptr {next_stack}, ptr {va_list}")
    if not floating or typ.kind != "array":
        address = w.value(f"select i1 {from_area}, ptr {saved}, ptr {stack}")
        return w.value(f"load {typ.text}, ptr {address}")
    member_size, _ = _aapcs_bytes(members[0])
    whole = "poison"
    for index, member in enumerate(members):
        in_registers = w.value(f"getelementptr i8, ptr {saved}, i64 {16 * index}")
        in_stack = w.value(f"getelementptr i8, ptr {stack}, i64 {member_size * index}")
        address = w.value(f"select i1 {from_area}, ptr {in_registers}, ptr {in_stack}")
        loaded = w.value(f"load {member.text}, ptr {address}")
        whole = w.value(
            f"insertvalue {typ.text} {whole}, {member.text} {loaded}, {index}"
        )
    return whole


def definition_parameters(case: Case) -> str:
    parameters = [
        f"{a.parameter_type()} %{a.name}" for a in case.arguments if not a.variadic
    ]
    if case.variadic:
        parameters.append("...")
    return ", ".join(parameters)


def declaration_parameters(case: Case) -> str:
    parameters = [a.parameter_type() for a in case.arguments if not a.variadic]
    if case.variadic:
        parameters.append("...")
    return ", ".join(parameters)


def result_type(case: Case, *, attributes: bool) -> str:
    if case.result is None:
        return "void"
    prefix = case.result.attributes.strip() + " " if case.result.attributes else ""
    return (prefix if attributes else "") + case.result.typ.text


def boolean_probe(case: Case) -> str:
    """Read both argument bytes, then produce a boolean from a dirty word."""
    if case.cpu not in AARCH64_CPUS:
        return ""
    n = case.number
    return rf"""
define i1 @bool{n}(i8 %reg, i32 %word, i64, i64, i64, i64, i64, i64, i8 %stack) #0 {{
  %a = zext i8 %reg to i64
  %b = zext i8 %stack to i64
  call void @abi_check(ptr @boolname{n}, i32 0, i64 %a, i64 {case.salt & 1})
  call void @abi_check(ptr @boolname{n}, i32 1, i64 %b, i64 {1 - (case.salt & 1)})
  %bit = trunc i32 %word to i1
  ret i1 %bit
}}
@boolname{n} = private constant [10 x i8] c"bool args\00"
"""


def check_boolean(w: Writer, case: Case, where: str) -> None:
    """Compile the two sides separately so that each observes a whole byte."""
    name = f"@bool{case.number}"
    w.globals.append(f"declare i8 {name}(i1, i32, i64, i64, i64, i64, i64, i64, i1)")
    address = w.constant_global(integer(32), str((case.salt & 0x7FFFFFFF) | 6))
    word = w.value(f"load volatile i32, ptr {address}")
    other = w.value(f"xor i32 {word}, 1")
    reg = w.value(f"trunc i32 {word} to i1")
    stack = w.value(f"trunc i32 {other} to i1")
    result = w.value(
        f"call i8 {name}(i1 {reg}, i32 {word}, i64 0, i64 0, i64 0, i64 0, "
        f"i64 0, i64 0, i1 {stack})"
    )
    label = w.text_global(where + " bool result")
    check_words(w, label, 0, 8, result, case.salt & 1, signed=False)


# Widths an AArch64 caller or callee extends to 32 bits at most, leaving
# the upper half of X open (AAPCS64), and how the other side reads them.
DIRTY_BITS = (1, 2, 7, 8, 9, 16, 17, 24, 31)
DIRTY_SHAPES = ("zext", "sext", "zext32", "sext32", "select", "phi", "freeze")


@dataclass(slots=True)
class DirtyProbe:
    """A narrow value in a register whose upper bits are dirty, as far as
    the ABI allows: a result declared `zeroext` or `signext` is extended to
    32 bits only, a plain argument not at all."""

    bits: int
    attribute: str  # "", "zeroext" or "signext"
    value: int
    register: int  # all of X as the sender leaves it
    shapes: list[str]

    @property
    def text(self) -> str:
        """As a result type: the attribute first."""
        prefix = f"{self.attribute} " if self.attribute else ""
        return f"{prefix}i{self.bits}"

    @property
    def parameter(self) -> str:
        """As a parameter type: the attribute after the type."""
        return f"i{self.bits} {self.attribute}".rstrip()


def dirty_probe(case: Case, *, result: bool) -> DirtyProbe:
    rng = random.Random(f"dirty/{'result' if result else 'argument'}/{case.salt}")  # noqa: S311
    bits = rng.choice(DIRTY_BITS)
    attributes = ("zeroext", "signext") if result else ("", "zeroext", "signext")
    attribute = rng.choice(attributes)
    value = rng.getrandbits(bits)
    if attribute:
        low = value
        if attribute == "signext" and value >> (bits - 1):
            low = (value - (1 << bits)) & 0xFFFFFFFF
        register = low | (rng.getrandbits(32) | 1) << 32
    else:
        register = value | (rng.getrandbits(64 - bits) | 1) << bits
    shapes = rng.sample(DIRTY_SHAPES, 3)
    return DirtyProbe(bits, attribute, value, register & (1 << 64) - 1, shapes)


def _signed64(value: int) -> int:
    value &= (1 << 64) - 1
    return value - (1 << 64) if value >> 63 else value


def read_dirty(w: Writer, probe: DirtyProbe, operand: str, where: str) -> None:
    """Read the narrow `operand` in the probe's shapes, each of which needs
    all of X, and report a wrong value."""
    n = probe.bits
    narrow = f"i{n} {operand}"
    signed = probe.value - (1 << n) if probe.value >> (n - 1) else probe.value
    for lane, shape in enumerate(probe.shapes):
        if shape == "zext":
            got, want = w.value(f"zext {narrow} to i64"), probe.value
        elif shape == "sext":
            got, want = w.value(f"sext {narrow} to i64"), signed
        elif shape == "zext32":
            word = w.value(f"zext {narrow} to i32")
            got, want = w.value(f"zext i32 {word} to i64"), probe.value
        elif shape == "sext32":
            word = w.value(f"sext {narrow} to i32")
            got, want = w.value(f"zext i32 {word} to i64"), signed & 0xFFFFFFFF
        elif shape == "freeze":
            frozen = w.value(f"freeze {narrow}")
            got, want = w.value(f"zext i{n} {frozen} to i64"), probe.value
        else:
            flag = w.constant_global(integer(8), "1")
            byte = w.value(f"load volatile i8, ptr {flag}")
            condition = w.value(f"trunc i8 {byte} to i1")
            if shape == "select":
                chosen = w.value(f"select i1 {condition}, {narrow}, i{n} 0")
            else:
                label = f"{w.prefix}.dirty{lane}"
                w.emit(f"br i1 {condition}, label %{label}.a, label %{label}.b")
                w.lines += [
                    f"{label}.a:",
                    f"  br label %{label}.e",
                    f"{label}.b:",
                    f"  br label %{label}.e",
                    f"{label}.e:",
                ]
                chosen = w.value(
                    f"phi i{n} [ {operand}, %{label}.a ], [ 0, %{label}.b ]"
                )
            got, want = w.value(f"sext i{n} {chosen} to i64"), signed
        name = w.text_global(f"{where} dirty {probe.text} {shape}")
        w.emit(
            f"call void @abi_check(ptr {name}, i32 {lane}, i64 {got}, "
            f"i64 {_signed64(want)})"
        )


def dirty_callee(case: Case) -> str:
    """The callee module's side of both probes: a result left dirty above
    its extension, and a narrow argument read from a dirty register."""
    if case.cpu not in AARCH64_CPUS:
        return ""
    n = case.number
    result = dirty_probe(case, result=True)
    argument = dirty_probe(case, result=False)
    w = Writer(f"da{n}", random.Random(0))  # noqa: S311
    read_dirty(w, argument, "%x", f"case {n} callee")
    body = "\n".join(w.lines)
    return (
        f"define i64 @dirty_result{n}() #0 {{\n"
        f"  ret i64 {_signed64(result.register)}\n}}\n\n"
        + "\n".join(w.globals)
        + f"\ndefine void @dirty_argument{n}({argument.parameter} %x) #0 {{\n"
        f"{body}\n  ret void\n}}\n\n"
    )


def check_dirty(w: Writer, case: Case, where: str) -> None:
    """The caller module's side of both probes (`dirty_callee()`)."""
    n = case.number
    result = dirty_probe(case, result=True)
    argument = dirty_probe(case, result=False)
    w.globals.append(f"declare {result.text} @dirty_result{n}()")
    w.globals.append(f"declare void @dirty_argument{n}(i64)")
    value = w.value(f"call {result.text} @dirty_result{n}()")
    read_dirty(w, result, value, where)
    w.emit(f"call void @dirty_argument{n}(i64 {_signed64(argument.register)})")


def callee_module(case: Case) -> str:
    """The module that defines the function."""
    w = Writer(f"g{case.number}", random.Random(f"callee/{case.salt}"))  # noqa: S311
    number = case.number
    where = f"case {number} callee"
    slot = w.value("alloca i64, align 16")
    w.emit(f"call void @abi_aligned(ptr {w.text_global(where + ' stack')}, ptr {slot})")
    if case.clobber:
        code = "; ".join(f"movq $$-1, %{r}" for r in CLOBBERED)
        clobbers = ",".join(f"~{{{r}}}" for r in CLOBBERED)
        w.emit(f'call void asm sideeffect "{code}", "{clobbers}"()')
    fixed = [a for a in case.arguments if not a.variadic and a.role != "sret"]
    w.rng.shuffle(fixed)
    for argument in fixed:
        check_value(w, argument, f"%{argument.name}", where)
    for argument in fixed:
        if argument.role == "byval" and case.write_byval:
            w.emit(f"store i8 85, ptr %{argument.name}, align 1")
    if case.cpu in AARCH64_FLOAT_CPUS:
        # Floats again, live over all the calls above: one that arrived on
        # the stack is loaded a second time from its incoming slot.
        for argument in fixed:
            if argument.role == "value" and any(
                leaf.scalar.kind == "float" for leaf in leaves(argument.typ)
            ):
                check_value(w, argument, f"%{argument.name}", where + " again")
    if case.variadic:
        size = 32 if case.cpu in AARCH64_CPUS else 24
        arguments = w.value(f"alloca [{size} x i8], align 16")
        w.emit(f"call void @llvm.va_start.p0(ptr {arguments})")
        for argument in case.arguments:
            if not argument.variadic:
                continue
            if case.cpu in AARCH64_CPUS:
                operand = aapcs_va_arg(w, arguments, argument.typ)
            else:
                operand = w.value(f"va_arg ptr {arguments}, {argument.typ.text}")
            check_value(w, argument, operand, where)
        w.emit(f"call void @llvm.va_end.p0(ptr {arguments})")
    for argument in case.arguments:
        if argument.role == "sret":
            store_value(w, argument, f"%{argument.name}")
    if case.result is None:
        w.emit("ret void")
    else:
        operand = make_value(w, case.result)
        w.emit(f"ret {case.result.typ.text} {operand}")
    body = "\n".join(w.lines)
    return (
        f"; {case.describe()}\n{header(case.cpu)}\n{RUNTIME_DECLARATIONS}\n"
        + "\n".join(w.globals)
        + f"\n\ndefine {case.convention} {result_type(case, attributes=True)} "
        f"@f{number}({definition_parameters(case)}) #0 {{\n{body}\n}}\n\n"
        + boolean_probe(case)
        + dirty_callee(case)
        + f"attributes #0 = {{ {case.function_attributes} }}\n"
    )


def call_text(
    case: Case, convention: str, callee: str, operands: list[str], leading: str = ""
) -> str:
    """`CC TYPE CALLEE(ARGUMENTS)` of a call of the case's signature, after
    `leading` arguments."""
    typ = result_type(case, attributes=True)
    if case.variadic:
        fixed = [a.llvm_type() for a in case.arguments if not a.variadic]
        typ += f" ({', '.join([*fixed, '...'])})"
    passed = ", ".join(
        [
            *([leading] if leading else []),
            *(
                f"{a.parameter_type()} {operand}"
                for a, operand in zip(case.arguments, operands, strict=True)
            ),
        ]
    )
    return f"{convention} {typ} {callee}({passed})"


def wrapper(case: Case) -> str:
    """A function of the same signature that ends in a call of the case's."""
    named = [a for a in case.arguments if not a.variadic]
    if case.variadic:
        fixed = ", ".join([*(a.llvm_type() for a in named), "..."])
        typ = f"{result_type(case, attributes=True)} ({fixed})"
    else:
        typ = result_type(case, attributes=True)
    passed = [f"{a.parameter_type()} %{a.name}" for a in named]
    if case.variadic:
        passed.append("...")
    target, parameters, before = f"@f{case.number}", definition_parameters(case), ""
    if case.target_argument:
        # The target arrives in a register and has to survive a call.
        target = "%target"
        parameters = ", ".join(p for p in ("ptr %target", parameters) if p)
        before = "  call void @abi_touch(ptr %target)\n"
    call = f"{case.call} call {case.convention} {typ} {target}({', '.join(passed)})"
    if case.result is None:
        body = f"{before}  {call}\n  ret void"
    else:
        body = f"{before}  %r = {call}\n  ret {case.result.typ.text} %r"
    return (
        f"define {case.wrapper_convention} {result_type(case, attributes=True)} "
        f"@w{case.number}({parameters}) #0 {{\n{body}\n}}\n\n"
    )


def caller_module(case: Case) -> str:
    """The module that calls the function, from `@tN`."""
    w = Writer(f"c{case.number}", random.Random(f"caller/{case.salt}"))  # noqa: S311
    number = case.number
    where = f"case {number} caller"
    live = []
    for argument in case.live:
        text = literal(argument.typ, iter(argument.values))
        name = w.constant_global(argument.typ, text)
        live.append(w.value(f"load volatile {argument.typ.text}, ptr {name}, align 16"))
    memory = [
        (a, w.value(f"alloca {a.typ.text}, align {max(a.align, 16)}"))
        for a in case.arguments
        if a.role != "value"
    ]
    for argument, slot in memory:
        if argument.role == "byval":
            store_value(w, argument, slot)
    slots = {a.name: slot for a, slot in memory}
    operands = [
        slots[a.name] if a.role != "value" else make_value(w, a) for a in case.arguments
    ]
    convention, callee = case.convention, f"@f{number}"
    extra = ""
    if case.call in ("tail", "musttail"):
        convention, callee = case.wrapper_convention, f"@w{number}"
        extra = wrapper(case)
    elif case.call == "pointer":
        w.globals.append(f"@p{number} = global ptr @f{number}")
        callee = w.value(f"load volatile ptr, ptr @p{number}")
    leading = f"ptr @f{number}" if case.target_argument else ""
    text = call_text(case, convention, callee, operands, leading)
    result = "" if case.result is None else "%result = "
    personality = ""
    if case.call == "invoke":
        personality = " personality ptr @__gcc_personality_v0"
        w.emit(f"{result}invoke {text} to label %normal unwind label %pad")
        w.lines += [
            "pad:",
            "  %pad.value = landingpad { ptr, i32 } cleanup",
            "  resume { ptr, i32 } %pad.value",
            "normal:",
        ]
    else:
        w.emit(f"{result}call {text}")
    if case.result is not None:
        check_value(w, case.result, "%result", where)
    for argument, operand in zip(case.live, live, strict=True):
        check_value(w, argument, operand, where)
    for argument, slot in memory:
        check_value(w, argument, slot, where)
    if case.cpu in AARCH64_CPUS:
        check_boolean(w, case, where)
        check_dirty(w, case, where)
    else:
        w.emit(f"call void @abi_x87(ptr {w.text_global(where + ' x87 stack')})")
    w.emit("ret void")
    body = "\n".join(w.lines)
    return (
        f"; {case.describe()}\n{header(case.cpu)}\n{RUNTIME_DECLARATIONS}"
        "declare i32 @__gcc_personality_v0(...)\n"
        f"declare {case.convention} {result_type(case, attributes=True)} "
        f"@f{number}({declaration_parameters(case)}) #0\n\n"
        + "\n".join(w.globals)
        + f"\n\n{extra}define void @t{number}() #0{personality} {{\n{body}\n}}\n\n"
        f"attributes #0 = {{ {case.function_attributes} }}\n"
    )


RUNTIME_CHECKS = r"""
@abi_failures = internal global i32 0
@wrong = private constant [38 x i8] c"%s lane %d: got 0x%llx, want 0x%llx\0A\00\00"
@unaligned = private constant [24 x i8] c"%s: misaligned, at %p\0A\00\00"
@x87 = private constant [25 x i8] c"%s: not empty, tags %x\0A\00\00"

declare i32 @printf(ptr, ...)
declare i32 @atoi(ptr)

define internal void @failed() {
  %n = load i32, ptr @abi_failures
  %m = add i32 %n, 1
  store i32 %m, ptr @abi_failures
  ret void
}

define void @abi_check(ptr %name, i32 %lane, i64 %got, i64 %want) {
  %same = icmp eq i64 %got, %want
  br i1 %same, label %done, label %differs

differs:
  %p = call i32 (ptr, ...) @printf(ptr @wrong, ptr %name, i32 %lane, i64 %got,
                                   i64 %want)
  call void @failed()
  br label %done

done:
  ret void
}

; Takes a pointer that its caller needs afterwards, as any call may.
@abi_touched = internal global ptr null

define void @abi_touch(ptr %p) {
  store volatile ptr %p, ptr @abi_touched
  ret void
}

; The stack pointer has to be a multiple of 16 at the call that led here.
define void @abi_aligned(ptr %name, ptr %slot) {
  %address = ptrtoint ptr %slot to i64
  %low = and i64 %address, 15
  %same = icmp eq i64 %low, 0
  br i1 %same, label %done, label %differs

differs:
  %p = call i32 (ptr, ...) @printf(ptr @unaligned, ptr %name, ptr %slot)
  call void @failed()
  br label %done

done:
  ret void
}
"""
RUNTIME_X87 = r"""
; A call leaves the x87 stack empty.
define void @abi_x87(ptr %name) {
  %state = alloca [28 x i8], align 16
  call void asm sideeffect "fnstenv $0; fninit",
      "=*m,~{memory}"(ptr elementtype([28 x i8]) %state)
  %address = getelementptr i8, ptr %state, i64 8
  %tags = load i16, ptr %address
  %same = icmp eq i16 %tags, -1
  br i1 %same, label %done, label %differs

differs:
  %wide = zext i16 %tags to i32
  %p = call i32 (ptr, ...) @printf(ptr @x87, ptr %name, i32 %wide)
  call void @failed()
  br label %done

done:
  ret void
}
"""
RUNTIME = HEADER + RUNTIME_CHECKS + RUNTIME_X87


def main_module(numbers: Sequence[int], cpu: str = "x86-64") -> str:
    """`main N` runs case N and returns whether a check failed."""
    declarations = "".join(f"declare extern_weak void @t{n}()\n" for n in numbers)
    cases = "\n".join(f"    i32 {n}, label %c{n}" for n in numbers)
    blocks = "".join(
        f"c{n}:\n  call void @t{n}()\n  br label %done\n\n" for n in numbers
    )
    runtime = header(cpu) + RUNTIME_CHECKS if cpu in AARCH64_CPUS else RUNTIME
    return f"""{runtime}
{declarations}
define i32 @main(i32 %argc, ptr %argv) {{
  %address = getelementptr ptr, ptr %argv, i64 1
  %text = load ptr, ptr %address
  %number = call i32 @atoi(ptr %text)
  switch i32 %number, label %unknown [
{cases}
  ]

{blocks}unknown:
  ret i32 99

done:
  %failures = load i32, ptr @abi_failures
  %any = icmp ne i32 %failures, 0
  %status = zext i1 %any to i32
  ret i32 %status
}}
"""


# Compiling and running


@dataclass(slots=True, frozen=True)
class Tools:
    """The programs a run uses; `compiler` is None for this repository's."""

    llc: str
    cc: str
    compiler: str | None
    keep: Path | None


@dataclass(slots=True)
class Finding:
    """What went wrong in a case, or why a side of it was refused."""

    kind: str  # refused, compiler error, wrong, crash, control
    seed: int
    number: int
    cpu: str
    where: str  # callee or caller, or the pair of compilers as CALLER->CALLEE
    detail: str
    signature: str


def compile_here(source: Path, output: Path, options: Sequence[str] = ()) -> str | None:
    """Compile with this repository's compiler in a child process; return the
    error, if any."""
    log = output.with_suffix(".log")
    child = os.fork()
    if child == 0:
        status = 1
        with log.open("w") as out:
            os.dup2(out.fileno(), 2)
            os.dup2(out.fileno(), 1)
            with contextlib.suppress(BaseException):
                signal.alarm(COMPILE_SECONDS)
                status = _run_driver([str(source), "-o", str(output), *options])
            sys.stderr.flush()
            sys.stdout.flush()
        os._exit(status)
    _, status = os.waitpid(child, 0)
    if status == 0:
        return None
    if os.WIFSIGNALED(status):
        return f"signal {os.WTERMSIG(status)}"
    return error_line(log.read_text(errors="replace"))


def _run_driver(arguments: list[str]) -> int:
    if str(ROOT) not in sys.path:
        sys.path.insert(0, str(ROOT))
    try:
        import cg_test  # noqa: PLC0415 - not needed with --compiler

        cg_test.main(arguments)
    except SystemExit as error:
        if error.code in (None, 0):
            return 0
        if not isinstance(error.code, int):
            print(error.code, file=sys.stderr)
        return 1
    except BaseException:
        traceback.print_exc()
        return 1
    return 0


def error_line(text: str) -> str:
    """The message of an exception or a failed check in a compiler's log."""
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    for index, line in enumerate(lines):
        if line.startswith("Function check failed"):
            return " ".join(lines[index : index + 2])
    places = [line for line in lines if line.startswith("File ")]
    if lines and lines[-1] == "AssertionError" and places:
        return f"AssertionError at {places[-1].rpartition('/')[2]}"
    return lines[-1] if lines else "no message"


def compile_other(command: str, source: Path, output: Path) -> str | None:
    """Compile with another command that takes `INPUT.ll -o OUT.s`."""
    try:
        run = subprocess.run(
            [*shlex.split(command), str(source), "-o", str(output)],
            capture_output=True,
            text=True,
            errors="replace",
            timeout=COMPILE_SECONDS,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return "signal 14"
    if run.returncode == 0:
        return None
    if run.returncode < 0:
        return f"signal {-run.returncode}"
    return error_line(run.stderr + run.stdout)


def is_refusal(error: str) -> bool:
    """Whether the compiler declined the input, rather than failed on it."""
    return re.search(
        r"TODO|No ISEL pattern|[Uu]nsupported|RefusedInputError", error
    ) is not None or (
        error.startswith(("ValueError", "NotImplementedError", "error: "))
    )


def reason(error: str) -> str:
    """An error without the numbers and types of its case."""
    error = re.sub(r"VectorType\(.*|StructType\(.*|ArrayType\(.*", "TYPE", error)
    error = re.sub(r"@[\w.]+", "@F", error)
    error = re.sub(r"\^[\w.]+", "^B", error)
    error = re.sub(r"(?<![\w.])[<\[{].*[>\]}]", "TYPE", error)
    return re.sub(r"(?<![a-zA-Z])\d+", "N", error)[:160]


def aarch64_tools():  # noqa: ANN201 - aarch64_run.Tools, imported late
    """The cross tools of scripts/aarch64_run.py, or None outside the flake's
    `aarch64` shell."""
    if str(ROOT / "scripts") not in sys.path:
        sys.path.insert(0, str(ROOT / "scripts"))
    import aarch64_run  # noqa: PLC0415 - only for AArch64 CPUs

    return aarch64_run.tools()


def assemble(tools: Tools, source: Path, cpu: str = "x86-64") -> str | None:
    command = [tools.cc]
    if cpu in AARCH64_CPUS:
        cross = aarch64_tools()
        assert cross is not None
        import aarch64_run  # noqa: PLC0415 - on the path since aarch64_tools()

        command = [cross.cc, *aarch64_run.CC_OPTIONS]
    run = subprocess.run(
        [*command, "-w", "-c", source.name, "-o", source.stem + ".o"],
        cwd=source.parent,
        capture_output=True,
        text=True,
        check=False,
    )
    return None if run.returncode == 0 else error_line(run.stderr)


def run_llc(tools: Tools, source: Path, output: Path) -> str | None:
    run = subprocess.run(
        [
            tools.llc,
            "-O2",
            "-relocation-model=pic",
            "-filetype=obj",
            str(source),
            "-o",
            str(output),
        ],
        capture_output=True,
        text=True,
        errors="replace",
        check=False,
    )
    if run.returncode == 0:
        return None
    lines = [line for line in run.stderr.splitlines() if line.strip()]
    return next((x for x in lines if "rror" in x), lines[0] if lines else "failed")


def run_batch(
    seed: int, numbers: Sequence[int], cpu: str, tools: Tools
) -> tuple[list[Finding], Counter[str]]:
    """Compile, link and run cases for one CPU. The counter has the number of
    cases run per pair of compilers."""
    findings: list[Finding] = []
    counts: Counter[str] = Counter()
    with tempfile.TemporaryDirectory(prefix="abi_fuzz.") as name:
        directory = Path(name)
        cases = {n: make_case(seed, n, cpu) for n in numbers}
        (directory / "main.ll").write_text(main_module(numbers, cpu))
        if error := run_llc(tools, directory / "main.ll", directory / "main.o"):
            raise RuntimeError(f"the runtime does not compile: {error}")
        for number, case in cases.items():
            for side, text in (
                ("callee", callee_module(case)),
                ("caller", caller_module(case)),
            ):
                source = directory / f"{side}{number}.ll"
                source.write_text(text)
                found = PartialFinding(seed, case, side)
                if error := run_llc(tools, source, directory / f"llc_{side}{number}.o"):
                    findings.append(found("control", f"llc: {error}"))
                ours = directory / f"our_{side}{number}.s"
                error = (
                    compile_here(source, ours)
                    if tools.compiler is None
                    else compile_other(tools.compiler, source, ours)
                )
                if error is not None:
                    kind = "refused" if is_refusal(error) else "compiler error"
                    findings.append(found(kind, error))
                elif error := assemble(tools, ours, cpu):
                    findings.append(found("compiler error", f"assembler: {error}"))
        failed_control: set[int] = set()
        for caller, callee in (
            ("llc", "llc"),
            ("our", "our"),
            ("our", "llc"),
            ("llc", "our"),
        ):
            findings += run_pair(
                directory, seed, cases, (caller, callee), tools, counts, failed_control
            )
        keep_failures(directory, cases, findings, tools)
    return findings, counts


@dataclass(slots=True, frozen=True)
class PartialFinding:
    """Makes the findings of one side or pair of a case."""

    seed: int
    case: Case
    where: str

    def __call__(self, kind: str, detail: str) -> Finding:
        case = self.case
        return Finding(
            kind,
            self.seed,
            case.number,
            case.cpu,
            self.where,
            detail,
            case.describe(),
        )


def run_pair(
    directory: Path,
    seed: int,
    cases: dict[int, Case],
    pair: tuple[str, str],
    tools: Tools,
    counts: Counter[str],
    failed_control: set[int],
) -> list[Finding]:
    """Link the callers of one compiler with the callees of another and run
    the cases that both compiled."""
    caller, callee = pair
    where = f"{caller}->{callee}"
    numbers = [
        n
        for n in cases
        if n not in failed_control
        and (directory / f"{caller}_caller{n}.o").exists()
        and (directory / f"{callee}_callee{n}.o").exists()
    ]
    if not numbers:
        return []
    program = directory / f"{caller}_{callee}"
    objects = [f"{caller}_caller{n}.o" for n in numbers]
    objects += [f"{callee}_callee{n}.o" for n in numbers]
    cpu = cases[numbers[0]].cpu
    command = [tools.cc, "-w", "main.o", *objects, "-lgcc_s", "-lm"]
    run_prefix: list[str] = []
    if cpu in AARCH64_CPUS:
        cross = aarch64_tools()
        assert cross is not None
        command = [cross.cc, "-static", f"-L{cross.static_libraries}", "main.o"]
        command += objects
        run_prefix = [cross.qemu]
    link = subprocess.run(
        [*command, "-o", program.name],
        cwd=directory,
        capture_output=True,
        text=True,
        check=False,
    )
    if link.returncode:
        raise RuntimeError(f"{cases[numbers[0]].cpu} {where}: {link.stderr[-2000:]}")
    findings = []
    for number in numbers:
        counts[where] += 1
        found = PartialFinding(seed, cases[number], where)
        try:
            run = subprocess.run(
                [*run_prefix, str(program), str(number)],
                capture_output=True,
                text=True,
                errors="replace",
                timeout=RUN_SECONDS,
                check=False,
            )
            status, output = run.returncode, run.stdout
        except subprocess.TimeoutExpired:
            status, output = -14, ""
        if status == 0:
            continue
        lines = output.splitlines()
        detail = "; ".join(lines[:3]) + (
            f" (+{len(lines) - 3})" if len(lines) > 3 else ""
        )
        kind = "wrong" if status == 1 else "crash"
        if status != 1:
            detail = f"status {status} {detail}"
        if pair == ("llc", "llc"):
            kind = "control"
            failed_control.add(number)
        findings.append(found(kind, detail))
    return findings


def keep_failures(
    directory: Path, cases: dict[int, Case], findings: list[Finding], tools: Tools
) -> None:
    """Copy the modules and our assembly of the cases that failed."""
    if tools.keep is None:
        return
    for number in {f.number for f in findings if f.kind != "refused"}:
        target = tools.keep / cases[number].cpu
        target.mkdir(parents=True, exist_ok=True)
        for side in ("callee", "caller"):
            shutil.copy(directory / f"{side}{number}.ll", target)
            ours = directory / f"our_{side}{number}.s"
            if ours.exists():
                shutil.copy(ours, target)
        (target / f"main{number}.ll").write_text(
            main_module([number], cases[number].cpu)
        )


def supported_cpus() -> list[str]:
    """The CPUs whose code this machine runs."""
    try:
        text = Path("/proc/cpuinfo").read_text(encoding="utf-8")
    except OSError:
        return []
    flags = set(re.search(r"^flags\s*:(.*)$", text, re.MULTILINE)[1].split())  # ty: ignore[not-subscriptable]
    cpus = [cpu for cpu, (_, flag) in CPUS.items() if flag in flags]
    if aarch64_tools() is not None:
        cpus += list(AARCH64_CPUS)
    return cpus


def combinations(case: Case) -> Iterator[str]:
    """What the narrow arguments of a case cover: the call, the extension,
    the place and whether it is a constant. The place is an estimate: the
    first six integers of a C signature go into registers."""
    integers = 0
    call = "variadic " + case.call if case.variadic else case.call
    for argument in case.arguments:
        if argument.role == "byval" or argument.variadic:
            continue
        kinds = [leaf.scalar.kind for leaf in leaves(argument.typ) if leaf.lane is None]
        integers += sum(k != "float" for k in kinds) if argument.role == "value" else 1
        if argument.attributes.startswith((" signext", " zeroext")):
            place = "register" if integers <= 6 else "stack"
            constant = argument.source in ("const", "folded", "chosen")
            value = "constant" if constant else "value"
            yield f"{call:17} {argument.attributes.split()[0]} {place:8} {value}"


def print_coverage(seed: int, numbers: Sequence[int], findings: list[Finding]) -> None:
    """How many narrow arguments of each combination our caller passed."""
    refused = {f.number for f in findings if f.where == "caller"}
    counts = Counter(
        text
        for number in numbers
        if number not in refused
        for text in combinations(make_case(seed, number, "x86-64"))
    )
    calls = ("direct", "pointer", "invoke", "tail", "musttail")
    calls += tuple(f"variadic {c}" for c in ("direct", "pointer", "invoke", "musttail"))
    print("narrow arguments passed by our callers, by combination:")
    for call in calls:
        for extension in ("signext", "zeroext"):
            for place in ("register", "stack"):
                for value in ("constant", "value"):
                    text = f"{call:17} {extension} {place:8} {value}"
                    print(f"  {counts[text]:5} {text}")


def emit_modules(
    seed: int, numbers: Sequence[int], cpus: list[str], keep: Path
) -> None:
    for cpu in cpus:
        target = keep / cpu
        target.mkdir(parents=True, exist_ok=True)
        (target / "main.ll").write_text(main_module(numbers, cpu))
        for number in numbers:
            case = make_case(seed, number, cpu)
            (target / f"callee{number}.ll").write_text(callee_module(case))
            (target / f"caller{number}.ll").write_text(caller_module(case))


def report(findings: list[Finding], counts: Counter[str], cases: int) -> int:
    """Print what was found; return the number of errors."""
    print(f"cases: {cases}")
    for pair, count in sorted(counts.items()):
        print(f"ran {pair}: {count}")
    refused = [f for f in findings if f.kind == "refused"]
    by_reason = Counter((f.where, reason(f.detail)) for f in refused)
    print(f"refused: {len(refused)}")
    for (where, text), count in by_reason.most_common():
        print(f"  {count:5} {where} {text}".rstrip())
    # Each one alone, with what repeats it: llc failed on its own, which
    # says nothing about us.
    control = [f for f in findings if f.kind == "control"]
    print(f"control, llc alone: {len(control)}")
    for f in sorted(control, key=lambda f: (f.number, f.cpu, f.where)):
        repeat = f"--seed {f.seed} --case {f.number} --cpu {f.cpu}"
        detail = " ".join(f.detail.split())[:200]
        print(f"  llc alone {repeat} {f.where}: {detail}")
    errors = [f for f in findings if f.kind not in ("refused", "control")]
    print(f"errors: {len(errors)}")
    for f in sorted(errors, key=lambda f: (f.kind, f.number, f.cpu, f.where)):
        print(f"  {f.kind} --seed {f.seed} --case {f.number} --cpu {f.cpu} {f.where}")
        print(f"      {f.signature[:300]}")
        print(f"      {f.detail[:400]}")
    return len(errors)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=__doc__.split("\n")[0] if __doc__ else ""
    )
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--cases", type=int, default=100)
    parser.add_argument("--case", type=int, action="append", help="run this case only")
    parser.add_argument(
        "--cpu",
        action="append",
        choices=[*CPUS, *AARCH64_CPUS],
        help="x86 CPUs by default; neoverse-v2 (-float, -vector) for AArch64 "
        "Linux under QEMU",
    )
    parser.add_argument("--jobs", type=int, default=1)
    parser.add_argument("--batch", type=int, default=25, help="cases linked together")
    parser.add_argument("--llc", default="llc")
    parser.add_argument("--cc", default="cc")
    parser.add_argument("--compiler", help="run `COMMAND INPUT.ll -o OUT.s` for ours")
    parser.add_argument("--keep", type=Path, help="keep the modules of failed cases")
    parser.add_argument("--emit-only", action="store_true")
    parser.add_argument(
        "--coverage", action="store_true", help="count the narrow arguments passed"
    )
    args = parser.parse_args(argv)
    numbers = args.case or list(range(args.cases))
    if args.emit_only:
        if args.keep is None:
            parser.error("--emit-only needs --keep DIR")
        emit_modules(args.seed, numbers, args.cpu or list(CPUS), args.keep)
        return 0
    runnable = supported_cpus()
    cpus = [cpu for cpu in args.cpu or CPUS if cpu in runnable]
    for cpu in args.cpu or CPUS:
        if cpu not in runnable:
            print(f"skipped {cpu}: this machine does not run its code")
    tools = Tools(args.llc, args.cc, args.compiler, args.keep)
    findings: list[Finding] = []
    counts: Counter[str] = Counter()
    batches = [numbers[i : i + args.batch] for i in range(0, len(numbers), args.batch)]
    work = [(args.seed, batch, cpu, tools) for batch in batches for cpu in cpus]
    if args.jobs == 1:
        results = list(starmap(run_batch, work))
    else:
        with ProcessPoolExecutor(args.jobs) as executor:
            results = list(executor.map(run_batch, *zip(*work, strict=True)))
    for found, ran in results:
        findings += found
        counts += ran
    errors = report(findings, counts, len(numbers) * len(cpus))
    if args.coverage:
        print_coverage(args.seed, numbers, findings)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
