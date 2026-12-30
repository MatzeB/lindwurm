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
planned result's, such as one without its register constraint, and those
that do not hold an extension the planned result declares. Constants
carry their type. See doc/generic_simplify.md.

`simplify_generic_mir()` applies the rules to every pure operation of a
function in place (`simplify_test.py`). `simplify_transferred()` is the
transfer's construction-time simplification: one sweep in reverse
postorder, each operation after its operands. `ConstructionSimplifier` is
what the builders of isel/generic_build.py ask before they build an
operation. `simplify_legalized_mir()` is the
pipeline's late pass: it runs that on legalized generic MIR right before
instruction selection, materializing constants through the legalization
policy, and removes what became dead. For example, `%r = g.or %x, %x` is
replaced by `%x` and goes.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass
from functools import partial

from graph.dfs import postorder
from ir.ir import TERMINATOR, Block, Operation, OperationName, Value, successor_blocks
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from isel.extensions import Extension, constant_extension
from isel.generic_ext_ops import I_PtrAdd
from llvm_ir.constants import (
    Constant,
    ConstantExpr,
    ConstantInt,
    ConstantPtrAuth,
    ConstantVector,
)
from llvm_ir.function import Function
from llvm_ir.types import ArrayType, IntegerType, PointerType, StructType, VectorType
from mir.dead_code import remove_dead_code
from mir.definition_order import sort_into_definition_order
from mir.mifunction import MIBlockProperties, MIFunction
from mir.mioperation import RegisterValueType
from mir.mistate import type_state

from .generic_build import build_constant, build_iconst
from .generic_ops import (
    I_Add,
    I_AddrSpaceCast,
    I_And,
    I_AShr,
    I_BitCast,
    I_BuiltinCall,
    I_ExtractElement,
    I_ExtractValue,
    I_FAdd,
    I_FCmp,
    I_FDiv,
    I_FMul,
    I_FNeg,
    I_FPExt,
    I_FPToSI,
    I_FPToUI,
    I_FPTrunc,
    I_FRem,
    I_FSub,
    I_GetElementPtr,
    I_ICmp,
    I_InsertElement,
    I_InsertValue,
    I_IntToPtr,
    I_Load,
    I_LShr,
    I_Mul,
    I_Or,
    I_PtrToAddr,
    I_PtrToInt,
    I_SDiv,
    I_Select,
    I_SExt,
    I_Shl,
    I_ShuffleVector,
    I_SIToFP,
    I_SRem,
    I_Sub,
    I_Trunc,
    I_UDiv,
    I_UIToFP,
    I_URem,
    I_Xor,
    I_ZExt,
    LegalizedScalarType,
    LLVMValueType,
    value_extension,
)
from .legalize import ScalarLegalizationPolicy, legalize_operation
from .matchers import payload
from .simplify import (
    add_sub,
    bitops,
    bitshifts,
    calls,
    casts,
    fcmp,
    fp_arithmetic,
    get_element_pointer,
    icmp,
    insert_extract_value,
    load,
    mul_div_mod,
    select,
    vectors,
)
from .simplify.conditions import assumption_replaced
from .simplify.context import (
    RECURSION_LIMIT,
    Simplified,
    SimplifyContext,
    SimplifyRule,
    logical_type,
)
from .simplify.phi import simplify_phi
from .unread_loads import unordered_load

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
    # bitops.md
    I_And: bitops.simplify_and,
    I_Or: bitops.simplify_or,
    I_Xor: bitops.simplify_xor,
    # bitshifts.md
    I_Shl: bitshifts.simplify_shl,
    I_LShr: bitshifts.simplify_lshr,
    I_AShr: bitshifts.simplify_ashr,
    # mul_div_mod.md
    I_Mul: mul_div_mod.simplify_mul,
    I_UDiv: mul_div_mod.simplify_udiv,
    I_SDiv: mul_div_mod.simplify_sdiv,
    I_URem: mul_div_mod.simplify_urem,
    I_SRem: mul_div_mod.simplify_srem,
    # icmp.md
    I_ICmp: icmp.simplify_icmp,
    # select.md
    I_Select: select.simplify_select,
    # get_element_pointer.md
    I_GetElementPtr: get_element_pointer.simplify_gep,
    I_PtrAdd: get_element_pointer.simplify_ptradd,
    # load.md
    I_Load: load.simplify_load,
    # insert_extract_value.md
    I_InsertValue: insert_extract_value.simplify_insertvalue,
    I_ExtractValue: insert_extract_value.simplify_extractvalue,
    # fcmp.md
    I_FCmp: fcmp.simplify_fcmp,
    # fp_arithmetic.md
    I_FNeg: fp_arithmetic.simplify_fneg,
    I_FAdd: fp_arithmetic.simplify_fadd,
    I_FSub: fp_arithmetic.simplify_fsub,
    I_FMul: fp_arithmetic.simplify_fmul,
    I_FDiv: fp_arithmetic.simplify_fdiv,
    I_FRem: fp_arithmetic.simplify_frem,
    # vectors.md
    I_InsertElement: vectors.simplify_insertelement,
    I_ExtractElement: vectors.simplify_extractelement,
    I_ShuffleVector: vectors.simplify_shufflevector,
    # integer_builtins.md, fp_arithmetic.md, vectors.md
    I_BuiltinCall: calls.simplify_call,
}


def simplify_context(
    function: MIFunction,
    source: Function | None = None,
    legalization: ScalarLegalizationPolicy | None = None,
) -> SimplifyContext:
    """A context for simplifying in `function`, with `SIMPLIFY_RULES`.
    `source` is the LLVM function it came from, for its attributes."""
    layout = function.data_layout
    return SimplifyContext(
        layout,
        source is not None and null_pointer_is_valid(source),
        SIMPLIFY_RULES,
        legalization,
        function=function,
        source=source,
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
    ctx.recurse, ctx.block, ctx.use_undef = RECURSION_LIMIT, block, True
    result = rule(ctx, operands, typ, properties)
    ctx.block = None
    if isinstance(result, Value):
        found = result.type
        if (
            not isinstance(found, RegisterValueType)
            or found != result_type
            or found.register_constraint != result_type.register_constraint
            or not _keeps_extension(result_type, value_extension(result))
        ):
            return None
    elif isinstance(result, Constant):
        assert result.type == typ, "simplified to a constant of another type"
        if (
            isinstance(result, ConstantInt)
            and isinstance(typ, IntegerType)
            and isinstance(result_type, LegalizedScalarType)
            and not _keeps_extension(
                result_type,
                constant_extension(result.value, typ.bits, result_type.carrier_bits),
            )
        ):
            return None
    return result


def _keeps_extension(declared: RegisterValueType, extension: Extension | None) -> bool:
    """Whether a value of `extension` holds what the type `declared` says of
    the carrier above the source bits (isel/extensions.py). The rules see
    source types only, for which `and i32 %x, 15` of an `i32<i4>` is `%x`,
    where it is there to clear the bits above the four."""
    wanted = declared.extension if isinstance(declared, LegalizedScalarType) else None
    return wanted is None or (
        extension is not None and extension.covers(wanted.kind, wanted.extent_bits)
    )


def materialize_constant(
    ctx: SimplifyContext,
    function: MIFunction,
    constant: Constant,
    result_type: RegisterValueType,
) -> Value:
    """Define `constant` with the exact result type and legalize it as needed."""
    result = build_constant(function, constant, result_type)
    if ctx.legalization is not None:
        operation = result.owner
        assert isinstance(operation, Operation)
        legalize_operation(function, operation, ctx.legalization)
    return result


def _simplify_operation(
    ctx: SimplifyContext,
    function: MIFunction,
    operation: Operation,
    constants: Callable[[Constant], bool] | None,
    skip: Callable[[Operation], bool] | None,
) -> bool:
    """Simplify an operation with one data result. If it threads state, as
    a division that may trap or a load does, its state result becomes its
    state input: rules only replace operations whose effects may go."""
    data = [result for result in operation.results if result.type is not type_state]
    if (
        len(data) != 1
        or operation.has_trait(TERMINATOR)
        or (skip is not None and skip(operation))
    ):
        return False
    (result,) = data
    # A call kept for its effects once its result was replaced.
    if not result.uses:
        return False
    result_type = result.type
    if not isinstance(result_type, RegisterValueType):
        return False
    operands = [operand.value for operand in operation.operands]
    states = [value for value in operands if value.type is type_state]
    if len(states) > 1 or (len(operation.results) > 1 and not states):
        return False
    ctx.position = operation
    simplified = simplify(
        ctx,
        operation.name,
        operands,
        result_type,
        operation,
        operation.block,
    )
    ctx.position = None
    if simplified is None:
        return False
    if isinstance(simplified, Constant):
        if constants is not None and not constants(simplified):
            return False
        simplified = materialize_constant(ctx, function, simplified, result_type)
    if calls.keeps_operation(operation):
        replace_uses_with(result, simplified)
        assumption_replaced(ctx, result)
        return True
    for old in operation.results:
        replace_uses_with(old, states[0] if old.type is type_state else simplified)
        assumption_replaced(ctx, old)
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


def _simplify_phis(
    ctx: SimplifyContext,
    function: MIFunction,
    block: Block,
    constants: Callable[[Constant], bool] | None,
) -> bool:
    """Replace the PHIs (data arguments fed by edges) of `block` that
    simplify, and remove them."""
    # The arguments of the exit block are the function's results, those of a
    # landing pad come from the unwinder, those of an arrival from a jump.
    properties = block.properties
    if (
        not block.ins
        or block is function.exit()
        or (
            isinstance(properties, MIBlockProperties)
            and (properties.landing_pad or properties.abnormal_entry)
        )
    ):
        return False
    changed = False
    for argument in list(block.arguments[1:]):
        result_type = argument.type
        if not isinstance(result_type, RegisterValueType):
            continue
        ctx.recurse, ctx.block, ctx.use_undef = RECURSION_LIMIT, block, True
        simplified = simplify_phi(ctx, argument)
        ctx.block = None
        if simplified is None:
            continue
        if isinstance(simplified, Constant):
            if constants is not None and not constants(simplified):
                continue
            simplified = materialize_constant(ctx, function, simplified, result_type)
        elif simplified.type != result_type:
            continue
        replace_uses_with(argument, simplified)
        assumption_replaced(ctx, argument)
        remove_block_argument(argument)
        changed = True
    return changed


def simplify_generic_mir(
    function: MIFunction,
    ctx: SimplifyContext,
    constants: Callable[[Constant], bool] | None = None,
    skip: Callable[[Operation], bool] | None = None,
) -> bool:
    """Simplify every PHI and every operation with one data result of
    `function` until nothing changes; return whether anything did. What
    becomes unused stays in place. An assumption holds for what stands
    behind it in its block (`_valid_for_context()`), in the definition
    order. `constants` says which constant results may be materialized;
    an operation that simplifies to another stays. `skip` names operations
    to leave alone."""
    sort_into_definition_order(function.blocks)
    changed = False
    again = True
    while again:
        again = False
        for block in function:
            if _simplify_phis(ctx, function, block, constants):
                changed = again = True
            for operation in list(block.operations):
                if _simplify_operation(ctx, function, operation, constants, skip):
                    changed = again = True
    return changed


def simplify_transferred(function: MIFunction, source: Function) -> bool:
    """Simplify what the transfer from `source` built, once its operands
    and properties are in place: every PHI and operation with one data
    result, in reverse postorder of the blocks and in each block in LLVM's
    order, so an operation sees its operands simplified already but over a
    back edge. What became unused goes; unread loads stay for
    `remove_unread_loads()`. Return whether anything changed."""
    ctx = simplify_context(function, source)
    changed = False
    for block in reversed(postorder([function.entry()], successor_blocks)):
        changed |= _simplify_phis(ctx, function, block, None)
        for operation in list(block.operations):
            if operation.block is block:
                changed |= _simplify_operation(ctx, function, operation, None, None)
    if changed:
        remove_dead_code(function)
    return changed


def simplify_legalized_mir(
    function: MIFunction,
    legalization: ScalarLegalizationPolicy,
    *,
    remove_unread: bool = True,
    fold_vector_loads: bool = True,
) -> bool:
    """The late simplification before instruction selection: what
    in-place rewrites left simplifiable, and what needs operations built
    later (known bits, dominating conditions). New constants take the form
    `legalization` gives them. Operations that became unused go, and with
    `remove_unread` the loads that order nothing by themselves and are no
    longer read (`unordered_load()`), as `remove_unread_loads()` does.
    A target whose selection cannot materialize a vector constant sets
    `fold_vector_loads=False` to leave the vector load in place."""
    source = function.declaration
    ctx = simplify_context(
        function, source if isinstance(source, Function) else None, legalization
    )
    if not simplify_generic_mir(
        function,
        ctx,
        _selectable_constant,
        partial(_selection_form, function, fold_vector_loads),
    ):
        return False
    remove_dead_code(function, unordered=unordered_load if remove_unread else None)
    return True


def _selectable_constant(constant: Constant) -> bool:
    """A constant selection takes after lowering, which has expanded
    constant expressions, aggregates, vectors of pointers and vectors with
    an address in a lane by then: none of those."""
    typ = constant.type
    return not (
        isinstance(constant, (ConstantExpr, ConstantPtrAuth))
        or (
            isinstance(constant, ConstantVector)
            and any(isinstance(lane, ConstantExpr) for lane in constant.operands)
        )
        or isinstance(typ, (StructType, ArrayType))
        or (isinstance(typ, VectorType) and isinstance(typ.element_type, PointerType))
    )


def _selection_form(
    function: MIFunction, fold_vector_loads: bool, operation: Operation
) -> bool:
    """An operation lowering built for selection, which simplifying would
    undo: a load from the function's constant pool, legalization's form of
    a floating-point or vector constant, which materializing the constant
    would build again; and truncations of remaining load and cast pairs,
    whose shape lets selection absorb the load into the extension."""
    if operation.name is I_Load:
        if not fold_vector_loads:
            result = operation.results[0].type
            if isinstance(result, LLVMValueType) and isinstance(
                result.llvm_type, VectorType
            ):
                return True
        entry = payload(operation.operands[0].value)
        return any(entry is pooled for pooled in function.constant_pool)
    if operation.name is I_Trunc:
        extension = operation.operands[0].value.owner
        return (
            isinstance(extension, Operation)
            and extension.name in (I_SExt, I_ZExt)
            and extension.operands[0].value.owner.name is I_Load
        )
    return False


@dataclass(slots=True)
class ConstructionSimplifier:
    """What `build_value()` of isel/generic_build.py asks before it builds an
    operation. Its context has no function, so the rules that need dominance,
    assumptions or argument attributes do not apply, as the CFG changes under
    the passes that build; the late pass has them. It answers with an
    existing value, or an integer constant it defines as `build_iconst()`
    does, in the form every phase has; other constants take forms that
    depend on how far legalization got, and are left to the late pass."""

    context: SimplifyContext

    def simplified(
        self,
        function: MIFunction,
        operation: Operation,
        operands: Sequence[Value],
        result_type: LLVMValueType | LegalizedScalarType,
    ) -> Value | None:
        name = operation.name
        if name not in SIMPLIFY_RULES or any(
            operand.type is type_state for operand in operands
        ):
            return None
        found = simplify(self.context, name, operands, result_type, operation)
        if found is None or isinstance(found, Value):
            return found
        if not isinstance(found, ConstantInt):
            return None
        typ = (
            result_type.llvm_type
            if isinstance(result_type, LLVMValueType)
            else result_type
        )
        assert isinstance(typ, IntegerType | LegalizedScalarType)
        return build_iconst(function, typ, found.value)


def construction_simplifier(function: MIFunction) -> ConstructionSimplifier | None:
    """The simplifier of `function`'s builders; None without a module, whose
    data layout the rules need."""
    if function.module is None:
        return None
    source = function.declaration
    return ConstructionSimplifier(
        SimplifyContext(
            function.data_layout,
            isinstance(source, Function) and null_pointer_is_valid(source),
            SIMPLIFY_RULES,
        )
    )
