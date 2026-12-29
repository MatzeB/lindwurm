"""`INLINEASM`: a call of LLVM inline assembly, whose text goes into the
output with its operands filled in (doc/x86_isel.md, "Inline assembly").

The operation reads a state first and makes one; its other operands and
results are the registers of the assembly's operands, and its properties
say what each `$N` of the text stands for (`AsmOperands`):

- a register result, for an output `=r` or `={ax}`;
- a register operand, for an input `r`, `{cx}` or one tied to an output;
- memory at an x86 address: `*m`, the operand of
  `fnstcw $0`, prints as `(%rax)`;
- an immediate, for a constant input of `i` or `n`, which prints as `$42`
  or a symbol expression;
- an effective address, for `p` with the `:a` modifier;
- a flag output, which occupies an operand number and is captured after
  the template into a register result;
- a label, for an indirect destination of `callbr` (`!i`), which names
  an outgoing edge of `INLINEASM_BR` and prints as the label of its
  destination, `${N:l}`.

`INLINEASM_BR` is the same with its block's edges, as its terminator
(`ControlFlowShape.ASM_GOTO`): `outs[0]` where the text runs to its end,
then one edge per label, in the order of the `!i` constraints.

The clobbered registers are a clobber mask, as for a call. The text is the
LLVM template in its original dialect. `format_inline_asm()` expands it.
"""

from __future__ import annotations

import re
from collections.abc import Callable, Iterable, Iterator, Sequence
from dataclasses import dataclass, field, replace
from enum import Enum

from ir.ir import TERMINATOR, OperationName
from llvm_ir.keywords import decode_keyword
from mir.mioperation import (
    MI_CLOBBERS,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperation,
    MIOperationProperties,
    ReadState,
    RegisterClassOperand,
    RegisterClassResult,
    WriteState,
    mioperation_name,
    operand_constraints,
    remapped_operand_index,
)
from mir.mistack import StackObject
from mir.mistate import type_state
from mir.registers import Register, RegisterClass, RegisterUnits, SubRegIndex
from mir.symbol import SymbolName
from passes.refusal import RefusedInputError

from .gen import registers
from .gen.registers import (
    CLS_GR64,
    CLS_GR64_ABCD,
    CLS_GR64_NOREX,
    CLS_VR128,
    CLS_VR256,
    CLS_VR512,
    R_DF,
    R_EFLAGS,
    R_FPSW,
    X86SubReg,
)
from .operands import CCODE, AddressProperties


class AsmOperandKind(Enum):
    RESULT = "r"
    OPERAND = "o"
    MEMORY = "m"
    IMMEDIATE = "i"
    FLAG_OUTPUT = "f"
    ADDRESS = "a"
    SYMBOL = "s"
    # An indirect destination: `index` is its edge's position in `outs`.
    LABEL = "l"


@dataclass(slots=True, frozen=True)
class AsmOperand:
    """What `$N` of the template stands for: a result or an operand of the
    operation by its index, or an immediate. Registers use their MIR
    constraint for the default spelling. A mixed-width tie can name a
    narrower part than the register allocation needs to preserve."""

    kind: AsmOperandKind
    index: int
    bits: int = 64
    # The class of a register operand, for the verifier; None where the
    # operand is in a fixed register or the entry is no operand.
    register_class: RegisterClass | None = field(default=None, compare=False)

    condition: CCODE | None = None
    symbol: SymbolName | None = None
    spelling: X86SubReg | None = None

    # A register input which may instead read these bits from its spill.
    memory_allowed: bool = False
    # For a folded reload index names the frame operand that replaced
    # the register. Other MEMORY entries have no such operand (-1).
    address: AddressProperties | None = None

    def remapped(self, mapping: Sequence[int | None]) -> AsmOperand:
        if self.address is not None:
            address = replace(self.address)
            address.remap_operands(mapping)
            return replace(
                self, address=address, index=remapped_operand_index(mapping, self.index)
            )
        if self.kind in (AsmOperandKind.OPERAND, AsmOperandKind.ADDRESS):
            return replace(self, index=remapped_operand_index(mapping, self.index))
        return self

    def constraint(self, operation: MIOperation) -> AsmRegisterConstraint | None:
        if self.kind in (AsmOperandKind.RESULT, AsmOperandKind.FLAG_OUTPUT):
            if 0 <= self.index < len(operation.results):
                result = operation.results[self.index].type
                if isinstance(result, (FixedRegisterResult, RegisterClassResult)):
                    return result
        else:
            constraints = operand_constraints(operation)
            if 0 <= self.index < len(constraints):
                operand = constraints[self.index]
                if isinstance(operand, (FixedRegisterOperand, RegisterClassOperand)):
                    return operand
        return None

    def text(self) -> str:
        key = f"{self.kind.value}{self.index}"
        if self.memory_allowed:
            return f"{key}:{self.bits}:m"
        if self.kind in _DIRECT_REGISTER_KINDS:
            if self.spelling is None:
                return key
            return f"{key}:{_GPR_PART_BITS[self.spelling]}"
        text = f"{key}:{self.bits}"
        if self.condition is not None:
            return f"{text}:{self.condition.value}"
        if self.symbol is not None:
            return f"{text}:{self.symbol}"
        return text


type AsmRegisterConstraint = (
    FixedRegisterOperand
    | FixedRegisterResult
    | RegisterClassOperand
    | RegisterClassResult
)

_DIRECT_REGISTER_KINDS = (AsmOperandKind.RESULT, AsmOperandKind.OPERAND)


# The classes general-purpose constraints select, as llc does in 64-bit mode:
# any register for `r`, `q`, `l` and `g`; the eight legacy registers for `R`
# (at 8 bits only those with a low byte without REX, as for `Q`); RAX, RBX,
# RCX and RDX, which have a high byte, for `Q` (gpr_class()).
GPR_CLASSES = (CLS_GR64, CLS_GR64_NOREX, CLS_GR64_ABCD)


def gpr_class(codes: str, bits: int) -> RegisterClass:
    """The class of a general-purpose register constraint of `bits` bits.
    With several codes llc takes the class of the first of `r`, `q`, `l`,
    `Q` and `R` (`Qr` is Q, `rQ` any register); `g` counts only alone."""
    for code in codes:
        if code in "rql":
            return CLS_GR64
        if code == "Q":
            return CLS_GR64_ABCD
        if code == "R":
            return CLS_GR64_ABCD if bits == 8 else CLS_GR64_NOREX
    return CLS_GR64


def uses_gpr(constraint: AsmRegisterConstraint) -> bool:
    if isinstance(constraint, FixedRegisterOperand):
        return constraint.expected_register in CLS_GR64
    if isinstance(constraint, FixedRegisterResult):
        return constraint.register in CLS_GR64
    return constraint.register_class in GPR_CLASSES


def _valid_slot_read(entry: AsmOperand, operation: MIOperation) -> bool:
    address = entry.address
    return (
        address is not None
        and address.base == address.index == -1
        and address.segment is None
        and address.address is not None
        and address.address.offset == 0
        and isinstance(slot := address.address.symbol_or_stackaddress, StackObject)
        and 0 < entry.bits <= 8 * slot.size_bytes
        and entry.index < len(operation.operands)
        and operation.operands[entry.index].value.type is type_state
    )


def permits_reload(
    binding: AsmRegisterConstraint | None, bits: int, template: str, number: int
) -> bool:
    """Can this register input read its own spill slot at the given width?
    Mask inputs pass through a conversion and have no such reload fold.
    """
    if (
        not isinstance(binding, RegisterClassOperand)
        or binding.tied_to is not None
        or binding.outer_class is not None
        or not permits_memory(template, number)
    ):
        return False
    if uses_gpr(binding):
        return bits == _GPR_PART_BITS.get(binding.subregister_index, 64)
    if binding.register_class is CLS_VR128:
        return bits in (32, 64, 128)
    if binding.register_class is CLS_VR256:
        return bits == 256
    return binding.register_class is CLS_VR512 and bits == 512


@dataclass(slots=True)
class AsmOperands:
    """The template's operands in order, and the ties of inputs to outputs:
    an operand index and the result it shares a register with."""

    entries: tuple[AsmOperand, ...] = ()
    ties: tuple[tuple[int, int], ...] = ()

    def operand_indices(self) -> Iterable[int]:
        for entry in self.entries:
            if entry.address is not None:
                yield from entry.address.operand_indices()
                if entry.index >= 0:
                    yield entry.index
            elif entry.kind in (AsmOperandKind.OPERAND, AsmOperandKind.ADDRESS):
                yield entry.index
        for operand, _result in self.ties:
            yield operand

    def frame_objects(self) -> Iterable[StackObject | None]:
        for entry in self.entries:
            if entry.address is not None:
                yield from entry.address.frame_objects()

    def operand_classes(self) -> Iterable[tuple[int, RegisterClass]]:
        for entry in self.entries:
            if entry.address is not None:
                yield from entry.address.operand_classes()
            elif entry.register_class is not None:
                yield entry.index, entry.register_class

    def verify_references(self, operation: MIOperation) -> Iterable[str]:
        """Check template entries reference the typed registers and edges."""
        for number, entry in enumerate(self.entries):
            if entry.memory_allowed:
                binding = entry.constraint(operation)
                props = operation.props(InlineAsmProperties)
                if (
                    entry.kind is not AsmOperandKind.OPERAND
                    or entry.spelling is not None
                    or not permits_reload(binding, entry.bits, props.template, number)
                ):
                    yield f"inline asm operand {number} cannot fold a reload"
            if entry.kind is AsmOperandKind.LABEL:
                if not 0 < entry.index < len(operation.block.outs):
                    yield f"inline asm operand {number} has no label edge"
                continue
            if entry.kind is AsmOperandKind.MEMORY:
                if entry.index >= 0 and not _valid_slot_read(entry, operation):
                    yield f"inline asm operand {number} needs slot and frame state"
                if entry.address is None or not 0 <= entry.address.scale <= 3:
                    yield f"inline asm operand {number} needs a valid memory address"
                else:
                    constraints = operand_constraints(operation)
                    for i in entry.address.operand_indices():
                        if 0 <= i < len(constraints):
                            binding = constraints[i]
                            if (
                                not isinstance(binding, RegisterClassOperand)
                                or binding.subregister_index is not None
                            ):
                                yield (
                                    f"inline asm operand {number} "
                                    "needs a full address register"
                                )
                continue
            if entry.kind not in (
                *_DIRECT_REGISTER_KINDS,
                AsmOperandKind.ADDRESS,
                AsmOperandKind.FLAG_OUTPUT,
            ):
                continue
            constraint = entry.constraint(operation)
            if constraint is None:
                yield f"inline asm operand {number} has no register binding"
                continue
            if entry.kind is AsmOperandKind.ADDRESS and (
                not uses_gpr(constraint) or constraint.subregister_index is not None
            ):
                yield f"inline asm operand {number} needs a full address register"
            if entry.spelling is not None and (
                not uses_gpr(constraint)
                or _GPR_PART_BITS[entry.spelling]
                >= _GPR_PART_BITS.get(constraint.subregister_index, 64)
            ):
                yield f"inline asm operand {number} has an invalid register view"
        for operand, result in self.ties:
            if not (
                0 <= operand < len(operation.operands)
                and 0 <= result < len(operation.results)
            ):
                yield "inline asm ties a missing operand or result"
                continue
            constraint = operation.results[result].type
            if not isinstance(
                constraint, (FixedRegisterResult, RegisterClassResult)
            ) or (constraint.tied_to != operand):
                yield "inline asm tie differs from its register binding"

    def remap_operands(self, mapping: Sequence[int | None]) -> None:
        self.entries = tuple(entry.remapped(mapping) for entry in self.entries)
        self.ties = tuple(
            (remapped_operand_index(mapping, operand), result)
            for operand, result in self.ties
        )


@dataclass(slots=True, frozen=True)
class AsmOperandsSpec(MIOperandSpec):
    """Names the properties field with the template's operands."""


@dataclass(slots=True, unsafe_hash=True)
class InlineAsmProperties(MIOperationProperties):
    template: str = ""
    asm: AsmOperands = field(default_factory=AsmOperands, hash=False)
    clobbers: RegisterUnits = 0
    intel_dialect: bool = False

    def symbol_references(self, _name: OperationName) -> Iterable[SymbolName]:
        for entry in self.asm.entries:
            if entry.address is not None:
                yield from entry.address.symbol_references()
            if entry.symbol is not None:
                yield entry.symbol


I_INLINEASM = mioperation_name(
    "INLINEASM",
    None,
    InlineAsmProperties,
    (MI_CLOBBERS,),
    namespace="x86",
    text_name="INLINEASM",
    OP_state=ReadState(None, 0),
    OP_asm=AsmOperandsSpec("asm"),
    RES_state=WriteState(None, 0),
)

I_INLINEASM_BR = mioperation_name(
    "INLINEASM_BR",
    None,
    InlineAsmProperties,
    (MI_CLOBBERS, TERMINATOR),
    namespace="x86",
    text_name="INLINEASM_BR",
    control_flow=ControlFlowShape.ASM_GOTO,
    OP_state=ReadState(None, 0),
    OP_asm=AsmOperandsSpec("asm"),
    RES_state=WriteState(None, 0),
)

INLINE_ASM = frozenset((I_INLINEASM, I_INLINEASM_BR))


class InlineAsmError(NotImplementedError):
    """Inline assembly this backend cannot handle."""


class InlineAsmRefusedError(RefusedInputError):
    """Inline assembly that is refused input, as llc refuses it: the drivers
    report it as an error of the input, not of the compiler."""


class InlineAsmRegistersError(InlineAsmRefusedError):
    """Inline assembly whose operands, results and clobbers leave too few
    registers."""


class InlineAsmOperandError(InlineAsmRefusedError):
    """A template operand the register it got cannot spell: `${N:h}` of a
    register without a high byte."""


@dataclass(slots=True)
class Constraint:
    """One comma-separated entry of LLVM's constraint string."""

    output: bool = False
    indirect: bool = False
    early_clobber: bool = False
    # A digit: the output this input shares a register with.
    tied: int | None = None
    # `{ax}`, or a letter naming one register such as `a`.
    register: Register | None = None
    codes: str = ""
    symbolic: bool = False
    condition: CCODE | None = None
    # `!i`: an indirect destination of `callbr`, which takes no argument.
    label: bool = False
    memory_alternative: bool = False


@dataclass(slots=True)
class Constraints:
    operands: list[Constraint] = field(default_factory=list)
    clobbers: RegisterUnits = 0
    memory_clobber: bool = False


_LETTER_REGISTERS = {
    "a": "rax",
    "b": "rbx",
    "c": "rcx",
    "d": "rdx",
    "S": "rsi",
    "D": "rdi",
}
# The suffix spellings accepted by LLVM's X86 parseConstraintCode().
_FLAG_CONDITIONS = {
    "a": CCODE.ABOVE,
    "ae": CCODE.ABOVE_EQUAL,
    "b": CCODE.BELOW,
    "be": CCODE.BELOW_EQUAL,
    "c": CCODE.BELOW,
    "e": CCODE.EQUAL,
    "z": CCODE.EQUAL,
    "g": CCODE.GREATER,
    "ge": CCODE.GREATER_EQUAL,
    "l": CCODE.LESS,
    "le": CCODE.LESS_EQUAL,
    "na": CCODE.BELOW_EQUAL,
    "nae": CCODE.BELOW,
    "nb": CCODE.ABOVE_EQUAL,
    "nbe": CCODE.ABOVE,
    "nc": CCODE.ABOVE_EQUAL,
    "ne": CCODE.NOT_EQUAL,
    "nz": CCODE.NOT_EQUAL,
    "ng": CCODE.LESS_EQUAL,
    "nge": CCODE.LESS,
    "nl": CCODE.GREATER_EQUAL,
    "nle": CCODE.GREATER,
    "no": CCODE.NOT_OVERFLOW,
    "np": CCODE.NOT_PARITY,
    "ns": CCODE.NOT_SIGN,
    "o": CCODE.OVERFLOW,
    "p": CCODE.PARITY,
    "s": CCODE.SIGN,
}


# Constraint letters this backend satisfies: a general-purpose register,
# memory, an immediate, an SSE register.
_REGISTER_CODES = frozenset("rqQRlg")
_MEMORY_CODES = frozenset("moVg")
_IMMEDIATE_CODES = frozenset("inegIJKLMNOZ")
_VECTOR_CODES = frozenset("xvY")


def _registers_by_name() -> dict[str, Register]:
    return {
        value.asmname.lower(): value
        for value in vars(registers).values()
        if isinstance(value, Register) and value.asmname
    }


_REGISTERS = _registers_by_name()


def register_named(name: str) -> Register:
    """The register a constraint's `{name}` names, as LLVM spells it."""
    register = _REGISTERS.get(name.lower())
    if register is None:
        raise InlineAsmError(f"inline asm register {{{name}}}")
    return register


def _clobber(name: str) -> RegisterUnits:
    lowered = name.lower()
    if lowered == "memory":
        # The operation orders against every memory access by its state.
        return 0
    if lowered in ("cc", "flags", "eflags"):
        return R_EFLAGS.register_units
    if lowered == "dirflag":
        return R_DF.register_units
    if lowered == "fpsr":
        return R_FPSW.register_units
    return register_named(lowered).register_units


def parse_constraints(
    raw: bytes, score: Callable[[Constraints], int] | None = None
) -> Constraints:
    """Pick one column for the whole asm before building any operands.

    Each column is an ordinary constraint string. A rejected code or
    binding rules out just that column. A strict improvement keeps the
    first on ties. Naked bodies can only use immediate inputs.
    """
    text = decode_keyword(raw, "inline asm constraint string")
    if "|" not in text:
        return _parse_column(text)
    entries = text.split(",")
    count = next(entry.count("|") + 1 for entry in entries if "|" in entry)
    columns: list[list[str]] = [[] for _ in range(count)]
    for entry in entries:
        rest = entry.lstrip("=+&*%")
        prefix = entry[: len(entry) - len(rest)]
        codes = rest.split("|")
        if rest.isdigit() or rest.startswith(("~", "!")):
            codes = [rest] * count
        if len(codes) != count:
            raise InlineAsmError(
                f"inline asm constraint '{entry}' has {len(codes)} alternatives, "
                f"expected {count} in '{text}'"
            )
        for column, code in zip(columns, codes, strict=True):
            column.append(prefix + code)

    best: tuple[int, Constraints, list[str]] | None = None
    errors: list[str] = []
    for column in columns:
        try:
            candidate = _parse_column(",".join(column))
            if score is None:
                if not all(allows_immediate(c) for c in candidate.operands):
                    raise InlineAsmError("naked inline asm requires immediate inputs")
                return candidate
            cost = score(candidate)
        except InlineAsmError as error:
            errors.append(str(error))
            continue
        if best is None or cost < best[0]:
            best = cost, candidate, column
    if best is None:
        raise InlineAsmError(
            f"inline asm constraint '{text}' has no usable alternative: "
            + "; ".join(dict.fromkeys(errors))
        )
    # A later spill may change this input alone only if the other
    # bindings stay legal. Require identical rows everywhere else.
    _, chosen, winner = best
    for column in columns:
        changes = [i for i, code in enumerate(column) if code != winner[i]]
        if len(changes) == 1 and column[changes[0]].lstrip("%") == "m":
            # Two independent switches might not exist together.
            operand = sum(not row.startswith("~") for row in column[: changes[0]])
            chosen.operands[operand].memory_alternative = True
            break
    return chosen


def _parse_column(text: str) -> Constraints:
    result = Constraints()
    if not text:
        return result
    for entry in text.split(","):
        if entry.startswith("~"):
            if not (entry.startswith("~{") and entry.endswith("}")):
                raise InlineAsmError(f"inline asm clobber {entry}")
            result.memory_clobber |= entry[2:-1].lower() == "memory"
            result.clobbers |= _clobber(entry[2:-1])
            continue
        rest = entry.lstrip("=+&*%")
        prefix = entry[: len(entry) - len(rest)]
        constraint = Constraint(
            output="=" in prefix or "+" in prefix,
            early_clobber="&" in prefix,
            indirect="*" in prefix,
        )
        if rest == "!i" and not (
            constraint.output or constraint.indirect or constraint.early_clobber
        ):
            constraint.label = True
            result.operands.append(constraint)
            continue
        if rest == "^Ws" and not (
            constraint.output or constraint.indirect or constraint.early_clobber
        ):
            constraint.symbolic = True
            result.operands.append(constraint)
            continue
        if rest == "^Yk":
            constraint.codes = rest
            result.operands.append(constraint)
            continue
        if "|" in rest or rest.startswith(("^", "!")):
            raise InlineAsmError(f"inline asm constraint {entry}")
        if rest.startswith("{@cc") and rest.endswith("}"):
            condition = _FLAG_CONDITIONS.get(rest[4:-1])
            if (
                condition is None
                or not constraint.output
                or constraint.indirect
                or constraint.early_clobber
            ):
                raise InlineAsmError(f"inline asm flag output constraint {entry}")
            constraint.condition = condition
            result.clobbers |= R_EFLAGS.register_units
        elif rest.startswith("{") and rest.endswith("}"):
            constraint.register = register_named(rest[1:-1])
        elif rest.isdigit():
            constraint.tied = int(rest)
        elif len(rest) == 1 and rest in _LETTER_REGISTERS:
            constraint.register = register_named(_LETTER_REGISTERS[rest])
        elif rest in ("p", "ip", "pi"):
            if constraint.output or constraint.indirect:
                raise InlineAsmError(f"inline asm address constraint {entry}")
            constraint.codes = rest
        elif rest and all(
            code in _REGISTER_CODES | _MEMORY_CODES | _IMMEDIATE_CODES | _VECTOR_CODES
            for code in rest
        ):
            constraint.codes = rest
        else:
            raise InlineAsmError(f"inline asm constraint {entry}")
        result.operands.append(constraint)
    return result


def allows_register(constraint: Constraint) -> bool:
    return any(code in _REGISTER_CODES for code in constraint.codes)


def allows_vector(constraint: Constraint) -> bool:
    return any(code in _VECTOR_CODES for code in constraint.codes)


def allows_memory(constraint: Constraint) -> bool:
    return any(code in _MEMORY_CODES for code in constraint.codes)


def allows_immediate(constraint: Constraint) -> bool:
    return any(code in _IMMEDIATE_CODES for code in constraint.codes)


# `$N`, `${N}`, `${N:modifier}`, `${:name}`, `$$` and the dialect markers.
_TEMPLATE = re.compile(r"\$(?:(\d+)|\{(\d*)(?::([a-zA-Z]+))?\}|(\$)|([(|)]))")

_MODIFIER_SUB_REGISTERS = {
    "b": X86SubReg.sub_8bit,
    "h": X86SubReg.sub_8bit_hi,
    "w": X86SubReg.sub_16bit,
    "k": X86SubReg.sub_32bit,
}
_WIDTH_SUB_REGISTERS = {
    8: X86SubReg.sub_8bit,
    16: X86SubReg.sub_16bit,
    32: X86SubReg.sub_32bit,
}


_GPR_PART_BITS: dict[SubRegIndex, int] = {
    part: bits for bits, part in _WIDTH_SUB_REGISTERS.items()
}
_GPR_PART_BITS[X86SubReg.sub_8bit_hi] = 8


def gpr_subregister(bits: int) -> X86SubReg | None:
    return _WIDTH_SUB_REGISTERS.get(bits)


def operand_sub_register(
    default: SubRegIndex | None, modifier: str | None
) -> SubRegIndex | None:
    """The modifier overrides the register binding's default part."""
    if modifier is None:
        return default
    if modifier == "q":
        return None
    sub_register = _MODIFIER_SUB_REGISTERS.get(modifier)
    if sub_register is None:
        raise InlineAsmError(f"inline asm operand modifier {modifier}")
    return sub_register


def format_immediate(value: int, modifier: str | None, *, intel: bool = False) -> str:
    """Render the integer with its dialect's immediate spelling."""
    if modifier in ("a", "c", "P"):
        return str(value)
    if modifier == "n":
        return str(-value)
    if intel and modifier in ("b", "h", "w", "k", "q", "V", "x", "t", "g"):
        return str(value)
    if modifier is not None:
        raise InlineAsmError(f"inline asm modifier {modifier} of an immediate")
    return str(value) if intel else f"${value}"


def permits_memory(template: str, number: int) -> bool:
    """Direct register inputs can change form only with plain references.
    Be conservative across dialect variants, even for Intel size modifiers.
    """
    return not any(
        braced and int(braced) == number and modifier != ""
        for _, braced, modifier, _, _ in _TEMPLATE.findall(template)
    )


def format_inline_asm(
    template: str,
    operand: Callable[[int, str | None], str],
    unique_id: int,
    *,
    intel: bool = False,
) -> Iterator[str]:
    """Expand `$N` using `operand(N, modifier)` and select the matching variant.

    An Intel template changes the assembler's dialect for its own lines.
    Generated instructions outside it always use AT&T syntax.
    """
    pieces: list[str] = []
    position = 0
    selected = int(intel)
    # Inside `$(att$|intel$)`: whether the text belongs to the second variant.
    variant: int | None = None
    for match in _TEMPLATE.finditer(template):
        if variant is None or variant == selected:
            pieces.append(template[position : match.start()])
        position = match.end()
        number, braced, modifier, dollar, marker = match.groups()
        if marker is not None:
            if marker == "(":
                variant = 0
            elif marker == "|":
                variant = (variant or 0) + 1
            else:
                variant = None
            continue
        if variant is not None and variant != selected:
            continue
        if dollar is not None:
            if not intel:
                pieces.append("$")
        elif number is not None:
            pieces.append(operand(int(number), None))
        elif braced:
            pieces.append(operand(int(braced), modifier))
        elif modifier == "uid":
            pieces.append(str(unique_id))
        elif modifier == "comment":
            pieces.append("#")
        elif modifier == "private":
            pieces.append(".L")
        else:
            raise InlineAsmError(f"inline asm template ${{:{modifier}}}")
    if variant is None or variant == selected:
        pieces.append(template[position:])
    if intel:
        yield ".intel_syntax noprefix"
    for line in "".join(pieces).split("\n"):
        line = line.strip()
        if line:
            yield line
    if intel:
        yield ".att_syntax prefix"


def parse_asm_operand(text: str) -> AsmOperand:
    """Read a template entry, before its MIR constraints are available."""
    match = re.fullmatch(r"([romifasl])(-?\d+)(?::(\d+)(?::(.*))?)?", text, re.DOTALL)
    if match is None:
        raise ValueError(f"malformed inline asm operand '{text}'")
    kind = AsmOperandKind(match[1])
    detail = match[4]
    if kind is AsmOperandKind.OPERAND and detail == "m":
        return AsmOperand(kind, int(match[2]), int(match[3]), memory_allowed=True)
    if kind in _DIRECT_REGISTER_KINDS and detail is None:
        # The legacy spelling always included a width. The parser discards
        # it when the register constraint already implies the same view.
        spelling = None if match[3] is None else gpr_subregister(int(match[3]))
        return AsmOperand(kind, int(match[2]), spelling=spelling)
    if match[3] is None or kind in _DIRECT_REGISTER_KINDS:
        raise ValueError(f"malformed inline asm operand '{text}'")
    condition = None
    symbol = None
    if kind is AsmOperandKind.FLAG_OUTPUT and detail is not None:
        condition = CCODE(int(detail))
        if not 0 <= condition.value < 16:
            raise ValueError(f"invalid inline asm hardware condition {detail}")
    elif kind is AsmOperandKind.SYMBOL and detail:
        symbol = SymbolName(detail)
    elif detail is not None or kind in (
        AsmOperandKind.FLAG_OUTPUT,
        AsmOperandKind.SYMBOL,
    ):
        raise ValueError(f"malformed inline asm operand '{text}'")
    if kind is AsmOperandKind.MEMORY:
        return AsmOperand(
            kind, -1, int(match[3]), address=AddressProperties(base=int(match[2]))
        )
    return AsmOperand(
        kind,
        int(match[2]),
        int(match[3]),
        CLS_GR64 if kind is AsmOperandKind.ADDRESS else None,
        condition,
        symbol,
    )
