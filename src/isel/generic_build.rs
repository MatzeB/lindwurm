//! Build replacements in generic MIR before legalization and selection (Python's
//! `isel/generic_build.py`).
//!
//! These are the builders that rule bodies and expansion passes call. A new constant goes to the
//! function's entry block, where it dominates every use and where LLVM-to-MIR transfer puts the
//! constants of the source; placement moves it to its uses (doc/placement.md, "Constants").
//!
//! - [`build`] makes an operation without results in a block; the caller adds results where
//!   it needs the operation itself. [`build_value`] makes the one value of a pure operation,
//!   first asking the function's construction-time simplifier: what InstSimplify's rules find is
//!   an existing value or an integer constant is returned instead of built. [`build_values`]
//!   builds the results of one operation in the requested order, state results included,
//!   without simplification. Their operands are MIR values.
//! - [`build_iconst`], [`build_fconst`], [`build_splat`], [`build_undef`] and [`build_poison`]
//!   make the constants of generic MIR, [`build_constant`] that of any [`Const`]: a vector, an
//!   aggregate, a global.
//!
//! A constant's type is the logical LLVM type, or a carrier that scalar legalization chose
//! ([`ResultType`]).
use crate::ir::{BlockId, OperationId, ValueId};
use crate::llvm_ir;
use crate::mir::generic::{FConst, GenericProps, IConst, LlvmSource, Plain};
use crate::mir::{
    Context, DataValue, GenericOp, LlvmType, MIFunction, OperationProperties, Type, add_mi_operand,
    new_mi_operation,
};
use num_bigint::BigInt;

/// A constant of generic MIR, by what defines it (Python's LLVM `Constant`s that
/// `constant_operation_name()` and `constant_properties()` map).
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

/// The MIR type of a new value: an LLVM type, or a MIR type such as a legalized carrier
/// (Python's `Type | LegalizedScalarType`).
pub trait ResultType {
    fn result_type(self) -> Type;
}

impl ResultType for &LlvmType {
    fn result_type(self) -> Type {
        Type::Llvm(self.mir_text())
    }
}

impl ResultType for LlvmType {
    fn result_type(self) -> Type {
        Type::Llvm(self.mir_text())
    }
}

impl ResultType for &Box<LlvmType> {
    fn result_type(self) -> Type {
        Type::Llvm(self.mir_text())
    }
}

impl ResultType for Type {
    fn result_type(self) -> Type {
        self
    }
}

impl ResultType for &Type {
    fn result_type(self) -> Type {
        self.clone()
    }
}

/// The entry block of `function`.
fn entry(context: &Context, function: &MIFunction) -> BlockId {
    function
        .entry(context)
        .expect("a function with an entry block")
}

/// A constant of `function` (Python's `_build_constant`), in its entry block `entry`, before
/// the terminator: the constants of the source are there too, it dominates every use, and
/// placement moves it to its uses.
pub(crate) fn build_constant_of(
    context: &mut Context,
    entry: BlockId,
    op: GenericOp,
    ty: Type,
    properties: GenericProps,
) -> ValueId {
    let operation = new_mi_operation(context, entry, op, OperationProperties::new(properties));
    context.add_result(operation, ty)
}

/// The definition of `constant`: its opcode, MIR type and properties.
fn definition(constant: &Const) -> (GenericOp, &LlvmType, GenericProps) {
    let opaque = |ty: &LlvmType, text: String| {
        GenericProps::LlvmSource(LlvmSource {
            payload: DataValue::Null,
            attributes: [(
                "constant".to_string(),
                DataValue::String(format!("{ty} {text}").into()),
            )]
            .into(),
        })
    };
    match constant {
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
            GenericProps::FConst(FConst { text: text.clone() }),
        ),
        Const::Undef(ty) => (GenericOp::Undef, ty, GenericProps::Plain(Plain)),
        Const::Poison(ty) => (GenericOp::Poison, ty, GenericProps::Plain(Plain)),
        Const::Null(ty) => (GenericOp::Constant, ty, opaque(ty, "null".into())),
        Const::Global(ty, name) => (
            GenericOp::Global,
            ty,
            GenericProps::LlvmSource(LlvmSource {
                payload: match ty.address_space() {
                    Some(0) | None => DataValue::Symbol(name.clone().into()),
                    Some(_) => DataValue::TypedSymbol(ty.to_string(), name.clone().into()),
                },
                attributes: Default::default(),
            }),
        ),
        Const::Text(ty, text) => (GenericOp::Constant, ty, opaque(ty, text.clone())),
    }
}

/// [`build_constant`] in the function whose entry block is `entry`.
pub(crate) fn build_constant_at(
    context: &mut Context,
    entry: BlockId,
    constant: &Const,
) -> ValueId {
    let (op, ty, properties) = definition(constant);
    let ty = ty.result_type();
    build_constant_of(context, entry, op, ty, properties)
}

/// The constant `constant`, by the opcode that defines it: `g.iconst`, `g.fconst`, `g.undef`,
/// `g.poison`, `g.global` or `g.constant`.
pub fn build_constant(context: &mut Context, function: &MIFunction, constant: &Const) -> ValueId {
    let entry = entry(context, function);
    build_constant_at(context, entry, constant)
}

/// The integer `value` of type `ty`, or of a carrier of one.
pub fn build_iconst(
    context: &mut Context,
    function: &MIFunction,
    ty: impl ResultType,
    value: impl Into<BigInt>,
) -> ValueId {
    let entry = entry(context, function);
    build_constant_of(
        context,
        entry,
        GenericOp::Iconst,
        ty.result_type(),
        GenericProps::IConst(IConst {
            value: value.into(),
        }),
    )
}

/// The floating-point value of type `ty` that `text` spells, such as `0x1p+0`.
pub fn build_fconst(
    context: &mut Context,
    function: &MIFunction,
    ty: &LlvmType,
    text: impl Into<String>,
) -> ValueId {
    build_constant(context, function, &Const::Float(ty.clone(), text.into()))
}

/// `value` in an integer type, or in every lane of an integer vector.
pub fn build_splat(
    context: &mut Context,
    function: &MIFunction,
    ty: &LlvmType,
    value: impl Into<BigInt>,
) -> ValueId {
    let value = value.into();
    match ty {
        LlvmType::Vector { count, element, .. } => {
            let lanes: Vec<String> = (0..*count).map(|_| format!("{element} {value}")).collect();
            build_constant(
                context,
                function,
                &Const::Text(ty.clone(), format!("<{}>", lanes.join(", "))),
            )
        }
        _ => build_iconst(context, function, ty, value),
    }
}

/// An undefined value of type `ty`.
pub fn build_undef(context: &mut Context, function: &MIFunction, ty: &LlvmType) -> ValueId {
    build_constant(context, function, &Const::Undef(ty.clone()))
}

/// A poison value of type `ty`.
pub fn build_poison(context: &mut Context, function: &MIFunction, ty: &LlvmType) -> ValueId {
    build_constant(context, function, &Const::Poison(ty.clone()))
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

impl<'a, X> crate::isel::rewrite::RewriteContext<'a, X> {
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

    /// [`crate::isel::calls::build_call`] in this context, with the module's data.
    pub fn build_call(
        &mut self,
        block: BlockId,
        ty: impl ResultType,
        operands: &[ValueId],
        properties: GenericProps,
    ) -> Result<OperationId, String> {
        crate::isel::calls::build_call(
            self.context,
            self.data.as_ref(),
            block,
            ty,
            operands,
            properties,
        )
    }

    /// [`build_value`] in this context.
    pub fn build_value(
        &mut self,
        block: BlockId,
        op: impl Opcode,
        ty: impl ResultType,
        operands: &[ValueId],
        properties: impl Into<GenericProps>,
    ) -> ValueId {
        let (context, scope) = self.construction();
        build_value(context, &scope, block, op, ty, operands, properties)
    }
}

/// An opcode the builders make: one of generic MIR, or of a target's dialect of it (x86's
/// `x86/generic_ops.py`), which carries plain properties and is never simplified.
pub trait Opcode: Copy + std::fmt::Debug {
    fn id(self) -> crate::ir::OpId;
    /// The generic opcode, if this is one.
    fn generic(self) -> Option<GenericOp>;
}

impl Opcode for GenericOp {
    fn id(self) -> crate::ir::OpId {
        GenericOp::id(self)
    }
    fn generic(self) -> Option<GenericOp> {
        Some(self)
    }
}

impl Opcode for crate::mir::x86_ops::X86Op {
    fn id(self) -> crate::ir::OpId {
        crate::mir::x86_ops::X86Op::id(self)
    }
    fn generic(self) -> Option<GenericOp> {
        None
    }
}

/// The record `properties` is the one `op` carries (Python's assertion
/// `type(properties) is name.properties_type`).
fn checked(op: impl Opcode, properties: impl Into<GenericProps>) -> GenericProps {
    let properties = properties.into();
    if let Some(generic) = op.generic() {
        assert_eq!(properties.kind(), generic.info().props, "{op:?}");
    }
    properties
}

/// Build an operation with typed properties and no results, at the end of `block`, in front of
/// its terminator (Python's `build()`). The caller adds results where it needs the operation
/// itself.
pub fn build(
    context: &mut Context,
    block: BlockId,
    op: impl Opcode,
    operands: &[ValueId],
    properties: impl Into<GenericProps>,
) -> OperationId {
    let properties = checked(op, properties);
    let operation = match op.generic() {
        Some(generic) => new_mi_operation(
            context,
            block,
            generic,
            OperationProperties::new(properties),
        ),
        None => {
            let operation =
                context.add_operation(block, op.id(), OperationProperties::new(properties));
            crate::isel::rewrite::builder::append_operation(context, operation);
            operation
        }
    };
    for &value in operands {
        add_mi_operand(context, operation, Some(value), None);
    }
    operation
}

/// The record of an operation of opcode `op` made from `fields` in place of `anchor`, as the
/// rewrites of a piece of it take it: [`crate::mir::generic::piece_properties`], except that a
/// call keeps only the attributes of the same callee
/// ([`crate::isel::calls::build_call_properties`]).
pub fn anchored_properties(
    context: &Context,
    op: GenericOp,
    anchor: OperationId,
    fields: crate::mir::generic::Fields,
) -> Result<GenericProps, String> {
    if crate::isel::rewrite::builder::call_record(op) {
        let source = crate::isel::rewrite::matchers::generic(context, anchor);
        crate::isel::calls::build_call_properties(op, fields, Some(source))
    } else {
        crate::mir::generic::piece_properties(context, op, anchor, fields)
    }
}

/// [`build`] with the result of type `ty` (none for `void`) and, after the operands, `state`,
/// which makes a state result too: the shape of a memory access or call threading its state.
pub fn build_threaded(
    context: &mut Context,
    block: BlockId,
    op: impl Opcode,
    ty: Option<Type>,
    operands: &[ValueId],
    state: Option<ValueId>,
    properties: impl Into<GenericProps>,
) -> OperationId {
    let operation = build(context, block, op, operands, properties);
    if let Some(ty) = ty.filter(|ty| *ty != Type::Llvm("void".into())) {
        context.add_result(operation, ty);
    }
    if let Some(state) = state {
        add_mi_operand(context, operation, Some(state), None);
        context.add_result(operation, Type::State);
    }
    operation
}

/// Build one operation and return its results in the order of `types`, state results
/// included, without construction-time simplification (Python's `build_values()`).
pub fn build_values<T: ResultType>(
    context: &mut Context,
    block: BlockId,
    op: impl Opcode,
    types: impl IntoIterator<Item = T>,
    operands: &[ValueId],
    properties: impl Into<GenericProps>,
) -> Vec<ValueId> {
    let operation = build(context, block, op, operands, properties);
    for ty in types {
        let ty = ty.result_type();
        assert!(ty != Type::Llvm("void".into()), "{op:?}");
        context.add_result(operation, ty);
    }
    context.operation(operation).results().to_vec()
}

/// Build the one value of a pure operation `op` at the end of `block`, or return what the
/// function's construction-time simplifier finds it computes (Python's `build_value()`). The
/// simplifier sees the operation with its properties, not in its block's order and without
/// operands or results, the operand values and the result type; it answers with an existing
/// value, or an integer constant defined as [`build_iconst`] does.
pub fn build_value(
    context: &mut Context,
    scope: &Construction<'_>,
    block: BlockId,
    op: impl Opcode,
    ty: impl ResultType,
    operands: &[ValueId],
    properties: impl Into<GenericProps>,
) -> ValueId {
    let properties = checked(op, properties);
    // A call with its callee first is built with `isel::calls::build_call()`, which specializes
    // it; one of an intrinsic by name is complete.
    assert!(
        !op.generic().is_some_and(|op| {
            op != GenericOp::BuiltinCall && crate::isel::rewrite::builder::call_record(op)
        }),
        "{op:?}"
    );
    let ty = ty.result_type();
    let operation = context.add_operation(block, op.id(), OperationProperties::new(properties));
    if let Some(generic) = op.generic()
        && let Some(found) =
            construction_simplified(context, scope, operation, generic, operands, &ty)
    {
        return found;
    }
    assert!(ty != Type::Llvm("void".into()), "{op:?}");
    crate::isel::rewrite::builder::append_operation(context, operation);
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
