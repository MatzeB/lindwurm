"""Instruction simplification for generic MIR.

`simplify()` looks at an operation that is about to be built -- its name,
operands, result type and properties, but no Operation yet -- and returns
what it computes when that is already known: an existing SSA value, or an
LLVM constant the caller materializes. None means nothing simplified, and
the caller builds the operation as planned. Simplification never creates
operations; that is what combining does.

`SIMPLIFY_RULES` maps each operation name to the function simplifying it;
the rules live in isel/simplify/, one module per combinespec specification.
A rule knows the operand layout of its operation kind and reads operands by
position; `operands` includes any state operand. It folds constants before
trying anything else, and may query the simplification of operations that
do not exist (`query()`), down to LLVM's recursion limit. It sees the
logical LLVM type of the result and may return a value only if it has that
type; `simplify()` also rejects values whose MIR type differs from the
planned result's, such as one without its register constraint. Constants
carry their type. See doc/generic_simplify.md.

`simplify_generic_mir()` applies the rules to every pure operation of a
function in place (`simplify_test.py`).
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import Block, Operation, OperationName, Value
from ir.mutate import invalidate_operation, replace_uses_with
from llvm_ir.constants import Constant, UndefValue
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from mir.mifunction import MIFunction
from mir.mioperation import RegisterValueType
from mir.mistate import type_state

from .generic_ops import (
    I_Add,
    I_AddrSpaceCast,
    I_AShr,
    I_BitCast,
    I_FPExt,
    I_FPToSI,
    I_FPToUI,
    I_FPTrunc,
    I_IntToPtr,
    I_LShr,
    I_PtrToAddr,
    I_PtrToInt,
    I_SExt,
    I_Shl,
    I_SIToFP,
    I_Sub,
    I_Trunc,
    I_UIToFP,
    I_Xor,
    I_ZExt,
    LLVMSource,
    constant_operation_name,
)
from .legalize import ScalarLegalizationPolicy, legalize_operation
from .simplify import add_sub, bitops, bitshifts, casts
from .simplify.context import (
    RECURSION_LIMIT,
    Simplified,
    SimplifyContext,
    SimplifyRule,
    logical_type,
)

SIMPLIFY_RULES: dict[OperationName, SimplifyRule] = {
    # casts.md
    I_BitCast: casts.simplify_bitcast,
    I_Trunc: casts.simplify_trunc,
    I_ZExt: casts.simplify_zext,
    I_SExt: casts.simplify_sext,
    I_FPTrunc: casts.simplify_fptrunc,
    I_FPExt: casts.simplify_fpext,
    I_UIToFP: casts.simplify_uitofp,
    I_SIToFP: casts.simplify_sitofp,
    I_FPToUI: casts.simplify_fptoui,
    I_FPToSI: casts.simplify_fptosi,
    I_IntToPtr: casts.simplify_inttoptr,
    I_PtrToInt: casts.simplify_ptrtoint,
    I_PtrToAddr: casts.simplify_ptrtoaddr,
    I_AddrSpaceCast: casts.simplify_addrspacecast,
    # add_sub.md
    I_Add: add_sub.simplify_add,
    I_Sub: add_sub.simplify_sub,
    # bitops.md, as far as add_sub.md queries it
    I_Xor: bitops.simplify_xor,
    # bitshifts.md
    I_Shl: bitshifts.simplify_shl,
    I_LShr: bitshifts.simplify_lshr,
    I_AShr: bitshifts.simplify_ashr,
}


def simplify_context(
    function: MIFunction,
    layout: DataLayout,
    null_pointer_is_valid: bool,
    legalization: ScalarLegalizationPolicy | None = None,
) -> SimplifyContext:
    """A context for simplifying in `function`, with `SIMPLIFY_RULES`."""
    return SimplifyContext(
        layout,
        null_pointer_is_valid,
        SIMPLIFY_RULES,
        legalization,
        function=function,
    )


def simplify(
    ctx: SimplifyContext,
    name: OperationName,
    operands: Sequence[Value],
    result_type: RegisterValueType,
    properties: object,
    block: Block | None = None,
) -> Simplified | None:
    """What an operation `name` of these operands and properties computes,
    if that is an existing value or a constant; None if it must be built.

    `operands` are those the operation would take, in order, and
    `result_type` the type of its single data result. `block` is where it
    goes, for rules that use dominating conditions; without it they do not
    apply.
    """
    rule = ctx.rules.get(name)
    if rule is None:
        return None
    typ = logical_type(result_type)
    if typ is None:
        return None
    ctx.recurse, ctx.block = RECURSION_LIMIT, block
    result = rule(ctx, operands, typ, properties)
    ctx.block = None
    if isinstance(result, Value):
        found = result.type
        if (
            not isinstance(found, RegisterValueType)
            or found != result_type
            or found.register_constraint != result_type.register_constraint
        ):
            return None
    elif isinstance(result, Constant):
        assert result.type == typ, "simplified to a constant of another type"
    return result


def materialize_constant(
    ctx: SimplifyContext,
    function: MIFunction,
    constant: Constant,
    result_type: RegisterValueType,
) -> Value:
    """Define `constant` as a value of `result_type` at the start of the
    entry block, as LLVM-to-MIR transfer does; placement moves it later.
    Legalization turns it into the form a legalized constant has."""
    entry = function.entry()
    operation = Operation(
        constant_operation_name(constant),
        entry,
        None if isinstance(constant, UndefValue) else LLVMSource(constant),
    )
    entry.operations.insert(0, operation)
    result = operation.add_result(result_type)
    if ctx.legalization is not None:
        legalize_operation(function, operation, ctx.legalization)
    return result


def _simplify_operation(
    ctx: SimplifyContext, function: MIFunction, operation: Operation
) -> bool:
    if len(operation.results) != 1:
        return False
    result_type = operation.results[0].type
    if result_type is type_state or not isinstance(result_type, RegisterValueType):
        return False
    operands = [operand.value for operand in operation.operands]
    if any(value.type is type_state for value in operands):
        return False
    simplified = simplify(
        ctx,
        operation.name,
        operands,
        result_type,
        operation.properties,
        operation.block,
    )
    if simplified is None:
        return False
    if isinstance(simplified, Constant):
        simplified = materialize_constant(ctx, function, simplified, result_type)
    replace_uses_with(operation.results[0], simplified)
    invalidate_operation(operation)
    return True


def null_pointer_is_valid(function: Function) -> bool:
    """Whether an LLVM function has the `null_pointer_is_valid` attribute."""
    return any(
        attribute.name == "null_pointer_is_valid" and not attribute.is_string
        for attribute in (
            *function.attributes,
            *(a for group in function.attribute_groups for a in group.attributes),
        )
    )


def simplify_generic_mir(function: MIFunction, ctx: SimplifyContext) -> bool:
    """Simplify every pure operation of `function` until nothing changes;
    return whether anything did. What becomes unused stays in place."""
    changed = False
    again = True
    while again:
        again = False
        for block in function:
            for operation in list(block.operations):
                if _simplify_operation(ctx, function, operation):
                    changed = again = True
    return changed
