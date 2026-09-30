"""Local generic MIR rewrites before target instruction selection.

Each rule recognizes a generic operation and may replace it with operations
inserted immediately before the original. Replacements use ordinary SSA
mutation, preserve source provenance, and leave state edges intact. Rules are
run to a fixed point so an expansion's new operations may simplify
immediately. This pass does not edit LLVM IR.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Operation, OperationName, OpResult, Value
from ir.mutate import invalidate_operation, replace_uses_with
from llvm_ir.attributes import Attribute
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantByte,
    ConstantDataSequential,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
)
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.function import Argument, Function
from llvm_ir.gep import decompose_gep
from llvm_ir.instructions import (
    FLAG_NSW,
    FLAG_NUW,
    Call,
    Freeze,
    GetElementPtr,
    Predicate,
)
from llvm_ir.types import IntegerType, typ_i1
from llvm_ir.values import Value as LLVMValue
from mir.mifunction import MIFunction
from mir.mistate import StateType

from . import generic_ops as ops
from .llvm2mir import GeneratedSource, LLVMSource, LLVMValueType


@dataclass(slots=True)
class RewriteContext:
    function: MIFunction
    layout: DataLayout

    def emit(
        self,
        anchor: Operation,
        name: OperationName,
        operands: tuple[Value, ...],
        result_type: LLVMValueType,
        *,
        flags: int = 0,
        predicate: Predicate | None = None,
        input_source: LLVMValue | None = None,
    ) -> Value:
        source = anchor.properties
        if isinstance(source, LLVMSource):
            origin = source.value
        else:
            assert isinstance(source, GeneratedSource)
            origin = source.origin
        operation = Operation(
            name,
            anchor.block,
            GeneratedSource(origin, flags, predicate, input_source),
        )
        for value in operands:
            operation.add_operand(value)
        result = operation.add_result(result_type)
        block = anchor.block
        block.operations.insert(block.operations.index(anchor), operation)
        return result

    def constant(self, anchor: Operation, typ: IntegerType, value: int) -> Value:
        operation = Operation(
            ops.I_Constant,
            anchor.block,
            LLVMSource(ConstantInt(type=typ, value=value)),
        )
        result = operation.add_result(LLVMValueType(typ))
        block = anchor.block
        block.operations.insert(block.operations.index(anchor), operation)
        return result

    def replace(self, operation: Operation, result: Value) -> None:
        assert operation.results
        old = operation.results[0]
        replace_uses_with(old, result)
        names = self.function.value_names
        old_name = names.pop(id(old), None)
        if (
            old_name is not None
            and id(result) not in names
            and isinstance(result, OpResult)
            and isinstance(result.owner.properties, GeneratedSource)
        ):
            names[id(result)] = old_name
        invalidate_operation(operation)


def _rewrite_gep(ctx: RewriteContext, operation: Operation) -> bool:
    if operation.name is not ops.I_GetElementPtr:
        return False
    source = operation.properties
    if not isinstance(source, LLVMSource) or not isinstance(
        source.value, GetElementPtr
    ):
        return False
    gep = source.value
    try:
        plan = decompose_gep(gep, ctx.layout)
    except LayoutError:
        # A target may select GEP forms that the scalar byte-offset planner
        # cannot decompose, notably vector-result or scalable forms.
        return False
    index_type = LLVMValueType(plan.index_type)
    base = operation.operands[0].value
    for index, stride in plan.terms:
        position = next(
            position
            for position, operand in enumerate(gep.operands)
            if operand is index
        )
        value = operation.operands[position].value
        assert isinstance(index.type, IntegerType)
        if index.type.bits < plan.index_type.bits:
            value = ctx.emit(operation, ops.I_SExt, (value,), index_type)
        elif index.type.bits > plan.index_type.bits:
            value = ctx.emit(operation, ops.I_Trunc, (value,), index_type)
        if stride != 1:
            constant = ctx.constant(operation, plan.index_type, stride)
            flags = (FLAG_NSW if gep.inbounds or gep.nusw else 0) | (
                FLAG_NUW if gep.nuw else 0
            )
            value = ctx.emit(
                operation, ops.I_Mul, (value, constant), index_type, flags=flags
            )
        base = ctx.emit(operation, ops.I_PtrAdd, (base, value), LLVMValueType(gep.type))
    if plan.constant:
        offset = ctx.constant(operation, plan.index_type, plan.constant)
        base = ctx.emit(
            operation, ops.I_PtrAdd, (base, offset), LLVMValueType(gep.type)
        )
    ctx.replace(operation, base)
    return True


def _rewrite_abs(ctx: RewriteContext, operation: Operation) -> bool:
    if operation.name is not ops.I_Call:
        return False
    source = operation.properties
    if not isinstance(source, LLVMSource) or not isinstance(source.value, Call):
        return False
    call = source.value
    typ = call.type
    if not isinstance(typ, IntegerType):
        return False
    target = call.operands[Call.OP_target]
    if not isinstance(target, Function):
        return False
    if target.name != f"llvm.abs.i{typ.bits}":
        return False
    if (
        call.bundles
        or call.function_type.variable_arguments
        or len(call.arguments) != 2
        or call.arguments[0].type != typ
        or call.arguments[1].type != typ_i1
        or not isinstance(call.arguments[1], ConstantInt)
        or call.arguments[1].value not in (0, 1)
    ):
        return False
    input_value = operation.operands[1].value
    value_type = LLVMValueType(typ)
    frozen = ctx.emit(
        operation,
        ops.I_Freeze,
        (input_value,),
        value_type,
        input_source=call.arguments[0],
    )
    zero = ctx.constant(operation, typ, 0)
    negative = ctx.emit(
        operation,
        ops.I_ICmp,
        (frozen, zero),
        LLVMValueType(typ_i1),
        predicate=Predicate.SLT,
    )
    negated = ctx.emit(
        operation,
        ops.I_Sub,
        (zero, frozen),
        value_type,
        flags=FLAG_NSW if call.arguments[1].value else 0,
    )
    result = ctx.emit(operation, ops.I_Select, (negative, negated, frozen), value_type)
    if len(operation.results) > 1:
        assert isinstance(operation.results[-1].type, StateType)
        assert isinstance(operation.operands[-1].value.type, StateType)
        replace_uses_with(operation.results[-1], operation.operands[-1].value)
    ctx.replace(operation, result)
    return True


def _noundef(attributes: tuple[Attribute, ...]) -> bool:
    return any(
        attribute.name == "noundef" and not attribute.is_string
        for attribute in attributes
    )


def _known_defined(operand: Value) -> bool:
    if not isinstance(operand, OpResult):
        return False
    producer = operand.owner
    if producer.name is ops.I_Freeze or producer.name is ops.I_Global:
        return True
    source = producer.properties
    if producer.name is ops.I_Constant and isinstance(source, LLVMSource):
        return isinstance(
            source.value,
            (
                ConstantInt,
                ConstantByte,
                ConstantFP,
                ConstantPointerNull,
                ConstantAggregateZero,
                ConstantDataSequential,
            ),
        )
    if producer.name is ops.I_Call and isinstance(source, LLVMSource):
        call = source.value
        if isinstance(call, Call):
            target = call.operands[Call.OP_target]
            return _noundef(call.return_attributes) or (
                isinstance(target, Function) and _noundef(target.return_attributes)
            )
    return False


def _freeze_source_argument(operation: Operation) -> Argument | None:
    source = operation.properties
    if isinstance(source, LLVMSource) and isinstance(source.value, Freeze):
        value = source.value.operands[0]
    elif isinstance(source, GeneratedSource):
        value = source.input_source
    else:
        return None
    return value if isinstance(value, Argument) else None


def _rewrite_freeze(ctx: RewriteContext, operation: Operation) -> bool:
    if operation.name is not ops.I_Freeze:
        return False
    operand = operation.operands[0].value
    argument = _freeze_source_argument(operation)
    if not _known_defined(operand) and not (
        argument is not None and _noundef(argument.attributes)
    ):
        return False
    ctx.replace(operation, operand)
    return True


REWRITE_RULES = (_rewrite_gep, _rewrite_abs, _rewrite_freeze)


def rewrite_generic_mir(function: MIFunction, layout: DataLayout) -> bool:
    """Rewrite supported generic operations in place; return whether changed."""
    ctx = RewriteContext(function, layout)
    changed = False
    again = True
    while again:
        again = False
        for block in function:
            for operation in list(block.operations):
                for rule in REWRITE_RULES:
                    if rule(ctx, operation):
                        changed = True
                        again = True
                        break
    return changed
