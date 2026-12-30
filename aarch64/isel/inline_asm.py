"""Bind AArch64 integer asm constraints before scheduling.

An assembly operation uses the ordinary state chain. The constraints
supply fixed registers, ties and early clobbers in place of an ABI.
Indirect arguments already hold the address that Q and m require.
"""

from __future__ import annotations

from functools import partial

from ir.ir import Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import (
    SPECIAL_CALLS,
    I_ExtractValue,
    I_InlineAsmCallBr,
    I_PoisonValue,
    I_PtrToInt,
    I_UndefValue,
    IndicesProperties,
    InlineAsmCallProperties,
)
from isel.inline_asm import Constraint, ConstraintParser, Constraints
from isel.isel import isel_set_or_enqueue
from llvm_ir.constants import BlockAddress, ConstantPointerNull
from llvm_ir.globals import GlobalValue
from llvm_ir.linkage import Linkage
from llvm_ir.types import IntegerType, PointerType, StructType, Type, typ_void
from mir.arbitrary import ARBITRARY
from mir.block_address import constant_block_address_symbol
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    new_mi_operation,
)
from mir.mistate import type_state
from mir.registers import Register
from mir.symbol import SymbolName
from passes.refusal import RefusedInputError

from ..constants import materialize
from ..gen import registers as r
from ..gen.instructions import I_CSINCWr
from ..inline_asm import (
    INLINEASM,
    INLINEASM_BR,
    AsmProperties,
    Binding,
    Bindings,
    Kind,
    restore_ties,
)
from ..instruction_lists import CONDITIONS
from ..operands import encode_logical
from .context import Context, _instruction
from .matchers import _bits

_REGISTERS = {reg.asmname: reg for reg in r.CLS_GPR64}
_REGISTERS.update({"fp": r.R_FP, "lr": r.R_LR, "sp": r.R_SP})


def _register(name: str) -> Register:
    key = name.lower()
    if key.startswith("w") and key[1:].isdigit():
        key = "x" + key[1:]
    reg = _REGISTERS.get(key)
    if reg is None:
        raise RefusedInputError(f"unsupported inline asm register {{{name}}}")
    return reg


def _clobber(name: str) -> int:
    if name == "memory":
        return 0
    if name in ("cc", "nzcv"):
        return r.R_NZCV.register_units
    if len(name) in (2, 3) and name[0].lower() in "vbhsdq" and name[1:].isdecimal():
        index = int(name[1:])
        if index < 32 and name[1:] == str(index):
            # All spellings kill V and its extension through Z.
            return 0b111 * r.CLS_FPR64.members[index].register_units
    reg = _register(name)
    if reg is r.R_SP:
        raise RefusedInputError("inline asm clobber of sp")
    return reg.register_units


def _codes(
    _column: Constraints[int], c: Constraint[int], code: str, entry: str
) -> None:
    if (
        code.startswith("{@cc")
        and code.endswith("}")
        and c.output
        and not (c.indirect or c.early_clobber)
    ):
        cond = code[4:-1]
        cond = {"cs": "hs", "cc": "lo"}.get(cond, cond)
        if cond in CONDITIONS[:14]:
            c.condition = CONDITIONS.index(cond)
            return
    if not code or any(ch not in "rQminKLIJSMNZ" for ch in code):
        raise RefusedInputError(f"unsupported AArch64 inline asm constraint {entry}")
    c.codes = code


_PARSER = ConstraintParser[int](RefusedInputError, _register, _clobber, _codes)


def _fits(code: str, signed: int, raw: int) -> bool:
    if code in "in":
        return True
    if code == "Z":
        return not raw
    if code in "IJ":
        n = raw if code == "I" else -signed
        return 0 <= n < 4096 or (0 <= n < 1 << 24 and n % 4096 == 0)
    width = 32 if code in "KM" else 64
    if raw >= 1 << width:
        return False
    if code in "KL":
        return encode_logical(raw, width) is not None
    if code in "MN":
        return len(materialize(raw, width)) == 1
    return False


def _immediate(arg: Value, codes: str) -> Binding | None:
    if not codes or codes == "r":
        return None
    number = g.int_constant(arg)
    if isinstance(g.payload(arg), ConstantPointerNull):
        number = 0
    if number is not None:
        raw = number & ((1 << _bits(arg)) - 1)
        for code in codes:
            if _fits(code, number, raw):
                # Like LLVM, extend target immediates to 64 bits before
                # printing. Only J uses the signed value among them.
                n = raw if code in "IKLMN" and raw < 1 << 63 else number
                return Binding(Kind.IMMEDIATE, n)
        return None
    if "S" not in codes and "i" not in codes:
        return None
    if arg.owner.name is I_PtrToInt and _bits(arg) == 64:
        (arg,) = g.data_inputs(g.operation(arg))
    offset = 0
    while arg.owner.name is I_PtrAdd:
        arg, delta = g.data_inputs(g.operation(arg))
        add = g.int_constant(delta)
        if add is None:
            return None
        offset += add
    value = g.payload(arg)
    if isinstance(value, GlobalValue):
        kind = Kind.PRIVATE if value.linkage is Linkage.PRIVATE else Kind.SYMBOL
        return Binding(kind, offset, SymbolName(value.name))
    if isinstance(value, BlockAddress):
        return Binding(Kind.SYMBOL, offset, constant_block_address_symbol(value))
    return None


def _width(typ: Type) -> int:
    if isinstance(typ, PointerType) and typ.address_space_id == 0:
        return 64
    if isinstance(typ, IntegerType):
        if typ.bits <= 64:
            return typ.bits
        raise RefusedInputError(f"unsupported inline asm register pair i{typ.bits}")
    raise RefusedInputError("inline asm requires integer or pointer operands")


def _results(op: Operation) -> list[Type]:
    typ = g.call_properties(op).function_type.return_type
    if isinstance(typ, StructType):
        return list(typ.contained_types)
    return [] if typ is typ_void else [typ]


def _score(op: Operation, column: Constraints[int]) -> int:
    """Check the entire column without selecting or modifying operands."""
    args = iter(g.call_arguments(op))
    results = iter(_results(op))
    outputs: dict[int, Constraint[int]] = {}
    cost = 0
    labels = len(op.block.outs) - 1 if op.name is I_InlineAsmCallBr else 0
    if sum(c.label for c in column.operands) != labels:
        raise RefusedInputError("inline asm label count differs from destinations")
    for index, c in enumerate(column.operands):
        if c.label:
            continue
        if c.output:
            outputs[index] = c
        if c.output and not c.indirect:
            typ = next(results, None)
            if typ is None:
                raise RefusedInputError("inline asm output count")
            _width(typ)
            if c.condition is not None:
                if op.name is I_InlineAsmCallBr:
                    raise RefusedInputError("asm goto with flag output")
                continue
            if c.register is r.R_SP:
                raise RefusedInputError("inline asm output to sp")
        else:
            arg = next(args, None)
            if arg is None:
                raise RefusedInputError("inline asm argument count")
            _width(g.value_type(arg))
            if c.register is r.R_SP and arg.owner.name not in (
                I_UndefValue,
                I_PoisonValue,
                ARBITRARY,
            ):
                raise RefusedInputError("inline asm cannot assign an input to sp")
            if c.indirect:
                if g.pointer_address_space(arg) != 0:
                    raise RefusedInputError("inline asm memory needs an address")
                if "Q" not in c.codes and "m" not in c.codes:
                    raise RefusedInputError(
                        f"unsupported indirect inline asm constraint *{c.codes}"
                    )
                continue
            if c.tied is not None:
                target = outputs.get(c.tied)
                if target is None or target.condition is not None:
                    raise RefusedInputError("invalid inline asm tie")
                continue
            if _immediate(arg, c.codes) is not None:
                continue
        if c.register is None and "r" not in c.codes:
            raise RefusedInputError(f"cannot satisfy inline asm constraint {c.codes}")
        cost += 1
    if next(args, None) is not None or next(results, None) is not None:
        raise RefusedInputError("inline asm operand count")
    return cost


def constraints(op: Operation) -> Constraints[int]:
    props = op.props(InlineAsmCallProperties)
    if props.intel_dialect or props.can_unwind or props.bundles:
        reason = "inteldialect" if props.intel_dialect else "unwind or bundles"
        raise RefusedInputError(f"unsupported inline asm {reason}")
    column = _PARSER.parse(props.constraints, partial(_score, op))
    if b"|" not in props.constraints:
        _score(op, column)
    return column


def prints_symbol(use: OpOperand) -> bool:
    """Whether the asm argument of `use` is printed as a symbol (S or i),
    with no register to hold its address."""
    op = use.owner
    offset = 0 if op.name in SPECIAL_CALLS else 1
    position = use.number - offset
    try:
        column = constraints(op)
    except RefusedInputError:
        return False
    arguments = g.call_arguments(op)
    index = 0
    for c in column.operands:
        if c.label or (c.output and not c.indirect):
            continue
        if index == position:
            return (
                not c.indirect
                and c.tied is None
                and _immediate(arguments[index], c.codes) is not None
            )
        index += 1
    return False


def _output(op: Operation, c: Constraint[int], bits: int) -> Value:
    sub = r.AArch64SubReg.sub_32 if bits <= 32 else None
    if c.register is not None:
        return op.add_result(FixedRegisterResult(c.register, sub, c.early_clobber))
    dst = RegisterClassResult(r.CLS_GPR64, early_clobber=c.early_clobber)
    dst.subregister_index = sub
    return op.add_result(dst)


def _input(
    ctx: Context,
    op: Operation,
    value: Value,
    reg: Register | None,
    *,
    memory: bool = False,
    tied: int | None = None,
) -> Binding:
    if reg is r.R_SP:
        # Clang passes undef for a register variable naming SP. The state
        # already orders the template against calls and changes of SP.
        return Binding(Kind.SP)
    sub = r.AArch64SubReg.sub_32 if _bits(value) <= 32 else None
    if reg is None:
        read = RegisterClassOperand(r.CLS_GPR64)
        read.subregister_index = sub
    else:
        read = FixedRegisterOperand(reg, sub)
    index = len(op.operands)
    isel_set_or_enqueue(ctx, add_mi_operand(op, read), value)
    return Binding(Kind.MEMORY if memory else Kind.INPUT, index, tied=tied)


def select_asm(ctx: Context, source: Operation, state: Value) -> Value:
    col = constraints(source)
    template = source.props(InlineAsmCallProperties).asm_string.decode(
        "utf-8", errors="surrogateescape"
    )
    props = AsmProperties(template, clobbers=col.clobbers)
    branch = source.name is I_InlineAsmCallBr
    op = new_mi_operation(INLINEASM_BR if branch else INLINEASM, ctx.block, props)
    if branch:
        ctx.asm_gotos.append(op)
    label = 0
    add_mi_operand(op, type_state, state)
    after = op.add_result(type_state)
    entries: list[Binding] = []
    data: list[Value] = []
    results = iter(_results(source))
    args = iter(g.call_arguments(source))
    flags = None
    for c in col.operands:
        if c.label:
            label += 1
            entries.append(Binding(Kind.LABEL, label))
            continue
        if c.output and not c.indirect:
            bits = _width(next(results))
            if c.condition is not None:
                if flags is None:
                    flags = op.add_result(FixedRegisterResult(r.R_NZCV))
                data.append(
                    _instruction(
                        ctx, I_CSINCWr, None, None, flags, cond=c.condition ^ 1
                    )
                )
                entries.append(Binding(Kind.FLAGS))
            else:
                result = _output(op, c, bits)
                data.append(result)
                entries.append(Binding(Kind.RESULT, result.number))
            continue
        arg = next(args)
        if c.indirect:
            entry = _input(ctx, op, arg, None, memory=True)
        elif c.tied is not None:
            output = entries[c.tied]
            if output.kind is Kind.MEMORY:
                entry = output
            else:
                entry = _input(
                    ctx, op, arg, col.operands[c.tied].register, tied=output.index
                )
        else:
            entry = _immediate(arg, c.codes) or _input(ctx, op, arg, c.register)
        entries.append(entry)
    props.asm = Bindings(tuple(entries))
    restore_ties(op)
    if len(data) == 1:
        ctx.value_map[g.result_value(source)] = data[0]
    elif data:
        result = g.result_value(source)
        for use in result.uses:
            if not isinstance(use, OpOperand):
                raise RefusedInputError("inline asm aggregate on edge")
            user = use.owner
            if not isinstance(user, Operation) or user.name is not I_ExtractValue:
                raise RefusedInputError("inline asm aggregate requires extractvalue")
            (index,) = user.props(IndicesProperties).indices
            ctx.value_map[user.results[0]] = data[index]
    return after
