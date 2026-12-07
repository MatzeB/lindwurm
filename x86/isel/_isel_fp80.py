"""Select internal extended-precision arithmetic with balanced x87 sequences.

SSA values keep their 80 significant bits in XMM registers. Pseudo-instruction
and scratch definitions live in x86/fp80.py, independently of selection.
Explicit memory accesses preserve the ten significant bytes. External ABI
lowering is separate from the internal XMM representation.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field, fields

from ir.ir import Block, Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops
from isel import matchers as g
from isel.generic_ops import CompareProperties
from isel.isel import Forward, isel_parent
from llvm_ir.float_format import DOUBLE, SINGLE, X87_EXTENDED, convert
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, typ_double, typ_float, typ_x86_fp80
from llvm_ir.types import Type as LLVMType
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    add_mi_operand,
    new_mi_operation,
    operand_constraints,
)
from mir.mistack import StackObject, frame_setup
from mir.mistate import type_state
from mir.registers import Register
from mir.symbol import SymbolName
from x86 import fp80 as opcodes
from x86 import fp80_call, fp80_expression, fp80_regions, isel
from x86.gen import instructions as ins
from x86.gen.features import X86Feature
from x86.gen.registers import R_ST0, R_ST1
from x86.isel import _isel_vectors as vectors
from x86.isel.isel_context import X86ISel
from x86.isel.legalize import float_pool_entry, vector_pool_entry
from x86.operands import (
    ConstantAddress,
    RelocationType,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
)
from x86.policy import X86Policy


def select_low_bits(ctx: X86ISel, operation: Operation) -> Value:
    (source,) = g.data_inputs(operation)
    return isel._register_move(
        ctx, isel_parent(ctx, operation), ins.I_MOVPQIto64rr, source
    )


def select_high_bits(ctx: X86ISel, operation: Operation) -> Value:
    (source,) = g.data_inputs(operation)
    # The sign and exponent occupy the fifth 16-bit word. PEXTRW zero-extends.
    op = ins.I_PEXTRWrri
    extract = new_mi_operation(
        op, isel_parent(ctx, operation), op.properties_type(src2=4)
    )
    isel._isel_reg_op(ctx, extract, op.OP_src1, source)
    return add_reg_res(extract, op.RES_dst)


def select_from_bits(ctx: X86ISel, operation: Operation) -> Value:
    low, high = g.data_inputs(operation)
    block = isel_parent(ctx, operation)
    carrier = isel._register_move(ctx, block, ins.I_MOV64toPQIrr, low)
    op = ins.I_PINSRWrri
    insert = new_mi_operation(op, block, op.properties_type(src3=4))
    add_reg_op(insert, op.OP_src1, carrier)
    isel._isel_reg_op(ctx, insert, op.OP_src2, high)
    return add_reg_res(insert, op.RES_dst)


def require_features(function: MIFunction, policy: X86Policy) -> None:
    """The scratch-based internal representation needs x87 and SSE2."""
    required = X86Feature.FeatureX87 | X86Feature.FeatureSSE1 | X86Feature.FeatureSSE2
    if required in policy.features:
        return
    values = (
        value
        for block in function
        for value in (
            *block.arguments,
            *(
                v
                for op in block
                for v in (*op.results, *(o.value for o in op.operands))
            ),
            *(o.value for edge in block.outs for o in edge.operands),
        )
    )
    if any(
        value.type is not type_state and g.value_type(value) is typ_x86_fp80
        for value in values
    ):
        raise ValueError(f"@{function.name}: internal fp80 requires x87 and SSE2")


def _select(
    ctx: X86ISel,
    anchor: Operation,
    opcode: MIOperationName,
    operands: Sequence[Value],
) -> Value:
    operation = new_mi_operation(opcode, isel_parent(ctx, anchor))
    add_state_op(operation, opcode.OP_state, frame_setup(ctx.function))
    for spec, value in zip(
        (opcode.OP_src1, opcode.OP_src2) if len(operands) == 2 else (opcode.OP_src1,),
        operands,
        strict=True,
    ):
        if g.is_selected(value, ctx.function):
            add_reg_op(operation, spec, value)
        else:
            isel._isel_reg_op(ctx, operation, spec, value)
    _scratch_addresses(ctx, operation, opcode)
    result = add_reg_res(operation, opcode.RES_dst)
    if opcode in (
        *opcodes.TO_INT.values(),
        *opcodes.COMPARE.values(),
        opcodes.FROM_UINT64,
        *opcodes.TO_UINT64.values(),
    ):
        add_reg_res(operation, opcode.RES_EFLAGS)
    return result


def _scratch_addresses(
    ctx: X86ISel, operation: Operation, opcode: MIOperationName
) -> None:
    if ctx.fp80_scratch is None:
        ctx.fp80_scratch = StackObject(
            48, 16, name="fp80.scratch", does_not_escape=True
        )
    for spec, offset in (
        (opcode.OP_a, 0),
        (opcode.OP_b, 16),
        (opcode.OP_cw, 32),
        (opcode.OP_trunc_cw, 34),
    ):
        add_address_op(
            operation,
            spec,
            isel._stack_address(ctx.fp80_scratch, offset),
            None,
            None,
            0,
        )


def _clone(
    source: Operation,
    name: MIOperationName,
    properties: MIOperationProperties,
    dependencies: dict[int, Value] | None = None,
) -> Operation:
    operation = new_mi_operation(name, source.block, properties)
    for operand, constraint in zip(
        source.operands, operand_constraints(source), strict=True
    ):
        if dependencies is not None and operand.number in dependencies:
            add_mi_operand(operation, type_state, dependencies[operand.number])
        else:
            assert constraint is not None
            add_mi_operand(operation, constraint, operand.value)
    return operation


@dataclass(slots=True, frozen=True)
class _DirectInput:
    state: Value
    suffix: str
    address: ConstantAddress | None


def _direct_reader(
    operation: Operation,
    program: fp80_expression.ExpressionProgram,
    inputs: dict[int, _DirectInput],
) -> None:
    assert isinstance(operation.name, MIOperationName)
    assert isinstance(operation.properties, MIOperationProperties)
    opcode = fp80_expression.direct_input_opcode(
        operation.name, tuple((index, inputs[index].suffix) for index in sorted(inputs))
    )
    words = program.code.split()
    replacements = {
        f"f80:{index}": f"fld{source.suffix}:{index}"
        for index, source in inputs.items()
    }
    props = opcode.properties_type(
        **{
            item.name: getattr(operation.properties, item.name)
            for item in fields(operation.properties)
            if item.init and item.name != "program"
        },
        program=fp80_expression.ExpressionProgram(
            " ".join(replacements.get(word, word) for word in words)
        ),
    )
    reader = _clone(
        operation,
        opcode,
        props,
        {index: source.state for index, source in inputs.items()},
    )
    for index in sorted(inputs):
        address = inputs[index].address
        if address is not None:
            add_address_op(
                reader, getattr(opcode, f"OP_fp80_in{index}"), address, None, None, 0
            )
    for result in operation.results:
        replace_uses_with(result, reader.add_result(result.type))
    invalidate_operation(operation)


def _constant_input(ctx: X86ISel, bits: int) -> _DirectInput:
    state = frame_setup(ctx.function)
    if bits == 0:
        return _DirectInput(state, "z", None)
    if bits == 0x3FFF_8000_0000_0000_0000:
        return _DirectInput(state, "1", None)

    # Narrow only canonical finite encodings. A narrower subnormal could
    # raise the denormal-operand exception even when the extended value
    # was normal, so use the full-width pool for those values.
    exponent = (bits >> 64) & 0x7FFF
    entry = None
    suffix = "t"
    if (0 < exponent < 0x7FFF and bits & (1 << 63)) or bits == 1 << 79:
        for fmt, typ, narrower in ((SINGLE, typ_float, "s"), (DOUBLE, typ_double, "l")):
            narrow, exact = convert(bits, X87_EXTENDED, fmt)
            magnitude = narrow & ((1 << (fmt.bits - 1)) - 1)
            if exact and (magnitude == 0 or magnitude >= 1 << fmt.fraction_bits):
                entry = float_pool_entry(ctx.source, typ, narrow)
                suffix = narrower
                break
    if entry is None:
        entry = vector_pool_entry(ctx.source, bits)
    return _DirectInput(
        state, suffix, ConstantAddress(0, RelocationType.RIPREL, SymbolName(entry.name))
    )


def fold_direct_inputs(ctx: X86ISel) -> None:
    """Fold literals and private scalar x87 return homes into their readers.

    An ordinary call's state orders each home read, even across later calls.
    Restrict the fold to readers in the call's block. An edge use or opaque
    register reader still needs the usual XMM representation.
    """
    if ctx.fp80_scratch is None:
        return
    readers: dict[Operation, dict[int, _DirectInput]] = {}
    programs: dict[Operation, fp80_expression.ExpressionProgram] = {}
    old_calls: list[Operation] = []
    for block in ctx.function.blocks:
        for call in tuple(block.operations):
            name = call.name
            if not isinstance(name, MIOperationName) or not fp80_call.is_call(name):
                continue
            opcode = fp80_call.home_opcode(name)
            if opcode is None or len(call.results) != 2:
                continue
            state, result = call.results
            uses = []
            for use in result.uses:
                if not isinstance(use, OpOperand) or use.owner.block is not block:
                    break
                program = fp80_regions.program(use.owner)
                if program is None or f"f80:{use.number}" not in program.code.split():
                    break
                uses.append(use)
                programs[use.owner] = program
            if not uses or len(uses) != len(result.uses):
                continue

            address = isel._stack_address(
                StackObject(16, 16, name="fp80.call", does_not_escape=True)
            )
            assert isinstance(call.properties, MIOperationProperties)
            props = fp80_call.properties(opcode, call.properties, home_address=address)
            new_call = _clone(call, opcode, props)
            new_state = new_call.add_result(type_state)
            replace_uses_with(state, new_state)
            for use in uses:
                readers.setdefault(use.owner, {})[use.number] = _DirectInput(
                    new_state, "t", address
                )
            old_calls.append(call)

    for value, bits in ctx.fp80_constants.items():
        source = None
        for use in value.uses:
            if not isinstance(use, OpOperand):
                continue
            reader = use.owner
            program = fp80_regions.program(reader)
            if reader.name is opcodes.ABI_TO[80,]:
                program = fp80_expression.ExpressionProgram("f80:1 outst0")
            if program is None or f"f80:{use.number}" not in program.code.split():
                continue
            if source is None:
                source = _constant_input(ctx, bits)
            readers.setdefault(reader, {})[use.number] = source
            programs[reader] = program

    # Use lists need not be in definition order. Visit the readers in the
    # selected block order so the transformation is deterministic.
    for block in ctx.function.blocks:
        for operation in tuple(block.operations):
            if operation in readers:
                _direct_reader(operation, programs[operation], readers[operation])
    for call in old_calls:
        invalidate_operation(call)
    for value in ctx.fp80_constants:
        owner = value.owner
        assert isinstance(owner, Operation)
        if not any(result.uses for result in owner.results):
            invalidate_operation(owner)


@dataclass(slots=True)
class _Expression:
    anchor: Operation = field(repr=False)
    inputs: list[tuple[Value, str]] = field(default_factory=list, repr=False)
    program: list[str] = field(default_factory=list)
    operations: int = 0
    depth: int = 0
    budget: int = 24


def _expression_input(expression: _Expression, value: Value, kind: str) -> bool:
    index = 1
    for source, source_kind in expression.inputs:
        if source is value and source_kind == kind:
            break
        index += 1
    else:
        if len(expression.inputs) == 8:
            return False
        expression.inputs.append((value, kind))
    expression.program.append(f"{kind}:{index}")
    expression.depth += 1
    return expression.depth <= 8


def _append_expression(ctx: X86ISel, expression: _Expression, value: Value) -> bool:
    owner = value.owner
    anchor = expression.anchor
    cover = (
        isinstance(owner, Operation)
        and owner.block is anchor.block
        and expression.budget > 0
        and (
            owner is anchor
            or (
                (len(g.data_uses(value)) == 1 or owner.name is generic_ops.I_FPExt)
                and value not in ctx.value_map
                and ctx.standing.get(owner) is ctx.standing.get(anchor)
            )
        )
    )
    if cover and isinstance(owner, Operation):
        expression.budget -= 1
        name = owner.name
        if name in opcodes.BINARY:
            lhs, rhs = g.data_inputs(owner)
            if not _append_expression(ctx, expression, rhs) or not _append_expression(
                ctx, expression, lhs
            ):
                return False
            mnemonics: dict[OperationName, str] = {
                generic_ops.I_FAdd: "add",
                generic_ops.I_FSub: "sub",
                generic_ops.I_FMul: "mul",
                generic_ops.I_FDiv: "div",
            }
            expression.program.append(mnemonics[name])
            expression.depth -= 1
            expression.operations += 1
            return True
        if name in (generic_ops.I_FNeg, generic_ops.I_Freeze):
            if not _append_expression(ctx, expression, owner.operands[0].value):
                return False
            if name is generic_ops.I_FNeg:
                expression.program.append("neg")
                expression.operations += 1
            return True
        source = owner.operands[0].value if owner.operands else None
        if (
            name is generic_ops.I_FPExt
            and source is not None
            and g.value_type(source) in (typ_float, typ_double)
        ):
            kind = "f32" if g.value_type(source) is typ_float else "f64"
            expression.operations += 1
            return _expression_input(expression, source, kind)
        if (
            name is generic_ops.I_UIToFP
            and source is not None
            and g.value_type(source) == IntegerType(64)
        ):
            expression.operations += 1
            return _expression_input(expression, source, "u64")
        if (
            name is generic_ops.I_SIToFP
            and source is not None
            and g.value_type(source) in (IntegerType(32), IntegerType(64))
        ):
            expression.operations += 1
            return _expression_input(expression, source, f"s{g.integer_bits(source)}")
    return _expression_input(expression, value, "f80")


def _select_expression(ctx: X86ISel, operation: Operation) -> Value | None:
    name = operation.name
    result_type = g.value_type(operation.results[0])
    if result_type is typ_x86_fp80:
        if name not in (*opcodes.BINARY, generic_ops.I_FNeg):
            return None
    elif (
        name not in (generic_ops.I_FPTrunc, generic_ops.I_FPToSI, generic_ops.I_FCmp)
        or g.value_type(operation.operands[0].value) is not typ_x86_fp80
    ):
        return None
    expression = _Expression(operation)
    kind = "80"
    if result_type is typ_x86_fp80 and name in (
        *opcodes.BINARY,
        generic_ops.I_FNeg,
    ):
        if not _append_expression(ctx, expression, operation.results[0]):
            return None
        expression.program.append("out80")
    elif (
        name in (generic_ops.I_FPTrunc, generic_ops.I_FPToSI)
        and g.value_type(operation.operands[0].value) is typ_x86_fp80
    ):
        if not _append_expression(ctx, expression, operation.operands[0].value):
            return None
        expression.operations += 1
        if name is generic_ops.I_FPTrunc and result_type in (typ_float, typ_double):
            expression.program.append(
                "outf32" if result_type is typ_float else "outf64"
            )
        elif name is generic_ops.I_FPToSI and isinstance(result_type, IntegerType):
            kind = "32" if result_type.bits <= 32 else "64"
            truncate = "t" if X86Feature.FeatureSSE3 in ctx.policy.features else ""
            expression.program.append(f"outi{kind}{truncate}")
        else:
            return None
    elif (
        name is generic_ops.I_FCmp
        and g.value_type(operation.operands[0].value) is typ_x86_fp80
        and (predicate := operation.props(CompareProperties).pred) in opcodes.COMPARE
    ):
        lhs, rhs = g.data_inputs(operation)
        if predicate in isel._FCMP_SWAPPED:
            lhs, rhs = rhs, lhs
        if not _append_expression(ctx, expression, rhs) or not _append_expression(
            ctx, expression, lhs
        ):
            return None
        expression.operations += 1
        expression.program.append(f"cmp.{predicate.name}")
        kind = "32"
    else:
        return None
    if expression.operations < 2:
        return None
    program = fp80_expression.ExpressionProgram(" ".join(expression.program))
    fp80_expression.assembly(program)  # Validate depth and balance before selection.
    opcode = fp80_expression.OPCODES[kind]
    selected = new_mi_operation(
        opcode,
        isel_parent(ctx, operation),
        fp80_expression.ExpressionProperties(program=program),
    )
    add_state_op(selected, opcode.OP_state, frame_setup(ctx.function))
    for value, source_kind in expression.inputs:
        spec = ReadRegister(
            None, len(selected.operands), fp80_expression.input_class(source_kind)
        )
        if g.is_selected(value, ctx.function):
            add_reg_op(selected, spec, value)
        else:
            isel._isel_reg_op(ctx, selected, spec, value)
    _scratch_addresses(ctx, selected, opcode)
    result = add_reg_res(selected, opcode.RES_dst)
    add_reg_res(selected, opcode.RES_EFLAGS)
    return result


def compare(ctx: X86ISel, instruction: Operation) -> Value:
    lhs, rhs = g.data_inputs(instruction)
    if instruction.props(CompareProperties).pred in isel._FCMP_SWAPPED:
        lhs, rhs = rhs, lhs
    return _select(
        ctx,
        instruction,
        opcodes.COMPARE[instruction.props(CompareProperties).pred],
        [lhs, rhs],
    )


def select_value(ctx: X86ISel, value: Operation) -> Value | Forward | None:
    if (expression := _select_expression(ctx, value)) is not None:
        return expression
    if (
        value.name is generic_ops.I_FCmp
        and g.value_type(value.operands[0].value) is typ_x86_fp80
    ):
        if value.props(CompareProperties).pred in (
            Predicate.FCMP_FALSE,
            Predicate.FCMP_TRUE,
        ):
            return isel._isel_int_constant(
                ctx,
                int(value.props(CompareProperties).pred is Predicate.FCMP_TRUE),
                32,
            )
        return compare(ctx, value)
    if g.value_type(value.results[0]) is typ_x86_fp80:
        if g.is_undef_or_poison(value.results[0]):
            return vectors._bits(ctx, 0)
        if value.name is generic_ops.I_Freeze:
            return Forward(value.operands[0].value)
        if value.name in opcodes.BINARY:
            return _select(
                ctx,
                value,
                opcodes.BINARY[value.name],
                g.data_inputs(value),
            )
        if (
            value.name is generic_ops.I_FPExt
            and g.value_type(value.operands[0].value) in opcodes.EXTEND
        ):
            return _select(
                ctx,
                value,
                opcodes.EXTEND[g.value_type(value.operands[0].value)],
                g.data_inputs(value),
            )
        if value.name in (generic_ops.I_SIToFP, generic_ops.I_UIToFP):
            source = g.value_type(value.operands[0].value)
            if isinstance(source, IntegerType) and 1 <= source.bits <= 64:
                unsigned = value.name is generic_ops.I_UIToFP
                operand = value.operands[0].value
                carrier = 32 if source.bits < 32 else 64
                if source.bits != 32 and source.bits < carrier:
                    operand = isel._isel_extended(
                        ctx,
                        isel_parent(ctx, value),
                        operand,
                        source.bits,
                        carrier,
                        signed=not unsigned,
                    )
                elif unsigned and source.bits == 32:
                    operand = isel._register_move(
                        ctx, isel_parent(ctx, value), ins.I_MOV32rr, operand
                    )
                opcode = (
                    opcodes.FROM_UINT64
                    if unsigned and source.bits == 64
                    else opcodes.FROM_INT[
                        64
                        if source.bits > 32 or (unsigned and source.bits == 32)
                        else 32
                    ]
                )
                return _select(ctx, value, opcode, [operand])
        if value.name is generic_ops.I_FNeg:
            return vectors._binary(
                ctx,
                isel_parent(ctx, value),
                ins.I_XORPSrr,
                value.operands[0].value,
                vectors._bits(ctx, 1 << 79),
            )
        if value.name is generic_ops.I_Select:
            block = isel_parent(ctx, value)
            cond, lhs, rhs = g.data_inputs(value)
            code, flags = isel._isel_condition(ctx, cond, block)
            bit = isel._setcc(ctx, block, flags, code)
            neg = new_mi_operation(ins.I_NEG32r, block)
            add_reg_op(neg, ins.I_NEG32r.OP_src1, bit)
            mask = add_reg_res(neg, ins.I_NEG32r.RES_dst)
            add_reg_res(neg, ins.I_NEG32r.RES_EFLAGS)
            mask = isel._register_move(ctx, block, ins.I_MOVDI2PDIrr, mask)
            mask = vectors._unary(ctx, block, ins.I_PSHUFDri, mask, 0)
            yes = vectors._binary(ctx, block, ins.I_ANDPSrr, mask, lhs)
            no = vectors._binary(ctx, block, ins.I_ANDNPSrr, mask, rhs)
            return vectors._binary(ctx, block, ins.I_ORPSrr, yes, no)
        raise ValueError(f"Unsupported internal fp80 operation: {type(value).__name__}")
    if (
        value.name
        in (generic_ops.I_FPTrunc, generic_ops.I_FPToSI, generic_ops.I_FPToUI)
        and g.value_type(value.operands[0].value) is typ_x86_fp80
    ):
        if (
            value.name is generic_ops.I_FPTrunc
            and g.value_type(value.results[0]) in opcodes.TRUNCATE
        ):
            return _select(
                ctx,
                value,
                opcodes.TRUNCATE[g.value_type(value.results[0])],
                g.data_inputs(value),
            )
        if isinstance(g.value_type(value.results[0]), IntegerType) and (
            1 <= (bits := g.integer_bits(value.results[0])) <= 64
        ):
            truncate = X86Feature.FeatureSSE3 in ctx.policy.features
            unsigned = value.name is generic_ops.I_FPToUI
            if unsigned and bits == 64:
                opcode = opcodes.TO_UINT64[truncate]
            else:
                width = 64 if bits > 32 or (unsigned and bits == 32) else 32
                opcode = (
                    opcodes.TO_INT_TRUNCATE[width]
                    if truncate
                    else opcodes.TO_INT[width]
                )
            return _select(
                ctx,
                value,
                opcode,
                g.data_inputs(value),
            )
        raise ValueError("Unsupported fp80 conversion")
    return None


def intrinsic(ctx: X86ISel, call: Operation, name: str) -> Value | None:
    """Pure extended-precision operations that do not need the external ABI."""
    if name not in ("llvm.fabs.f80", "llvm.copysign.f80", "llvm.sqrt.f80"):
        return None
    arguments = g.call_arguments(call)
    count = 2 if name == "llvm.copysign.f80" else 1
    if (
        g.call_properties(call).function_type.return_type is not typ_x86_fp80
        or len(arguments) != count
        or any(g.value_type(arg) is not typ_x86_fp80 for arg in arguments)
        or g.call_properties(call).function_type.variable_arguments
    ):
        raise ValueError(f"Invalid extended-precision intrinsic {name}")
    if name == "llvm.sqrt.f80":
        return _select(ctx, call, opcodes.SQRT80, arguments)
    block = isel_parent(ctx, call)
    magnitude = vectors._binary(
        ctx,
        block,
        ins.I_ANDPSrr,
        arguments[0],
        vectors._bits(ctx, ((1 << 128) - 1) ^ (1 << 79)),
    )
    if name == "llvm.fabs.f80":
        return magnitude
    sign = vectors._binary(
        ctx, block, ins.I_ANDPSrr, arguments[1], vectors._bits(ctx, 1 << 79)
    )
    return vectors._binary(ctx, block, ins.I_ORPSrr, magnitude, sign)


def bridge_abi(
    ctx: X86ISel,
    anchor: Operation,
    values: Sequence[Value],
    types: Sequence[LLVMType],
    registers: Sequence[Register],
    state: Value,
    *,
    returning: bool,
    block: Block | None = None,
) -> tuple[Value, tuple[Value, ...]]:
    positions = [i for i, reg in enumerate(registers) if reg in (R_ST0, R_ST1)]
    if not positions:
        return state, tuple(values)
    required = X86Feature.FeatureX87 | X86Feature.FeatureSSE1 | X86Feature.FeatureSSE2
    if required not in ctx.policy.features:
        raise ValueError("The x87 result ABI requires x87 and SSE2")
    kinds = tuple(
        80 if types[i] is typ_x86_fp80 else 32 if types[i] is typ_float else 64
        for i in positions
    )
    opcode = (opcodes.ABI_TO if returning else opcodes.ABI_FROM)[kinds]
    operation = new_mi_operation(opcode, block or isel_parent(ctx, anchor))
    if g.is_selected(state, ctx.function):
        add_state_op(operation, opcode.OP_state, state)
    else:
        isel._isel_state_op(ctx, operation, opcode.OP_state, state)
    for number, position in enumerate(positions, start=1):
        spec = getattr(opcode, f"OP_src{number}")
        source = values[position]
        if g.is_selected(source, ctx.function):
            add_reg_op(operation, spec, source)
        else:
            isel._isel_reg_op(ctx, operation, spec, source)
    if returning:
        # Finish every other return computation before filling ST0/ST1.
        # These read-only dependencies also establish its ABI registers.
        for source, register in zip(values, registers, strict=True):
            if register in (R_ST0, R_ST1):
                continue
            constraint = FixedRegisterOperand(register)
            if g.is_selected(source, ctx.function):
                add_mi_operand(operation, constraint, source)
            else:
                isel._isel_reg_op_direct(ctx, operation, constraint, source)
    _scratch_addresses(ctx, operation, opcode)
    state = add_state_res(operation, opcode.RES_state)
    converted = list(values)
    for number, position in enumerate(positions, start=1):
        converted[position] = add_reg_res(
            operation, getattr(opcode, f"RES_dst{number}")
        )
    return state, tuple(converted)
