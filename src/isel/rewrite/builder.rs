//! Build replacements in generic MIR before legalization and selection (Python's
//! `isel/rewrite_utils.py`).
//!
//! [`Emit`] (from `RewriteContext::build`) makes operations, [`replace_pure`] and [`replace_call`] retire the
//! old one. Emitted operations belong to the anchor's real block. Pure replacements forward
//! state; replacement calls own ordinary state inputs and results. Builders accept MIR values,
//! result-producing operations, or constants, which [`as_value`] wraps in generic definitions
//! before they become operands.
use super::{RewriteContext, matchers};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::calls::{PyAttribute, attributes_data};
use crate::llvm_ir;
use crate::llvm_print::ValuePrinter;
use crate::mir::generic::{Fields, GenericProps, IConst, LlvmSource, Plain, PropsKind};
use crate::mir::state::{input_state, optional_input_state};
use crate::mir::{
    Context, DataValue, GenericOp, LlvmType, OperationProperties, Type, add_mi_operand,
    new_mi_operation,
};
use num_bigint::BigInt;

/// A constant an operand is made of, defined where it is first needed.
#[derive(Clone, Debug)]
pub enum Const {
    Int(LlvmType, BigInt),
    /// The spelling of a floating-point value, such as `0x1p+0`.
    Float(LlvmType, String),
    Null(LlvmType),
    Undef(LlvmType),
    Poison(LlvmType),
    /// Any other constant, as LLVM writes its value after the type.
    Text(LlvmType, String),
    /// The address of a global or function of the module's data.
    Global(LlvmType, String),
}

/// An operand: a MIR value, the first data result of an operation, or a constant.
#[derive(Clone, Debug)]
pub enum Arg {
    Value(ValueId),
    Op(OperationId),
    Const(Const),
}
impl From<ValueId> for Arg {
    fn from(value: ValueId) -> Self {
        Self::Value(value)
    }
}
impl From<OperationId> for Arg {
    fn from(op: OperationId) -> Self {
        Self::Op(op)
    }
}
impl From<Const> for Arg {
    fn from(constant: Const) -> Self {
        Self::Const(constant)
    }
}

/// Where and with what an emitted operation goes.
#[derive(Clone, Copy, Debug, Default)]
pub struct Options {
    /// A state to read, which makes a state result as well.
    pub state: Option<ValueId>,
    /// Insert before this operation, else before the block's terminator.
    pub before: Option<OperationId>,
    /// An operation whose fields a rebuilt operation of the same opcode starts from.
    pub source: Option<OperationId>,
}

fn call_record(op: GenericOp) -> bool {
    matches!(
        op.info().props,
        PropsKind::Call | PropsKind::BuiltinCall | PropsKind::InlineAsmCall
    )
}

/// Build an opcode's record from builder fields. Rebuilding the same opcode copies the fields of
/// `source` that are not overridden; calls start from nothing, except that an intrinsic keeps
/// the attributes of its callee when the callee is the same.
fn build_properties(
    context: &Context,
    op: GenericOp,
    mut fields: Fields,
    source: Option<OperationId>,
) -> Result<GenericProps, String> {
    let kind = op.info().props;
    if let Some(source) = source
        && let Some(opcode) = context.try_opcode(source)
    {
        let old = matchers::generic(context, source);
        if call_record(op) {
            if op == GenericOp::BuiltinCall
                && opcode == op.id()
                && let GenericProps::BuiltinCall(old_call) = old
                && fields.0.get("callee_name")
                    == Some(&DataValue::String(old_call.callee_name.clone()))
            {
                for (name, value) in old.to_attributes() {
                    if matches!(
                        name,
                        "callee_return_attributes" | "callee_argument_attributes"
                    ) {
                        fields.0.entry(name.to_string()).or_insert(value);
                    }
                }
            }
        } else if opcode == op.id() {
            // Alias facts describe the source's bytes; the copy states its own.
            let memory_access = matches!(kind, PropsKind::Load | PropsKind::Store);
            for (name, value) in old.to_attributes() {
                if memory_access && matches!(name, "tbaa" | "alias_scopes" | "noalias_scopes") {
                    continue;
                }
                fields.0.entry(name.to_string()).or_insert(value);
            }
        }
    }
    GenericProps::from_attributes(kind, fields.0)
}

/// An operation being made, by chained calls; see `RewriteContext::build`.
///
/// ```text
/// cx.build(GenericOp::Fcmp).before(call).ty(&i1).operands([x, zero])
///     .fields(Fields::new().pred(Predicate::Oge)).emit()?
/// ```
///
/// Where an operation goes in its block does not matter before scheduling; `before` exists so
/// that the printed MIR matches Python's, whose passes place some operations in front of the
/// operation they replace. Otherwise an operation goes before the block's terminator.
///
/// With `before(anchor)` the operation goes in front of the anchor, in its block, and a rebuilt
/// operation of the anchor's opcode starts from the anchor's fields; `at_end(block)` puts it
/// before the block's terminator; `like(op)` names another operation to start from. A call of
/// an intrinsic becomes a builtin call, as `specialize_call` does.
#[must_use = "call .emit() to make the operation"]
pub struct Emit<'c, 'a, X> {
    cx: &'c mut RewriteContext<'a, X>,
    op: GenericOp,
    ty: Option<LlvmType>,
    operands: Vec<Arg>,
    options: Options,
    block: Option<BlockId>,
    fields: Fields,
    copy_from: Option<OperationId>,
    x86: Option<crate::mir::x86_ops::X86Op>,
    x86_attributes: std::collections::BTreeMap<String, DataValue>,
}

impl<'c, 'a, X> Emit<'c, 'a, X> {
    pub(super) fn new(cx: &'c mut RewriteContext<'a, X>, op: GenericOp) -> Self {
        Self {
            cx,
            op,
            ty: None,
            operands: Vec::new(),
            options: Options::default(),
            block: None,
            fields: Fields::default(),
            copy_from: None,
            x86: None,
            x86_attributes: Default::default(),
        }
    }
    /// The type of the one data result; none (the default) for a void operation.
    /// Make an operation of the x86 dialect instead (`op` of `build` then is a placeholder).
    pub(super) fn x86(mut self, op: crate::mir::x86_ops::X86Op) -> Self {
        self.x86 = Some(op);
        self
    }
    /// A keyed attribute of an x86 operation.
    pub fn x86_attribute(mut self, key: &str, value: DataValue) -> Self {
        self.x86_attributes.insert(key.to_string(), value);
        self
    }
    pub fn ty(mut self, ty: &LlvmType) -> Self {
        self.ty = Some(ty.clone());
        self
    }
    pub fn operand(mut self, operand: impl Into<Arg>) -> Self {
        self.operands.push(operand.into());
        self
    }
    pub fn operands<A: Into<Arg>>(mut self, operands: impl IntoIterator<Item = A>) -> Self {
        self.operands.extend(operands.into_iter().map(Into::into));
        self
    }
    /// Read `state`, which makes a state result as well.
    pub fn state(mut self, state: ValueId) -> Self {
        self.options.state = Some(state);
        self
    }
    pub fn before(mut self, anchor: OperationId) -> Self {
        self.options.before = Some(anchor);
        self.options.source.get_or_insert(anchor);
        self
    }
    pub fn at_end(mut self, block: BlockId) -> Self {
        self.block = Some(block);
        self
    }
    /// Start from no other operation's fields, even in front of an anchor of the same opcode.
    pub fn fresh(mut self) -> Self {
        self.options.source = None;
        self
    }
    /// Start from all the fields of `source`, whatever its opcode's rules (a call rebuilt with
    /// other operands keeps its type and attributes).
    pub fn copy_fields_of(mut self, source: OperationId) -> Self {
        self.copy_from = Some(source);
        self
    }
    pub fn like(mut self, source: OperationId) -> Self {
        self.options.source = Some(source);
        self
    }
    pub fn fields(mut self, fields: Fields) -> Self {
        self.fields = fields;
        self
    }
    /// The value of a pure operation, or what the function's construction-time simplifier finds
    /// it computes: an existing value, or an integer constant (Python's `build_value()`). An
    /// operation with state, a call, an operation of the x86 dialect and one without a result
    /// are built as asked (Python's `build()`, `build_values()` and `build_call()`).
    pub fn value(mut self) -> Result<ValueId, String> {
        let exact = self.x86.is_some()
            || call_record(self.op)
            || self.options.state.is_some()
            || self.ty.as_ref().is_none_or(|t| *t == LlvmType::Void);
        if exact {
            let (operation, cx) = self.finish()?;
            return Ok(matchers::result_value(cx.context, operation));
        }
        let cx = self.cx;
        if let Some(source) = self.copy_from {
            for (name, value) in matchers::generic(cx.context, source).to_attributes() {
                self.fields.0.entry(name.to_string()).or_insert(value);
            }
        }
        let block = match (self.block, self.options.before) {
            (Some(block), _) => block,
            (None, Some(anchor)) => cx
                .context
                .operation(anchor)
                .block
                .ok_or("the anchor is erased")?,
            (None, None) => return Err("an operation needs a place: before or at_end".into()),
        };
        let generic = build_properties(cx.context, self.op, self.fields, self.options.source)?;
        let values: Vec<ValueId> = self
            .operands
            .iter()
            .map(|o| as_value(cx.context, block, o))
            .collect();
        let ty = self.ty.expect("a result type");
        Ok(cx.build_value(block, self.op, generic, &values, Type::Llvm(ty.mir_text())))
    }

    /// Make the operation exactly as asked (Python's `build()`).
    pub fn emit(self) -> Result<OperationId, String> {
        self.finish().map(|(operation, _)| operation)
    }

    fn finish(mut self) -> Result<(OperationId, &'c mut RewriteContext<'a, X>), String> {
        let cx = self.cx;
        if let Some(source) = self.copy_from {
            for (name, value) in matchers::generic(cx.context, source).to_attributes() {
                self.fields.0.entry(name.to_string()).or_insert(value);
            }
        }
        let block = match (self.block, self.options.before) {
            (Some(block), _) => block,
            (None, Some(anchor)) => cx
                .context
                .operation(anchor)
                .block
                .ok_or("the anchor is erased")?,
            (None, None) => return Err("an operation needs a place: before or at_end".into()),
        };
        let operation = if let Some(x86) = self.x86 {
            emit_x86(
                cx.context,
                block,
                x86,
                self.ty.as_ref(),
                &self.operands,
                self.options,
                self.x86_attributes,
            )?
        } else {
            emit(
                cx.context,
                cx.data.as_ref(),
                block,
                self.op,
                self.ty.as_ref(),
                &self.operands,
                self.options,
                self.fields,
            )?
        };
        Ok((operation, cx))
    }
}

/// What the construction-time simplifier reads besides the MIR: the function built in, the
/// module's data, its layout, and what Python's `construction_simplifier()` takes from the
/// function's declaration.
#[derive(Clone, Copy)]
pub struct Construction<'a> {
    pub function: &'a crate::mir::MIFunction,
    pub data: Option<&'a llvm_ir::Module>,
    pub layout: &'a llvm_ir::DataLayout,
    pub env: crate::isel::generic_simplify::SimplifyEnv,
}

impl<'a> Construction<'a> {
    pub fn new(
        function: &'a crate::mir::MIFunction,
        data: Option<&'a llvm_ir::Module>,
        layout: &'a llvm_ir::DataLayout,
    ) -> Self {
        let env = crate::isel::generic_simplify::SimplifyEnv::new(function, data, false);
        Self {
            function,
            data,
            layout,
            env,
        }
    }
}

impl<'a, X> RewriteContext<'a, X> {
    /// The MIR and what its construction-time simplifier reads, the latter made on first use
    /// (Python's `MIFunction.simplification`).
    pub fn construction(&mut self) -> (&mut Context, Construction<'_>) {
        let (function, data) = (self.function, &*self.data);
        let env = *self.construction.get_or_insert_with(|| {
            crate::isel::generic_simplify::SimplifyEnv::new(function, data.as_ref(), false)
        });
        (
            &mut *self.context,
            Construction {
                function,
                data: data.as_ref(),
                layout: &self.layout,
                env,
            },
        )
    }

    /// [`build_value`] in this context.
    pub fn build_value(
        &mut self,
        block: BlockId,
        op: GenericOp,
        properties: GenericProps,
        operands: &[ValueId],
        ty: Type,
    ) -> ValueId {
        let (context, scope) = self.construction();
        build_value(context, &scope, block, None, op, properties, operands, ty)
    }
}

/// Build the one value of a pure operation `op` in `block`, at its end or in front of `before`,
/// or return what the function's construction-time simplifier finds it computes (Python's
/// `build_value()`). The simplifier sees the operation with its properties, not in its block's
/// order and without operands or results, the operand values and the result type; it answers
/// with an existing value, or an integer constant defined as `build_iconst()` does. Calls are
/// built as asked.
// Python's parameters.
#[allow(clippy::too_many_arguments)]
pub fn build_value(
    context: &mut Context,
    scope: &Construction<'_>,
    block: BlockId,
    before: Option<OperationId>,
    op: GenericOp,
    properties: GenericProps,
    operands: &[ValueId],
    ty: Type,
) -> ValueId {
    let operation = context.add_operation(block, op.id(), OperationProperties::new(properties));
    if !call_record(op)
        && let Some(found) = construction_simplified(context, scope, operation, op, operands, &ty)
    {
        return found;
    }
    match before {
        Some(anchor) => insert_before(context, anchor, operation),
        None => append_operation(context, operation),
    }
    for &value in operands {
        add_mi_operand(context, operation, Some(value), None);
    }
    context.add_result(operation, ty)
}

/// Python's `ConstructionSimplifier.simplified()`. `operation` is the planned operation, at the
/// end of its block's list; it goes when the answer is used.
fn construction_simplified(
    context: &mut Context,
    scope: &Construction<'_>,
    operation: OperationId,
    op: GenericOp,
    operands: &[ValueId],
    ty: &Type,
) -> Option<ValueId> {
    use crate::isel::generic_simplify::{rule, simplify};
    use crate::isel::simplify::context::{Props, SimplifyState, Term};
    rule(op)?;
    if operands
        .iter()
        .any(|&value| context.value(value).ty == Type::State)
    {
        return None;
    }
    let state = SimplifyState::default();
    let found = {
        let mut sx =
            scope
                .env
                .construction(context, scope.layout, scope.data, scope.function, &state);
        let terms: Vec<Term> = operands.iter().map(|&value| Term::Value(value)).collect();
        simplify(&mut sx, op, &terms, ty, Props::Op(operation), None)?
    };
    let value = match found {
        Term::Value(value) => value,
        Term::Const(constant) => {
            let crate::isel::simplify::constant::Const::Int { value, .. } = &*constant else {
                return None;
            };
            let value = value.clone();
            context.invalidate_operation(operation);
            let entry = scope.function.entry(context).expect("an entry block");
            let iconst = crate::mir::new_mi_operation(
                context,
                entry,
                GenericOp::Iconst,
                OperationProperties::new(GenericProps::IConst(IConst { value })),
            );
            return Some(context.add_result(iconst, ty.unconstrained().clone()));
        }
    };
    context.invalidate_operation(operation);
    Some(value)
}

/// An operation of the x86 dialect, which has no properties.
fn emit_x86(
    context: &mut Context,
    block: BlockId,
    op: crate::mir::x86_ops::X86Op,
    ty: Option<&LlvmType>,
    operands: &[Arg],
    _options: Options,
    attributes: std::collections::BTreeMap<String, DataValue>,
) -> Result<OperationId, String> {
    let properties = OperationProperties::new(if attributes.is_empty() {
        GenericProps::Plain(Plain)
    } else {
        GenericProps::LlvmSource(LlvmSource {
            payload: DataValue::Null,
            attributes,
        })
    });
    let values: Vec<ValueId> = operands
        .iter()
        .map(|o| as_value(context, block, o))
        .collect();
    let operation = context.add_operation(block, op.id(), properties);
    append_operation(context, operation);
    for value in values {
        add_mi_operand(context, operation, Some(value), None);
    }
    if let Some(ty) = ty.filter(|t| **t != LlvmType::Void) {
        context.add_result(operation, Type::Llvm(ty.mir_text()));
    }
    Ok(operation)
}

/// Make an operation. `ty` is the type of its one data result, none for a void operation.
// Python's parameters.
#[allow(clippy::too_many_arguments)]
fn emit(
    context: &mut Context,
    data: Option<&llvm_ir::Module>,
    block: BlockId,
    op: GenericOp,
    ty: Option<&LlvmType>,
    operands: &[Arg],
    options: Options,
    fields: Fields,
) -> Result<OperationId, String> {
    let generic = build_properties(context, op, fields, options.source)?;
    // Constants among the operands are defined first, at the end of the block.
    let values: Vec<ValueId> = operands
        .iter()
        .map(|o| as_value(context, block, o))
        .collect();
    // Nothing reads the place of an operation in an unscheduled list: it goes to the end of
    // its block, in front of the terminator, whatever anchor named the block.
    let operation = new_mi_operation(context, block, op, OperationProperties::new(generic));
    for value in values {
        add_mi_operand(context, operation, Some(value), None);
    }
    if let Some(ty) = ty.filter(|t| **t != LlvmType::Void) {
        context.add_result(operation, Type::Llvm(ty.mir_text()));
    }
    if let Some(state) = options.state {
        add_mi_operand(context, operation, Some(state), None);
        context.add_result(operation, Type::State);
    }
    specialize_call(context, data, operation)?;
    Ok(operation)
}

/// The attributes of a declared function's return value and parameters as MIR keeps them.
fn declared_attributes(
    data: &llvm_ir::Module,
    function: llvm_ir::FunctionId,
) -> Result<(Vec<PyAttribute>, Vec<Vec<PyAttribute>>), String> {
    let declaration = data.function(function).map_err(|e| format!("{e:?}"))?;
    let mut printer = None;
    let mut convert = |attributes: &[llvm_ir::Attribute]| -> Result<Vec<PyAttribute>, String> {
        attributes
            .iter()
            .map(|attribute| match PyAttribute::simple(attribute) {
                Some(simple) => Ok(simple),
                None => {
                    if printer.is_none() {
                        printer = Some(ValuePrinter::new(data).map_err(|e| format!("{e:?}"))?);
                    }
                    PyAttribute::from_llvm(printer.as_ref().unwrap(), attribute)
                        .map_err(|e| e.to_string())
                }
            })
            .collect()
    };
    let returned = convert(declaration.return_attributes())?;
    let mut parameters = Vec::new();
    for index in 0..declaration.arguments().len() {
        parameters.push(convert(
            declaration.argument_attributes(index).unwrap_or(&[]),
        )?);
    }
    Ok((returned, parameters))
}

/// Finish a call made by a builder. A call whose callee is an intrinsic becomes a builtin call:
/// the callee operand goes, its name and the attributes of its declaration become fields. Then
/// the number of arguments is what remains of the operands.
pub fn specialize_call(
    context: &mut Context,
    data: Option<&llvm_ir::Module>,
    operation: OperationId,
) -> Result<(), String> {
    let opcode = context.opcode(operation);
    if opcode == GenericOp::Call.id()
        && let Some(callee) = matchers::callee_name(context, operation)
        && callee.starts_with("llvm.")
    {
        let old = matchers::call_record(context, operation)
            .expect("a call record")
            .clone();
        let mut fields = Fields::default();
        for (name, value) in GenericProps::Call(old).to_attributes() {
            fields.0.insert(name.to_string(), value);
        }
        // The bundles' operand positions lose the callee.
        if let Some(DataValue::Tuple(bundles)) = fields.0.get_mut("bundles") {
            for bundle in bundles {
                if let DataValue::Constructor(_, parts) = bundle {
                    for (name, value) in parts {
                        if matches!(name.as_str(), "start" | "end")
                            && let DataValue::Number(n) = value
                        {
                            *value =
                                DataValue::Number((n.parse::<i64>().unwrap_or(1) - 1).to_string());
                        }
                    }
                }
            }
        }
        fields.set("callee_name", callee.clone());
        if let Some(data) = data
            && let Some(value) = data.named_global(callee.as_bytes())
            && let llvm_ir::ValueKind::Function(function) =
                data.value(value).map_err(|e| format!("{e:?}"))?.kind
        {
            let (returned, parameters) = declared_attributes(data, function)?;
            fields.set_if("callee_return_attributes", !returned.is_empty(), || {
                attributes_data(&returned)
            });
            fields.set_if(
                "callee_argument_attributes",
                parameters.iter().any(|p| !p.is_empty()),
                || DataValue::Tuple(parameters.iter().map(|p| attributes_data(p)).collect()),
            );
        }
        let rebuilt = GenericProps::from_attributes(PropsKind::BuiltinCall, fields.0)?;
        let properties = context
            .properties_mut::<OperationProperties>(operation)
            .expect("MIR properties");
        properties.generic = rebuilt;
        context.set_operation_name(operation, GenericOp::BuiltinCall.id());
        crate::mir::remove_mi_operands(context, operation, 0, 1);
    }
    let opcode = context.opcode(operation);
    let Some(op) = GenericOp::from_id(opcode).filter(|&op| call_record(op)) else {
        return Ok(());
    };
    let data_inputs = matchers::data_inputs(context, operation).len();
    let arguments = data_inputs - usize::from(!matchers::is_special_call(opcode));
    let properties = context
        .properties_mut::<OperationProperties>(operation)
        .expect("MIR properties");
    let _ = op;
    match &mut properties.generic {
        GenericProps::Call(c) if c.num_arguments < 0 => c.num_arguments = arguments as i64,
        GenericProps::BuiltinCall(c) if c.num_arguments < 0 => c.num_arguments = arguments as i64,
        GenericProps::InlineAsmCall(c) if c.num_arguments < 0 => c.num_arguments = arguments as i64,
        _ => {}
    }
    Ok(())
}

/// Where a constant for an operation of `block` goes: the entry block of its function. Placement
/// moves it to its uses (Python `_constant_block`).
fn constant_block(context: &Context, block: BlockId) -> BlockId {
    let region = context.block(block).parent;
    *context
        .region(region)
        .blocks()
        .first()
        .expect("a function with an entry block")
}

/// The MIR value of an argument, defining a constant if needed: in the entry block of the
/// function, before its terminator, where it dominates every use.
pub fn as_value(context: &mut Context, block: BlockId, arg: &Arg) -> ValueId {
    let constant = match arg {
        Arg::Value(value) => return *value,
        Arg::Op(op) => return matchers::result_value(context, *op),
        Arg::Const(constant) => constant,
    };
    let block = constant_block(context, block);
    let opaque = |ty: &LlvmType, text: String| {
        GenericProps::LlvmSource(LlvmSource {
            payload: DataValue::Null,
            attributes: [(
                "constant".to_string(),
                DataValue::String(format!("{ty} {text}")),
            )]
            .into(),
        })
    };
    let (op, ty, props) = match constant {
        Const::Int(ty, value) => (
            GenericOp::Iconst,
            ty,
            GenericProps::IConst(IConst {
                value: value.clone(),
            }),
        ),
        Const::Float(ty, text) => (
            GenericOp::Fconst,
            ty,
            GenericProps::FConst(crate::mir::generic::FConst { text: text.clone() }),
        ),
        Const::Undef(ty) => (GenericOp::Undef, ty, GenericProps::Plain(Plain)),
        Const::Poison(ty) => (GenericOp::Poison, ty, GenericProps::Plain(Plain)),
        Const::Null(ty) => (GenericOp::Constant, ty, opaque(ty, "null".into())),
        Const::Global(ty, name) => (
            GenericOp::Global,
            ty,
            GenericProps::LlvmSource(LlvmSource {
                payload: match ty.address_space() {
                    Some(0) | None => DataValue::Symbol(name.clone()),
                    Some(_) => DataValue::TypedSymbol(ty.to_string(), name.clone()),
                },
                attributes: Default::default(),
            }),
        ),
        Const::Text(ty, text) => (GenericOp::Constant, ty, opaque(ty, text.clone())),
    };
    let operation = new_mi_operation(context, block, op, OperationProperties::new(props));
    context.add_result(operation, Type::Llvm(ty.mir_text()))
}

/// Hand the name of `old`, which `new` replaces, to `new` unless that has a name of its own
/// (Python `inherit_value_name`). A number is not a name: definitions are numbered anew whenever
/// the function is printed.
pub fn inherit_value_name(context: &mut Context, old: ValueId, new: ValueId) {
    let (name, numbered) = {
        let value = context.value(old);
        (value.name.clone(), value.numbered)
    };
    let Some(name) = name else {
        return;
    };
    if numbered {
        return;
    }
    let value = context.value(new);
    if value.name.is_some() && !value.numbered {
        return;
    }
    context.set_value_name(new, name);
}

/// Replace one data result and bypass any state on the old operation. The replacement takes the
/// name of the value it replaces unless it has one of its own, so that a dump still tells what
/// a value was.
pub fn replace_pure(context: &mut Context, operation: OperationId, replacement: &Arg) {
    let result = match replacement {
        Arg::Value(v) => *v,
        Arg::Op(op) => matchers::result_value(context, *op),
        Arg::Const(_) => panic!("a replacement is an existing value"),
    };
    let state = optional_input_state(context, operation);
    for old in context.operation(operation).results().to_vec() {
        if context.value(old).ty == Type::State {
            context.replace_uses_with(old, state);
        } else {
            context.replace_uses_with(old, Some(result));
            inherit_value_name(context, old, result);
        }
    }
    context.invalidate_operation(operation);
}

/// Attach a real call to the old state position, including unused results.
pub fn replace_call(context: &mut Context, original: OperationId, call: OperationId) {
    let input = input_state(context, original);
    add_mi_operand(context, call, Some(input), None);
    let state = context.add_result(call, Type::State);
    let data = context.operation(call).results().first().copied();
    for old in context.operation(original).results().to_vec() {
        if context.value(old).ty == Type::State {
            context.replace_uses_with(old, Some(state));
        } else {
            context.replace_uses_with(old, data.filter(|&d| d != state));
        }
    }
    context.invalidate_operation(original);
}

/// Replace operand `index` of an operation.
pub fn set_operand(context: &mut Context, operation: OperationId, index: usize, operand: &Arg) {
    let block = context
        .operation(operation)
        .block
        .expect("a placed operation");
    let value = as_value(context, block, operand);
    let slot = context.operation(operation).operands()[index];
    context.set_operand(slot, Some(value));
}

/// Put `operation` at the end of its block, in front of the terminator (Python
/// `append_operation`).
pub fn append_operation(context: &mut Context, operation: OperationId) {
    let block = context
        .operation(operation)
        .block
        .expect("a placed operation");
    let rest: Vec<OperationId> = context
        .block(block)
        .operations()
        .iter()
        .copied()
        .filter(|&other| other != operation)
        .collect();
    let end = match rest.last() {
        Some(&last) if context.has_trait(last, &crate::ir::Trait::Terminator) => rest.len() - 1,
        _ => rest.len(),
    };
    context.move_operation(operation, block, end);
}

/// Move `operation` to `block`, to its end in front of the terminator; one that is there
/// already stays where it is (Python `move_operation`).
pub fn move_to_block(context: &mut Context, operation: OperationId, block: BlockId) {
    if context.operation(operation).block == Some(block) {
        return;
    }
    let end = context.block(block).operations().len();
    context.move_operation(operation, block, end);
    append_operation(context, operation);
}

/// Move `new` to just before `anchor`.
pub fn insert_before(context: &mut Context, anchor: OperationId, new: OperationId) {
    let block = context.operation(anchor).block.expect("a placed anchor");
    let mut index = context
        .block(block)
        .operations()
        .iter()
        .position(|&o| o == anchor)
        .expect("the anchor is in its block");
    if context.operation(new).block == Some(block)
        && let Some(old) = context
            .block(block)
            .operations()
            .iter()
            .position(|&o| o == new)
        && old < index
    {
        index -= 1;
    }
    context.move_operation(new, block, index);
}

/// Change fields of an operation's record.
pub fn update_fields(
    context: &mut Context,
    operation: OperationId,
    change: impl FnOnce(&mut Fields),
) -> Result<(), String> {
    let generic = matchers::generic(context, operation);
    let kind = generic.kind();
    let mut fields = Fields::default();
    for (name, value) in generic.to_attributes() {
        fields.0.insert(name.to_string(), value);
    }
    change(&mut fields);
    let rebuilt = GenericProps::from_attributes(kind, fields.0)?;
    context
        .properties_mut::<OperationProperties>(operation)
        .expect("MIR properties")
        .generic = rebuilt;
    Ok(())
}
