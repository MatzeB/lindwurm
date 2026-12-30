"""Select a call of inline assembly as `INLINEASM` (x86/inline_asm.py).

LLVM numbers the constraints outputs first: each direct output is a result
of the call, a struct of them where there are several; an indirect one, as
`=*m`, and every input take the call's arguments in order. Inputs are
registers, fixed or of a class, immediates where the constraint allows one
and the value is a constant, or memory where the argument is its address.
An input tied to an output shares the output's register. An early-clobber
output (`=&r`) is written before the inputs are read: its result is
`early_clobber`, and the allocator keeps it out of every input's register
but its tied one's. Named outputs retain their fixed register.

The operation takes the call's state and makes one, whether or not the
assembly has side effects or touches memory: it stays where the program
has it.

A `callbr` is `INLINEASM_BR`, the terminator of its block: its edges are
the call's destinations in order, the default one first, and each `!i`
constraint is a label operand naming the edge of its indirect destination
(`${N:l}` prints that block's label). Its results exist on every edge,
as LLVM has it; once the function is selected, `pass_asm_goto_results()`
hands them to block arguments of the successors it alone enters, so that
nothing behind the terminator but its edges reads them. What would have to
run behind the template, a flag output's `setcc` or the move of a float
output out of a general-purpose register, is refused there.
"""

from __future__ import annotations

from dataclasses import dataclass, replace
from functools import partial

from ir.ir import Block, Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import I_Load, I_PtrToInt, InlineAsmCallProperties, LoadProperties
from isel.inline_asm import pass_results
from isel.isel import isel_map_state, isel_map_value, isel_parent
from isel.memory_disambiguate import accesses_disjoint
from isel.mir_state import contract_load_inputs, load_fold_crosses_barrier
from llvm_ir.constants import BlockAddress, ConstantPointerNull
from llvm_ir.data_layout import LayoutError
from llvm_ir.globals import GlobalValue
from llvm_ir.types import (
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
    typ_double,
    typ_float,
    typ_i1,
)
from mir.block_address import constant_block_address_symbol
from mir.mifunction import copy_successor_probabilities
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    new_mi_operation,
    operand_constraints,
)
from mir.mistate import join_states
from mir.registers import (
    Register,
    RegisterClass,
    get_recursive_sub_register,
    outer_register,
)
from mir.symbol import SymbolName

from .. import isel
from ..available_registers import missing_register_units
from ..gen.features import X86Feature
from ..gen.instructions import (
    I_KMOVDkr,
    I_KMOVDrk,
    I_KMOVQkr,
    I_KMOVQrk,
    I_KMOVWkr,
    I_KMOVWrk,
    I_MOV64rr,
    I_MOV64toPQIrr,
    I_MOVDI2PDIrr,
    I_MOVPDI2DIrr,
    I_MOVPQIto64rr,
    I_SHL32ri,
    I_SHR32ri,
    I_VEXTRACTF32X4Zrri,
    I_VEXTRACTF64X4Zrri,
    I_VMOV64toPQIZrr,
    I_VMOVAPSZrr,
    I_VMOVDI2PDIZrr,
    I_VMOVPDI2DIZrr,
    I_VMOVPQIto64Zrr,
)
from ..gen.registers import (
    CLS_GR64,
    CLS_VK16WM,
    CLS_VK32WM,
    CLS_VK64,
    CLS_VK64WM,
    CLS_VR128,
    CLS_VR128X,
    CLS_VR256,
    CLS_VR256X,
    CLS_VR512,
    X86SubReg,
)
from ..inline_asm import (
    GPR_CLASSES,
    I_INLINEASM,
    I_INLINEASM_BR,
    AsmOperand,
    AsmOperandKind,
    AsmOperands,
    Constraint,
    Constraints,
    InlineAsmError,
    InlineAsmProperties,
    allows_immediate,
    allows_memory,
    allows_register,
    allows_vector,
    gpr_class,
    gpr_subregister,
    parse_constraints,
    permits_memory,
    permits_reload,
)
from ..operands import (
    AddressProperties,
    add_reg_op,
    add_reg_res,
    add_reg_res_direct,
    add_state_res,
)
from ._isel_address import AddressMatch
from .isel_context import X86ISel
from .vector import element_bits


def _bits(typ: Type) -> int:
    if typ == typ_i1:
        return 8
    if isinstance(typ, IntegerType) and typ.bits in (8, 16, 32, 64):
        return typ.bits
    if isinstance(typ, PointerType):
        return 64
    if typ is typ_float:
        return 32
    if typ is typ_double:
        return 64
    bits = _vector_bits(typ)
    if bits:
        return bits
    raise InlineAsmError(f"inline asm operand of type {typ}")


def _vector_bits(typ: Type) -> int:
    """The width of a vector one vector register holds whole, 0 for
    other types."""
    if not isinstance(typ, VectorType) or typ.scalable:
        return 0
    try:
        bits = element_bits(typ) * typ.num_elements
    except ValueError:
        return 0
    return bits if bits in (128, 256, 512) else 0


def _vector(typ: Type) -> bool:
    """A float, double or vector that fits one vector register."""
    return typ is typ_float or typ is typ_double or _vector_bits(typ) != 0


def _gpr_float(typ: Type) -> bool:
    """A float or double in a general-purpose register, moved there and
    back around the template."""
    if isinstance(typ, VectorType):
        raise InlineAsmError(f"inline asm vector of type {typ} in a general register")
    return typ is typ_float or typ is typ_double


def _full_register(register: Register) -> tuple[Register, X86SubReg | None]:
    """The 64-bit register around a general-purpose register `{eax}` names,
    and the part of it; vector registers are as they are."""
    for full in CLS_GR64:
        if full is register:
            return full, None
        for index in (
            X86SubReg.sub_32bit,
            X86SubReg.sub_16bit,
            X86SubReg.sub_8bit,
            X86SubReg.sub_8bit_hi,
        ):
            if get_recursive_sub_register(full, index) is register:
                return full, index
    return register, None


def _register_class(constraint: Constraint, typ: Type, bits: int) -> RegisterClass:
    if _vector(typ) and allows_vector(constraint):
        return {256: CLS_VR256, 512: CLS_VR512}.get(_vector_bits(typ), CLS_VR128)
    if allows_register(constraint):
        return gpr_class(constraint.codes, bits)
    raise InlineAsmError(
        f"inline asm constraint '{constraint.codes}' for a value of type {typ}"
    )


def _fixed(
    register: Register, typ: Type, bits: int
) -> tuple[Register, X86SubReg | None]:
    full, index = _full_register(register)
    if full in CLS_GR64:
        _gpr_float(typ)  # Diagnose a vector in a GPR before allocation.
        if index != X86SubReg.sub_8bit_hi or typ != IntegerType(8):
            index = gpr_subregister(bits)
        return full, index

    # LLVM selects the width of a GPR from the operand type. The XMM,
    # YMM and ZMM spellings, however, each require their own vector width.
    expected = {256: CLS_VR256X, 512: CLS_VR512}.get(bits, CLS_VR128X)
    if full not in expected:
        raise InlineAsmError(
            f"inline asm register {full.asmname} for a {bits}-bit value"
        )
    if full in CLS_VR128X and bits < 32:
        raise InlineAsmError(
            f"inline asm register {full.asmname} for a {bits}-bit value"
        )
    return full, index


def _check_named_register(ctx: X86ISel, register: Register) -> None:
    """Refuse a register named for an operand that the target does not have,
    as llc does for vector and mask registers. It takes R16 to R31 without
    EGPR too; nothing here can hold a value in one, with it or without. A
    clobber may name any register, for both."""
    units = register.register_units
    if units & missing_register_units(ctx.policy.features):
        raise InlineAsmError(
            f"inline asm register {register.asmname}, which the target does not have"
        )
    if units & missing_register_units(ctx.policy.features & ~X86Feature.FeatureEGPR):
        raise InlineAsmError(f"inline asm register {register.asmname}")


@dataclass(slots=True, frozen=True)
class _RegisterBinding:
    """A resolved LLVM asm register operand, before allocation."""

    location: Register | RegisterClass
    part: X86SubReg | None
    typ: Type
    bits: int
    read: MIOperationName | None
    write: MIOperationName | None

    @property
    def gpr(self) -> bool:
        return self.location in GPR_CLASSES or self.location in CLS_GR64

    def operand(self) -> FixedRegisterOperand | RegisterClassOperand:
        if isinstance(self.location, Register):
            return FixedRegisterOperand(self.location, self.part)
        operand = RegisterClassOperand(self.location)
        operand.subregister_index = self.part
        return operand

    def result(self, early: bool) -> FixedRegisterResult | RegisterClassResult:
        if isinstance(self.location, Register):
            return FixedRegisterResult(self.location, self.part, early_clobber=early)
        result = RegisterClassResult(self.location, early_clobber=early)
        result.subregister_index = self.part
        return result


def _binding_for(
    location: Register | RegisterClass, part: X86SubReg | None, typ: Type, bits: int
) -> _RegisterBinding:
    read = write = None
    if part == X86SubReg.sub_8bit_hi:
        read, write = I_SHL32ri, I_SHR32ri
    elif (location in GPR_CLASSES or location in CLS_GR64) and _gpr_float(typ):
        read, write = (
            (I_MOVPDI2DIrr, I_MOVDI2PDIrr)
            if typ is typ_float
            else (I_MOVPQIto64rr, I_MOV64toPQIrr)
        )
    elif location in CLS_VR128X and not _vector(typ):
        read, write = (
            (I_MOVDI2PDIrr, I_MOVPDI2DIrr)
            if bits == 32
            else (I_MOV64toPQIrr, I_MOVPQIto64rr)
        )
        if location not in CLS_VR128:
            # Only EVEX transfers reach the high sixteen, even without VL.
            read = I_VMOVDI2PDIZrr if bits == 32 else I_VMOV64toPQIZrr
            write = I_VMOVPDI2DIZrr if bits == 32 else I_VMOVPQIto64Zrr
    return _RegisterBinding(location, part, typ, bits, read, write)


_MASK_MOVES = {
    16: (CLS_VK16WM, I_KMOVWkr, I_KMOVWrk),
    32: (CLS_VK32WM, I_KMOVDkr, I_KMOVDrk),
    64: (CLS_VK64WM, I_KMOVQkr, I_KMOVQrk),
}
_MASK_INPUT_MOVES = frozenset(move for _, move, _ in _MASK_MOVES.values())


def _mask_binding(ctx: X86ISel, constraint: Constraint, typ: Type) -> _RegisterBinding:
    if not isinstance(typ, IntegerType):
        raise InlineAsmError("inline asm mask constraints need scalar integer operands")
    bits = _bits(typ)
    features = ctx.policy.features
    if X86Feature.FeatureAVX512 not in features:
        raise InlineAsmError("inline asm mask constraints require AVX-512F")
    if X86Feature.FeatureBWI not in features:
        if bits > 16:
            raise InlineAsmError(
                "inline asm mask operands above 16 bits require AVX-512BW"
            )
        width = 16
    else:
        width = max(32, bits)
    register_class, read, write = _MASK_MOVES[width]
    return _RegisterBinding(
        constraint.register or register_class, None, typ, bits, read, write
    )


def _resolve_register(
    ctx: X86ISel, constraint: Constraint, typ: Type
) -> _RegisterBinding:
    if constraint.codes == "^Yk" or constraint.register in CLS_VK64:
        return _mask_binding(ctx, constraint, typ)
    bits = _bits(typ)
    if constraint.register is not None:
        location, part = _fixed(constraint.register, typ, bits)
        if _vector(typ) and X86Feature.FeatureVLX not in ctx.policy.features:
            # Without VL a high XMM or YMM register is only reachable
            # through its enclosing ZMM. Keep the view for the template.
            if location in CLS_VR128X and location not in CLS_VR128:
                part, extract = X86SubReg.sub_xmm, I_VEXTRACTF32X4Zrri
            elif location in CLS_VR256X and location not in CLS_VR256:
                part, extract = X86SubReg.sub_ymm, I_VEXTRACTF64X4Zrri
            else:
                return _binding_for(location, part, typ, bits)
            return _RegisterBinding(
                outer_register(location, CLS_VR512),
                part,
                typ,
                bits,
                I_VMOVAPSZrr,
                extract,
            )
        return _binding_for(location, part, typ, bits)
    register_class = _register_class(constraint, typ, bits)
    part = gpr_subregister(bits) if register_class in GPR_CLASSES else None
    return _binding_for(register_class, part, typ, bits)


def _output_types(call: Operation, count: int) -> list[Type]:
    typ = g.call_properties(call).function_type.return_type
    if count == 0:
        return []
    if count == 1:
        return [typ]
    if not isinstance(typ, StructType) or len(typ.contained_types) != count:
        raise InlineAsmError("inline asm outputs do not match its result type")
    return list(typ.contained_types)


_NARROW_GPR_CLASSES = frozenset(GPR_CLASSES) - {CLS_GR64}


def _selected_into_class(block: Block, value: Value, location: RegisterClass) -> Value:
    """`value`, already selected (the extension of a tied input narrower
    than its output), as a value `location` may hold: a copy if it is fixed
    to a register outside the class, itself otherwise, a fresh register the
    allocator places in the class."""
    value_type = value.type
    if not isinstance(value_type, FixedRegisterResult) or (
        value_type.register in location
    ):
        return value
    move = new_mi_operation(I_MOV64rr, block)
    add_reg_op(move, I_MOV64rr.OP_src, value)
    return add_reg_res_direct(move, RegisterClassResult(location))


def _register_input(
    ctx: X86ISel,
    operation: Operation,
    binding: _RegisterBinding,
    constraint: FixedRegisterOperand | RegisterClassOperand,
    argument: Value,
) -> OpOperand:
    move = binding.read
    if move is I_VMOVAPSZrr:
        copy = new_mi_operation(move, operation.block)
        source = RegisterClassOperand(
            CLS_VR128 if binding.part == X86SubReg.sub_xmm else CLS_VR256
        )
        source.outer_class = CLS_VR512
        isel._isel_reg_op_direct(ctx, copy, source, argument)
        return add_mi_operand(operation, constraint, add_reg_res(copy, move.RES_dst))
    if move is I_SHL32ri:
        # Fixed-register transfers copy the enclosing register. Put the
        # byte in its high position before the transfer (even with a REX
        # source register, from which a movb to AH cannot be encoded).
        value = _shift_high_byte(ctx, operation.block, move, argument)
        return add_mi_operand(operation, constraint, value)
    if binding.typ == typ_i1:
        argument = isel._isel_zero_extended_to(ctx, operation.block, argument, 1, 64)
        if move is None:
            return add_mi_operand(operation, constraint, argument)
    if move is not None:
        value = isel._register_move(ctx, operation.block, move, argument)
        return add_mi_operand(operation, constraint, value)
    location = binding.location
    if isinstance(location, RegisterClass) and location in _NARROW_GPR_CLASSES:
        # `Q` and `R`: a value fixed in another register, an argument in RSI,
        # reaches the class through a copy.
        value = isel._isel_constrained_register(
            ctx, operation.block, argument, location
        )
        return add_mi_operand(operation, constraint, value)
    return isel._isel_reg_op_direct(ctx, operation, constraint, argument)


def _shift_high_byte(
    ctx: X86ISel, block: Block, opcode: MIOperationName, value: Value
) -> Value:
    shift = new_mi_operation(opcode, block, opcode.properties_type(src2=8))
    if g.is_selected(value, ctx.function):
        add_reg_op(shift, opcode.OP_src1, value)
    else:
        isel._isel_reg_op(ctx, shift, opcode.OP_src1, value)
    result = add_reg_res(shift, opcode.RES_dst)
    add_reg_res(shift, opcode.RES_EFLAGS)
    return result


def _symbolic_immediate(
    value: Value, bits: int, *, allow_block_offset: bool = True
) -> AsmOperand | None:
    """A symbol or block label, with a constant addend where permitted."""
    if bits == 64 and value.owner.name is I_PtrToInt:
        (value,) = g.data_inputs(g.operation(value))
    offset = 0
    while value.owner.name is I_PtrAdd:
        base, addend = g.data_inputs(g.operation(value))
        amount = g.int_constant(addend)
        if amount is None:
            return None
        offset += amount
        value = base
    constant = g.payload(value)
    if isinstance(constant, GlobalValue):
        symbol = SymbolName(constant.name)
    elif isinstance(constant, BlockAddress) and (allow_block_offset or not offset):
        symbol = constant_block_address_symbol(constant)
    else:
        return None
    return AsmOperand(AsmOperandKind.SYMBOL, offset, bits, symbol=symbol)


def _immediate(constraint: Constraint, argument: Value, typ: Type) -> AsmOperand | None:
    if constraint.symbolic:
        symbol = _symbolic_immediate(argument, _bits(typ), allow_block_offset=False)
        if symbol is None:
            raise InlineAsmError(
                "inline asm constraint ^Ws requires a symbol or block label"
            )
        return symbol
    if allows_immediate(constraint):
        value = g.int_constant(argument)
        if value is not None:
            return AsmOperand(AsmOperandKind.IMMEDIATE, value, _bits(typ))
        if "i" in constraint.codes:
            if isinstance(g.payload(argument), ConstantPointerNull):
                return AsmOperand(AsmOperandKind.IMMEDIATE, 0, _bits(typ))
            return _symbolic_immediate(argument, _bits(typ))
    return None


def _check_indirect(constraint: Constraint) -> None:
    if constraint.codes == "^Yk":
        raise InlineAsmError("inline asm indirect mask register constraint")
    if constraint.register is not None:
        raise InlineAsmError("inline asm indirect named register constraint")
    if constraint.codes and not allows_memory(constraint):
        raise InlineAsmError(f"inline asm constraint *{constraint.codes}")


def _fits_immediate(code: str, value: int) -> bool:
    """The restricted integer codes of X86TargetLowering."""
    match code:
        case "I":
            return 0 <= value <= 31
        case "J":
            return 0 <= value <= 63
        case "K":
            return -128 <= value <= 127
        case "L":
            return value in (255, 65535, 4294967295)
        case "M":
            return 0 <= value <= 3
        case "N":
            return 0 <= value <= 255
        case "O":
            return 0 <= value <= 127
        case "e":
            return -(1 << 31) <= value < (1 << 31)
        case "Z":
            return 0 <= value < (1 << 32)
        case _:
            return True


def _asm_load(
    ctx: X86ISel, call: Operation, value: Value, template: str, index: int
) -> tuple[Operation, AddressMatch] | None:
    """Only ordinary reads from this block and this parallel load group.
    In particular, never sink a read while trying out a column.
    """
    load = value.owner
    if (
        not isinstance(load, Operation)
        or load.name is not I_Load
        or load.block is not call.block
    ):
        return None
    access = load.props(LoadProperties)
    if (
        not permits_memory(template, index)
        or load_fold_crosses_barrier(ctx.standing, load, call)
        or access.memory_bits not in (None, _bits(g.value_type(value)))
    ):
        return None
    return isel._match_load_address_operand(ctx, value)


def _foldable_inputs(
    ctx: X86ISel, call: Operation, template: str, constraints: Constraints
) -> tuple[dict[int, tuple[Operation, AddressMatch]], list[Value]]:
    """Check a complete column, including the contractions, without edits.
    An asm may write an output before reading the input. Never move an
    earlier read into the template unless those writes cannot affect it.
    """
    retained = [isel._state_input(ctx, call)]
    folded: dict[int, tuple[Operation, AddressMatch]] = {}
    if constraints.memory_clobber:
        return folded, retained
    outputs: list[tuple[Value, int]] = []
    values = iter(enumerate(g.call_arguments(call)))
    for index, c in enumerate(constraints.operands):
        if c.label or (c.output and not c.indirect):
            continue
        position, value = next(values)
        if c.output:
            typ = _element_type(call, position)
            if typ is None:
                return {}, retained
            try:
                size = ctx.data_layout.store_size(typ)
            except LayoutError:
                return {}, retained
            outputs.append((value, size))
            continue
        if c.indirect or not allows_memory(c):
            continue
        match = _asm_load(ctx, call, value, template, index)
        if match is None:
            continue
        load, _ = match
        if any(
            not accesses_disjoint(
                load.operands[0].value,
                g.memory_access_size(load, ctx.data_layout),
                ptr,
                size,
                ctx.data_layout,
                ctx.policy.disambiguation,
            )
            for ptr, size in outputs
        ):
            continue
        contracted = contract_load_inputs(load, retained)
        if contracted is not None:
            retained = contracted
            folded[index] = match
    return folded, retained


def _alternative_cost(
    ctx: X86ISel, call: Operation, branch: bool, template: str, constraints: Constraints
) -> int:
    """Count direct inputs needing registers. Indirect operands must
    name memory and direct outputs must fit registers in every usable
    column. Test bindings without selecting or modifying any value.
    """
    folded, _ = _foldable_inputs(ctx, call, template, constraints)
    outputs = iter(
        _output_types(
            call, sum(c.output and not c.indirect for c in constraints.operands)
        )
    )
    arguments = iter(g.call_arguments(call))
    bindings: dict[int, _RegisterBinding] = {}
    cost = 0
    early = 0
    for index, c in enumerate(constraints.operands):
        if c.label:
            continue
        if c.indirect or not c.output:
            value = next(arguments)
            if c.indirect:
                _check_indirect(c)
                continue
            typ = g.value_type(value)
            if c.tied is not None:
                if c.tied in bindings:
                    _check_tied_width(bindings[c.tied], typ)
                continue
            if allows_immediate(c) and (number := g.int_constant(value)) is not None:
                c.codes = "".join(
                    code for code in c.codes if _fits_immediate(code, number)
                )
                if not c.codes:
                    raise InlineAsmError(f"immediate {number} out of range")
            if _immediate(c, value, typ) is not None:
                continue
            if index in folded:
                continue
            cost += 1
            if "p" in c.codes:
                if not isinstance(typ, PointerType) and typ != IntegerType(64):
                    raise InlineAsmError(
                        "inline asm address operand requires a pointer-sized value"
                    )
                continue
        else:
            typ = next(outputs)
            if c.condition is not None:
                if branch or not isinstance(typ, IntegerType):
                    raise InlineAsmError(
                        "inline asm flag output requires an integer and fallthrough"
                    )
                continue
        if c.register is not None:
            _check_named_register(ctx, c.register)
            if c.early_clobber:
                early |= c.register.register_units
            elif not c.output and early & c.register.register_units:
                raise InlineAsmError(
                    "named early-clobber output overlaps an untied named input"
                )
        binding = _resolve_register(ctx, c, typ)
        if c.output:
            bindings[index] = binding
        if branch and c.output and binding.write is not None:
            raise InlineAsmError("asm goto output that needs code behind it")
    return cost


def select_inline_asm(
    ctx: X86ISel, call: Operation, name: MIOperationName = I_INLINEASM
) -> tuple[Value, Value | None]:
    """The state after the assembly, and its result where it has one
    output; several are the parts of the call's struct. `name` is
    `INLINEASM_BR` for a `callbr`, whose edges its caller adds."""
    asm = call.props(InlineAsmCallProperties)
    if asm.can_unwind:
        raise InlineAsmError("inline asm that may unwind")
    branch = name is I_INLINEASM_BR
    template = asm.asm_string.decode("utf-8", errors="surrogateescape")
    constraints = parse_constraints(
        asm.constraints, partial(_alternative_cost, ctx, call, branch, template)
    )
    direct_outputs = [
        constraint
        for constraint in constraints.operands
        if constraint.output and not constraint.indirect
    ]
    output_types = iter(_output_types(call, len(direct_outputs)))
    arguments = iter(enumerate(g.call_arguments(call)))

    block = isel_parent(ctx, call)
    properties = InlineAsmProperties(
        template=template,
        clobbers=constraints.clobbers,
        intel_dialect=asm.intel_dialect,
    )
    operation = new_mi_operation(name, block, properties)
    folded, retained = _foldable_inputs(ctx, call, template, constraints)
    incoming = retained[0] if len(retained) == 1 else join_states(call.block, retained)
    isel._isel_state_op(ctx, operation, name.OP_state, incoming)
    state = add_state_res(operation, name.RES_state)
    # The indirect destinations' edges follow the default one.
    labels = iter(range(1, len(g.value_block(call).outs) if branch else 1))

    entries: list[AsmOperand] = []
    ties: list[tuple[int, int]] = []
    bindings: dict[int, _RegisterBinding] = {}
    results: list[Value] = []
    for index, constraint in enumerate(constraints.operands):
        if constraint.label:
            edge_index = next(labels, None)
            if edge_index is None:
                raise InlineAsmError("inline asm label without a destination")
            entries.append(AsmOperand(AsmOperandKind.LABEL, edge_index, 0))
            continue
        if constraint.register is not None:
            _check_named_register(ctx, constraint.register)
        if constraint.output and not constraint.indirect:
            typ = next(output_types)
            if constraint.condition is None:
                binding = _resolve_register(ctx, constraint, typ)
                result = operation.add_result(binding.result(constraint.early_clobber))
                bindings[result.number] = binding
                move = binding.write
                entry = AsmOperand(AsmOperandKind.RESULT, result.number)
            else:
                if not isinstance(typ, IntegerType):
                    raise InlineAsmError("inline asm flag output requires an integer")
                result_type = RegisterClassResult(CLS_GR64)
                result_type.subregister_index = gpr_subregister(_bits(typ))
                result = operation.add_result(result_type)
                entry = AsmOperand(
                    AsmOperandKind.FLAG_OUTPUT,
                    result.number,
                    _bits(typ),
                    condition=constraint.condition,
                )
                move = None
            if branch and (constraint.condition is not None or move is not None):
                raise InlineAsmError("asm goto output that needs code behind it")
            if move is None:
                results.append(result)
            elif move is I_VEXTRACTF32X4Zrri or move is I_VEXTRACTF64X4Zrri:
                extract = new_mi_operation(move, block, move.properties_type(idx=0))
                add_reg_op(extract, move.OP_src1, result)
                low = CLS_VR128 if move is I_VEXTRACTF32X4Zrri else CLS_VR256
                results.append(add_reg_res_direct(extract, RegisterClassResult(low)))
            elif move is I_SHR32ri:
                results.append(_shift_high_byte(ctx, block, move, result))
            else:
                results.append(isel._register_move(ctx, block, move, result))
            entries.append(entry)
            continue
        position, argument = next(arguments)
        typ = g.value_type(argument)
        if constraint.indirect:
            _check_indirect(constraint)
            address = AddressProperties()
            match = isel.match_address(
                argument,
                ctx.data_layout,
                fold_root=len(argument.uses) == 1,
                protected=ctx.protected_addresses,
            )
            isel._fill_address(ctx, operation, address, match)
            bits = _element_bits(call, position)
            entries.append(AsmOperand(AsmOperandKind.MEMORY, -1, bits, address=address))
            continue
        if constraint.tied is not None:
            entries.append(
                _tied_input(
                    ctx, operation, constraint, entries, bindings, ties, argument, typ
                )
            )
            continue
        immediate = _immediate(constraint, argument, typ)
        if immediate is not None:
            entries.append(immediate)
            continue
        if index in folded:
            load, match = folded[index]
            address = AddressProperties()
            isel._fill_address(ctx, operation, address, match)
            isel_map_state(ctx, load, state)
            entries.append(
                AsmOperand(AsmOperandKind.MEMORY, -1, _bits(typ), address=address)
            )
            continue
        if "p" in constraint.codes:
            if not isinstance(typ, PointerType) and typ != IntegerType(64):
                raise InlineAsmError(
                    "inline asm address operand requires a pointer-sized value"
                )
            operand = isel._isel_reg_op_direct(
                ctx, operation, RegisterClassOperand(CLS_GR64), argument
            )
            entries.append(
                AsmOperand(AsmOperandKind.ADDRESS, operand.number, 64, CLS_GR64)
            )
            continue
        if constraint.register is None and not (
            allows_register(constraint)
            or allows_vector(constraint)
            or constraint.codes == "^Yk"
        ):
            # A memory operand of a value, which would need a slot to hold it.
            raise InlineAsmError(f"inline asm constraint '{constraint.codes}'")
        binding = _resolve_register(ctx, constraint, typ)
        operand_constraint = binding.operand()
        operand = _register_input(ctx, operation, binding, operand_constraint, argument)
        entries.append(
            AsmOperand(
                AsmOperandKind.OPERAND,
                operand.number,
                bits=binding.bits,
                memory_allowed=(
                    (allows_memory(constraint) or constraint.memory_alternative)
                    and permits_reload(
                        operand_constraint, binding.bits, template, index
                    )
                ),
                register_class=operand_constraint.register_class
                if isinstance(operand_constraint, RegisterClassOperand)
                else None,
            )
        )
    if next(labels, None) is not None:
        raise InlineAsmError("asm goto destination without a label constraint")
    for result in operation.results:
        fixed = result.type
        if not isinstance(fixed, FixedRegisterResult) or not fixed.early_clobber:
            continue
        if any(
            index != fixed.tied_to
            and isinstance(operand, FixedRegisterOperand)
            and fixed.register.register_units & operand.expected_register.register_units
            for index, operand in enumerate(operand_constraints(operation))
        ):
            raise InlineAsmError(
                "named early-clobber output overlaps an untied named input"
            )
    properties.asm = AsmOperands(tuple(entries), tuple(ties))

    isel_map_state(ctx, call, state)
    if len(results) > 1:
        ctx.aggregate_parts[g.result_value(call)] = tuple(results)
        return state, None
    if results:
        isel_map_value(ctx, call, results[0])
        return state, results[0]
    return state, None


def _element_type(call: Operation, position: int) -> Type | None:
    attributes = g.call_properties(call).argument_attributes or ()
    for attribute in attributes[position] if position < len(attributes) else ():
        if attribute.name == "elementtype" and isinstance(attribute.argument, Type):
            return attribute.argument
    return None


def _element_bits(call: Operation, position: int) -> int:
    """A display width only. Never use this fallback to prove disjointness."""
    typ = _element_type(call, position)
    if typ is not None:
        try:
            return _bits(typ)
        except InlineAsmError:
            pass
    return 64


def _check_tied_width(binding: _RegisterBinding, typ: Type) -> int:
    input_bits = _bits(typ)
    if input_bits != binding.bits and (
        not binding.gpr
        or not isinstance(typ, (IntegerType, PointerType))
        or binding.part == X86SubReg.sub_8bit_hi
        or binding.bits > 64
    ):
        raise InlineAsmError("inline asm tied registers have different widths")
    return input_bits


def _tied_input(
    ctx: X86ISel,
    operation: Operation,
    constraint: Constraint,
    entries: list[AsmOperand],
    bindings: dict[int, _RegisterBinding],
    ties: list[tuple[int, int]],
    argument: Value,
    typ: Type,
) -> AsmOperand:
    """An input in the register of output `constraint.tied`."""
    assert constraint.tied is not None
    if constraint.tied >= len(entries):
        raise InlineAsmError("inline asm input tied to a later operand")
    output = entries[constraint.tied]
    if output.kind is AsmOperandKind.MEMORY:
        # The same memory, which holds the input's value, as LLVM has it.
        return output
    if output.kind is not AsmOperandKind.RESULT:
        raise InlineAsmError("inline asm input tied to a non-register output")
    result = operation.results[output.index]
    result_type = result.type
    assert isinstance(result_type, (FixedRegisterResult, RegisterClassResult))
    binding = bindings[result.number]
    input_bits = _check_tied_width(binding, typ)
    spelling = None
    if input_bits != binding.bits:
        if input_bits > binding.bits:
            spelling = binding.part
            entries[constraint.tied] = replace(output, spelling=spelling)
            result_type.subregister_index = gpr_subregister(input_bits)
        else:
            argument = isel._isel_extended(
                ctx,
                operation.block,
                argument,
                1 if typ == typ_i1 else input_bits,
                max(32, binding.bits),
                signed=False,
            )
    input_binding = (
        binding
        if typ == binding.typ
        else replace(binding, typ=typ)
        if binding.read in _MASK_INPUT_MOVES
        else _binding_for(binding.location, binding.part, typ, input_bits)
    )
    if input_bits > binding.bits:
        input_binding = replace(input_binding, part=gpr_subregister(input_bits))
    register_operand = input_binding.operand()
    location = input_binding.location
    if (
        input_bits < binding.bits
        and isinstance(location, RegisterClass)
        and location in _NARROW_GPR_CLASSES
    ):
        argument = _selected_into_class(operation.block, argument, location)
    operand = (
        add_mi_operand(operation, register_operand, argument)
        if input_bits < binding.bits
        else _register_input(ctx, operation, input_binding, register_operand, argument)
    )
    if isinstance(result_type, RegisterClassResult):
        assert isinstance(register_operand, RegisterClassOperand)
        register_operand.tied_to = result.number
        result_type.tied_to = operand.number
        ties.append((operand.number, result.number))
    elif result_type.early_clobber:
        if result_type.tied_to is not None:
            raise InlineAsmError("multiple inputs tied to a named early-clobber output")
        result_type.tied_to = operand.number
        ties.append((operand.number, result.number))
    return AsmOperand(
        AsmOperandKind.OPERAND,
        operand.number,
        register_class=register_operand.register_class
        if isinstance(register_operand, RegisterClassOperand)
        else None,
        spelling=spelling,
    )


def select_asm_goto(ctx: X86ISel, call: Operation) -> Value:
    """A `callbr`: `INLINEASM_BR` with an edge to each destination, in the
    call's order, all of them passed the state behind the template."""
    state, _result = select_inline_asm(ctx, call, I_INLINEASM_BR)
    source_block = g.value_block(call)
    block = isel_parent(ctx, call)
    for edge in source_block.outs:
        isel._isel_jumptarget(ctx, source_block, edge.dest, state=state)
    copy_successor_probabilities(source_block, block)
    ctx.asm_gotos.append(block.terminator())
    return state


def asm_goto_value(ctx: X86ISel, call: Operation) -> Value:
    select_asm_goto(ctx, call)
    result = ctx.value_map[g.result_value(call)]
    assert isinstance(result, Value)
    return result


def pass_asm_goto_results(ctx: X86ISel) -> None:
    """Hand the results of each `INLINEASM_BR` to its successors.

    A successor the terminator alone enters takes each result as an
    argument, and the reads past the terminator's own edges read those,
    through arguments where paths from several successors meet. The
    results then live on the edges only: nothing has to store or copy
    them in a block of one destination for the others.
    """
    for operation in ctx.asm_gotos:
        results = [
            result
            for result in operation.results
            if isinstance(result.type, (FixedRegisterResult, RegisterClassResult))
        ]
        if results:
            pass_results(operation.block, results)
