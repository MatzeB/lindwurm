"""Assembly spelling of allocated AArch64 integer instructions."""

from __future__ import annotations

from typing import TextIO

from asm_emit.format import (
    AssemblyFormat,
    begin_function,
    emit_module_footer,
    function_alignment,
)
from ir.ir import Operation
from llvm_ir.linkage import Linkage
from llvm_ir.visibility import Visibility
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from mir.mioperation import MIOperationName, operand_constraints
from mir.registers import Register, assigned_register
from mir.verify_quick import encoded_register
from passes.refusal import RefusedInputError

from .gen import instructions as i
from .gen import registers as r
from .operands import (
    ImmediateOperand,
    LogicalImmediateOperand,
    ShiftOperand,
    decode_logical,
)


def _input(op: Operation, index: int) -> Register:
    constraint = operand_constraints(op)[index]
    reg = encoded_register(constraint, assigned_register(op.operands[index].value))
    assert reg is not None
    return reg


def instruction_text(op: Operation) -> str:
    """The first result is Rd. MOVK's tied input and NZCV are implicit."""
    name = op.name
    if name is i.I_RET:
        rn = _input(op, 0)
        return "ret" if rn is r.R_LR else f"ret\t{rn.asmname}"
    assert isinstance(name, MIOperationName) and name.asmstring
    mnemonic = name.asmstring.split("\t", 1)[0]
    rd = encoded_register(op.results[0].type, assigned_register(op.results[0]))
    assert rd is not None
    inputs = [_input(op, n) for n in range(len(op.operands))]
    if name in (i.I_MOVKWi, i.I_MOVKXi):
        inputs.clear()
    args = [rd.asmname, *(reg.asmname for reg in inputs)]
    props = op.props(name.properties_type)
    for spec in name.operands_results:
        if not isinstance(
            spec, (ImmediateOperand, LogicalImmediateOperand, ShiftOperand)
        ):
            continue
        assert spec.name is not None
        field = getattr(props, spec.name)
        if not spec.accepts(field):
            raise ValueError(f"{name.name}: invalid {spec.name} {field}")
        if isinstance(spec, ShiftOperand):
            if field:
                kind = ("lsl", "lsr", "asr", "ror")[field >> 6]
                args.append(f"{kind} #{field & 63}")
            elif name in (i.I_ORRWrs, i.I_ORRXrs) and inputs[0] in (r.R_WZR, r.R_XZR):
                return f"mov\t{rd.asmname}, {inputs[1].asmname}"
        elif isinstance(spec, LogicalImmediateOperand):
            mask = decode_logical(field, spec.width)
            assert mask is not None
            args.append(f"#{mask:#x}")
        elif spec.name == "shift":
            if field:
                args.append(f"lsl #{field}")
        else:
            args.append(f"#{field}")
    return f"{mnemonic}\t{', '.join(args)}"


def aarch64_emit_function(
    out: TextIO,
    function: MIFunction,
    format: AssemblyFormat,
    function_number: int = 0,
    *,
    unwind_table: bool,
    footer: bool = True,
) -> None:
    """Write one allocated leaf with the module's symbol and section syntax."""
    decl = function.declaration
    if not function.has_property(REGISTERS_ASSIGNED) or len(function.blocks) != 2:
        raise RefusedInputError(
            f"@{function.name}: AArch64 emission needs an allocated leaf"
        )
    if decl is not None and (decl.section or decl.comdat):
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 section or comdat"
        )
    linkage = decl.linkage if decl else Linkage.EXTERNAL
    name = format.symbol_name(function.name, linkage)
    begin_function(
        out,
        name,
        linkage,
        function_alignment(decl, 4) if decl else 4,
        format,
        decl.visibility if decl else Visibility.DEFAULT,
    )
    cfi = unwind_table or function.personality is not None
    if cfi:
        out.write("\t.cfi_startproc\n")
    out.writelines(f"\t{instruction_text(op)}\n" for op in function.entry().operations)
    if format.function_size:
        label = format.private_label(f"func_end{function_number}")
        out.write(f"{label}:\n")
        out.write(format.function_size.format(name=name, end_label=label))
    if cfi:
        out.write("\t.cfi_endproc\n")
    if footer:
        emit_module_footer(out, format)
