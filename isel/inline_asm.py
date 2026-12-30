"""LLVM inline assembly constraint columns and template substitutions.

A target interprets the constraint codes, assigns register units and prices
each legal column. The chosen column applies to the entire instruction.
The target also spells operands and wraps the expanded template. After
selection pass_results connects the outputs of an asm goto to its users.
"""

from __future__ import annotations

import re
from collections.abc import Callable
from dataclasses import dataclass, field

from ir.ir import Block, BlockEdgeOperand, OpOperand, Value
from ir.ssa_construction import (
    SSAConstruct,
    ssa_read,
    ssa_values,
    ssa_write,
)
from llvm_ir.keywords import decode_keyword
from mir.mioperation import FixedRegisterResult, RegisterClassResult
from mir.registers import Register, RegisterUnits


@dataclass(slots=True)
class Constraint[C]:
    """One comma-separated entry of LLVM's constraint string."""

    output: bool = False
    indirect: bool = False
    early_clobber: bool = False
    # A digit: the output this input shares a register with.
    tied: int | None = None
    # A named register, or a letter naming one register.
    register: Register | None = None
    codes: str = ""
    symbolic: bool = False
    condition: C | None = None
    # `!i`: an indirect destination of `callbr`, which takes no argument.
    label: bool = False
    memory_alternative: bool = False


@dataclass(slots=True)
class Constraints[C]:
    operands: list[Constraint[C]] = field(default_factory=list)
    clobbers: RegisterUnits = 0
    memory_clobber: bool = False


@dataclass(frozen=True, slots=True)
class ConstraintParser[C]:
    error: type[Exception]
    register: Callable[[str], Register]
    clobber: Callable[[str], RegisterUnits]
    codes: Callable[[Constraints[C], Constraint[C], str, str], None]

    def parse(
        self, raw: bytes, score: Callable[[Constraints[C]], int | None]
    ) -> Constraints[C]:
        """Pick the cheapest legal column, keeping the first on a tie.

        A score of None accepts immediately, with no later change of
        binding. A single column is validated when binding its operands.
        """
        text = decode_keyword(raw, "inline asm constraint string")
        if "|" not in text:
            return self._column(text)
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
                raise self.error(
                    f"inline asm constraint '{entry}' has {len(codes)} alternatives, "
                    f"expected {count} in '{text}'"
                )
            for column, code in zip(columns, codes, strict=True):
                column.append(prefix + code)

        best: tuple[int, Constraints[C], list[str]] | None = None
        errors: list[str] = []
        for column in columns:
            try:
                candidate = self._column(",".join(column))
                cost = score(candidate)
                if cost is None:
                    return candidate
            except self.error as error:
                errors.append(str(error))
                continue
            if best is None or cost < best[0]:
                best = cost, candidate, column
        if best is None:
            raise self.error(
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

    def _column(self, text: str) -> Constraints[C]:
        result: Constraints[C] = Constraints()
        if not text:
            return result
        for entry in text.split(","):
            if entry.startswith("~"):
                if not (entry.startswith("~{") and entry.endswith("}")):
                    raise self.error(f"inline asm clobber {entry}")
                result.memory_clobber |= entry[2:-1].lower() == "memory"
                result.clobbers |= self.clobber(entry[2:-1])
                continue
            rest = entry.lstrip("=+&*%")
            prefix = entry[: len(entry) - len(rest)]
            constraint: Constraint[C] = Constraint(
                output="=" in prefix or "+" in prefix,
                early_clobber="&" in prefix,
                indirect="*" in prefix,
            )
            if rest == "!i" and not (
                constraint.output or constraint.indirect or constraint.early_clobber
            ):
                constraint.label = True
            elif rest.isdigit():
                constraint.tied = int(rest)
            elif (
                rest.startswith("{")
                and rest.endswith("}")
                and not rest.startswith("{@cc")
            ):
                constraint.register = self.register(rest[1:-1])
            else:
                self.codes(result, constraint, rest, entry)
            result.operands.append(constraint)
        return result


# `$N`, `${N}`, `${N:modifier}`, `${:name}`, `$$` and the dialect markers.
TEMPLATE = re.compile(r"\$(?:(\d+)|\{(\d*)(?::([a-zA-Z]+))?\}|(\$)|([(|)]))")


def expand_template(
    template: str,
    operand: Callable[[int, str | None], str],
    unique_id: int,
    *,
    error: type[Exception],
    comment: str,
    private: str,
    variant_index: int = 0,
    drop_dollar: bool = False,
) -> str:
    """Expand numbered operands, special substitutions and dialect alternatives."""
    pieces: list[str] = []
    position = 0
    # Inside `$(att$|intel$)`: whether the text belongs to the second variant.
    variant: int | None = None
    for match in TEMPLATE.finditer(template):
        if variant is None or variant == variant_index:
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
        if variant is not None and variant != variant_index:
            continue
        if dollar is not None:
            if not drop_dollar:
                pieces.append("$")
        elif number is not None:
            pieces.append(operand(int(number), None))
        elif braced:
            pieces.append(operand(int(braced), modifier))
        elif modifier == "uid":
            pieces.append(str(unique_id))
        elif modifier == "comment":
            pieces.append(comment)
        elif modifier == "private":
            pieces.append(private)
        else:
            raise error(f"inline asm template ${{:{modifier}}}")
    if variant is None or variant == variant_index:
        pieces.append(template[position:])
    return "".join(pieces)


def _argument_type(
    typ: FixedRegisterResult | RegisterClassResult,
) -> FixedRegisterResult | RegisterClassResult:
    """The type of an argument that takes a result of type `typ`, without
    its tie or early clobber."""
    if isinstance(typ, FixedRegisterResult):
        return FixedRegisterResult(typ.register, typ.subregister_index)
    argument = RegisterClassResult(typ.register_class)
    argument.subregister_index = typ.subregister_index
    return argument


def pass_results(block: Block, results: list[Value]) -> None:
    """Pass an asm goto's data results through its successor arguments.

    Only the terminator's own edges may read the results directly. Build
    arguments where paths from several destinations meet.
    """
    construct = SSAConstruct(sealed=True)
    source = ssa_values(construct, block)
    types: list[FixedRegisterResult | RegisterClassResult] = []
    for index, result in enumerate(results):
        typ = result.type
        assert isinstance(typ, (FixedRegisterResult, RegisterClassResult))
        types.append(typ)
        ssa_write(source, index, result)
    for edge in block.outs:
        dest = edge.dest
        if len(dest.ins) != 1:
            continue
        values = ssa_values(construct, dest)
        for index, result in enumerate(results):
            argument = dest.add_argument(_argument_type(types[index]))
            edge.add_operand().set(result)
            ssa_write(values, index, argument)
    for index, result in enumerate(results):
        for use in list(result.uses):
            if isinstance(use, BlockEdgeOperand):
                user_block = use.owner.source
                if user_block is block:
                    continue
            else:
                assert isinstance(use, OpOperand)
                user_block = use.owner.block
                assert user_block is not block
            use.set(
                ssa_read(
                    ssa_values(construct, user_block),
                    index,
                    _argument_type(types[index]),
                )
            )
