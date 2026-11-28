//! Build replacements in generic MIR before legalization and selection (Python's
//! `isel/generic_build.py`).
//!
//! These are the builders that rule bodies and expansion passes call. A new constant goes to the
//! function's entry block, where it dominates every use and where LLVM-to-MIR transfer puts the
//! constants of the source; placement moves it to its uses (doc/placement.md, "Constants").
//!
//! - [`build_iconst`], [`build_fconst`], [`build_splat`], [`build_undef`] and [`build_poison`]
//!   make the constants of generic MIR, [`build_constant`] that of any [`Const`]: a vector, an
//!   aggregate, a global.
//!
//! A constant's type is the logical LLVM type, or a carrier that scalar legalization chose
//! ([`ResultType`]).
use crate::ir::{BlockId, ValueId};
use crate::mir::generic::{FConst, GenericProps, IConst, LlvmSource, Plain};
use crate::mir::{
    Context, DataValue, GenericOp, LlvmType, MIFunction, OperationProperties, Type,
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

/// A constant of `function`, in its entry block, before the terminator: the constants of the
/// source are there too, it dominates every use, and placement moves it to its uses.
fn constant_in(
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
                DataValue::String(format!("{ty} {text}")),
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
                    Some(0) | None => DataValue::Symbol(name.clone()),
                    Some(_) => DataValue::TypedSymbol(ty.to_string(), name.clone()),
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
    constant_in(context, entry, op, ty, properties)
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
    constant_in(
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
