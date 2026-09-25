"""Render allocated x86 MIR as ELF or Mach-O AT&T assembly.

See :doc:`../doc/x86_emit.md` for object-format selection and differences.
"""

from __future__ import annotations

import re
from collections.abc import Callable, Iterable, Mapping
from dataclasses import dataclass
from typing import TextIO, TypeVar, cast

from ir.ir import (
    Block,
    Operation,
    Value,
)
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantDataSequential,
    ConstantInt,
)
from llvm_ir.globals import GlobalValue, GlobalVariable, is_local_linkage
from llvm_ir.linkage import Linkage
from llvm_ir.target import ObjectFormat
from mir.arbitrary import ARBITRARY, is_arbitrary
from mir.mifunction import (
    BLOCKS_LAYOUTED,
    REGISTERS_ASSIGNED,
    SCHEDULED,
    MIFunction,
    block_alignment,
)
from mir.mioperation import (
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperation,
    MIOperationName,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    is_mi_operation,
    operand_constraints,
)
from target.registers import Register, get_recursive_sub_register

from .encoding import (
    CCODE,
    CCODE_ASMNAME,
    AddressOperand,
    AddressProperties,
    BranchTargetOperand,
    CallTargetOperand,
    CCodeOperand,
    ConstantAddress,
    ImmediateOperand,
    RelocationType,
    ccode_hardware,
    ccode_needs_parity,
)
from .gen.instructions import I_MOV32r0


@dataclass(frozen=True, slots=True)
class _AssemblyFormat:
    global_prefix: str
    private_label_prefix: str
    constant_section: str
    function_type: str
    object_type: str
    function_size: str
    object_size: str
    plt_suffix: str
    module_footer: str

    def private_label(self, name: str) -> str:
        """Name a temporary label omitted from the object symbol table."""
        return f"{self.private_label_prefix}{name}"

    def symbol_name(self, name: str, linkage: Linkage) -> str:
        if linkage is Linkage.PRIVATE:
            return self.private_label(name)
        return f"{self.global_prefix}{name}"


_ASSEMBLY_FORMATS = {
    ObjectFormat.ELF: _AssemblyFormat(
        global_prefix="",
        private_label_prefix=".L",
        constant_section=".section\t.rodata",
        function_type=".type\t{name},@function\n",
        object_type=".type\t{name},@object\n",
        function_size=".size\t{name}, {end_label}-{name}\n",
        object_size=".size\t{name}, {size}\n",
        plt_suffix="@PLT",
        module_footer='.section\t.note.GNU-stack,"",@progbits\n',
    ),
    ObjectFormat.MACHO: _AssemblyFormat(
        global_prefix="_",
        private_label_prefix="L",
        constant_section=".section\t__TEXT,__const",
        function_type="",
        object_type="",
        function_size="",
        object_size="",
        plt_suffix="",
        module_footer=".subsections_via_symbols\n",
    ),
}


def _assembly_format(object_format: ObjectFormat) -> _AssemblyFormat:
    try:
        return _ASSEMBLY_FORMATS[object_format]
    except KeyError:
        raise ValueError(
            f"x86 emission does not support {object_format.value}"
        ) from None


def x86_symbol_names(
    globals_: Iterable[GlobalValue], object_format: ObjectFormat = ObjectFormat.ELF
) -> dict[str, str]:
    format = _assembly_format(object_format)
    # Only private linkage takes the assembler's temporary label prefix, which
    # keeps the symbol out of the object file's symbol table entirely. Internal
    # linkage keeps its name and is made local by the absence of `.globl`, so
    # that a debugger or a backtrace can still name it.
    return {
        global_value.name: format.symbol_name(global_value.name, global_value.linkage)
        for global_value in globals_
    }


@dataclass(slots=True)
class _EmitContext:
    out: TextIO
    symbol_names: Mapping[str, str]
    block_labels: Mapping[Block, str]
    format: _AssemblyFormat


def _symbol_name(ctx: _EmitContext, name: str) -> str:
    return ctx.symbol_names.get(name, f"{ctx.format.global_prefix}{name}")


def _block_label(ctx: _EmitContext, block: Block) -> str:
    return ctx.block_labels[block]


def _begin_function(
    out: TextIO,
    name: str,
    linkage: Linkage,
    alignment: int,
    format: _AssemblyFormat,
) -> None:
    global_directive = "" if is_local_linkage(linkage) else f".globl\t{name}\n"
    # Nothing executes the padding in front of a function, so its fill byte
    # does not matter.
    align_directive = (
        f".p2align\t{alignment.bit_length() - 1}, 0x90\n" if alignment > 1 else ""
    )
    type_directive = format.function_type.format(name=name)
    out.write(
        f"""\
.text
{global_directive}\
{align_directive}\
{type_directive}\
{name}:
"""
    )


_ASCII_ESCAPES = {
    ord("\\"): "\\\\",
    ord('"'): '\\"',
    ord("\n"): "\\n",
    ord("\t"): "\\t",
    ord("\r"): "\\r",
}


def _asm_string(data: bytes) -> str:
    out = []
    for byte in data:
        escape = _ASCII_ESCAPES.get(byte)
        if escape is not None:
            out.append(escape)
        elif 0x20 <= byte < 0x7F:
            out.append(chr(byte))
        else:
            out.append(f"\\{byte:03o}")
    return "".join(out)


def _emit_global(
    out: TextIO,
    global_variable: GlobalVariable,
    symbol_names: Mapping[str, str],
    format: _AssemblyFormat,
) -> None:
    operands = global_variable.operands
    if not operands:
        # Declared elsewhere, nothing to define.
        return

    if global_variable.constant:
        section = format.constant_section
    else:
        section = ".data"
    out.write(f"{section}\n")

    name = symbol_names.get(
        global_variable.name,
        format.symbol_name(global_variable.name, global_variable.linkage),
    )
    alignment = global_variable.alignment
    if alignment > 1:
        out.write(f".p2align\t{alignment.bit_length() - 1}\n")
    if not is_local_linkage(global_variable.linkage):
        out.write(f".globl\t{name}\n")
    out.write(format.object_type.format(name=name))
    out.write(f"{name}:\n")

    initializer = operands[0]
    total_size = global_variable.value_type.size_bytes()
    if isinstance(initializer, ConstantAggregateZero):
        # The type decides how much space the object takes, see below.
        written = 0
    elif isinstance(initializer, ConstantDataSequential):
        data = initializer.data_elements
        if data:
            if data.endswith(b"\0"):
                out.write(f'\t.asciz\t"{_asm_string(data[:-1])}"\n')
            else:
                out.write(f'\t.ascii\t"{_asm_string(data)}"\n')
        written = len(data)
    elif isinstance(initializer, ConstantInt):
        size = initializer.type.size_bytes()
        directive = {1: ".byte", 2: ".short", 4: ".long", 8: ".quad"}.get(size)
        if size is None or directive is None:
            raise Exception(f"No directive for {size} byte integer {name}")
        out.write(f"\t{directive}\t{initializer.value}\n")
        written = size
    else:
        raise Exception(
            f"Cannot emit initializer {type(initializer).__name__} of {name}"
        )

    if total_size is not None and total_size > written:
        out.write(f"\t.zero\t{total_size - written}\n")
    size = total_size if total_size is not None else f".-{name}"
    out.write(format.object_size.format(name=name, size=size))


def x86_emit_globals(
    out: TextIO,
    globals_: Iterable[GlobalValue],
    symbol_names: Mapping[str, str] | None = None,
    *,
    object_format: ObjectFormat = ObjectFormat.ELF,
) -> None:
    format = _assembly_format(object_format)
    global_values = list(globals_)
    if symbol_names is None:
        symbol_names = x86_symbol_names(global_values, object_format)
    for global_value in global_values:
        if isinstance(global_value, GlobalVariable):
            _emit_global(out, global_value, symbol_names, format)

    out.write(format.module_footer)


ASSEMBLER_VARIANTS = re.compile(r"{(?P<variants>[^}]*)}")


def _pick_att(match: re.Match[str]) -> str:
    variants_str = match.group("variants")
    variants = variants_str.split("|")
    return variants[0]


def _att_asmstring(asmstring: str) -> str:
    return ASSEMBLER_VARIANTS.sub(_pick_att, asmstring)


def _att_register(register: Register) -> str:
    return f"%{register.asmname}"


def _arbitrary_register(
    operation: MIOperation, constraint: FixedRegisterOperand | RegisterClassOperand
) -> Register:
    """The register an operand reading an ARBITRARY value names: any the operand
    allows, as its bits do not matter (mir/arbitrary.py). A tied operand
    reads the result's register, which the instruction overwrites."""
    if isinstance(constraint, FixedRegisterOperand):
        return constraint.expected_register
    if constraint.tied_to is not None:
        result_type = operation.results[constraint.tied_to].type
        assert isinstance(result_type, RegisterClassResult)
        return result_type.register
    return next(iter(constraint.register_class))


def _operand_register(operation: MIOperation, operand_index: int) -> str:
    operands = operation.operands
    constraints = operand_constraints(operation)
    operand = operands[operand_index]
    value = operand.value
    assert isinstance(value, Value)
    value_type = value.type
    assert isinstance(value_type, (FixedRegisterResult, RegisterClassResult))
    constraint = constraints[operand_index]
    assert isinstance(constraint, (FixedRegisterOperand, RegisterClassOperand))
    if is_arbitrary(value):
        register = _arbitrary_register(operation, constraint)
    else:
        register = value_type.register
    subregister_index = constraint.subregister_index
    if subregister_index is not None:
        sub_register = get_recursive_sub_register(register, subregister_index)
        assert sub_register is not None
        register = sub_register
    return _att_register(register)


def _read_register_op(operation: MIOperation, spec: ReadRegister) -> str:
    return _operand_register(operation, spec.operand_index)


def _write_register_op(operation: MIOperation, spec: WriteRegister) -> str:
    result_index = spec.result_index
    results = operation.results
    result = results[result_index]
    result_type = result.type
    assert isinstance(result_type, (FixedRegisterResult, RegisterClassResult))
    register = result_type.register
    assert register is not None
    subregister_index = result_type.subregister_index
    if subregister_index is not None:
        sub_register = get_recursive_sub_register(register, subregister_index)
        assert sub_register is not None
        register = sub_register
    return _att_register(register)


def _immediate_op(
    ctx: _EmitContext, operation: MIOperation, spec: ImmediateOperand
) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    if isinstance(value, ConstantAddress):
        assert spec.symbolic and value.relocation is RelocationType.ABSOLUTE
        symbol = value.symbol_or_stackaddress
        assert isinstance(symbol, str)
        result = "$" + _symbol_name(ctx, symbol)
        if value.offset:
            result += f"{value.offset:+d}"
        return result
    assert isinstance(value, int)
    return f"${value}"


def _branch_target_op(
    ctx: _EmitContext, operation: MIOperation, _spec: BranchTargetOperand
) -> str:
    name = operation.name
    assert isinstance(name, MIOperationName)
    assert name.control_flow in (
        ControlFlowShape.JUMP,
        ControlFlowShape.CONDITIONAL,
        ControlFlowShape.CONDITIONAL_FIXED,
    )
    return _block_label(ctx, operation.block.outs[0].dest)


def _call_target_op(
    ctx: _EmitContext, operation: MIOperation, spec: CallTargetOperand
) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    assert isinstance(value, ConstantAddress)
    symbol = value.symbol_or_stackaddress
    assert isinstance(symbol, str)
    result = _symbol_name(ctx, symbol)
    relocation = value.relocation
    if relocation is RelocationType.RIPREL:
        # The branch displacement is pc-relative by construction, the assembler
        # picks the relocation (or resolves the target locally).
        pass
    elif relocation is RelocationType.PLT:
        result += ctx.format.plt_suffix
    else:
        raise Exception(f"Unsupported/invalid call relocation {relocation}")
    offset = value.offset
    if offset != 0:
        result += f"{offset:+d}"
    return result


def _ccode_op(operation: MIOperation, spec: CCodeOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    assert isinstance(value, CCODE)
    # Only a branch can test the parity flag besides (_emit_conditional()).
    assert not ccode_needs_parity(value), f"{operation.name.name} on {value.name}"
    asmname = CCODE_ASMNAME.get(ccode_hardware(value))
    assert asmname is not None
    return asmname


def _address_op(ctx: _EmitContext, operation: MIOperation, spec: AddressOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    address_properties = getattr(operation.properties, operand_name)
    assert isinstance(address_properties, AddressProperties)
    address = address_properties.address

    result = ""
    base_reg = None
    if address is not None:
        symbol = address.symbol_or_stackaddress
        if isinstance(symbol, str):
            relocation = address.relocation
            result = _symbol_name(ctx, symbol)
            if relocation is RelocationType.ABSOLUTE:
                pass
            elif relocation is RelocationType.RIPREL:
                base_reg = "%rip"
            elif relocation is RelocationType.GOTPCREL:
                base_reg = "%rip"
                result += "@GOTPCREL"
            else:
                raise Exception(f"Unsupported/invalid relocation {relocation}")
        else:
            assert symbol is None and address.relocation is RelocationType.ABSOLUTE

        offset = address.offset
        if offset != 0:
            result += f"{offset:+d}" if result else f"{offset:d}"

    base = address_properties.base
    index = address_properties.index
    if base_reg is None and base < 0 and index < 0:
        return result

    result += "("
    if base_reg is not None:
        assert base == -1
        result += base_reg
    elif base >= 0:
        result += _operand_register(operation, base)
    if index >= 0:
        result += f",{_operand_register(operation, index)}"
        scale = address_properties.scale
        if scale > 0:
            result += f",{1 << scale}"
    result += ")"
    return result


def _invalid_op(operation: MIOperation, spec: MIOperandSpec) -> str:
    raise Exception(f"No emit code for operand {spec} of {operation.name}")


TSpec = TypeVar("TSpec", bound=MIOperandSpec)
type OperandFunc[TSpec] = Callable[[MIOperation, TSpec], str]
OPERAND_TO_STR = {
    CCodeOperand: _ccode_op,
    ReadRegister: _read_register_op,
    WriteRegister: _write_register_op,
}


def _block_targets(operation: Operation) -> list[Block]:
    name = operation.name
    if not isinstance(name, MIOperationName) or name.control_flow not in (
        ControlFlowShape.JUMP,
        ControlFlowShape.CONDITIONAL,
        ControlFlowShape.CONDITIONAL_FIXED,
        ControlFlowShape.INVOKE,
    ):
        return []
    return [edge.dest for edge in operation.block.outs]


# Pseudo instructions LLVM expands after allocation, which have no assembly
# string of their own.
_PSEUDO_ASMSTRINGS: dict[MIOperationName, str] = {
    I_MOV32r0: "xor{l}\t{$dst, $dst|$dst, $dst}",
}


def _emit_operation(
    ctx: _EmitContext,
    operation: Operation,
    next_block: Block | None,
) -> None:
    """Emit an operation, omitting fallthroughs and expanding branches as needed."""
    out = ctx.out
    if not is_mi_operation(operation) or operation.name is ARBITRARY:
        return

    operation_name = operation.name
    assert isinstance(operation_name, MIOperationName)
    shape = operation_name.control_flow

    targets = _block_targets(operation)
    # An unconditional jump to the block we are about to emit is a no-op.
    if shape is ControlFlowShape.JUMP and targets[0] is next_block:
        return
    if shape is ControlFlowShape.CONDITIONAL:
        condition = getattr(operation.properties, "cond", None)
        assert isinstance(condition, CCODE)
        _emit_conditional(ctx, condition, targets[0], targets[1], next_block)
        return

    out.write("\t")
    template = operation_name.asmstring or _PSEUDO_ASMSTRINGS.get(operation_name)
    assert template, f"Unlowered operation: {operation_name.name}"
    asmstring = _att_asmstring(template)

    # Build operand representations
    for operand_spec in operation_name.operands_results:
        operand_name = operand_spec.name
        if operand_name is None:
            continue
        if isinstance(operand_spec, AddressOperand):
            operand_string = _address_op(ctx, operation, operand_spec)
        elif isinstance(operand_spec, BranchTargetOperand):
            operand_string = _branch_target_op(ctx, operation, operand_spec)
        elif isinstance(operand_spec, CallTargetOperand):
            operand_string = _call_target_op(ctx, operation, operand_spec)
        elif isinstance(operand_spec, ImmediateOperand):
            operand_string = _immediate_op(ctx, operation, operand_spec)
        else:
            operand_type = type(operand_spec)
            operand_to_str = cast(
                OperandFunc[MIOperandSpec],
                OPERAND_TO_STR.get(operand_type, _invalid_op),
            )
            operand_string = operand_to_str(operation, operand_spec)
        asmstring = asmstring.replace(f"${operand_name}", operand_string)

    out.write(asmstring)
    out.write("\n")

    # An invoke continues at its normal successor; nothing jumps to the
    # landing pad, the unwinder lands there.
    if shape is ControlFlowShape.INVOKE and targets[0] is not next_block:
        out.write(f"\tjmp\t{_block_label(ctx, targets[0])}\n")

    # Conditional branches encode the taken target; the other edge falls through.
    if shape is ControlFlowShape.CONDITIONAL_FIXED:
        false_target = targets[1]
        if false_target is not next_block:
            out.write(f"\tjmp\t{_block_label(ctx, false_target)}\n")


def _emit_conditional(
    ctx: _EmitContext,
    condition: CCODE,
    taken: Block,
    not_taken: Block,
    next_block: Block | None,
) -> None:
    """A branch on `condition`, using whichever target comes next as the fall
    through: when that is the taken one, branch on the opposite condition to
    the other target instead."""
    out = ctx.out
    if taken is not_taken:
        # Both edges lead to the same place, for instance after forwarding.
        if taken is not next_block:
            out.write(f"\tjmp\t{_block_label(ctx, taken)}\n")
        return
    if taken is next_block:
        condition = CCODE(condition.value ^ CCODE.NEGATED.value)
        taken, not_taken = not_taken, taken
    hardware = CCODE_ASMNAME[ccode_hardware(condition)]
    if not ccode_needs_parity(condition):
        out.write(f"\tj{hardware}\t{_block_label(ctx, taken)}\n")
    elif condition.value & CCODE.NEGATED.value:
        # Taken for an unordered pair as well: PF=1 or the rest.
        out.write(f"\tjp\t{_block_label(ctx, taken)}\n")
        out.write(f"\tj{hardware}\t{_block_label(ctx, taken)}\n")
    elif not_taken is next_block:
        # Not taken for an unordered pair, and that target comes next and may
        # have no label: skip the second jump with a local one.
        out.write("\tjp\t1f\n")
        out.write(f"\tj{hardware}\t{_block_label(ctx, taken)}\n")
        out.write("1:\n")
    else:
        out.write(f"\tjp\t{_block_label(ctx, not_taken)}\n")
        out.write(f"\tj{hardware}\t{_block_label(ctx, taken)}\n")
    if not_taken is not next_block:
        out.write(f"\tjmp\t{_block_label(ctx, not_taken)}\n")


def _emit_block(ctx: _EmitContext, block: Block, next_block: Block | None) -> None:
    alignment = block_alignment(block)
    if alignment != 1:
        # No fill byte, as llc: the assembler then pads code with a few long
        # nops rather than up to 15 single-byte 0x90, which matters because
        # a fall-through into the block executes the padding.
        ctx.out.write(f"\t.p2align\t{alignment.bit_length() - 1}\n")
    label = ctx.block_labels.get(block)
    if label is not None:
        ctx.out.write(f"{label}:\n")
    for operation in block.operations:
        _emit_operation(ctx, operation, next_block)


def _referenced_blocks(layout: list[Block]) -> set[Block]:
    """The blocks some branch names, which are the ones that need a label."""
    referenced: set[Block] = set()
    for index, block in enumerate(layout):
        next_block = layout[index + 1] if index + 1 < len(layout) else None
        terminator = block.terminator()
        targets = _block_targets(terminator)
        if not targets:
            continue
        name = terminator.name
        assert isinstance(name, MIOperationName)
        if name.control_flow is ControlFlowShape.JUMP:
            if targets[0] is not next_block:
                referenced.add(targets[0])
            continue
        if name.control_flow is ControlFlowShape.CONDITIONAL_FIXED:
            # Branches such as JRCXZ retain their explicit taken target even
            # when it comes next: _emit_operation() cannot invert them.
            referenced.add(targets[0])
        if name.control_flow is ControlFlowShape.INVOKE:
            # The call-site table names the landing pad wherever it is.
            referenced.add(targets[1])
        # Every target that does not fall through also needs a label. Ordinary
        # conditionals become a plain jump when both targets coincide, see
        # _emit_conditional(); fixed conditionals retain the instruction above.
        referenced.update(target for target in targets if target is not next_block)
    return referenced


def x86_emit_function(
    out: TextIO,
    name: str,
    function: MIFunction,
    *,
    function_number: int = 0,
    linkage: Linkage = Linkage.EXTERNAL,
    symbol_names: Mapping[str, str] | None = None,
    alignment: int = 16,
    object_format: ObjectFormat = ObjectFormat.ELF,
) -> None:
    """Emit assembly using the function's laid-out block order and rewritten CFG.

    Requires SCHEDULED, REGISTERS_ASSIGNED, and BLOCKS_LAYOUTED. Cost analysis
    belongs before emission; prologue/epilogue instructions must already be
    lowered. This function only writes assembly.
    """
    format = _assembly_format(object_format)
    assert function.has_property(SCHEDULED)
    assert function.has_property(REGISTERS_ASSIGNED)
    assert function.has_property(BLOCKS_LAYOUTED)

    if symbol_names is None:
        symbol_names = {}
    emitted_name = symbol_names.get(name, format.symbol_name(name, linkage))
    _begin_function(out, emitted_name, linkage, alignment, format)

    layout = function.blocks[:-1]
    referenced_blocks = _referenced_blocks(layout)
    block_labels = {
        block: format.private_label(f"BB{function_number}_{index}")
        for index, block in enumerate(layout)
        if block in referenced_blocks
    }
    ctx = _EmitContext(out, symbol_names, block_labels, format)
    for index, block in enumerate(layout):
        next_block = layout[index + 1] if index + 1 < len(layout) else None
        _emit_block(ctx, block, next_block)

    end_label = format.private_label(f"func_end{function_number}")
    out.write(f"{end_label}:\n")
    out.write(format.function_size.format(name=emitted_name, end_label=end_label))
