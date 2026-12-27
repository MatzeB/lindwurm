#!/usr/bin/env python3
"""Fuzz register allocation against llc: random functions that stress it.

    python scripts/regalloc_fuzz.py [--seed N] [--cases N] [--jobs N]
        [--generator NAME]... [--case N]... [--cpu CPU] [--tune CPU]
        [--keep DIR] [--emit-only] [--compiler COMMAND] [--llc LLC]

A case is one module with a function `i64 @f(i64 x 6)` from one of four
generators: inline assembly with clobbers, ties and fixed registers
(`asm`); a loop whose values cross on the back edge and at the joins of its
body (`joins`); a random CFG with irreducible and multi-entry loops and dead
blocks (`cfg`); and nested loops and diamonds full of calls, with values of
both register files live across them (`calls`). Loops are bounded, so every
function returns, a hash of what it computed.

We compile the module with --check-regalloc and llc compiles it too; each
is linked with a runtime compiled by llc that defines the callees and calls
@f with fixed arguments, printing the results. A case is wrong if the two
programs print different results or ours crashes. A case llc rejects, or
whose llc program fails, is counted apart and says nothing about us. A
compile of ours that ends in a ValueError, a NotImplementedError or a
message saying TODO or unsupported is a refusal; any other failure,
the checker's included, is an error. The exit status is 1 on an error or
a wrong result.

A case follows from the generator, the seed, its number and the CPUs, so
`--generator G --case N` repeats one. The module of every failed case goes
into `--keep DIR`, with our assembly and log; `--emit-only` writes the
modules alone. `--compiler` runs another compiler, such as another build of
cg_test, as `COMMAND INPUT.ll -o OUT.s`. doc/regalloc_fuzz.md says what
the generators make and what they leave out.
"""

from __future__ import annotations

import argparse
import random
import shutil
import subprocess
import sys
import tempfile
from collections import Counter
from collections.abc import Callable, Sequence
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass, field
from itertools import starmap
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from scripts.abi_fuzz import (
    HEADER,
    compile_here,
    compile_other,
    error_line,
    is_refusal,
    reason,
)

RUN_SECONDS = 20
ARGUMENTS = tuple(f"%a{i}" for i in range(6))
BITS = {"i8": 8, "i16": 16, "i32": 32, "i64": 64, "float": 32, "double": 64}
FLOATS = ("float", "double")
GPRS = ("rax", "rbx", "rcx", "rdx", "rsi", "rdi", "r8", "r9", "r10", "r12")
GPRS += ("r13", "r14", "r15")

DECLARATIONS = """\
declare i64 @g(i64)
declare double @gd(double)
declare i64 @g8(i64, i64, i64, i64, i64, i64, i64, i64)
"""

# The callees and a main that calls @f with fixed arguments and prints what
# it returns.
RUNTIME = (
    HEADER
    + r"""
@format = private constant [6 x i8] c"%llx\0A\00"
declare i32 @printf(ptr, ...)
declare i64 @f(i64, i64, i64, i64, i64, i64)

define i64 @g(i64 %x) {
  %a = mul i64 %x, 6364136223846793005
  %b = lshr i64 %a, 29
  %c = xor i64 %a, %b
  ret i64 %c
}

define double @gd(double %x) {
  %a = fmul double %x, 0.5
  %b = fadd double %a, 1.25
  ret double %b
}

define i64 @g8(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) {
  %1 = mul i64 %a, 3
  %2 = add i64 %1, %b
  %3 = mul i64 %2, 5
  %4 = sub i64 %3, %c
  %5 = xor i64 %4, %d
  %6 = mul i64 %5, 7
  %7 = add i64 %6, %e
  %8 = sub i64 %7, %f
  %9 = mul i64 %8, 11
  %10 = add i64 %9, %g
  %11 = xor i64 %10, %h
  ret i64 %11
}

define void @show(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f) {
  %r = call i64 @f(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f)
  %p = call i32 (ptr, ...) @printf(ptr @format, i64 %r)
  ret void
}

define i32 @main() {
  call void @show(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6)
  call void @show(i64 17, i64 -9, i64 1000, i64 77, i64 3, i64 12345)
  call void @show(i64 63, i64 12, i64 -5, i64 99999, i64 42, i64 7)
  call void @show(i64 -1, i64 5, i64 8, i64 -2, i64 1, i64 0)
  ret i32 0
}
"""
)


# Building a function


@dataclass(slots=True)
class Body:
    """The blocks of @f as text, with the helpers every generator uses."""

    rng: random.Random
    lines: list[str] = field(default_factory=list)
    count: int = 0
    block: str = "entry"

    def fresh(self) -> str:
        self.count += 1
        return f"%t{self.count}"

    def op(self, text: str) -> str:
        name = self.fresh()
        self.lines.append(f"  {name} = {text}")
        return name

    def emit(self, text: str) -> None:
        self.lines.append(f"  {text}")

    def label(self, name: str) -> None:
        self.lines.append(f"{name}:")
        self.block = name

    def arith(self, typ: str, a: str, b: str) -> str:
        """A binary operation; shifts and divisions take fixed registers."""
        if typ in FLOATS:
            return self.op(
                f"{self.rng.choice(('fadd', 'fsub', 'fmul'))} {typ} {a}, {b}"
            )
        op = self.rng.choice(
            ("add", "sub", "mul", "xor", "or", "and", "shl", "lshr", "ashr", "udiv")
        )
        if op in ("shl", "lshr", "ashr"):
            b = self.op(f"and {typ} {b}, {BITS[typ] - 1}")
        elif op == "udiv":
            b = self.op(f"or {typ} {b}, 1")
        return self.op(f"{op} {typ} {a}, {b}")

    def integer(self, value: str, typ: str) -> str:
        """The bits of a float; a NaN, whose payload llc may take from either
        operand of a commuted operation, becomes zero."""
        nan = self.op(f"fcmp uno {typ} {value}, 0.0")
        clean = self.op(f"select i1 {nan}, {typ} 0.0, {typ} {value}")
        return self.op(f"bitcast {typ} {clean} to i{BITS[typ]}")

    def convert(self, value: str, source: str, target: str) -> str:
        if source == target:
            return value
        if source in FLOATS and target in FLOATS:
            cast = "fpext" if source == "float" else "fptrunc"
            return self.op(f"{cast} {source} {value} to {target}")
        if source in FLOATS:
            return self.convert(self.integer(value, source), f"i{BITS[source]}", target)
        if target in FLOATS:
            return self.op(f"sitofp {source} {value} to {target}")
        if BITS[source] > BITS[target]:
            return self.op(f"trunc {source} {value} to {target}")
        cast = self.rng.choice(("zext", "sext"))
        return self.op(f"{cast} {source} {value} to {target}")

    def mix(self, values: Sequence[str], types: Sequence[str]) -> str:
        """A hash of all values, which keeps them live to the end."""
        total = "0"
        for value, typ in zip(values, types, strict=True):
            scaled = self.op(f"mul i64 {total}, 31")
            total = self.op(f"add i64 {scaled}, {self.convert(value, typ, 'i64')}")
        return total

    def start(self, types: Sequence[str]) -> list[str]:
        """Initial values of slots of these types, from the arguments."""
        result = []
        for typ in types:
            seed = self.op(
                f"xor i64 {self.rng.choice(ARGUMENTS)}, {self.rng.randint(1, 999)}"
            )
            result.append(self.convert(seed, "i64", typ))
        return result

    def phis(self, types: Sequence[str]) -> tuple[list[str], int]:
        """Names of a phi per slot, and the line whose text `fill` writes once
        the incoming values are known."""
        self.lines.append("")
        return [self.fresh() for _ in types], len(self.lines) - 1

    def fill(
        self,
        line: int,
        names: Sequence[str],
        types: Sequence[str],
        incoming: Sequence[tuple[Sequence[str], str]],
    ) -> None:
        self.lines[line] = "\n".join(
            f"  {name} = phi {typ} "
            + ", ".join(f"[ {values[k]}, %{block} ]" for values, block in incoming)
            for k, (name, typ) in enumerate(zip(names, types, strict=True))
        )

    def permute(self, values: Sequence[str], types: Sequence[str]) -> list[str]:
        """The values exchanged among slots of the same type, mostly."""
        result = list(values)
        for typ in dict.fromkeys(types):
            slots = [k for k, t in enumerate(types) if t == typ]
            if self.rng.random() < 0.2:
                continue
            order = slots.copy()
            self.rng.shuffle(order)
            for target, source in zip(slots, order, strict=True):
                result[target] = values[source]
        return result

    def condition(self, values: Sequence[str], types: Sequence[str]) -> str:
        k = self.rng.randrange(len(values))
        bits = self.convert(values[k], types[k], "i64")
        low = self.op(f"and i64 {bits}, {self.rng.choice((1, 2, 4, 6))}")
        return self.op(f"icmp eq i64 {low}, 0")


def slot_types(rng: random.Random, low: int, high: int) -> list[str]:
    pool = rng.choice(
        (
            ("i64",),
            ("i64", "i32"),
            ("i64", "i32", "i16", "i8"),
            ("double", "float"),
            ("i64", "double"),
            ("i64", "i64", "i32", "i8", "double", "float"),
        )
    )
    return [rng.choice(pool) for _ in range(rng.randint(low, high))]


# Inline assembly


def generate_asm(body: Body) -> str:
    """Inline assembly with fixed, tied and early-clobber operands and
    clobbers. Each statement writes a pattern into every clobber and
    early-clobber result, sums its inputs into R11 and writes each result
    as a constant plus that sum: a result or input placed in a register the
    assembly overwrites gives a wrong sum."""
    rng = body.rng
    values = list(ARGUMENTS)
    for _ in range(rng.randint(1, 6)):
        if rng.random() < 0.6:
            values.append(body.op(f"call i64 @g(i64 {rng.choice(values)})"))
        used = {"r11"}
        results: list[tuple[str, bool]] = []  # constraint, early clobber
        for _ in range(rng.randint(0, 3)):
            kind = rng.random()
            if kind < 0.3:
                register = rng.choice([g for g in GPRS if g not in used])
                used.add(register)
                results.append(("={" + register + "}", False))
            else:
                results.append(("=&r" if kind < 0.6 else "=r", kind < 0.6))
        inputs: list[tuple[str, str]] = []
        tied: set[int] = set()
        for _ in range(rng.randint(1, 4)):
            kind = rng.random()
            free = [
                j for j, (_, early) in enumerate(results) if j not in tied and not early
            ]
            if kind < 0.35 and free:
                j = rng.choice(free)
                tied.add(j)
                inputs.append((str(j), rng.choice(values)))
            elif kind < 0.6:
                register = rng.choice([g for g in GPRS if g not in used])
                used.add(register)
                inputs.append(("{" + register + "}", rng.choice(values)))
            else:
                inputs.append(("r", rng.choice(values)))
        clobbers = [g for g in GPRS if g not in used and rng.random() < 0.15] + ["r11"]
        template = [f"movq $$0x5a5a, %{c}" for c in clobbers[:-1]] + [
            "xorl %r11d, %r11d"
        ]
        template += [
            f"movq $$0x7777, ${j}" for j, (_, early) in enumerate(results) if early
        ]
        template += [f"addq ${len(results) + k}, %r11" for k in range(len(inputs))]
        template += [
            f"leaq {rng.randint(1, 999)}(%r11), ${j}" for j in range(len(results))
        ]
        # Feed a single-use load to an instruction accepting memory.
        # Sometimes a second use or a write keeps the load separate.
        if rng.random() < 0.4:
            slot = body.op("alloca [4 x i64], align 16")
            offset = body.op(f"and i64 {rng.choice(values)}, 3")
            addr = body.op(f"getelementptr i64, ptr {slot}, i64 {offset}")
            body.emit(f"store i64 {rng.choice(values)}, ptr {addr}")
            # Prevent store forwarding before the address matcher runs.
            body.emit('call void asm sideeffect "", "~{memory}"()')
            mode = rng.randrange(6)
            load = "load volatile" if mode == 1 else "load"
            value = body.op(f"{load} i64, ptr {addr}")
            if mode in (4, 5):
                # An early write through the pointer must not change the
                # input, whether expressed by a clobber or an output.
                if mode == 4:
                    write = "movq $$0, ($1)"
                    codes = "=&r,r,rm,~{memory}"
                    ptr = f"ptr {addr}"
                else:
                    write = "movq $$0, $1"
                    codes = "=&r,=*m,rm"
                    ptr = f"ptr elementtype(i64) {addr}"
                value = body.op(
                    f'call i64 asm sideeffect "{write}; movq $2, $0", '
                    f'"{codes}"({ptr}, i64 {value})'
                )
            if mode == 2:
                values.append(value)
            if mode == 3:
                body.emit(f"store i64 0, ptr {addr}")
            template.insert(
                len(template) - len(results),
                f"addq ${len(results) + len(inputs)}, %r11",
            )
            inputs.append(("rm", value))
        constraints = [c for c, _ in results] + [c for c, _ in inputs]
        if "r" in constraints and rng.random() < 0.5:
            # All operands choose the same column. Ties follow their output.
            constraints = [
                c if c.isdigit() else "r|m" if c == "r" else c + "|" + c.lstrip("=&")
                for c in constraints
            ]
        constraints += [f"~{{{c}}}" for c in clobbers] + [
            "~{dirflag}",
            "~{fpsr}",
            "~{flags}",
        ]
        operands = ", ".join(f"i64 {v}" for _, v in inputs)
        text = f'"{"; ".join(template)}", "{",".join(constraints)}"'
        asm = f"asm sideeffect {text}({operands})"
        if not results:
            body.emit(f"call void {asm}")
        elif len(results) == 1:
            values.append(body.op(f"call i64 {asm}"))
        else:
            typ = "{ " + ", ".join(["i64"] * len(results)) + " }"
            aggregate = body.op(f"call {typ} {asm}")
            values += [
                body.op(f"extractvalue {typ} {aggregate}, {j}")
                for j in range(len(results))
            ]
    if rng.random() < 0.5:
        # Two last uses across a barrier that leaves no caller-saved GPR.
        a = body.op(f"add i64 {rng.choice(values)}, 17")
        b = body.op(f"xor i64 {rng.choice(values)}, 23")
        clobbers = ",".join("~{" + reg + "}" for reg in (*GPRS, "r11", "r15", "rbp"))
        body.emit(f'call void asm sideeffect "nop", "{clobbers}"()')
        code = rng.choice(("=r,0,rm", "=r,0,imr", "=r|r,0,r|m"))
        values.append(
            body.op(f'call i64 asm "addq $2,$0", "{code},~{{flags}}"(i64 {a},i64 {b})')
        )
    return body.mix(values, ["i64"] * len(values))


# A loop with crossing values


def generate_joins(body: Body) -> str:
    """A loop whose body is a DAG of blocks: every edge exchanges values of
    the same type, so joins and the back edge need parallel copies, many of
    them cycles, and the blocks with several successors make critical
    edges. Calls and mixed widths add pressure."""
    rng = body.rng
    types = slot_types(rng, 10, 30)
    values = body.start(types)
    trips = body.op(f"and i64 {rng.choice(ARGUMENTS)}, 15")
    body.emit("br label %b0")
    count = rng.randint(3, 8)
    successors: dict[int, list[str]] = {}
    for i in range(count - 1):
        later = [f"b{t}" for t in range(i + 1, count)]
        targets = rng.sample(later, min(len(later), rng.choice((1, 2, 2, 3))))
        if rng.random() < 0.4:
            targets.append("exit")
        successors[i] = targets
    successors[count - 1] = ["exit", "b0"]
    for i in range(1, count):
        if not any(f"b{i}" in s for s in successors.values()):
            successors[i - 1].append(f"b{i}")
    edges: dict[tuple[int, str], list[str]] = {}
    joins: dict[str, tuple[list[str], int]] = {}
    for i in range(count):
        name = f"b{i}"
        predecessors = [p for p, s in successors.items() if name in s]
        body.label(name)
        if i == 0:
            joins[name] = body.phis(types)
            entry = joins[name][0]
            counter = body.op(f"phi i64 [ 0, %entry ], [ %next, %b{count - 1} ]")
        elif len(predecessors) == 1 and rng.random() < 0.3:
            entry = edges[predecessors[0], name]
        else:
            entry, line = body.phis(types)
            body.fill(
                line, entry, types, [(edges[p, name], f"b{p}") for p in predecessors]
            )
        current = list(entry)
        if rng.random() < 0.6:
            k, j = rng.randrange(len(types)), rng.randrange(len(types))
            result = body.op(
                f"call i64 @g(i64 {body.convert(current[k], types[k], 'i64')})"
            )
            current[j] = body.convert(result, "i64", types[j])
        for _ in range(rng.randint(0, 4)):
            k, j = rng.randrange(len(types)), rng.randrange(len(types))
            other = body.convert(current[j], types[j], types[k])
            current[k] = body.arith(types[k], current[k], other)
        for target in successors[i]:
            edges[i, target] = body.permute(current, types)
        targets = successors[i]
        if i == count - 1:
            body.lines.append(f"  %next = add i64 {counter}, 1")
            done = body.op(f"icmp ugt i64 %next, {trips}")
            body.emit(f"br i1 {done}, label %exit, label %b0")
        elif len(targets) == 1:
            body.emit(f"br label %{targets[0]}")
        elif len(targets) == 2 and rng.random() < 0.6:
            test = body.condition(current, types)
            body.emit(f"br i1 {test}, label %{targets[0]}, label %{targets[1]}")
        else:
            sum_ = body.op(f"add i64 {counter}, {rng.choice(ARGUMENTS)}")
            selector = body.op(f"urem i64 {sum_}, {len(targets)}")
            cases = " ".join(
                f"i64 {k}, label %{t}" for k, t in enumerate(targets[1:], 1)
            )
            body.emit(f"switch i64 {selector}, label %{targets[0]} [ {cases} ]")
    names, line = joins["b0"]
    body.fill(
        line,
        names,
        types,
        [(values, "entry"), (edges[count - 1, "b0"], f"b{count - 1}")],
    )
    body.label("exit")
    predecessors = [p for p, s in successors.items() if "exit" in s]
    final, line = body.phis(types)
    body.fill(line, final, types, [(edges[p, "exit"], f"b{p}") for p in predecessors])
    return body.mix(final, types)


# A random CFG


def generate_cfg(body: Body) -> str:
    """Blocks that branch to any block but the entry, so loops are often
    irreducible and entered in several places, some through switches with
    repeated targets; every block joins all values and counts down fuel
    that bounds the run. Dead blocks branch into live ones."""
    rng = body.rng
    count = rng.randint(4, 14)
    types = [*slot_types(rng, 3, 18), "i64"]  # the last slot is the fuel
    successors: list[list[int]] = []
    for _ in range(count):
        r = rng.random()
        width = rng.randint(6, 10) if r < 0.15 else 2 if r < 0.75 else 1
        successors.append([rng.randrange(1, count) for _ in range(width)])
    reached = {0}
    work = [0]
    while len(reached) < count:
        if not work:
            missing = min(set(range(count)) - reached)
            successors[rng.choice(sorted(reached))].append(missing)
            work.append(missing)
            reached.add(missing)
        for target in successors[work.pop()]:
            if target not in reached:
                reached.add(target)
                work.append(target)
    values = body.start(types[:-1])
    fuel = body.op(f"and i64 {ARGUMENTS[0]}, 63")
    values.append(body.op(f"add i64 {fuel}, 40"))
    out: dict[int, list[str]] = {}
    joins: dict[int, tuple[list[str], int]] = {}
    for b in range(count):
        if b:
            body.label(f"b{b}")
            joins[b] = body.phis(types)
        current = list(joins[b][0]) if b else values
        for _ in range(rng.randint(1, 5)):
            k, j = rng.randrange(len(types) - 1), rng.randrange(len(types) - 1)
            other = body.convert(current[j], types[j], types[k])
            current[k] = body.arith(types[k], current[k], other)
        if rng.random() < 0.35:
            k = rng.randrange(len(types) - 1)
            if types[k] == "double" and rng.random() < 0.5:
                current[k] = body.op(f"call double @gd(double {current[k]})")
            else:
                result = body.op(
                    f"call i64 @g(i64 {body.convert(current[k], types[k], 'i64')})"
                )
                current[k] = body.convert(result, "i64", types[k])
        current[-1] = body.op(f"sub i64 {current[-1]}, 1")
        out[b] = current
        done = body.op(f"icmp slt i64 {current[-1]}, 0")
        body.emit(f"br i1 {done}, label %exit, label %c{b}")
        body.label(f"c{b}")
        targets = successors[b]
        if len(targets) == 1:
            body.emit(f"br label %b{targets[0]}")
        else:
            k = rng.randrange(len(types) - 1)
            bits = body.convert(current[k], types[k], "i64")
            selector = body.op(f"and i64 {bits}, 15")
            cases = " ".join(f"i64 {k}, label %b{t}" for k, t in enumerate(targets[1:]))
            body.emit(f"switch i64 {selector}, label %b{targets[0]} [ {cases} ]")
    incoming: dict[int, list[tuple[list[str], str]]] = {b: [] for b in range(1, count)}
    for b, targets in enumerate(successors):
        for target in targets:  # a phi has an entry per edge
            incoming[target].append((out[b], f"c{b}"))
    if rng.random() < 0.4:
        target = rng.randrange(1, count)
        incoming[target].append(dead_blocks(body, types, f"b{target}"))
    for b in range(1, count):
        body.fill(joins[b][1], joins[b][0], types, incoming[b])
    body.label("exit")
    final, line = body.phis(types)
    body.fill(
        line,
        final,
        types,
        [(out[b], "entry" if b == 0 else f"b{b}") for b in range(count)],
    )
    return body.mix(final, types)


def dead_blocks(body: Body, types: list[str], target: str) -> tuple[list[str], str]:
    """A block no path enters, which calls, maybe loops, and branches to the
    target; the values it passes and the block that passes them."""
    n = body.count
    body.label(f"dead{n}")
    values = dead_call(body, types, body.start(types))
    if body.rng.random() < 0.5:
        body.emit(f"br label %deadloop{n}")
        body.label(f"deadloop{n}")
        names, line = body.phis(types)
        inside = dead_call(body, types, names)
        body.fill(line, names, types, [(values, f"dead{n}"), (inside, f"deadloop{n}")])
        test = body.condition(inside, types)
        body.emit(f"br i1 {test}, label %deadloop{n}, label %{target}")
        return inside, f"deadloop{n}"
    body.emit(f"br label %{target}")
    return values, f"dead{n}"


def dead_call(body: Body, types: list[str], values: list[str]) -> list[str]:
    k = body.rng.randrange(len(types))
    result = body.op(f"call i64 @g(i64 {body.convert(values[k], types[k], 'i64')})")
    return [*values[:k], body.convert(result, "i64", types[k]), *values[k + 1 :]]


# Calls under pressure


def generate_calls(body: Body) -> str:
    """Nested loops and diamonds whose statements call often: a value of
    either register file lives across many calls, which clobber all vector
    registers, and calls with stack arguments and shifts and divisions take
    fixed registers."""
    types = slot_types(body.rng, 6, 28)
    values = body.start(types)
    values = region(body, types, values, 0)
    return body.mix(values, types)


def region(body: Body, types: list[str], values: list[str], depth: int) -> list[str]:
    rng = body.rng
    values = list(values)
    for _ in range(rng.randint(2, 6)):
        r = rng.random()
        if r < 0.15 and depth < 3:
            values = diamond(body, types, values, depth)
        elif r < 0.27 and depth < 2:
            values = loop(body, types, values, depth)
        elif r < 0.5:
            call(body, types, values)
        else:
            k, j = rng.randrange(len(types)), rng.randrange(len(types))
            other = body.convert(values[j], types[j], types[k])
            values[k] = body.arith(types[k], values[k], other)
    return values


def call(body: Body, types: list[str], values: list[str]) -> None:
    rng = body.rng
    doubles = [j for j, t in enumerate(types) if t == "double"]
    if doubles and rng.random() < 0.3:
        j = rng.choice(doubles)
        values[j] = body.op(f"call double @gd(double {values[j]})")
        return
    k = rng.randrange(len(types))
    count = rng.choice((1, 8))
    picked = [rng.randrange(len(types)) for _ in range(count)]
    operands = ", ".join(
        f"i64 {body.convert(values[j], types[j], 'i64')}" for j in picked
    )
    result = body.op(f"call i64 @{'g' if count == 1 else 'g8'}({operands})")
    values[k] = body.convert(result, "i64", types[k])


def diamond(body: Body, types: list[str], values: list[str], depth: int) -> list[str]:
    n = body.count
    test = body.condition(values, types)
    empty = body.rng.random() < 0.3
    otherwise = f"join{n}" if empty else f"else{n}"
    body.emit(f"br i1 {test}, label %then{n}, label %{otherwise}")
    incoming = [] if not empty else [(values, body.block)]
    for arm in ("then", "else")[: 1 if empty else 2]:
        body.label(f"{arm}{n}")
        incoming.append((region(body, types, values, depth + 1), body.block))
        body.emit(f"br label %join{n}")
    if body.rng.random() < 0.1:
        incoming.append(dead_blocks(body, types, f"join{n}"))
    body.label(f"join{n}")
    names, line = body.phis(types)
    body.fill(line, names, types, incoming)
    return names


def loop(body: Body, types: list[str], values: list[str], depth: int) -> list[str]:
    n, before = body.count, body.block
    trips = body.op(f"and i64 {body.rng.choice(ARGUMENTS)}, 7")
    body.emit(f"br label %loop{n}")
    body.label(f"loop{n}")
    names, line = body.phis(types)
    counter = body.op(f"phi i64 [ 0, %{before} ], [ %next{n}, %latch{n} ]")
    inside = region(body, types, names, depth + 1)
    body.emit(f"br label %latch{n}")
    body.label(f"latch{n}")
    body.lines.append(f"  %next{n} = add i64 {counter}, 1")
    done = body.op(f"icmp ugt i64 %next{n}, {trips}")
    body.emit(f"br i1 {done}, label %done{n}, label %loop{n}")
    back = body.permute(inside, types)
    body.fill(line, names, types, [(values, before), (back, f"latch{n}")])
    body.label(f"done{n}")
    return inside


GENERATORS: dict[str, Callable[[Body], str]] = {
    "asm": generate_asm,
    "joins": generate_joins,
    "cfg": generate_cfg,
    "calls": generate_calls,
}


def make_module(generator: str, seed: int, number: int, cpu: str, tune: str) -> str:
    body = Body(random.Random(f"{generator}:{seed}:{number}"))  # noqa: S311
    body.label("entry")
    result = GENERATORS[generator](body)
    parameters = ", ".join(f"i64 {a}" for a in ARGUMENTS)
    return (
        f"{HEADER}\n{DECLARATIONS}\ndefine i64 @f({parameters}) #0 {{\n"
        + "\n".join(body.lines)
        + f"\n  ret i64 {result}\n}}\n\n"
        f'attributes #0 = {{ nounwind "target-cpu"="{cpu}" "tune-cpu"="{tune}" }}\n'
    )


# Compiling and running


@dataclass(slots=True, frozen=True)
class Options:
    seed: int
    cpu: str
    tune: str
    llc: str
    cc: str
    compiler: str | None
    keep: Path
    runtime: Path  # the runtime's object


@dataclass(slots=True, frozen=True)
class Finding:
    kind: str  # llc, refused, compiler error, wrong
    generator: str
    number: int
    detail: str


def run_case(generator: str, number: int, options: Options) -> Finding | None:
    module = make_module(generator, options.seed, number, options.cpu, options.tune)
    with tempfile.TemporaryDirectory(prefix="regalloc_fuzz.") as name:
        directory = Path(name)
        (directory / "f.ll").write_text(module)
        result = check_case(directory, options)
        if result is None:
            return None
        if result[0] != "refused":
            keep(directory, f"{generator}_{options.seed}_{number}", options.keep)
    return Finding(result[0], generator, number, result[1])


def check_case(directory: Path, options: Options) -> tuple[str, str] | None:
    """The kind of failure of the case in `directory` and its detail."""
    source = directory / "f.ll"
    llc = subprocess.run(
        llc_command(options.llc, source, directory / "llc.o"),
        capture_output=True,
        text=True,
        errors="replace",
        check=False,
    )
    if llc.returncode:
        return "llc", error_line(llc.stderr)
    ours = directory / "f.s"
    error = (
        compile_here(source, ours, ["--check-regalloc"])
        if options.compiler is None
        else compile_other(options.compiler, source, ours)
    )
    if error is not None:
        return "refused" if is_refusal(error) else "compiler error", error
    expected = run_program(directory, "llc.o", options)
    if expected[0] != 0:
        return "llc", f"llc's program: status {expected[0]} {expected[1]}"
    actual = run_program(directory, "f.s", options)
    if actual[0] == -1:
        return "compiler error", actual[1]
    if actual != expected:
        return "wrong", f"ours {actual} llc {expected}"
    return None


def llc_command(llc: str, source: Path, output: Path) -> list[str]:
    options = ["-O2", "-relocation-model=pic", "-filetype=obj"]
    return [llc, *options, str(source), "-o", str(output)]


def run_program(directory: Path, code: str, options: Options) -> tuple[int, str]:
    program = directory / f"{code}.out"
    link = subprocess.run(
        [options.cc, "-w", code, str(options.runtime), "-o", program.name],
        cwd=directory,
        capture_output=True,
        text=True,
        errors="replace",
        check=False,
    )
    if link.returncode:
        return -1, "link: " + error_line(link.stderr)
    try:
        run = subprocess.run(
            [str(program)],
            capture_output=True,
            text=True,
            errors="replace",
            timeout=RUN_SECONDS,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return -14, ""
    return run.returncode, " ".join(run.stdout.split())


def keep(directory: Path, stem: str, target: Path) -> None:
    target.mkdir(parents=True, exist_ok=True)
    for name, suffix in (("f.ll", ".ll"), ("f.s", ".s"), ("f.log", ".log")):
        if (directory / name).exists():
            shutil.copy(directory / name, target / f"{stem}{suffix}")


def report(findings: list[Finding], cases: int, options: Options) -> int:
    print(f"cases: {cases}")
    for kind, title in (("llc", "llc rejects"), ("refused", "refusals")):
        counts = Counter(reason(f.detail) for f in findings if f.kind == kind)
        print(f"{title}: {sum(counts.values())}")
        for text, n in counts.most_common():
            print(f"  {n:4} {text}")
    errors = [f for f in findings if f.kind in ("compiler error", "wrong")]
    print(f"errors: {len(errors)}")
    for f in sorted(errors, key=lambda f: (f.kind, f.generator, f.number)):
        stem = options.keep / f"{f.generator}_{options.seed}_{f.number}"
        repeat = f"--generator {f.generator} --seed {options.seed} --case {f.number}"
        print(f"  {f.kind} {repeat}")
        print(f"      {f.detail[:400]}")
        print(f"      {stem}.ll")
    return len(errors)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=__doc__.split("\n")[0] if __doc__ else ""
    )
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--cases", type=int, default=50, help="cases per generator")
    parser.add_argument("--case", type=int, action="append", help="run this case only")
    parser.add_argument("--generator", action="append", choices=list(GENERATORS))
    parser.add_argument("--cpu", default="haswell", help="target-cpu of @f")
    parser.add_argument("--tune", default="znver4", help="tune-cpu of @f")
    parser.add_argument("--jobs", type=int, default=1)
    parser.add_argument("--llc", default="llc")
    parser.add_argument("--cc", default="cc")
    parser.add_argument("--compiler", help="run `COMMAND INPUT.ll -o OUT.s` for ours")
    parser.add_argument(
        "--keep",
        type=Path,
        default=Path(tempfile.gettempdir()) / "regalloc_fuzz",
        help="where the modules of failed cases go",
    )
    parser.add_argument(
        "--emit-only", action="store_true", help="write the modules alone"
    )
    args = parser.parse_args(argv)
    numbers = args.case or list(range(args.cases))
    work = [(g, n) for g in args.generator or GENERATORS for n in numbers]
    if args.emit_only:
        args.keep.mkdir(parents=True, exist_ok=True)
        for generator, number in work:
            text = make_module(generator, args.seed, number, args.cpu, args.tune)
            (args.keep / f"{generator}_{args.seed}_{number}.ll").write_text(text)
        return 0
    with tempfile.TemporaryDirectory(prefix="regalloc_fuzz.") as name:
        runtime = Path(name) / "runtime.o"
        (Path(name) / "runtime.ll").write_text(RUNTIME)
        subprocess.run(
            llc_command(args.llc, Path(name) / "runtime.ll", runtime),
            check=True,
        )
        options = Options(
            args.seed,
            args.cpu,
            args.tune,
            args.llc,
            args.cc,
            args.compiler,
            args.keep,
            runtime,
        )
        jobs = [(g, n, options) for g, n in work]
        if args.jobs == 1:
            results = list(starmap(run_case, jobs))
        else:
            with ProcessPoolExecutor(args.jobs) as executor:
                results = list(executor.map(run_case, *zip(*jobs, strict=True)))
    findings = [f for f in results if f is not None]
    return 1 if report(findings, len(work), options) else 0


if __name__ == "__main__":
    sys.exit(main())
