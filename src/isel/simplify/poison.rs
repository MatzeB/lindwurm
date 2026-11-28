//! Poison, after LLVM's ValueTracking: which operations can create it, and whether one value
//! being poison makes another poison (impliesPoison) (Python's `isel/simplify/poison.py`).
use super::constant::Const;
use super::context::{
    FLAG_DISJOINT, FLAG_EXACT, FLAG_NNEG, FLAG_NSW, FLAG_NUW, FLAG_SAMESIGN, Props, Sx, Term,
    as_constant, constant_elements, intrinsic, is_zero, noundef_argument, property_flags, same,
};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::mir::GenericOp;

/// The flags that make an operation poison on some inputs (LLVM's hasPoisonGeneratingFlags): a
/// value carrying them is not a replacement for an operation without them.
pub const POISON_FLAGS: u32 = FLAG_NUW | FLAG_NSW | FLAG_EXACT | FLAG_DISJOINT | FLAG_NNEG;

/// LLVM's isGuaranteedNotToBePoison: fully defined constants, `noundef` arguments, `freeze`,
/// and operations that cannot create poison of operands that are not poison.
pub fn guaranteed_not_poison(sx: &Sx<'_>, term: &Term, depth: u32) -> bool {
    if let Some(constant) = as_constant(sx, term) {
        // Undef is not poison.
        if constant.is_undef_or_poison() {
            return !constant.is_poison();
        }
        return constant_elements(&constant).is_some_and(|lanes| {
            lanes.iter().all(|lane| {
                matches!(
                    **lane,
                    Const::Int { .. }
                        | Const::Null { .. }
                        | Const::Fp { .. }
                        | Const::Global { .. }
                        | Const::Undef { .. }
                )
            })
        });
    }
    let Term::Value(value) = term else {
        return false;
    };
    if noundef_argument(sx, *value) {
        return true;
    }
    if depth >= 6 {
        return false;
    }
    let ValueProducer::Operation(owner) = sx.mir.value(*value).owner else {
        return false;
    };
    let name = GenericOp::from_id(sx.opcode(owner));
    if name == Some(GenericOp::Freeze) {
        return true;
    }
    if matches!(
        name,
        Some(
            GenericOp::Call
                | GenericOp::BuiltinCall
                | GenericOp::InlineAsmCall
                | GenericOp::Load
                | GenericOp::Alloca
                | GenericOp::ExtractValue
        )
    ) {
        return false;
    }
    if can_create_poison(sx, owner, true) {
        return false;
    }
    sx.operands(owner)
        .into_iter()
        .filter(|&v| !sx.is_state(v))
        .all(|v| guaranteed_not_poison(sx, &Term::Value(v), depth + 1))
}

/// The operands poison in which makes the result poison.
fn propagating_operands(sx: &Sx<'_>, operation: OperationId) -> Vec<ValueId> {
    match GenericOp::from_id(sx.opcode(operation)) {
        Some(GenericOp::Select) => vec![sx.operand(operation, 0)],
        Some(
            GenericOp::Call | GenericOp::BuiltinCall | GenericOp::InlineAsmCall | GenericOp::Alloca,
        ) => Vec::new(),
        _ => sx
            .operands(operation)
            .into_iter()
            .filter(|&v| !sx.is_state(v))
            .collect(),
    }
}

/// LLVM's directlyImpliesPoison.
pub fn directly_implies_poison(sx: &Sx<'_>, assumed: &Term, term: &Term, depth: u32) -> bool {
    if same(sx, assumed, term) {
        return true;
    }
    let Term::Value(value) = term else {
        return false;
    };
    if depth >= 2 {
        return false;
    }
    let ValueProducer::Operation(operation) = sx.mir.value(*value).owner else {
        return false;
    };
    propagating_operands(sx, operation)
        .into_iter()
        .any(|v| directly_implies_poison(sx, assumed, &Term::Value(v), depth + 1))
}

/// LLVM's canCreatePoison; without `consider_flags` the poison flags of an operation and the
/// poison arguments of ctlz, cttz and abs are left out.
pub fn can_create_poison(sx: &Sx<'_>, operation: OperationId, consider_flags: bool) -> bool {
    let name = GenericOp::from_id(sx.opcode(operation));
    let flags = property_flags(sx, Props::Op(operation));
    match name {
        Some(GenericOp::Icmp) => flags & FLAG_SAMESIGN != 0,
        Some(GenericOp::Call | GenericOp::InlineAsmCall) => true,
        Some(GenericOp::BuiltinCall) => call_can_create_poison(sx, operation, consider_flags),
        Some(
            GenericOp::Shl | GenericOp::Lshr | GenericOp::Ashr | GenericOp::Udiv | GenericOp::Sdiv,
        ) => true,
        _ => flags & POISON_FLAGS != 0,
    }
}

/// Intrinsics defined on every input that is not poison (canCreatePoison).
const TOTAL_INTRINSICS: [&str; 21] = [
    "llvm.ctpop",
    "llvm.bswap",
    "llvm.bitreverse",
    "llvm.fshl",
    "llvm.fshr",
    "llvm.smax",
    "llvm.smin",
    "llvm.umax",
    "llvm.umin",
    "llvm.scmp",
    "llvm.ucmp",
    "llvm.sadd.with.overflow",
    "llvm.uadd.with.overflow",
    "llvm.ssub.with.overflow",
    "llvm.usub.with.overflow",
    "llvm.smul.with.overflow",
    "llvm.umul.with.overflow",
    "llvm.sadd.sat",
    "llvm.uadd.sat",
    "llvm.ssub.sat",
    "llvm.usub.sat",
];

fn call_can_create_poison(sx: &Sx<'_>, call: OperationId, consider_flags: bool) -> bool {
    let results = sx.mir.operation(call).results();
    let found = results
        .first()
        .and_then(|&r| intrinsic(sx, &Term::Value(r)));
    let Some((name, arguments)) = found else {
        return true;
    };
    if matches!(name.as_str(), "llvm.ctlz" | "llvm.cttz" | "llvm.abs") {
        if !consider_flags {
            return false;
        }
        return arguments.len() < 2 || !is_zero(sx, &Term::Value(arguments[1]));
    }
    !TOTAL_INTRINSICS.contains(&name.as_str())
}

/// LLVM's impliesPoison: whether `assumed` being poison makes `term` poison.
pub fn implies_poison(sx: &Sx<'_>, assumed: &Term, term: &Term, depth: u32) -> bool {
    if guaranteed_not_poison(sx, assumed, 0) {
        return true;
    }
    if directly_implies_poison(sx, assumed, term, 0) {
        return true;
    }
    let Term::Value(value) = assumed else {
        return false;
    };
    if depth >= 2 {
        return false;
    }
    let ValueProducer::Operation(operation) = sx.mir.value(*value).owner else {
        return false;
    };
    if can_create_poison(sx, operation, true) {
        return false;
    }
    propagating_operands(sx, operation)
        .into_iter()
        .all(|v| implies_poison(sx, &Term::Value(v), term, depth + 1))
}
