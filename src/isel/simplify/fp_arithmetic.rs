//! fp_arithmetic.md: the rules of the floating arithmetic (Python's
//! `isel/simplify/fp_arithmetic.py`).
//!
//! LLVM 23's simplifyFNegInst, simplifyFAddInst, simplifyFSubInst, simplifyFMulInst (with
//! simplifyFMAFMul), simplifyFDivInst and simplifyFRemInst, with their shared simplifyFPOp, and
//! the dispatch of `fma`, `fmuladd` and the constrained intrinsics ([`simplify_fp_call`]). An
//! [`FpEnvironment`] holds the rounding and exception behaviour; ordinary instructions have the
//! default one, constrained calls take theirs from their metadata arguments.
use super::constant::{C, Const};
use super::context::{
    FLAG_NINF, FLAG_NNAN, FLAG_NSZ, FLAG_REASSOC, Props, Simplified, Sx, Term, as_constant,
    intrinsic, producer, property_flags, same, undef,
};
use super::floating::{
    cannot_be_negative_zero, fold_fneg, fold_fp_binary, fp_class, fp_nan, fp_value, fp_zero,
    is_any_zero, is_fp_one, is_inf, is_nan, is_negative_zero, is_positive_zero, propagate_nan,
};
use crate::mir::{GenericOp, LlvmType};

/// The rounding mode and exception behaviour, as the constrained intrinsics spell them without
/// their prefixes.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FpEnvironment {
    pub rounding: crate::bytes::ByteString,
    pub exceptions: crate::bytes::ByteString,
}

impl Default for FpEnvironment {
    fn default() -> Self {
        Self {
            rounding: "tonearest".to_string().into(),
            exceptions: "ignore".to_string().into(),
        }
    }
}

impl FpEnvironment {
    /// isDefaultFPEnvironment.
    pub fn default_environment(&self) -> bool {
        self.rounding == "tonearest" && self.exceptions == "ignore"
    }
    /// canRoundingModeBe(TowardNegative).
    pub fn may_round_down(&self) -> bool {
        self.rounding == "downward" || self.rounding == "dynamic"
    }
    /// canIgnoreSNaN.
    pub fn ignores_snan(&self, flags: u32) -> bool {
        self.exceptions == "ignore" || flags & FLAG_NNAN != 0
    }
}

/// m_FNeg: `fneg X`, `fsub -0.0, X`, or `fsub nsz` of either zero.
pub fn fneg_operand(sx: &Sx<'_>, term: &Term) -> Option<Term> {
    if let Some(negation) = producer(sx, term, GenericOp::Fneg) {
        return Some(Term::Value(sx.operand(negation, 0)));
    }
    let subtraction = producer(sx, term, GenericOp::Fsub)?;
    let left = Term::Value(sx.operand(subtraction, 0));
    let matched = if property_flags(sx, Props::Op(subtraction)) & FLAG_NSZ != 0 {
        is_any_zero(sx, &left)
    } else {
        is_negative_zero(sx, &left)
    };
    matched.then(|| Term::Value(sx.operand(subtraction, 1)))
}

/// `fsub (+0 or -0), X` whatever its flags (m_FNegNSZ's form).
pub fn zero_minus(sx: &Sx<'_>, term: &Term) -> Option<Term> {
    let subtraction = producer(sx, term, GenericOp::Fsub)?;
    if !is_any_zero(sx, &Term::Value(sx.operand(subtraction, 0))) {
        return None;
    }
    Some(Term::Value(sx.operand(subtraction, 1)))
}

/// Whether a matcher found `term`.
fn is(sx: &Sx<'_>, matched: Option<Term>, term: &Term) -> bool {
    matched.is_some_and(|matched| same(sx, &matched, term))
}

fn binary_operands(sx: &Sx<'_>, term: &Term, name: GenericOp) -> Option<(Term, Term)> {
    let operation = producer(sx, term, name)?;
    Some((
        Term::Value(sx.operand(operation, 0)),
        Term::Value(sx.operand(operation, 1)),
    ))
}

fn constant(term: C) -> Option<Simplified> {
    Some(Term::Const(term))
}

/// fp.special: LLVM's simplifyFPOp.
pub fn simplify_fp_operands(
    sx: &Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    flags: u32,
    env: &FpEnvironment,
) -> Option<Simplified> {
    if operands
        .iter()
        .any(|o| as_constant(sx, o).is_some_and(|c| c.is_poison()))
    {
        return constant(Const::poison(ty.clone()));
    }
    for operand in operands {
        let (nan, inf, is_undef) = (is_nan(sx, operand), is_inf(sx, operand), undef(sx, operand));
        if flags & FLAG_NNAN != 0 && (nan || is_undef) {
            return constant(Const::poison(ty.clone()));
        }
        if flags & FLAG_NINF != 0 && (inf || is_undef) {
            return constant(Const::poison(ty.clone()));
        }
        let value = as_constant(sx, operand);
        if env.default_environment() {
            if is_undef {
                return fp_nan(ty).map(Term::Const);
            }
            if nan && let Some(value) = &value {
                return propagate_nan(value, ty).map(Term::Const);
            }
        } else if env.exceptions != "strict"
            && nan
            && let Some(value) = &value
        {
            return propagate_nan(value, ty).map(Term::Const);
        }
    }
    None
}

fn fold(sx: &Sx<'_>, name: GenericOp, left: &Term, right: &Term, ty: &LlvmType) -> Option<C> {
    let a = as_constant(sx, left)?;
    let b = as_constant(sx, right)?;
    fold_fp_binary(name, &a, &b, ty)
}

/// The signature of the binary rules: Python's `fadd(ctx, left, right, typ, flags, env)`.
type BinaryRule = fn(&Sx<'_>, Term, Term, &LlvmType, u32, &FpEnvironment) -> Option<Simplified>;

/// simplifyFAddInst.
pub fn fadd(
    sx: &Sx<'_>,
    mut left: Term,
    mut right: Term,
    ty: &LlvmType,
    flags: u32,
    env: &FpEnvironment,
) -> Option<Simplified> {
    if env.default_environment() {
        if let Some(folded) = fold(sx, GenericOp::Fadd, &left, &right, ty) {
            return constant(folded);
        }
        if as_constant(sx, &left).is_some() {
            std::mem::swap(&mut left, &mut right);
        }
    }
    if let Some(result) = simplify_fp_operands(sx, &[left.clone(), right.clone()], ty, flags, env) {
        return Some(result);
    }
    let nsz = flags & FLAG_NSZ != 0;
    // fadd.zero
    if env.ignores_snan(flags) && (!env.may_round_down() || nsz) && is_negative_zero(sx, &right) {
        return Some(left);
    }
    if env.ignores_snan(flags)
        && is_positive_zero(sx, &right)
        && (nsz || cannot_be_negative_zero(sx, &left, 0))
    {
        return Some(left);
    }
    if !env.default_environment() {
        return None;
    }
    if flags & FLAG_NNAN != 0 {
        // fadd.infinity
        if is_inf(sx, &right) {
            return Some(right);
        }
        // fadd.cancel
        if is(sx, zero_minus(sx, &left), &right)
            || is(sx, zero_minus(sx, &right), &left)
            || is(sx, fneg_operand(sx, &left), &right)
            || is(sx, fneg_operand(sx, &right), &left)
        {
            return fp_zero(ty, false).map(Term::Const);
        }
    }
    // fadd.reassociate
    if nsz && flags & FLAG_REASSOC != 0 {
        for (difference, other) in [(&left, &right), (&right, &left)] {
            if let Some((minuend, subtrahend)) = binary_operands(sx, difference, GenericOp::Fsub)
                && same(sx, &subtrahend, other)
            {
                return Some(minuend);
            }
        }
    }
    None
}

/// simplifyFSubInst.
pub fn fsub(
    sx: &Sx<'_>,
    left: Term,
    right: Term,
    ty: &LlvmType,
    flags: u32,
    env: &FpEnvironment,
) -> Option<Simplified> {
    if env.default_environment()
        && let Some(folded) = fold(sx, GenericOp::Fsub, &left, &right, ty)
    {
        return constant(folded);
    }
    if let Some(result) = simplify_fp_operands(sx, &[left.clone(), right.clone()], ty, flags, env) {
        return Some(result);
    }
    let nsz = flags & FLAG_NSZ != 0;
    let ignores_snan = env.ignores_snan(flags);
    // fsub.zero
    if ignores_snan && (!env.may_round_down() || nsz) && is_positive_zero(sx, &right) {
        return Some(left);
    }
    if ignores_snan
        && is_negative_zero(sx, &right)
        && (nsz || cannot_be_negative_zero(sx, &left, 0))
    {
        return Some(left);
    }
    // fsub.double-negation
    if ignores_snan {
        let negated = fneg_operand(sx, &right);
        if negated.is_some() && is_negative_zero(sx, &left) {
            return negated;
        }
        if nsz && is_any_zero(sx, &left) {
            let negated = zero_minus(sx, &right).or(negated);
            if negated.is_some() {
                return negated;
            }
        }
    }
    if !env.default_environment() {
        return None;
    }
    if flags & FLAG_NNAN != 0 {
        // fsub.self
        if same(sx, &left, &right) {
            return fp_zero(ty, false).map(Term::Const);
        }
        // fsub.infinity
        if is_inf(sx, &left) {
            return Some(left);
        }
        let value = as_constant(sx, &right);
        if is_inf(sx, &right)
            && let Some(value) = value
        {
            return fold_fneg(&value, ty).map(Term::Const);
        }
    }
    // fsub.reassociate
    if nsz && flags & FLAG_REASSOC != 0 {
        if let Some((minuend, subtrahend)) = binary_operands(sx, &right, GenericOp::Fsub)
            && same(sx, &minuend, &left)
        {
            return Some(subtrahend);
        }
        if let Some((first, second)) = binary_operands(sx, &left, GenericOp::Fadd) {
            if same(sx, &first, &right) {
                return Some(second);
            }
            if same(sx, &second, &right) {
                return Some(first);
            }
        }
    }
    None
}

/// simplifyFMAFMul.
pub fn fma_fmul(
    sx: &Sx<'_>,
    mut left: Term,
    mut right: Term,
    ty: &LlvmType,
    flags: u32,
    env: &FpEnvironment,
) -> Option<Simplified> {
    if !env.default_environment() {
        return None;
    }
    if is_fp_one(sx, &left) || is_any_zero(sx, &left) {
        std::mem::swap(&mut left, &mut right);
    }
    // fmul.one
    if is_fp_one(sx, &right) {
        return Some(left);
    }
    // fmul.zero
    if is_any_zero(sx, &right) {
        if flags & FLAG_NNAN != 0 && flags & FLAG_NSZ != 0 {
            return fp_zero(ty, false).map(Term::Const);
        }
        let known = fp_class(sx, &left, flags, 0, false);
        if !known.nan() && !known.inf() {
            if flags & FLAG_NSZ != 0 {
                return fp_zero(ty, false).map(Term::Const);
            }
            if known.sign == Some(false) {
                return Some(right);
            }
            if known.sign == Some(true)
                && let Some(value) = as_constant(sx, &right)
            {
                return fold_fneg(&value, ty).map(Term::Const);
            }
        }
    }
    // fmul.sqrt-square
    if same(sx, &left, &right)
        && flags & FLAG_REASSOC != 0
        && flags & FLAG_NNAN != 0
        && flags & FLAG_NSZ != 0
        && let Some((name, arguments)) = intrinsic(sx, &left)
        && name == "llvm.sqrt"
    {
        return Some(Term::Value(arguments[0]));
    }
    None
}

/// simplifyFMulInst.
pub fn fmul(
    sx: &Sx<'_>,
    mut left: Term,
    mut right: Term,
    ty: &LlvmType,
    flags: u32,
    env: &FpEnvironment,
) -> Option<Simplified> {
    if env.default_environment() {
        if let Some(folded) = fold(sx, GenericOp::Fmul, &left, &right, ty) {
            return constant(folded);
        }
        if as_constant(sx, &left).is_some() {
            std::mem::swap(&mut left, &mut right);
        }
    }
    if let Some(result) = simplify_fp_operands(sx, &[left.clone(), right.clone()], ty, flags, env) {
        return Some(result);
    }
    fma_fmul(sx, left, right, ty, flags, env)
}

/// simplifyFDivInst.
pub fn fdiv(
    sx: &Sx<'_>,
    left: Term,
    right: Term,
    ty: &LlvmType,
    flags: u32,
    env: &FpEnvironment,
) -> Option<Simplified> {
    if env.default_environment()
        && let Some(folded) = fold(sx, GenericOp::Fdiv, &left, &right, ty)
    {
        return constant(folded);
    }
    let result = simplify_fp_operands(sx, &[left.clone(), right.clone()], ty, flags, env);
    if result.is_some() || !env.default_environment() {
        return result;
    }
    // fdiv.one
    if is_fp_one(sx, &right) {
        return Some(left);
    }
    // fdiv.zero
    if flags & FLAG_NNAN != 0 && flags & FLAG_NSZ != 0 && is_any_zero(sx, &left) {
        return fp_zero(ty, false).map(Term::Const);
    }
    if flags & FLAG_NNAN != 0 {
        // fdiv.self
        if same(sx, &left, &right) {
            return fp_value(ty, 1).map(Term::Const);
        }
        // fdiv.cancel
        if flags & FLAG_REASSOC != 0
            && let Some((first, second)) = binary_operands(sx, &left, GenericOp::Fmul)
        {
            if same(sx, &second, &right) {
                return Some(first);
            }
            if same(sx, &first, &right) {
                return Some(second);
            }
        }
        if is(sx, zero_minus(sx, &left), &right) || is(sx, zero_minus(sx, &right), &left) {
            return fp_value(ty, -1).map(Term::Const);
        }
        // fdiv.zero-divisor
        if flags & FLAG_NINF != 0 && is_any_zero(sx, &right) {
            return constant(Const::poison(ty.clone()));
        }
    }
    None
}

/// simplifyFRemInst.
pub fn frem(
    sx: &Sx<'_>,
    left: Term,
    right: Term,
    ty: &LlvmType,
    flags: u32,
    env: &FpEnvironment,
) -> Option<Simplified> {
    if env.default_environment()
        && let Some(folded) = fold(sx, GenericOp::Frem, &left, &right, ty)
    {
        return constant(folded);
    }
    let result = simplify_fp_operands(sx, &[left.clone(), right.clone()], ty, flags, env);
    if result.is_some() || !env.default_environment() {
        return result;
    }
    // frem.zero
    if flags & FLAG_NNAN != 0 {
        if is_positive_zero(sx, &left) {
            return fp_zero(ty, false).map(Term::Const);
        }
        if is_negative_zero(sx, &left) {
            return fp_zero(ty, true).map(Term::Const);
        }
    }
    None
}

/// Python's `_BINARY`.
fn binary_rule(name: GenericOp) -> BinaryRule {
    match name {
        GenericOp::Fadd => fadd,
        GenericOp::Fsub => fsub,
        GenericOp::Fmul => fmul,
        GenericOp::Fdiv => fdiv,
        GenericOp::Frem => frem,
        _ => panic!("not a floating binary operation: {name:?}"),
    }
}

/// Python's `_CONSTRAINED`.
fn constrained_rule(name: &str) -> Option<BinaryRule> {
    Some(match name {
        "llvm.experimental.constrained.fadd" => fadd,
        "llvm.experimental.constrained.fsub" => fsub,
        "llvm.experimental.constrained.fmul" => fmul,
        "llvm.experimental.constrained.fdiv" => fdiv,
        "llvm.experimental.constrained.frem" => frem,
        _ => return None,
    })
}

/// fp.constant and fneg.double-negation: simplifyFNegInst.
pub fn simplify_fneg(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    _properties: Props,
) -> Option<Simplified> {
    let operand = &operands[0];
    if let Some(value) = as_constant(sx, operand)
        && let Some(folded) = fold_fneg(&value, ty)
    {
        return constant(folded);
    }
    fneg_operand(sx, operand)
}

fn simplify_binary(
    sx: &mut Sx<'_>,
    name: GenericOp,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let rule = binary_rule(name);
    let flags = property_flags(sx, properties);
    rule(
        sx,
        operands[0].clone(),
        operands[1].clone(),
        ty,
        flags,
        &FpEnvironment::default(),
    )
}

macro_rules! binary_rules {
    ($($function:ident => $name:ident,)*) => {
        $(
            pub fn $function(
                sx: &mut Sx<'_>,
                operands: &[Term],
                ty: &LlvmType,
                properties: Props,
            ) -> Option<Simplified> {
                simplify_binary(sx, GenericOp::$name, operands, ty, properties)
            }
        )*
    };
}

binary_rules! {
    simplify_fadd => Fadd,
    simplify_fsub => Fsub,
    simplify_fmul => Fmul,
    simplify_fdiv => Fdiv,
    simplify_frem => Frem,
}

/// The string of a `metadata !"..."` argument, as text. One that is not UTF-8 raises
/// [`InvalidKeywordError`](crate::llvm_ir::keywords::InvalidKeywordError) naming `what`.
fn metadata_string(sx: &Sx<'_>, term: &Term, what: &str) -> Option<String> {
    let operation = producer(sx, term, GenericOp::MetadataAsValue)?;
    match crate::isel::rewrite::matchers::generic(sx.mir, operation) {
        crate::mir::generic::GenericProps::LlvmSource(source)
            if let crate::mir::DataValue::String(text) = &source.payload =>
        {
            Some(
                crate::llvm_ir::keywords::decode_keyword(text, what)
                    .unwrap_or_else(|error| crate::llvm_ir::keywords::raise(error))
                    .to_string(),
            )
        }
        _ => None,
    }
}

/// The environment of a constrained call's metadata arguments.
fn environment(sx: &Sx<'_>, rounding: &Term, exceptions: &Term) -> Option<FpEnvironment> {
    let mode = metadata_string(sx, rounding, "constrained FP rounding mode");
    let behaviour = metadata_string(sx, exceptions, "constrained FP exception behavior");
    let (mode, behaviour) = (mode?, behaviour?);
    Some(FpEnvironment {
        rounding: mode.strip_prefix("round.")?.into(),
        exceptions: behaviour.strip_prefix("fpexcept.")?.into(),
    })
}

/// The floating intrinsics [`simplify_fp_call`] handles (Python's `FP_INTRINSICS`).
pub const FP_INTRINSICS: [&str; 8] = [
    "llvm.fma",
    "llvm.fmuladd",
    "llvm.experimental.constrained.fma",
    "llvm.experimental.constrained.fadd",
    "llvm.experimental.constrained.fsub",
    "llvm.experimental.constrained.fmul",
    "llvm.experimental.constrained.fdiv",
    "llvm.experimental.constrained.frem",
];

/// The environment of a constrained call from its last two arguments.
pub fn constrained_environment(sx: &Sx<'_>, arguments: &[Term]) -> Option<FpEnvironment> {
    if arguments.len() < 2 {
        return None;
    }
    environment(
        sx,
        &arguments[arguments.len() - 2],
        &arguments[arguments.len() - 1],
    )
}

/// fp.constrained and fp.fma-special: the floating intrinsics of simplifyIntrinsic.
pub fn simplify_fp_call(
    sx: &Sx<'_>,
    name: &str,
    arguments: &[Term],
    ty: &LlvmType,
    flags: u32,
) -> Option<Simplified> {
    if (name == "llvm.fma" || name == "llvm.fmuladd") && arguments.len() == 3 {
        return simplify_fp_operands(sx, arguments, ty, 0, &FpEnvironment::default());
    }
    if name == "llvm.experimental.constrained.fma" && arguments.len() == 5 {
        let env = constrained_environment(sx, arguments)?;
        return simplify_fp_operands(sx, &arguments[..3], ty, 0, &env);
    }
    let rule = constrained_rule(name)?;
    if arguments.len() != 4 {
        return None;
    }
    let env = constrained_environment(sx, arguments)?;
    rule(
        sx,
        arguments[0].clone(),
        arguments[1].clone(),
        ty,
        flags,
        &env,
    )
}
