//! Instruction simplification for generic MIR (Python's `isel/generic_simplify.py`).
//!
//! [`simplify`] looks at an operation that is about to be built -- its name, operands, result
//! type and properties, but no operation yet -- and returns what it computes when that is
//! already known: an existing SSA value, or an LLVM constant the caller materializes. None
//! means nothing simplified, and the caller builds the operation as planned. Simplification
//! never creates operations; that is what combining does.
//!
//! [`rule`] maps each operation to the function simplifying it; the rules live in
//! `isel/simplify/`, one module per combinespec specification. [`simplify_generic_mir`] applies
//! the rules to every pure operation of a function in place. See Python's
//! doc/generic_simplify.md.
use super::simplify::constant::{C, Const};
use super::simplify::context::{
    Props, RECURSION_LIMIT, Simplified, SimplifyRule, SimplifyState, Source, Sx, Term, logical_type,
};
use crate::ir::{BlockId, OperationId, Trait, ValueId};
use crate::isel::rewrite::{RewriteContext, Rewrites, rewrite_operation, rewrites_of};
use crate::mir::generic::{FConst, GenericProps, IConst, LlvmSource, Plain};
use crate::mir::{Context, DataValue, GenericOp, LlvmType, MIFunction, OperationProperties, Type};
use smallvec::SmallVec;

/// The rule simplifying an operation, if it has one (Python's `SIMPLIFY_RULES`).
pub fn rule(name: GenericOp) -> Option<SimplifyRule> {
    use super::simplify::{
        add_sub, bitops, bitshifts, calls, casts, fcmp, fp_arithmetic, get_element_pointer, icmp,
        insert_extract_value, load, mul_div_mod, select, vectors,
    };
    Some(match name {
        // casts.md
        GenericOp::Bitcast => casts::simplify_bitcast,
        GenericOp::Trunc => casts::simplify_trunc,
        GenericOp::Zext => casts::simplify_zext,
        GenericOp::Sext => casts::simplify_sext,
        GenericOp::Fptrunc => casts::simplify_fptrunc,
        GenericOp::Fpext => casts::simplify_fpext,
        GenericOp::Uitofp => casts::simplify_uitofp,
        GenericOp::Sitofp => casts::simplify_sitofp,
        GenericOp::Fptoui => casts::simplify_fptoui,
        GenericOp::Fptosi => casts::simplify_fptosi,
        GenericOp::Inttoptr => casts::simplify_inttoptr,
        GenericOp::Ptrtoint => casts::simplify_ptrtoint,
        GenericOp::Ptrtoaddr => casts::simplify_ptrtoaddr,
        GenericOp::AddrSpaceCast => casts::simplify_addrspacecast,
        // add_sub.md
        GenericOp::Add => add_sub::simplify_add,
        GenericOp::Sub => add_sub::simplify_sub,
        // bitshifts.md
        GenericOp::Shl => bitshifts::simplify_shl,
        GenericOp::Lshr => bitshifts::simplify_lshr,
        GenericOp::Ashr => bitshifts::simplify_ashr,
        // mul_div_mod.md
        GenericOp::Mul => mul_div_mod::simplify_mul,
        GenericOp::Udiv => mul_div_mod::simplify_udiv,
        GenericOp::Sdiv => mul_div_mod::simplify_sdiv,
        GenericOp::Urem => mul_div_mod::simplify_urem,
        GenericOp::Srem => mul_div_mod::simplify_srem,
        // get_element_pointer.md
        GenericOp::Gep => get_element_pointer::simplify_gep,
        GenericOp::PtrAdd => get_element_pointer::simplify_ptradd,
        // load.md
        GenericOp::Load => load::simplify_load,
        // insert_extract_value.md
        GenericOp::InsertValue => insert_extract_value::simplify_insertvalue,
        GenericOp::ExtractValue => insert_extract_value::simplify_extractvalue,
        // bitops.md
        GenericOp::And => bitops::simplify_and,
        GenericOp::Or => bitops::simplify_or,
        GenericOp::Xor => bitops::simplify_xor,
        // select.md
        GenericOp::Select => select::simplify_select,
        // fp_arithmetic.md
        GenericOp::Fneg => fp_arithmetic::simplify_fneg,
        GenericOp::Fadd => fp_arithmetic::simplify_fadd,
        GenericOp::Fsub => fp_arithmetic::simplify_fsub,
        GenericOp::Fmul => fp_arithmetic::simplify_fmul,
        GenericOp::Fdiv => fp_arithmetic::simplify_fdiv,
        GenericOp::Frem => fp_arithmetic::simplify_frem,
        // icmp.md, fcmp.md
        GenericOp::Icmp => icmp::simplify_icmp,
        GenericOp::Fcmp => fcmp::simplify_fcmp,
        // vectors.md
        GenericOp::InsertElement => vectors::simplify_insertelement,
        GenericOp::ExtractElement => vectors::simplify_extractelement,
        GenericOp::ShuffleVector => vectors::simplify_shufflevector,
        // integer_builtins.md, fp_arithmetic.md, vectors.md
        GenericOp::BuiltinCall => calls::simplify_call,
        _ => return None,
    })
}

/// What a simplification context knows of the function besides its MIR: the LLVM function it
/// came from, for its attributes, and whether its scalar operations are legalized, so that new
/// constants take the forms legalization gives them (Python's `simplify_context`).
#[derive(Clone, Copy, Debug)]
pub struct SimplifyEnv {
    pub source: Option<Source>,
    pub null_pointer_is_valid: bool,
    pub legalized: bool,
}

impl SimplifyEnv {
    /// The context of `function`, whose source is the LLVM function of its name in the module's
    /// data.
    pub fn new(
        function: &MIFunction,
        data: Option<&crate::llvm_ir::Module>,
        legalized: bool,
    ) -> Self {
        let source = data.and_then(|data| {
            let global = data.named_global(function.name.as_bytes())?;
            match data.value(global).ok()?.kind {
                crate::llvm_ir::ValueKind::Function(id) => Some(Source { function: id }),
                _ => None,
            }
        });
        let null_pointer_is_valid = match (data, source) {
            (Some(data), Some(source)) => null_pointer_is_valid(data, source.function),
            _ => false,
        };
        Self {
            source,
            null_pointer_is_valid,
            legalized,
        }
    }

    pub fn context<'b, X>(
        &self,
        cx: &'b RewriteContext<'_, X>,
        state: &'b SimplifyState,
    ) -> Sx<'b> {
        Sx {
            mir: cx.context,
            layout: &cx.layout,
            data: cx.data.as_ref(),
            null_pointer_is_valid: self.null_pointer_is_valid,
            rules: rule,
            legalized: self.legalized,
            recurse: RECURSION_LIMIT,
            block: None,
            use_undef: true,
            function: Some(cx.function),
            source: self.source,
            home: Some(cx.function),
            home_source: self.source,
            position: None,
            state,
        }
    }

    /// The context of the construction-time simplifier, which the builders ask before they
    /// build an operation (Python's `construction_simplifier`): no function, so the rules that
    /// need dominance, assumptions or argument attributes do not apply, as the CFG changes under
    /// the passes that build; no source and no legalization.
    pub fn construction<'b>(
        &self,
        mir: &'b Context,
        layout: &'b crate::llvm_ir::DataLayout,
        data: Option<&'b crate::llvm_ir::Module>,
        home: &'b MIFunction,
        state: &'b SimplifyState,
    ) -> Sx<'b> {
        Sx {
            mir,
            layout,
            data,
            null_pointer_is_valid: self.null_pointer_is_valid,
            rules: rule,
            legalized: false,
            recurse: RECURSION_LIMIT,
            block: None,
            use_undef: true,
            function: None,
            source: None,
            home: Some(home),
            home_source: self.source,
            position: None,
            state,
        }
    }
}

/// Whether an LLVM function has the `null_pointer_is_valid` attribute.
pub fn null_pointer_is_valid(
    data: &crate::llvm_ir::Module,
    function: crate::llvm_ir::FunctionId,
) -> bool {
    data.function_attributes(function).is_ok_and(|attributes| {
        attributes.iter().any(|attribute| {
            !matches!(attribute, crate::llvm_ir::Attribute::String { .. })
                && attribute
                    .kind()
                    .is_some_and(|kind| kind.to_string() == "null_pointer_is_valid")
        })
    })
}

/// What an operation `name` of these operands and properties computes, if that is an existing
/// value or a constant; None if it must be built.
///
/// `operands` are those the operation would take, in order, and `result_type` the type of its
/// single data result. `block` is where it goes, for rules that use dominating conditions.
pub fn simplify(
    sx: &mut Sx<'_>,
    name: GenericOp,
    operands: &[Term],
    result_type: &Type,
    properties: Props,
    block: Option<BlockId>,
) -> Option<Simplified> {
    let rule = (sx.rules)(name)?;
    apply_rule(sx, rule, operands, result_type, properties, block)
}

fn apply_rule(
    sx: &mut Sx<'_>,
    rule: SimplifyRule,
    operands: &[Term],
    result_type: &Type,
    properties: Props,
    block: Option<BlockId>,
) -> Option<Simplified> {
    let ty = logical_type(result_type)?;
    (sx.recurse, sx.block, sx.use_undef) = (RECURSION_LIMIT, block, true);
    let result = rule(sx, operands, &ty, properties);
    sx.block = None;
    match &result {
        Some(Term::Value(value)) => {
            let found = &sx.mir.value(*value).ty;
            if !is_register_value_type(found)
                || found != result_type
                || !keeps_extension(
                    result_type,
                    super::legalize::value_extension(sx.mir, *value),
                )
            {
                return None;
            }
        }
        Some(Term::Const(constant)) => {
            assert!(
                *constant.ty() == ty,
                "simplified to a constant of another type"
            );
            if let (Const::Int { value, .. }, LlvmType::Integer(bits)) = (&**constant, &ty)
                && let Type::Scalar { bits: carrier, .. } = result_type.unconstrained()
                && !keeps_extension(
                    result_type,
                    Some(crate::mir::constant_extension(value, *bits, *carrier)),
                )
            {
                return None;
            }
        }
        None => {}
    }
    result
}

/// Whether a value of `extension` holds what the type `declared` says of the carrier above the
/// source bits (`isel/extensions.rs`). The rules see source types only, for which `and i32 %x, 15`
/// of an `i32<i4>` is `%x`, where it is there to clear the bits above the four.
fn keeps_extension(declared: &Type, extension: Option<crate::mir::Extension>) -> bool {
    super::legalize::declared_extension(declared).is_none_or(|wanted| {
        extension.is_some_and(|extension| extension.covers(wanted.kind, wanted.extent_bits))
    })
}

/// Python's `RegisterValueType`: a type a data value of generic MIR may have.
fn is_register_value_type(ty: &Type) -> bool {
    matches!(ty.unconstrained(), Type::Llvm(_) | Type::Scalar { .. })
}

/// The operation and properties that define `constant` (Python's `constant_operation_name` and
/// `constant_properties`).
pub fn constant_definition(
    constant: &Const,
    data: Option<&crate::llvm_ir::Module>,
) -> (GenericOp, GenericProps) {
    match constant {
        Const::Poison { .. } => (GenericOp::Poison, GenericProps::Plain(Plain)),
        Const::Undef { .. } => (GenericOp::Undef, GenericProps::Plain(Plain)),
        Const::Global { ty, name } => {
            let thread_local = data.is_some_and(|data| {
                data.named_global(name.as_bytes())
                    .and_then(|global| match data.value(global).ok()?.kind {
                        crate::llvm_ir::ValueKind::Global(id) => {
                            Some(data.global(id).ok()?.properties().thread_local.is_some())
                        }
                        _ => None,
                    })
                    .unwrap_or(false)
            });
            let text = ty.to_string();
            let payload = if text == "ptr" {
                DataValue::Symbol(name.clone())
            } else {
                DataValue::TypedSymbol(text, name.clone())
            };
            (
                if thread_local {
                    GenericOp::ThreadLocal
                } else {
                    GenericOp::Global
                },
                GenericProps::from(LlvmSource {
                    payload,
                    attributes: Default::default(),
                }),
            )
        }
        Const::Int { value, .. } => (
            GenericOp::Iconst,
            GenericProps::from(IConst {
                value: value.clone(),
            }),
        ),
        Const::Fp { ty, bits } => (
            GenericOp::Fconst,
            GenericProps::FConst(FConst {
                text: ty
                    .to_llvm()
                    .and_then(|llvm| {
                        crate::llvm_text::floating::format_value_literal(llvm.get(), *bits)
                    })
                    .unwrap_or_else(|| format!("0x{bits:x}")),
            }),
        ),
        _ => (
            GenericOp::Constant,
            GenericProps::from(LlvmSource {
                payload: DataValue::Null,
                attributes: [(
                    "constant".to_string(),
                    DataValue::String(constant.typed_text().into()),
                )]
                .into(),
            }),
        ),
    }
}

/// Define `constant` as a value of `result_type` at the start of the entry block, as LLVM-to-MIR
/// transfer does; placement moves it later. With `legalization`, the definition goes through the
/// legalization rules, so it takes exactly the form legalization gives every other constant.
pub fn materialize_constant<X>(
    cx: &mut RewriteContext<'_, X>,
    constant: &C,
    result_type: &Type,
    legalization: Option<&Rewrites<X>>,
) -> Result<ValueId, String> {
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let (name, properties) = constant_definition(constant, cx.data.as_ref());
    let operation =
        cx.context
            .add_operation(entry, name.id(), OperationProperties::new(properties));
    cx.context.move_operation(operation, entry, 0);
    let result = cx.context.add_result(operation, result_type.clone());
    if let Some(rewrites) = legalization {
        rewrite_operation(rewrites, cx, operation)?;
    }
    Ok(result)
}

/// Which operations to leave alone.
pub type SkipFilter<'a> = &'a dyn Fn(&Context, OperationId) -> bool;

/// Which constant results a caller can materialize, and which operations to leave alone.
#[derive(Default)]
pub struct Filters<'a> {
    pub constants: Option<&'a dyn Fn(&Const) -> bool>,
    pub skip: Option<SkipFilter<'a>>,
}

/// What a pass over a function keeps: its context and the legalization rules for new constants.
struct Pass<'a, X> {
    env: SimplifyEnv,
    state: SimplifyState,
    legalization: Option<&'a Rewrites<X>>,
    filters: &'a Filters<'a>,
}

/// Simplify an operation with one data result. If it threads state, as a division that may
/// trap or a load does, its state result becomes its state input: rules only replace operations
/// whose effects may go.
fn simplify_operation<X>(
    cx: &mut RewriteContext<'_, X>,
    pass: &Pass<'_, X>,
    operation: OperationId,
) -> Result<bool, String> {
    let mir = &*cx.context;
    let op = mir.operation(operation);
    let mut data = op
        .results()
        .iter()
        .copied()
        .filter(|&r| mir.value(r).ty != Type::State);
    let Some(result) = data.next() else {
        return Ok(false);
    };
    if data.next().is_some()
        || mir.has_trait(operation, &Trait::Terminator)
        || pass.filters.skip.is_some_and(|skip| skip(mir, operation))
    {
        return Ok(false);
    }
    // A call kept for its effects once its result was replaced.
    if mir.value(result).uses().is_empty() {
        return Ok(false);
    }
    let result_type = &mir.value(result).ty;
    if !is_register_value_type(result_type) {
        return Ok(false);
    }
    let Some(name) = GenericOp::from_id(mir.opcode(operation)) else {
        return Ok(false);
    };
    let mut sx = pass.env.context(cx, &pass.state);
    let Some(rule) = (sx.rules)(name) else {
        return Ok(false);
    };
    let mut state = None;
    let mut terms = SmallVec::<[Term; 4]>::new();
    for &operand in op.operands() {
        let value = mir.operand(operand).value.expect("an operand with a value");
        if mir.value(value).ty == Type::State && state.replace(value).is_some() {
            return Ok(false);
        }
        terms.push(Term::Value(value));
    }
    if op.results().len() > 1 && state.is_none() {
        return Ok(false);
    }
    let (simplified, keeps) = {
        sx.position = Some(operation);
        let simplified = apply_rule(
            &mut sx,
            rule,
            &terms,
            result_type,
            Props::Op(operation),
            op.block,
        );
        let keeps = simplified.is_some() && super::simplify::calls::keeps_operation(&sx, operation);
        (simplified, keeps)
    };
    let Some(simplified) = simplified else {
        return Ok(false);
    };
    let simplified = match simplified {
        Term::Value(value) => value,
        Term::Const(constant) => {
            if pass
                .filters
                .constants
                .is_some_and(|accept| !accept(&constant))
            {
                return Ok(false);
            }
            let ty = result_type.clone();
            materialize_constant(cx, &constant, &ty, pass.legalization)?
        }
    };
    if keeps {
        cx.context.replace_uses_with(result, Some(simplified));
        assumption_replaced(cx, pass, result);
        return Ok(true);
    }
    for old in cx.context.operation(operation).results().to_vec() {
        let new = if cx.context.value(old).ty == Type::State {
            state.expect("a state result needs a state input")
        } else {
            simplified
        };
        cx.context.replace_uses_with(old, Some(new));
        assumption_replaced(cx, pass, old);
    }
    cx.context.invalidate_operation(operation);
    Ok(true)
}

/// Tell the pass's assumption index that `value` was replaced (Python `assumption_replaced`).
fn assumption_replaced<X>(cx: &RewriteContext<'_, X>, pass: &Pass<'_, X>, value: ValueId) {
    let sx = pass.env.context(cx, &pass.state);
    super::simplify::conditions::assumption_replaced(&sx, value);
}

/// Replace the PHIs (data arguments fed by edges) of `block` that simplify, and remove them.
fn simplify_phis<X>(
    cx: &mut RewriteContext<'_, X>,
    pass: &Pass<'_, X>,
    block: BlockId,
) -> Result<bool, String> {
    // The arguments of the exit block are the function's results, those of a landing pad come
    // from the unwinder, those of an arrival from a jump.
    if cx.context.block(block).incoming().is_empty()
        || cx.function.exit(cx.context) == Some(block)
        || cx.context.block(block).properties.landing_pad
        || cx.context.block(block).properties.abnormal_entry
    {
        return Ok(false);
    }
    let mut changed = false;
    // A block split onto an edge has no arguments, not even a state.
    let arguments = cx
        .context
        .block(block)
        .arguments()
        .get(1..)
        .unwrap_or(&[])
        .to_vec();
    for argument in arguments {
        let result_type = cx.context.value(argument).ty.clone();
        if !is_register_value_type(&result_type) {
            continue;
        }
        let simplified = {
            let mut sx = pass.env.context(cx, &pass.state);
            (sx.recurse, sx.block, sx.use_undef) = (RECURSION_LIMIT, Some(block), true);
            super::simplify::phi::simplify_phi(&mut sx, argument)
        };
        let Some(simplified) = simplified else {
            continue;
        };
        let simplified = match simplified {
            Term::Const(constant) => {
                if pass
                    .filters
                    .constants
                    .is_some_and(|accept| !accept(&constant))
                {
                    continue;
                }
                materialize_constant(cx, &constant, &result_type, pass.legalization)?
            }
            Term::Value(value) => {
                // Python's type equality leaves the register constraint out.
                if cx.context.value(value).ty.unconstrained() != result_type.unconstrained() {
                    continue;
                }
                value
            }
        };
        cx.context.replace_uses_with(argument, Some(simplified));
        assumption_replaced(cx, pass, argument);
        cx.context.remove_block_argument(argument);
        changed = true;
    }
    Ok(changed)
}

/// Simplify every PHI and every operation with one data result of the function until nothing
/// changes; return whether anything did. What becomes unused stays in place. `legalization`
/// gives new constants their legalized forms.
pub fn simplify_generic_mir<X>(
    cx: &mut RewriteContext<'_, X>,
    env: SimplifyEnv,
    legalization: Option<&Rewrites<X>>,
    filters: &Filters<'_>,
) -> Result<bool, String> {
    crate::mir::definition_order::sort_into_definition_order(cx.context, cx.function);
    let pass = Pass {
        env,
        state: SimplifyState::sharing(cx.initializers.as_ref()),
        legalization,
        filters,
    };
    let mut changed = false;
    let mut again = true;
    while again {
        again = false;
        for block in cx.function.blocks(cx.context).to_vec() {
            if simplify_phis(cx, &pass, block)? {
                changed = true;
                again = true;
            }
            for operation in cx.context.block(block).operations().to_vec() {
                if simplify_operation(cx, &pass, operation)? {
                    changed = true;
                    again = true;
                }
            }
        }
    }
    Ok(changed)
}

/// The late simplification before instruction selection: what in-place rewrites left
/// simplifiable, and what needs operations built later (known bits, dominating conditions). New
/// constants take the forms the context's legalization policy gives them. Operations that became unused go,
/// and with `remove_unread` the loads that order nothing by themselves and are no longer read.
pub fn simplify_legalized_mir(
    cx: &mut RewriteContext<'_, crate::isel::legalize::ScalarLegalizationContext>,
    remove_unread: bool,
) -> Result<bool, String> {
    let env = SimplifyEnv::new(cx.function, cx.data.as_ref(), true);
    let rewrites = rewrites_of(cx.extra.policy.rules());
    let function = cx.function;
    let pool = pool_symbols(cx);
    let fold_vector_loads = cx.extra.policy.fold_vector_loads();
    let skip = |mir: &Context, operation: OperationId| {
        selection_form(mir, &pool, fold_vector_loads, operation)
    };
    let filters = Filters {
        constants: Some(&selectable_constant),
        skip: Some(&skip),
    };
    if !simplify_generic_mir(cx, env, Some(&rewrites), &filters)? {
        return Ok(false);
    }
    let unordered: Option<SkipFilter<'_>> = if remove_unread {
        Some(&crate::isel::unread_loads::unordered_load)
    } else {
        None
    };
    crate::mir::dead_code::remove_dead_code_with(cx.context, function, unordered);
    Ok(true)
}

/// A constant selection takes after lowering, which has expanded constant expressions,
/// aggregates and vectors of pointers by then: none of those.
fn selectable_constant(constant: &Const) -> bool {
    let ty = constant.ty();
    !(matches!(constant, Const::Expr(_))
        || matches!(constant, Const::Vector { lanes, .. } if lanes.iter().any(|c| matches!(**c, Const::Expr(_))))
        || matches!(constant, Const::Other { text, .. } if text.starts_with("ptrauth"))
        || matches!(
            ty,
            LlvmType::Struct { .. } | LlvmType::Array { .. } | LlvmType::Named(_)
        )
        || matches!(ty, LlvmType::Vector { element, .. } if matches!(**element, LlvmType::Pointer { .. })))
}

/// The symbols of the function's constant pool, those of earlier stages and those this pass
/// may add.
fn pool_symbols<X>(cx: &RewriteContext<'_, X>) -> Vec<String> {
    let mut symbols = Vec::new();
    let lines = cx
        .function
        .constant_pool
        .iter()
        .flat_map(|pool| pool.lines())
        .chain(cx.new_pool_entries.iter().map(String::as_str));
    for line in lines {
        let Some(rest) = line.trim_start().strip_prefix('@') else {
            continue;
        };
        let name = match rest.strip_prefix('"') {
            Some(quoted) => quoted.split('"').next().unwrap_or(""),
            None => rest.split([' ', '=']).next().unwrap_or(""),
        };
        symbols.push(name.to_string());
    }
    symbols
}

/// An operation lowering built for selection, which simplifying would undo: a load from the
/// function's constant pool, legalization's form of a floating-point or vector constant, which
/// materializing the constant would build again; and the truncation of an extended load by
/// which its other users read it, so that selection folds the load into the extension.
fn selection_form(
    mir: &Context,
    pool: &[String],
    fold_vector_loads: bool,
    operation: OperationId,
) -> bool {
    use crate::isel::rewrite::matchers;
    let opcode = mir.opcode(operation);
    if opcode == GenericOp::Load.id() {
        if !fold_vector_loads
            && let Type::Llvm(text) = mir
                .value(matchers::result_value(mir, operation))
                .ty
                .unconstrained()
            && matches!(LlvmType::from_mir_text(text), LlvmType::Vector { .. })
        {
            return true;
        }
        let address = matchers::operand_value(mir, mir.operation(operation).operands()[0]);
        return matchers::global_symbol(mir, address)
            .is_some_and(|name| pool.iter().any(|pooled| pooled == name));
    }
    if opcode == GenericOp::Trunc.id() {
        let source = matchers::operand_value(mir, mir.operation(operation).operands()[0]);
        return matchers::defining_op(mir, source).is_some_and(|extension| {
            matches!(
                GenericOp::from_id(mir.opcode(extension)),
                Some(GenericOp::Sext | GenericOp::Zext)
            ) && matchers::defining_op(
                mir,
                matchers::operand_value(mir, mir.operation(extension).operands()[0]),
            )
            .is_some_and(|load| mir.opcode(load) == GenericOp::Load.id())
        });
    }
    false
}

/// Simplify what the transfer built, once its operands and properties are in place: every PHI
/// and operation with one data result, in reverse postorder of the blocks and in each block in
/// LLVM's order, so an operation sees its operands simplified already but over a back edge.
/// What became unused goes; unread loads stay for `remove_unread_loads()`. Return whether
/// anything changed (Python's `simplify_transferred`).
pub fn simplify_transferred<X>(cx: &mut RewriteContext<'_, X>) -> Result<bool, String> {
    let filters = Filters::default();
    let pass = Pass {
        env: SimplifyEnv::new(cx.function, cx.data.as_ref(), false),
        state: SimplifyState::sharing(cx.initializers.as_ref()),
        legalization: None,
        filters: &filters,
    };
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let mut blocks = {
        let mir = &*cx.context;
        crate::graph::dfs::postorder([entry], |b| mir.successors(b))
    };
    blocks.reverse();
    let mut changed = false;
    for block in blocks {
        changed |= simplify_phis(cx, &pass, block)?;
        for operation in cx.context.block(block).operations().to_vec() {
            if cx.context.try_opcode(operation).is_some()
                && cx.context.operation(operation).block == Some(block)
            {
                changed |= simplify_operation(cx, &pass, operation)?;
            }
        }
    }
    if changed {
        crate::mir::dead_code::remove_dead_code(cx.context, cx.function);
    }
    Ok(changed)
}
