"""Shared x86 AT&T instruction classification for static and executed counts.

Input rows name a function, address/index, weight, prefixes, mnemonic, operands,
and optional conditional taken/fallthrough counts. Static weights are one;
dynamic weights are exclusive profiler Ir. Categories overlap, are counts of
instructions/explicit memory operands, not bytes, cycles, or proven spills:

* instructions: every row's weight; push/pop separately. Implicit stack traffic
  of push/pop/call/ret is excluded from memory counts to avoid conflating it with
  explicit addressing. Explicit memory operands of push/pop still count.
* rsp_{load,store,rmw}, rbp_{...}: memory operands whose BASE is rsp/esp or
  rbp/ebp, irrespective of whether rbp really is a frame pointer. other_{...}
  covers other memory operands. lea, nop and prefetch are not data accesses.
  Read-only comparison/test/bit-test families and implicit-source instructions
  use an explicit table; ALU destinations and exchanges are RMW, moves/setcc
  to memory are stores. Unknown memory destinations are *_unknown, never
  silently called spills. String operations count their implicit source/store
  once per weight, without an additional REP multiplier.
* moves: register-to-register integer/SSE/AVX copies; extensions (movsx/movzx,
  movslq etc.) are separate. xchg counts register-register exchanges only.
  zeroing counts equal-source integer xor/sub, pxor/xorps/xorpd and AVX xor
  forms (including different destinations), not floating subtract or mov $0.
* cmov and setcc: all conditions; jumps_direct and jumps_indirect are jmp;
  conditional includes jcc, j[er]cxz and loop*. calls_direct/calls_indirect and
  returns are separate. conditional_taken/fallthrough use recorded associations,
  not inferred direction; conditional_unrecorded reports missing coverage.
* lea is address calculation. vector means an xmm/ymm/zmm operand or vzero*;
  scalar SSE instructions are included, so this is not a SIMD-lane count.
* fp_function is an unweighted display heuristic: rbp-based data access or
  adjacent push rbp; mov rsp,rbp. It does not alter stack categorization.
* padding: alignment no-ops (`is_padding()`); of the other classes only
  instructions includes them. bytes: the weighted encoded length of the
  other instructions, where the rows carry one (objdump's, not assembly's);
  padding_bytes that of the padding.

Code size (`code_sizes()`, `count_executed()`) counts, per function and
without padding unless asked to include it, the instructions of the code and
their bytes, and how many of them ran and how many bytes those took up: an
instruction that ran N times counts N times.

Assembly/objdump readers, CSV adapters, summaries and table formatting live here
so bench.py and bench_diff.py use the same classifier. Shared-library executions
are excluded by the profiler adapters, not by this module.
"""

from __future__ import annotations

import csv
import re
from collections import Counter
from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field
from pathlib import Path

PREFIXES = frozenset(
    [
        "rep",
        "repz",
        "repnz",
        "repe",
        "repne",
        "lock",
        "notrack",
        "bnd",
        "data16",
        "addr32",
        "cs",
        "ds",
        "es",
        "fs",
        "gs",
        "ss",
        "xacquire",
        "xrelease",
    ]
)
PREFIX_SEPARATOR = re.compile(r"\b(" + "|".join(sorted(PREFIXES)) + r");\s*")
ENCODING_PREFIX = re.compile(r"^(?:rex(?:\.[WRXB]+)?|\{[a-z0-9]+\})$")
CONDITIONS = (
    "o|no|b|nb|c|nc|ae|nae|e|z|ne|nz|be|nbe|a|na|s|ns|p|np|pe|po|l|nl|ge|nge|le"
    "|nle|g|ng"
)
CONDITIONAL = re.compile(rf"^(j|set|cmov)(?:{CONDITIONS})$")
SCALAR = frozenset(
    [
        "mov",
        "movabs",
        "lea",
        "push",
        "pop",
        "add",
        "sub",
        "and",
        "or",
        "xor",
        "inc",
        "dec",
        "neg",
        "not",
        "adc",
        "sbb",
        "shl",
        "shr",
        "sar",
        "sal",
        "rol",
        "ror",
        "rcl",
        "rcr",
        "shld",
        "shrd",
        "bt",
        "btc",
        "bts",
        "btr",
        "cmp",
        "test",
        "xchg",
        "cmpxchg",
        "xadd",
        "mul",
        "imul",
        "div",
        "idiv",
        "call",
        "jmp",
        "ret",
        "lret",
        "nop",
    ]
)
RMW = frozenset(
    [
        "add",
        "sub",
        "and",
        "or",
        "xor",
        "inc",
        "dec",
        "neg",
        "not",
        "adc",
        "sbb",
        "shl",
        "shr",
        "sar",
        "sal",
        "rol",
        "ror",
        "rcl",
        "rcr",
        "shld",
        "shrd",
        "btc",
        "bts",
        "btr",
        "xchg",
        "cmpxchg",
        "xadd",
        "cmpxchg8b",
        "cmpxchg16b",
    ]
)
# These can put memory last in AT&T syntax while only reading it. In particular
# suffix stripping must not turn bt into the modifying bts/btr/btc families.
READ_ONLY = frozenset(
    [
        "cmp",
        "test",
        "bt",
        "mul",
        "imul",
        "div",
        "idiv",
        "push",
        "call",
        "jmp",
        "ldmxcsr",
        "vldmxcsr",
        "fldcw",
        "fldenv",
        "frstor",
        "fxrstor",
        "fxrstor64",
        "xrstor",
        "xrstor64",
        "xrstors",
        "xrstors64",
        "fld",
        "fild",
        "fbld",
        "flds",
        "fldl",
        "fldt",
        "filds",
        "fildl",
        "fildll",
        "fadd",
        "fadds",
        "faddl",
        "fsub",
        "fsubs",
        "fsubl",
        "fsubr",
        "fsubrs",
        "fsubrl",
        "fmul",
        "fmuls",
        "fmull",
        "fdiv",
        "fdivs",
        "fdivl",
        "fdivr",
        "fdivrs",
        "fdivrl",
        "fcom",
        "fcoms",
        "fcoml",
        "fcomp",
        "fcomps",
        "fcompl",
        "ficom",
        "ficoms",
        "ficoml",
        "ficomp",
        "ucomiss",
        "ucomisd",
        "comiss",
        "comisd",
        "vucomiss",
        "vucomisd",
        "vcomiss",
        "vcomisd",
        "ptest",
        "vptest",
        "vptestmb",
        "vptestmw",
        "vptestmd",
        "vptestmq",
        "vptestnmb",
        "vptestnmw",
        "vptestnmd",
        "vptestnmq",
        "vtestps",
        "vtestpd",
    ]
)
READ_ONLY_COMPARE = re.compile(r"^v?p?cmp(?!xchg)")
MOVES = re.compile(
    r"^v?mov(?:[bwlq]|abs[bwlq]?|aps|ups|apd|upd|dqa(?:32|64)?|dqu(?:8|16|32|64)?|d|ss|sd)?$"
)
EXTENSIONS = re.compile(r"^mov(?:[zs][bwl][wlq]|[zs]x|sxd)$")
STORES = re.compile(
    r"^(?:v?mov|v?maskmov|vpmaskmov|v?p?extr|v?extract|v?cvt.*2.*|set|pop|fst|fist|fbst|fnst|fst|"
    r"stmxcsr|vstmxcsr|fxsave|xsave|v?scatter|vpscatter|vcompress|vpcompress)"
)
OBJDUMP_INSTRUCTION = re.compile(r"^\s*([0-9a-fA-F]+):\s+(.*)$")
OBJDUMP_FUNCTION = re.compile(r"^[0-9a-fA-F]+ <(.+)>:$")
OBJDUMP_BYTES = re.compile(r"[0-9a-fA-F]{2}(?: [0-9a-fA-F]{2})*")
BASE = re.compile(r"\(\s*%(rsp|esp|rbp|ebp)\s*[,)]")
CATEGORIES = (
    "instructions",
    "push",
    "pop",
    *(
        f"{base}_{access}"
        for base in ("rsp", "rbp", "other")
        for access in ("load", "store", "rmw", "unknown")
    ),
    "moves",
    "extensions",
    "xchg",
    "zeroing",
    "cmov",
    "setcc",
    "jumps_direct",
    "jumps_indirect",
    "conditional",
    "conditional_taken",
    "conditional_fallthrough",
    "conditional_unrecorded",
    "calls_direct",
    "calls_indirect",
    "returns",
    "lea",
    "vector",
)


@dataclass(slots=True, frozen=True)
class Instruction:
    function: str
    address: int
    count: int
    prefixes: str
    mnemonic: str
    operands: str
    taken: int | None = None
    fallthrough: int | None = None
    # Encoded length in bytes; 0 where the input has none (assembly).
    size: int = 0


@dataclass(slots=True)
class CodeSize:
    """The code of one function, without padding unless asked for it: its
    instructions and their bytes, and if it was profiled, the instructions
    that ran and their bytes, each as often as it ran."""

    insts: int = 0
    bytes: int = 0
    executed: int | None = None
    executed_bytes: int | None = None

    def add(self, other: CodeSize) -> None:
        self.insts += other.insts
        self.bytes += other.bytes
        if other.executed is not None:
            self.executed = (self.executed or 0) + other.executed
            self.executed_bytes = (self.executed_bytes or 0) + (
                other.executed_bytes or 0
            )


def split_instruction(text: str) -> tuple[str, str, str]:
    """Separate prefixes, mnemonic and operands; remove comments/encoding hints."""
    text = PREFIX_SEPARATOR.sub(r"\1 ", text)
    words = text.split("#", 1)[0].split(None, 1)
    prefixes = []
    while len(words) == 2 and (words[0] in PREFIXES or ENCODING_PREFIX.match(words[0])):
        if words[0] in PREFIXES:
            prefixes.append(words[0])
        words = words[1].split(None, 1)
    return (
        " ".join(prefixes),
        words[0] if words else "",
        words[1].strip() if len(words) == 2 else "",
    )


def normalize_mnemonic(mnemonic: str) -> str:
    match = CONDITIONAL.fullmatch(mnemonic)
    if match is None and mnemonic[-1:] in "bwlq":
        match = CONDITIONAL.fullmatch(mnemonic[:-1])
    return match[1] + "cc" if match else mnemonic


def scalar_mnemonic(mnemonic: str) -> str:
    return (
        mnemonic[:-1]
        if mnemonic[-1:] in "bwlq" and mnemonic[:-1] in SCALAR
        else mnemonic
    )


def operands(text: str) -> list[str]:
    """Split AT&T operands, retaining address tuples and register decorators."""
    result, start, depth = [], 0, 0
    for index, char in enumerate(text):
        if char in "({":
            depth += 1
        elif char in ")}":
            depth -= 1
        elif char == "," and depth == 0:
            result.append(text[start:index].strip())
            start = index + 1
    if text[start:].strip():
        result.append(text[start:].strip())
    return result


def is_padding(row: Instruction) -> bool:
    """Whether `row` is a no-op of the kind assemblers and linkers fill
    alignment gaps with: `nop` of any length, and `66 90`, which objdump
    prints as `xchg %ax,%ax`. A `nop` the program asked for counts too."""
    mnemonic = row.mnemonic.lower()
    return scalar_mnemonic(mnemonic) == "nop" or (
        scalar_mnemonic(mnemonic) == "xchg" and row.operands == "%ax,%ax"
    )


def register(operand: str) -> bool:
    return operand.startswith("%") and ":" not in operand


def is_conditional(mnemonic: str) -> bool:
    return normalize_mnemonic(mnemonic) == "jcc" or mnemonic in (
        "jcxz",
        "jecxz",
        "jrcxz",
        "loop",
        "loope",
        "loopne",
        "loopz",
        "loopnz",
    )


def classify(row: Instruction) -> Counter[str]:
    """Weighted categories for one AT&T instruction, without function heuristics."""
    count = row.count
    result: Counter[str] = Counter(instructions=count)
    if is_padding(row):
        result["padding"] += count
        result["padding_bytes"] += count * row.size
        return result
    result["bytes"] += count * row.size
    mnemonic = row.mnemonic.lower()
    base = scalar_mnemonic(mnemonic)
    family = normalize_mnemonic(mnemonic)
    ops = operands(row.operands)
    regs = bool(ops) and all(register(op) for op in ops)
    if base in ("push", "pop"):
        result[base] += count
    if family in ("cmovcc", "setcc"):
        result["cmov" if family == "cmovcc" else "setcc"] += count
    if base in ("jmp", "call"):
        indirect = bool(ops) and ops[0].startswith("*")
        result[
            ("jumps" if base == "jmp" else "calls")
            + ("_indirect" if indirect else "_direct")
        ] += count
    elif is_conditional(mnemonic):
        result["conditional"] += count
        taken, fallthrough = row.taken or 0, row.fallthrough or 0
        result["conditional_taken"] += taken
        result["conditional_fallthrough"] += fallthrough
        result["conditional_unrecorded"] += max(0, count - taken - fallthrough)
    if base in ("ret", "lret") or mnemonic in ("retf", "iret", "iretq"):
        result["returns"] += count
    if base == "lea":
        result["lea"] += count
    if re.search(r"%[xyz]mm\d+", row.operands) or mnemonic in (
        "vzeroupper",
        "vzeroall",
    ):
        result["vector"] += count
    if regs:
        if EXTENSIONS.fullmatch(mnemonic):
            result["extensions"] += count
        elif MOVES.fullmatch(mnemonic):
            result["moves"] += count
        if base == "xchg":
            result["xchg"] += count
        zero = base in ("xor", "sub") or mnemonic in (
            "pxor",
            "xorps",
            "xorpd",
            "vpxor",
            "vpxord",
            "vpxorq",
            "vxorps",
            "vxorpd",
        )
        if zero and len(ops) >= 2 and ops[0] == ops[1] and "{" not in row.operands:
            result["zeroing"] += count
    if base in ("lea", "nop") or mnemonic.startswith("prefetch"):
        return result
    # String instructions may spell their implicit addresses in objdump but not
    # assembly. Handle both forms once; scalar SSE movsd has vector registers.
    string = re.fullmatch(r"(movs|stos|lods|cmps|scas)[bwlq]?", mnemonic)
    if string and not any(re.search(r"%[xyz]mm", op) for op in ops):
        kind = string[1]
        result["other_load"] += count * (
            2 if kind == "cmps" else int(kind in ("movs", "lods", "scas"))
        )
        result["other_store"] += count * int(kind in ("movs", "stos"))
        return result
    for index, operand in enumerate(ops):
        operand = operand.lstrip("*")
        if register(operand) or operand.startswith("$"):
            continue
        if (base in ("jmp", "call") or is_conditional(mnemonic)) and not ops[
            index
        ].startswith("*"):
            continue
        match = BASE.search(operand)
        area = (
            "rsp"
            if match and match[1] in ("rsp", "esp")
            else "rbp"
            if match
            else "other"
        )
        if base in ("xchg", "cmpxchg", "xadd", "cmpxchg8b", "cmpxchg16b") or (
            base in RMW and index == len(ops) - 1
        ):
            access = "rmw"
        elif (
            base in READ_ONLY
            or READ_ONLY_COMPARE.match(mnemonic)
            or index < len(ops) - 1
        ):
            access = "load"
        elif STORES.match(mnemonic):
            access = "store"
        else:
            access = "unknown"
        result[f"{area}_{access}"] += count
    return result


@dataclass(slots=True)
class FunctionStats:
    counts: Counter[str] = field(default_factory=Counter)
    opcodes: Counter[str] = field(default_factory=Counter)
    fp_function: bool = False

    @property
    def insts(self) -> int:
        return self.counts["instructions"]

    @property
    def rsp(self) -> int:
        return sum(
            self.counts[f"rsp_{kind}"] for kind in ("load", "store", "rmw", "unknown")
        )

    @property
    def jmp(self) -> int:
        return self.counts["jumps_direct"] + self.counts["jumps_indirect"]

    def add(self, other: FunctionStats) -> None:
        self.counts.update(other.counts)
        self.opcodes.update(other.opcodes)
        self.fp_function |= other.fp_function


def summarize(
    rows: Iterable[Instruction | tuple[str, int, int, str, str, str]],
) -> dict[str, FunctionStats]:
    functions: dict[str, FunctionStats] = {}
    previous: dict[str, Instruction] = {}
    for value in rows:
        row = value if isinstance(value, Instruction) else Instruction(*value)
        summary = functions.setdefault(row.function, FunctionStats())
        categories = classify(row)
        summary.counts.update(categories)
        summary.opcodes[row.mnemonic] += row.count
        # Inspect addressing even for an unexecuted row: this is a code property.
        rbp = any(
            (match := BASE.search(op)) is not None and match[1] in ("rbp", "ebp")
            for op in operands(row.operands)
        )
        old = previous.get(row.function)
        prologue = (
            old is not None
            and scalar_mnemonic(old.mnemonic) == "push"
            and old.operands == "%rbp"
            and scalar_mnemonic(row.mnemonic) == "mov"
            and operands(row.operands) == ["%rsp", "%rbp"]
        )
        summary.fp_function |= (
            rbp
            and scalar_mnemonic(row.mnemonic) not in ("lea", "nop")
            and not row.mnemonic.startswith("prefetch")
        ) or prologue
        previous[row.function] = row
    return functions


def total(functions: Iterable[FunctionStats]) -> FunctionStats:
    result = FunctionStats()
    for function in functions:
        result.add(function)
    return result


def summary_rows(
    functions: dict[str, FunctionStats],
) -> list[dict[str, str | int | bool]]:
    return [
        {
            "scope": scope,
            "function": name,
            "fp_function": stats.fp_function,
            **{category: stats.counts[category] for category in CATEGORIES},
        }
        for scope, name, stats in [
            ("benchmark", "", total(functions.values())),
            *(("function", name, stats) for name, stats in sorted(functions.items())),
        ]
    ]


def assembly_rows(text: str, *, include_unscoped: bool = False) -> list[Instruction]:
    """Read emitted assembly with .type functions (or .globl + .cfi_startproc)."""
    lines = text.splitlines()
    symbols = {
        line.strip().split(None, 1)[1].split(",", 1)[0].strip().strip('"')
        for line in lines
        if line.strip().startswith(".type") and "@function" in line
    }
    globals_ = {
        line.strip().split(None, 1)[1].strip().strip('"')
        for line in lines
        if line.strip().startswith((".globl\t", ".globl ", ".global "))
    }
    result: list[Instruction] = []
    current, label = "", ""
    for index, line in enumerate(lines):
        stripped = line.split("#", 1)[0].strip()
        if not stripped or stripped.startswith("#"):
            continue
        if stripped.endswith(":"):
            label = stripped[:-1].strip('"')
            if label in symbols:
                current = label
            elif label.startswith(".Lfunc_end"):
                current = ""
            continue
        if stripped == ".cfi_startproc" and not current and label in globals_:
            current = label
        if stripped.startswith((".size", ".cfi_endproc")):
            current = ""
        if (not current and not include_unscoped) or stripped.startswith("."):
            continue
        prefix, mnemonic, args = split_instruction(stripped)
        result.append(Instruction(current, index, 1, prefix, mnemonic, args))
    return result


def objdump_rows(text: str) -> list[Instruction]:
    """objdump -d's instructions; with raw bytes on the line, as
    `--insn-width=15` keeps them for every instruction, their sizes."""
    result = []
    function = ""
    for line in text.splitlines():
        match = OBJDUMP_FUNCTION.match(line.strip())
        if match:
            function = match[1]
            continue
        match = OBJDUMP_INSTRUCTION.match(line)
        if match and function:
            size = 0
            encoding, tab, instruction = match[2].partition("\t")
            if tab and OBJDUMP_BYTES.fullmatch(encoding.strip()):
                size = len(encoding.split())
            else:
                instruction = re.sub(r"^(?:[0-9a-fA-F]{2}\s+)+", "", match[2])
            prefixes, mnemonic, args = split_instruction(instruction)
            if mnemonic:
                result.append(
                    Instruction(
                        function,
                        int(match[1], 16),
                        1,
                        prefixes,
                        mnemonic,
                        args,
                        size=size,
                    )
                )
    return result


def code_sizes(
    code: Iterable[Instruction], *, padding: bool = False
) -> dict[str, CodeSize]:
    """Per function, the instructions of `code` (rows of the program's own
    objects) and their bytes, without padding unless `padding`."""
    sizes: dict[str, CodeSize] = {}
    for row in code:
        if padding or not is_padding(row):
            size = sizes.setdefault(row.function, CodeSize())
            size.insts += 1
            size.bytes += row.size
    return sizes


def count_executed(
    sizes: dict[str, CodeSize],
    executed: Iterable[Instruction],
    *,
    padding: bool = False,
) -> None:
    """Add to `sizes` how many instructions ran and their bytes, from profiled
    rows of the executable, without padding unless `padding`. Rows of
    functions `sizes` does not have, the executable's crt and PLT stubs, are
    left out."""
    for size in sizes.values():
        size.executed = size.executed_bytes = 0
    for row in executed:
        size = sizes.get(row.function)
        if size is not None and row.count and (padding or not is_padding(row)):
            size.executed = (size.executed or 0) + row.count
            size.executed_bytes = (size.executed_bytes or 0) + row.count * row.size


def read_instruction_rows(path: Path) -> list[Instruction]:
    """Read bench.py's AT&T CSV: six base columns, normalized, taken,
    fallthrough and size, which older rows lack."""
    with path.open(encoding="utf-8", newline="") as file:
        return [
            Instruction(
                row[0],
                int(row[1]),
                int(row[2]),
                row[3],
                row[4],
                row[5],
                int(row[7]) if row[7] else None,
                int(row[8]) if row[8] else None,
                int(row[9]) if len(row) > 9 and row[9] else 0,
            )
            for row in csv.reader(file)
        ]


def format_count(value: int, *, signed: bool = False, exact: bool = True) -> str:
    """Exact comma-separated counts, or compact counts for wide tables."""
    if exact:
        return f"{value:+,}" if signed else f"{value:,}"
    for divisor, suffix in ((1_000_000_000, "G"), (1_000_000, "M"), (1000, "k")):
        if abs(value) >= divisor:
            return (
                f"{value / divisor:+.1f}{suffix}"
                if signed
                else f"{value / divisor:.1f}{suffix}"
            )
    return f"{value:+}" if signed else str(value)


def percentage(delta: int, baseline: int, *, small: bool = False) -> str:
    """Signed percentage of baseline instructions; n/a for an empty baseline."""
    if not baseline:
        return "n/a"
    if small and delta and abs(delta) * 1000 < baseline:
        return ("+" if delta > 0 else "-") + "<0.1%"
    return f"{100 * delta / baseline:+.1f}%"


def delta_count(delta: int, baseline: int) -> str:
    return f"{format_count(delta, signed=True)} ({percentage(delta, baseline)})"


def format_table(rows: Sequence[Sequence[str]], *, text_column: int = 0) -> list[str]:
    """Align exact numeric columns without truncating large counts."""
    widths = [max(map(len, column)) for column in zip(*rows, strict=True)]
    return [
        "  ".join(
            value.ljust(width) if index == text_column else value.rjust(width)
            for index, (value, width) in enumerate(zip(row, widths, strict=True))
        ).rstrip()
        for row in rows
    ]


def category_delta(a: FunctionStats, b: FunctionStats) -> str:
    return (
        ", ".join(
            f"{format_count(b.counts[key] - a.counts[key], signed=True)} {key} "
            f"({percentage(b.counts[key] - a.counts[key], a.insts)})"
            for key in CATEGORIES
            if key != "instructions" and b.counts[key] != a.counts[key]
        )
        or "classes unchanged"
    )


def table(
    functions: dict[str, FunctionStats], top: int = 10, *, exact: bool = False
) -> list[str]:
    """Compact totals and hot functions; slash groups follow the column headings."""
    rows = [
        ("TOTAL", total(functions.values())),
        *sorted(functions.items(), key=lambda item: (-item[1].insts, item[0]))[:top],
    ]
    headings = [
        "function",
        "instructions",
        "push/pop",
        "rsp L/S/R",
        "rbp L/S/R",
        "other L/S/R",
        "mov/ext/xchg",
        "zero",
        "cmov/set",
        "jcc T/F/?",
        "jmp D/I",
        "call D/I",
        "ret",
        "fp",
    ]
    groups: Sequence[Sequence[str]] = [
        ["instructions"],
        ["push", "pop"],
        *[
            [f"{base}_{kind}" for kind in ("load", "store", "rmw")]
            for base in ("rsp", "rbp", "other")
        ],
        ["moves", "extensions", "xchg"],
        ["zeroing"],
        ["cmov", "setcc"],
        ["conditional_taken", "conditional_fallthrough", "conditional_unrecorded"],
        ["jumps_direct", "jumps_indirect"],
        ["calls_direct", "calls_indirect"],
        ["returns"],
    ]
    cells = [
        headings,
        *[
            [
                name,
                *[
                    "/".join(
                        format_count(stats.counts[key], exact=exact) for key in group
                    )
                    for group in groups
                ],
                "yes" if stats.fp_function else "no",
            ]
            for name, stats in rows
        ],
    ]
    widths = [max(map(len, column)) for column in zip(*cells, strict=True)]
    lines = [
        "  ".join(
            value.ljust(width) for value, width in zip(row, widths, strict=True)
        ).rstrip()
        for row in cells
    ]
    unknown = sum(
        total(functions.values()).counts[f"{base}_unknown"]
        for base in ("rsp", "rbp", "other")
    )
    if unknown:
        lines.append(
            f"unclassified memory destinations: {unknown:,}; inspect *_unknown in JSON"
        )
    return lines
