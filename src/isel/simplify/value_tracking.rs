//! Facts about generic MIR values, after LLVM's ValueTracking (Python's
//! `isel/simplify/value_tracking.py`).
//!
//! [`is_known_nonzero`] (isKnownNonZero) and [`is_known_non_equal`] (isKnownNonEqual) look
//! through the operations LLVM's versions understand, to depth 6. [`underlying_objects`] and
//! [`object_size`] find what a pointer points into, for pointer comparisons. Function arguments
//! are read through the context's LLVM function; globals through the module's data.
use super::binary::is_known_negation;
use super::constant::Const;
use super::constant_range::{
    AttributeArgument, AttributeView, annotated_range, attribute_of_data, attribute_of_llvm,
    call_return_attributes,
};
use super::context::{
    FLAG_DISJOINT, FLAG_EXACT, FLAG_NSW, FLAG_NUW, IntLane, Props, Sx, Term, argument_attributes,
    as_constant, declared_function, entry_argument, incoming, int_lanes, intrinsic, phi_block,
    producer, property_flags, same, scalar, signed, splat, term_type,
};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::isel::generic_analysis::known_bits::known_bits;
use crate::isel::rewrite::matchers;
use crate::llvm_ir::{Linkage, ThreadLocalMode, UnnamedAddr, ValueKind, Visibility};
use crate::mir::generic::GenericProps;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{One, ToPrimitive, Zero};

pub const MAX_DEPTH: usize = 6;

/// The non-string attribute `name` of the LLVM argument `index` of the function simplified in
/// (Python's `argument_attribute()` of an `Argument`).
pub fn argument_attribute<'a>(
    sx: &Sx<'a>,
    index: usize,
    name: &str,
) -> Option<&'a crate::llvm_ir::Attribute> {
    argument_attributes(sx, index)?.iter().find(|attribute| {
        !matches!(attribute, crate::llvm_ir::Attribute::String { .. })
            && attribute
                .kind()
                .is_some_and(|kind| kind.to_string() == name)
    })
}

/// LLVM's NullPointerIsDefined: always outside address space 0.
pub fn null_is_valid(sx: &Sx<'_>, ty: Option<&LlvmType>) -> bool {
    if let Some(LlvmType::Pointer { address_space }) = ty.map(scalar)
        && *address_space != 0
    {
        return true;
    }
    sx.null_pointer_is_valid
}

/// What kind of global value a global is.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GlobalKind {
    Variable(crate::llvm_ir::GlobalId),
    Function(crate::llvm_ir::FunctionId),
    Alias,
    IFunc,
    /// A symbol the module's data does not define.
    Unknown,
}

/// What the rules read of Python's `GlobalValue`.
#[derive(Clone, Debug, PartialEq)]
pub struct GlobalValue {
    pub name: crate::bytes::ByteString,
    pub kind: GlobalKind,
    pub linkage: Linkage,
    pub visibility: Visibility,
    pub unnamed_addr: UnnamedAddr,
    /// `thread_local_mode`, which only variables and aliases have.
    pub thread_local_mode: Option<ThreadLocalMode>,
}

/// The global value of the module's data a symbol names; for a symbol it does not define, one
/// with default properties, as the global of a module without data.
fn lookup_global(sx: &Sx<'_>, name: &[u8]) -> GlobalValue {
    let mut glob = GlobalValue {
        name: name.into(),
        kind: GlobalKind::Unknown,
        linkage: Linkage::External,
        visibility: Visibility::Default,
        unnamed_addr: UnnamedAddr::None,
        thread_local_mode: None,
    };
    let Some(data) = sx.data else {
        return glob;
    };
    let Some(value) = data.named_global(name) else {
        return glob;
    };
    match data.value(value).map(|v| v.kind) {
        Ok(ValueKind::Global(id)) => {
            if let Ok(global) = data.global(id) {
                let properties = global.properties();
                glob.kind = GlobalKind::Variable(id);
                glob.linkage = properties.linkage;
                glob.visibility = properties.visibility;
                glob.unnamed_addr = properties.unnamed_addr;
                glob.thread_local_mode = properties.thread_local;
            }
        }
        Ok(ValueKind::Function(id)) => {
            if let Ok(function) = data.function(id) {
                let properties = function.properties();
                glob.kind = GlobalKind::Function(id);
                glob.linkage = properties.linkage;
                glob.visibility = properties.visibility;
                glob.unnamed_addr = properties.unnamed_addr;
            }
        }
        Ok(ValueKind::IndirectSymbol(id)) => {
            if let Ok(symbol) = data.indirect_symbol(id) {
                let properties = &symbol.properties;
                let alias = symbol.kind == crate::llvm_ir::IndirectSymbolKind::Alias;
                glob.kind = if alias {
                    GlobalKind::Alias
                } else {
                    GlobalKind::IFunc
                };
                glob.linkage = properties.linkage;
                glob.visibility = properties.visibility;
                glob.unnamed_addr = properties.unnamed_addr;
                glob.thread_local_mode = if alias { properties.thread_local } else { None };
            }
        }
        _ => {}
    }
    glob
}

pub fn global_value(sx: &Sx<'_>, term: &Term) -> Option<GlobalValue> {
    if let Some(constant) = as_constant(sx, term)
        && let Const::Global { name, .. } = &*constant
    {
        return Some(lookup_global(sx, name));
    }
    let value = term.value()?;
    if producer(sx, term, GenericOp::Global).is_some() {
        return matchers::global_symbol(sx.mir, value).map(|name| lookup_global(sx, name));
    }
    None
}

fn constant_nonzero(constant: &Const) -> bool {
    let Some(lanes) = int_lanes(constant) else {
        return false;
    };
    let defined: Vec<&IntLane> = lanes.iter().filter(|l| **l != IntLane::Poison).collect();
    !defined.is_empty()
        && defined
            .iter()
            .all(|lane| lane.int().is_some_and(|v| !v.is_zero()))
}

fn range_excludes_zero(sx: &Sx<'_>, term: &Term) -> bool {
    annotated_range(sx, term).is_some_and(|range| !range.contains_value(&BigInt::zero()))
}

/// The PHIs whose query is in progress on the way to a value (doc/generic_simplify.md, "PHIs
/// in progress"); for powers of two with the query's `or_zero`.
type NonzeroPhis = std::cell::RefCell<crate::hash::HashSet<ValueId>>;
type PowerPhis = std::cell::RefCell<crate::hash::HashSet<(ValueId, bool)>>;

/// LLVM's isKnownNonZero.
pub fn is_known_nonzero(sx: &Sx<'_>, term: &Term, depth: usize) -> bool {
    known_nonzero_in(sx, term, depth, &NonzeroPhis::default())
}

/// [`is_known_nonzero`] with the PHIs whose query is in progress on the way here; they count as
/// nonzero.
fn known_nonzero_in(sx: &Sx<'_>, term: &Term, depth: usize, phis: &NonzeroPhis) -> bool {
    let constant = as_constant(sx, term);
    let ty = term_type(sx, term);
    if let Some(constant) = constant {
        if matches!(
            *constant,
            Const::Null { .. } | Const::Undef { .. } | Const::Poison { .. }
        ) {
            return false;
        }
        if let Some(glob) = global_value(sx, term) {
            return glob.linkage != Linkage::ExternWeak && !null_is_valid(sx, ty.as_ref());
        }
        return constant_nonzero(&constant);
    }
    if let Some(glob) = global_value(sx, term) {
        return glob.linkage != Linkage::ExternWeak && !null_is_valid(sx, ty.as_ref());
    }
    if term.value().is_some_and(|v| phis.borrow().contains(&v)) {
        return true;
    }
    if depth >= MAX_DEPTH {
        return false;
    }
    let value = term.value().expect("AssertionError: not a constant");
    if let Some(index) = entry_argument(sx, term) {
        if argument_attribute(sx, index, "nonnull").is_some() {
            return true;
        }
        if let Some(crate::llvm_ir::Attribute::Integer { value, .. }) =
            argument_attribute(sx, index, "dereferenceable")
            && *value > 0
            && !null_is_valid(sx, ty.as_ref())
        {
            return true;
        }
    }
    if range_excludes_zero(sx, term) {
        return true;
    }
    if let Some(known) = known_bits(sx, term, depth)
        && known.one.bits() != 0
    {
        return true;
    }
    if phi_block(sx, term).is_some() {
        let values: Vec<ValueId> = incoming(sx, value)
            .into_iter()
            .map(|(_source, v)| v)
            .filter(|&v| v != value)
            .collect();
        phis.borrow_mut().insert(value);
        let answer = !values.is_empty()
            && values
                .iter()
                .all(|&v| known_nonzero_in(sx, &Term::Value(v), depth + 1, phis));
        phis.borrow_mut().remove(&value);
        return answer;
    }
    let ValueProducer::Operation(operation) = sx.mir.value(value).owner else {
        return false;
    };
    operation_nonzero(sx, operation, depth + 1, phis)
}

fn operation_nonzero(
    sx: &Sx<'_>,
    operation: OperationId,
    depth: usize,
    phis: &NonzeroPhis,
) -> bool {
    let Some(name) = GenericOp::from_id(sx.opcode(operation)) else {
        return false;
    };
    let operands: Vec<Term> = sx
        .operands(operation)
        .into_iter()
        .map(Term::Value)
        .collect();
    let flags = property_flags(sx, Props::Op(operation));
    let nonzero = |term: &Term| known_nonzero_in(sx, term, depth, phis);
    let result = || Term::Value(sx.mir.operation(operation).results()[0]);
    use GenericOp::*;
    match name {
        Alloca => !null_is_valid(sx, term_type(sx, &result()).as_ref()),
        Gep => {
            // An inbounds or nuw GEP of a nonnull pointer stays nonnull.
            let GenericProps::Gep(properties) = sx.generic(operation) else {
                panic!("a GEP without its properties");
            };
            let inbounds = properties.inbounds || properties.nuw;
            inbounds
                && !null_is_valid(sx, term_type(sx, &result()).as_ref())
                && nonzero(&operands[0])
        }
        Bitcast => nonzero(&operands[0]),
        Ptrtoint | Inttoptr => {
            let source_type = term_type(sx, &operands[0]);
            let result_type = term_type(sx, &result());
            if let (Some(source_type), Some(result_type)) = (source_type, result_type)
                && width(sx, &source_type) <= width(sx, &result_type)
            {
                return nonzero(&operands[0]);
            }
            false
        }
        Or => nonzero(&operands[0]) || nonzero(&operands[1]),
        Sext | Zext => nonzero(&operands[0]),
        Trunc | Shl => flags & (FLAG_NUW | FLAG_NSW) != 0 && nonzero(&operands[0]),
        Lshr | Ashr => {
            if flags & FLAG_EXACT != 0 {
                return nonzero(&operands[0]);
            }
            let known = known_bits(sx, &operands[0], depth);
            name == Ashr && known.is_some_and(|known| known.one.bit(u64::from(known.bits - 1)))
        }
        Udiv | Sdiv => flags & FLAG_EXACT != 0 && nonzero(&operands[0]),
        Add => nonzero_add(sx, &operands[0], &operands[1], flags, depth, phis),
        Sub | Xor => is_known_non_equal(sx, &operands[0], &operands[1], depth),
        Mul => {
            if flags & (FLAG_NSW | FLAG_NUW) != 0 {
                return nonzero(&operands[0]) && nonzero(&operands[1]);
            }
            let (left, right) = (
                known_bits(sx, &operands[0], depth),
                known_bits(sx, &operands[1], depth),
            );
            matches!((left, right), (Some(l), Some(r)) if l.one.bit(0) && r.one.bit(0))
        }
        Select => nonzero(&operands[1]) && nonzero(&operands[2]),
        // `!nonnull`, which llvm2mir keeps as an attribute.
        Load => match sx.generic(operation) {
            GenericProps::Load(properties) => properties.nonnull,
            _ => panic!("a load without its properties"),
        },
        Call | BuiltinCall | InlineAsmCall => {
            let Some((base, arguments)) = intrinsic(sx, &result()) else {
                return call_nonnull(sx, operation);
            };
            let argument = |index: usize| Term::Value(arguments[index]);
            match base.as_str() {
                "llvm.abs" | "llvm.bswap" | "llvm.bitreverse" | "llvm.ctpop" => {
                    nonzero(&argument(0))
                }
                "llvm.umax" | "llvm.uadd.sat" => nonzero(&argument(0)) || nonzero(&argument(1)),
                "llvm.umin" | "llvm.smin" | "llvm.smax" => {
                    nonzero(&argument(0)) && nonzero(&argument(1))
                }
                _ => false,
            }
        }
        _ => false,
    }
}

fn call_nonnull(sx: &Sx<'_>, operation: OperationId) -> bool {
    let (own, _callee) = call_return_attributes(sx, operation).expect("call properties");
    own.iter()
        .filter_map(attribute_of_data)
        .any(|a| a.name == "nonnull" && !a.is_string)
}

fn width(sx: &Sx<'_>, ty: &LlvmType) -> u64 {
    match scalar(ty) {
        LlvmType::Integer(bits) => u64::from(*bits),
        LlvmType::Pointer { address_space } => sx
            .layout
            .pointer_size_bits(*address_space)
            .expect("a pointer size"),
        _ => 0,
    }
}

/// LLVM's isNonZeroAdd.
fn nonzero_add(
    sx: &Sx<'_>,
    left: &Term,
    right: &Term,
    flags: u32,
    depth: usize,
    phis: &NonzeroPhis,
) -> bool {
    if flags & FLAG_NUW != 0 {
        return known_nonzero_in(sx, left, depth, phis) || known_nonzero_in(sx, right, depth, phis);
    }
    let (Some(left_known), Some(right_known)) =
        (known_bits(sx, left, depth), known_bits(sx, right, depth))
    else {
        return false;
    };
    let sign = u64::from(left_known.bits - 1);
    if left_known.zero.bit(sign) && right_known.zero.bit(sign) {
        return known_nonzero_in(sx, left, depth, phis) || known_nonzero_in(sx, right, depth, phis);
    }
    left_known.one.bit(sign) && right_known.one.bit(sign)
}

/// LLVM's getInvertibleOperands: operands of two equal one-to-one operations that are equal
/// exactly when the results are.
fn invertible_operands(
    sx: &Sx<'_>,
    first: OperationId,
    second: OperationId,
) -> Option<(Term, Term)> {
    let name = sx.opcode(first);
    if sx.opcode(second) != name {
        return None;
    }
    let name = GenericOp::from_id(name)?;
    let a: Vec<Term> = sx.operands(first).into_iter().map(Term::Value).collect();
    let b: Vec<Term> = sx.operands(second).into_iter().map(Term::Value).collect();
    let first_flags = property_flags(sx, Props::Op(first));
    let second_flags = property_flags(sx, Props::Op(second));
    let pair = |x: &Term, y: &Term| Some((x.clone(), y.clone()));
    use GenericOp::*;
    match name {
        Add | Sub | Xor => {
            if same(sx, &a[0], &b[0]) {
                return pair(&a[1], &b[1]);
            }
            if same(sx, &a[1], &b[1]) {
                return pair(&a[0], &b[0]);
            }
            if name != Sub {
                if same(sx, &a[0], &b[1]) {
                    return pair(&a[1], &b[0]);
                }
                if same(sx, &a[1], &b[0]) {
                    return pair(&a[0], &b[1]);
                }
            }
            None
        }
        Mul => {
            let factor = splat(sx, &a[1]);
            let both = first_flags & second_flags;
            if factor.is_some_and(|f| !f.is_zero())
                && same(sx, &a[1], &b[1])
                && (both & FLAG_NUW != 0 || both & FLAG_NSW != 0)
            {
                return pair(&a[0], &b[0]);
            }
            None
        }
        Shl => {
            let both = first_flags & second_flags;
            if same(sx, &a[1], &b[1]) && both & (FLAG_NUW | FLAG_NSW) != 0 {
                return pair(&a[0], &b[0]);
            }
            None
        }
        Ashr | Lshr => {
            if same(sx, &a[1], &b[1]) && first_flags & second_flags & FLAG_EXACT != 0 {
                return pair(&a[0], &b[0]);
            }
            None
        }
        Sext | Zext => {
            if term_type(sx, &a[0]) == term_type(sx, &b[0]) {
                return pair(&a[0], &b[0]);
            }
            None
        }
        _ => None,
    }
}

/// The two operands of a binary operation, as Python unpacks them.
fn two_operands(sx: &Sx<'_>, operation: OperationId) -> (Term, Term) {
    let operands = sx.operands(operation);
    let [first, second] = operands[..] else {
        panic!(
            "ValueError: too many values to unpack (expected 2, got {})",
            operands.len()
        );
    };
    (Term::Value(first), Term::Value(second))
}

/// LLVM's isModifyingBinopOfNonZero: `first` is `second op N` with a nonzero N, for op `add`,
/// `xor`, disjoint `or` and `sub`.
fn modifying_binop_of_nonzero(sx: &Sx<'_>, first: &Term, second: &Term, depth: usize) -> bool {
    let mut operation = None;
    for name in [
        GenericOp::Add,
        GenericOp::Xor,
        GenericOp::Or,
        GenericOp::Sub,
    ] {
        operation = producer(sx, first, name).map(|op| (op, name));
        if operation.is_some() {
            break;
        }
    }
    let Some((operation, name)) = operation else {
        return false;
    };
    if name == GenericOp::Or && property_flags(sx, Props::Op(operation)) & FLAG_DISJOINT == 0 {
        return false;
    }
    let (a, b) = two_operands(sx, operation);
    let other = if same(sx, second, &a) {
        b
    } else if same(sx, second, &b) && name != GenericOp::Sub {
        a
    } else {
        return false;
    };
    is_known_nonzero(sx, &other, depth + 1)
}

/// `second` is `first * C` (C not 0 or 1) or `first << C` (C not 0) without wrapping, and
/// `first` is nonzero.
fn non_equal_scaled(
    sx: &Sx<'_>,
    first: &Term,
    second: &Term,
    name: GenericOp,
    depth: usize,
) -> bool {
    let Some(operation) = producer(sx, second, name) else {
        return false;
    };
    let (a, b) = two_operands(sx, operation);
    let constant = splat(sx, &b);
    let Some(constant) = constant.filter(|_| same(sx, &a, first)) else {
        return false;
    };
    if property_flags(sx, Props::Op(operation)) & (FLAG_NUW | FLAG_NSW) == 0 {
        return false;
    }
    if name == GenericOp::Mul && (constant.is_zero() || constant.is_one()) {
        return false;
    }
    if name == GenericOp::Shl && constant.is_zero() {
        return false;
    }
    is_known_nonzero(sx, first, depth + 1)
}

fn owner_operation(term: &Term, sx: &Sx<'_>) -> Option<OperationId> {
    match sx.mir.value(term.value()?).owner {
        ValueProducer::Operation(operation) => Some(operation),
        ValueProducer::Block(_) => None,
    }
}

/// LLVM's isKnownNonEqual.
pub fn is_known_non_equal(sx: &Sx<'_>, first: &Term, second: &Term, depth: usize) -> bool {
    if same(sx, first, second) {
        return false;
    }
    if term_type(sx, first) != term_type(sx, second) || depth >= MAX_DEPTH {
        return false;
    }
    if let (Some(left_constant), Some(right_constant)) =
        (as_constant(sx, first), as_constant(sx, second))
        && let (Some(left_lanes), Some(right_lanes)) =
            (int_lanes(&left_constant), int_lanes(&right_constant))
    {
        assert_eq!(
            left_lanes.len(),
            right_lanes.len(),
            "ValueError: zip() arguments of different lengths"
        );
        return left_lanes
            .iter()
            .zip(&right_lanes)
            .all(|(x, y)| matches!((x, y), (IntLane::Int(x), IntLane::Int(y)) if x != y));
    }
    if let (Some(first_operation), Some(second_operation)) =
        (owner_operation(first, sx), owner_operation(second, sx))
        && let Some((x, y)) = invertible_operands(sx, first_operation, second_operation)
    {
        return is_known_non_equal(sx, &x, &y, depth + 1);
    }
    if modifying_binop_of_nonzero(sx, first, second, depth)
        || modifying_binop_of_nonzero(sx, second, first, depth)
    {
        return true;
    }
    for name in [GenericOp::Mul, GenericOp::Shl] {
        if non_equal_scaled(sx, first, second, name, depth)
            || non_equal_scaled(sx, second, first, name, depth)
        {
            return true;
        }
    }
    if let (Some(left), Some(right)) = (known_bits(sx, first, depth), known_bits(sx, second, depth))
        && ((&left.zero & &right.one).bits() != 0 || (&right.zero & &left.one).bits() != 0)
    {
        return true;
    }
    for (this, other) in [(first, second), (second, first)] {
        if let Some(select) = producer(sx, this, GenericOp::Select)
            && [1, 2].iter().all(|&index| {
                is_known_non_equal(
                    sx,
                    &Term::Value(sx.operand(select, index)),
                    other,
                    depth + 1,
                )
            })
        {
            return true;
        }
    }
    if let (Some(left_cast), Some(right_cast)) = (
        producer(sx, first, GenericOp::Ptrtoint),
        producer(sx, second, GenericOp::Ptrtoint),
    ) {
        return is_known_non_equal(
            sx,
            &Term::Value(sx.operand(left_cast, 0)),
            &Term::Value(sx.operand(right_cast, 0)),
            depth + 1,
        );
    }
    false
}

/// Intrinsics that return their pointer argument (getArgumentAliasingToReturnedPointer).
pub const POINTER_PRESERVING: [&str; 2] =
    ["llvm.launder.invariant.group", "llvm.strip.invariant.group"];

fn returned_argument(sx: &Sx<'_>, term: &Term) -> Option<ValueId> {
    let (name, arguments) = intrinsic(sx, term)?;
    if POINTER_PRESERVING.contains(&name.as_str()) {
        return arguments.first().copied();
    }
    None
}

/// LLVM's getUnderlyingObject: through GEPs, ptradds, pointer casts and the invariant-group
/// intrinsics.
pub fn underlying_object(sx: &Sx<'_>, term: &Term) -> Term {
    let mut term = term.clone();
    for _ in 0..MAX_DEPTH {
        let mut stepped = false;
        for name in [
            GenericOp::Gep,
            GenericOp::PtrAdd,
            GenericOp::Bitcast,
            GenericOp::AddrSpaceCast,
        ] {
            if let Some(operation) = producer(sx, &term, name) {
                term = Term::Value(sx.operand(operation, 0));
                stepped = true;
                break;
            }
        }
        if !stepped {
            let Some(returned) = returned_argument(sx, &term) else {
                return term;
            };
            term = Term::Value(returned);
        }
    }
    term
}

/// LLVM's getUnderlyingObjects: also through selects and PHIs.
pub fn underlying_objects(sx: &Sx<'_>, term: &Term) -> Vec<Term> {
    let mut result: Vec<Term> = Vec::new();
    let mut pending = vec![term.clone()];
    let mut seen: Vec<Term> = Vec::new();
    while !pending.is_empty() && seen.len() < 6 {
        let value = underlying_object(sx, &pending.pop().expect("a pending term"));
        if seen.iter().any(|other| value.is(other)) {
            continue;
        }
        seen.push(value.clone());
        if let Some(select) = producer(sx, &value, GenericOp::Select) {
            pending.push(Term::Value(sx.operand(select, 1)));
            pending.push(Term::Value(sx.operand(select, 2)));
            continue;
        }
        if phi_block(sx, &value).is_some() {
            let phi = value.value().expect("a PHI is a value");
            pending.extend(incoming(sx, phi).into_iter().map(|(_, v)| Term::Value(v)));
            continue;
        }
        result.push(value);
    }
    result.extend(pending);
    result
}

/// The `g.alloca` that `term` is the result of, or None.
pub fn is_alloca(sx: &Sx<'_>, term: &Term) -> Option<OperationId> {
    producer(sx, term, GenericOp::Alloca)
}

/// The global variable `term` is, if it is one.
pub fn global_variable(sx: &Sx<'_>, term: &Term) -> Option<GlobalValue> {
    global_value(sx, term).filter(|glob| matches!(glob.kind, GlobalKind::Variable(_)))
}

pub fn is_static_alloca(sx: &Sx<'_>, term: &Term) -> bool {
    let Some(alloca) = is_alloca(sx, term) else {
        return false;
    };
    let Some(function) = sx.function else {
        return false;
    };
    let count = as_constant(sx, &Term::Value(sx.operand(alloca, 0)));
    sx.mir.operation(alloca).block == function.entry(sx.mir)
        && count.is_some_and(|c| matches!(*c, Const::Int { .. }))
}

pub fn is_byval(sx: &Sx<'_>, term: &Term) -> bool {
    entry_argument(sx, term).is_some_and(|index| argument_attribute(sx, index, "byval").is_some())
}

pub fn is_dereferenceable_argument(sx: &Sx<'_>, term: &Term) -> bool {
    entry_argument(sx, term)
        .is_some_and(|index| argument_attribute(sx, index, "dereferenceable").is_some())
}

/// The LLVM function the callee operand of an ordinary call or invoke names
/// (`g.payload(operation.operands[0].value)` when it is a `Function`).
fn callee_function(sx: &Sx<'_>, operation: OperationId) -> Option<crate::llvm_ir::FunctionId> {
    let callee = *sx.mir.operation(operation).operands().first()?;
    let callee = matchers::operand_value(sx.mir, callee);
    let name = matchers::global_symbol(sx.mir, callee)?;
    declared_function(sx, name)
}

/// A call or invoke whose result is `noalias`: a fresh allocation, as LLVM's isNoAliasCall()
/// sees it.
pub fn is_noalias_call(sx: &Sx<'_>, term: &Term) -> bool {
    let Some(value) = term.value() else {
        return false;
    };
    let ValueProducer::Operation(operation) = sx.mir.value(value).owner else {
        return false;
    };
    let name = GenericOp::from_id(sx.opcode(operation));
    if !matches!(
        name,
        Some(
            GenericOp::Call | GenericOp::Invoke | GenericOp::BuiltinCall | GenericOp::InlineAsmCall
        )
    ) {
        return false;
    }
    let (own, callee) = call_return_attributes(sx, operation).expect("call properties");
    let mut attributes: Vec<AttributeView> = own
        .iter()
        .chain(callee)
        .filter_map(attribute_of_data)
        .collect();
    if matches!(name, Some(GenericOp::Call | GenericOp::Invoke))
        && let Some(function) = callee_function(sx, operation)
        && let Some(data) = sx.data
        && let Ok(function) = data.function(function)
    {
        attributes.extend(
            function
                .return_attributes()
                .iter()
                .map(|a| attribute_of_llvm(data.types(), a)),
        );
    }
    attributes
        .iter()
        .any(|a| a.name == "noalias" && !a.is_string)
}

/// LLVM's isAllocLikeFn: a call of a function marked as allocating.
pub fn is_alloc_like_call(sx: &Sx<'_>, term: &Term) -> bool {
    let Some(operation) = producer(sx, term, GenericOp::Call) else {
        return false;
    };
    let callee = sx.operand(operation, 0);
    if !matchers::matches(sx.mir, callee, &[GenericOp::Global]) {
        return false;
    }
    let Some(name) = matchers::global_symbol(sx.mir, callee) else {
        return false;
    };
    let (Some(function), Some(data)) = (declared_function(sx, name), sx.data) else {
        return false;
    };
    let Ok(function) = data.function(function) else {
        return false;
    };
    let mut attributes: Vec<AttributeView> = function
        .attributes()
        .iter()
        .map(|a| attribute_of_llvm(data.types(), a))
        .collect();
    for &group in function.attribute_groups() {
        if let Ok(group) = data.attribute_group(group) {
            attributes.extend(
                group
                    .attributes
                    .iter()
                    .flatten()
                    .map(|a| attribute_of_llvm(data.types(), a)),
            );
        }
    }
    for attribute in &attributes {
        if attribute.name == "allockind"
            && let AttributeArgument::Text(text) = &attribute.argument
        {
            let text = text.to_str().unwrap_or_default();
            let kinds: Vec<&str> = text.trim_matches('"').split(',').collect();
            if kinds.contains(&"alloc") {
                return true;
            }
        }
        if attribute.name == "allocsize" {
            return true;
        }
    }
    false
}

/// LLVM's isAllocDisjoint: storage no allocation call can return.
pub fn is_alloc_disjoint(sx: &Sx<'_>, term: &Term) -> bool {
    if is_alloca(sx, term).is_some() {
        return is_static_alloca(sx, term);
    }
    if let Some(glob) = global_value(sx, term) {
        return (matches!(glob.linkage, Linkage::Internal | Linkage::Private)
            || matches!(glob.visibility, Visibility::Hidden | Visibility::Protected)
            || glob.unnamed_addr == UnnamedAddr::Global)
            && glob.thread_local_mode.is_none();
    }
    is_byval(sx, term)
}

/// `layout.alloc_size()` of a MIR type; None where Python's raises LayoutError.
fn alloc_size(sx: &Sx<'_>, ty: &LlvmType) -> Option<BigInt> {
    let ty = ty.to_llvm()?;
    sx.layout
        .alloc_size(&ty.types, ty.get())
        .ok()
        .map(BigInt::from)
}

/// The smallest size of what `term` points to (getObjectSize in Min mode): allocas, globals,
/// byval and dereferenceable arguments.
pub fn object_size(sx: &Sx<'_>, term: &Term) -> Option<BigInt> {
    if let Some(alloca) = is_alloca(sx, term) {
        let count = as_constant(sx, &Term::Value(sx.operand(alloca, 0)))?;
        let Const::Int { value, .. } = &*count else {
            return None;
        };
        let GenericProps::Alloca(properties) = sx.generic(alloca) else {
            panic!("an alloca without its properties");
        };
        let allocated = super::context::logical_type(&properties.allocated_type)?;
        return Some(value * alloc_size(sx, &allocated)?);
    }
    if let Some(variable) = global_variable(sx, term) {
        if variable.linkage == Linkage::ExternWeak {
            return None;
        }
        let GlobalKind::Variable(id) = variable.kind else {
            unreachable!("a variable");
        };
        let global = sx.data?.global(id).ok()?;
        let data = sx.data?;
        return sx
            .layout
            .alloc_size(data.types(), data.ty(global.value_type))
            .ok()
            .map(BigInt::from);
    }
    if let Some(index) = entry_argument(sx, term) {
        if let Some(byval) = argument_attribute(sx, index, "byval")
            && let crate::llvm_ir::Attribute::Type { ty, .. } = byval
        {
            let data = sx.data?;
            return sx
                .layout
                .alloc_size(data.types(), data.ty(*ty))
                .ok()
                .map(BigInt::from);
        }
        if let Some(crate::llvm_ir::Attribute::Integer { value, .. }) =
            argument_attribute(sx, index, "dereferenceable")
        {
            return Some(BigInt::from(*value));
        }
    }
    None
}

const STRIPPED: [GenericOp; 4] = [
    GenericOp::Gep,
    GenericOp::PtrAdd,
    GenericOp::AddrSpaceCast,
    GenericOp::Bitcast,
];

/// A named type as the struct it names.
pub fn resolved(sx: &Sx<'_>, ty: &LlvmType) -> LlvmType {
    resolved_in(sx.data, ty)
}

/// [`resolved`] with the types of `data`.
pub fn resolved_in(data: Option<&crate::llvm_ir::Module>, ty: &LlvmType) -> LlvmType {
    match ty {
        LlvmType::Named(_) => {
            let body = ty.resolved().into_owned();
            if matches!(body, LlvmType::Named(_)) {
                crate::mir::with_identified_types(data, || ty.resolved().into_owned())
            } else {
                body
            }
        }
        other => other.clone(),
    }
}

/// The constant an index operand of a `g.gep` is as Python's `g.gep_of()` makes it: an
/// `I_IConst` of integer type, or the payload of an `I_Constant`.
fn gep_index_constant(sx: &Sx<'_>, value: ValueId) -> Option<crate::isel::simplify::constant::C> {
    let operation = sx.op(value)?;
    let name = GenericOp::from_id(sx.opcode(operation))?;
    match name {
        GenericOp::Iconst => {
            let ty = super::context::value_type(sx, value)?;
            let LlvmType::Integer(_) = ty else {
                return None;
            };
            let GenericProps::IConst(record) = sx.generic(operation) else {
                return None;
            };
            Some(Const::int(ty, record.value.clone()))
        }
        GenericOp::Constant => as_constant(sx, &Term::Value(value)),
        _ => None,
    }
}

/// Python's `signed_index` of `llvm_ir.gep`: the low bits as a signed index (including i1 true
/// == -1).
fn signed_index(value: &BigInt, bits: u32) -> BigInt {
    let value = value & super::context::mask(bits);
    if value >= BigInt::one() << (bits - 1) {
        value - (BigInt::one() << bits)
    } else {
        value
    }
}

/// The byte offset of a GEP whose indices are all constant, scalar or splat, also of vectors of
/// pointers; None for any other.
fn constant_gep_offset(sx: &Sx<'_>, operation: OperationId) -> Option<BigInt> {
    let GenericProps::Gep(properties) = sx.generic(operation) else {
        panic!("a GEP without its properties");
    };
    let mut ty = super::context::logical_type(&properties.source_element_type)?;
    let mut offset = BigInt::zero();
    for (position, index) in sx.operands(operation).into_iter().skip(1).enumerate() {
        let constant = gep_index_constant(sx, index)?;
        let amount = super::context::splat_of(&constant);
        let LlvmType::Integer(index_bits) = scalar(constant.ty()) else {
            return None;
        };
        let amount = signed_index(&amount?, *index_bits);
        if position == 0 {
            offset += &amount * alloc_size(sx, &ty)?;
            continue;
        }
        let body = resolved(sx, &ty);
        match &body {
            LlvmType::Struct { fields, .. } => {
                // Python indexes lists from the end for a negative index.
                let count = BigInt::from(fields.len());
                let field = if amount < BigInt::zero() {
                    &amount + &count
                } else {
                    amount.clone()
                };
                let field = field.to_usize().filter(|&f| f < fields.len())?;
                let layout = {
                    let t = ty.to_llvm()?;
                    sx.layout.struct_layout(&t.types, t.get())
                }
                .ok()?;
                offset += BigInt::from(*layout.field_offsets.get(field)?);
                ty = fields[field].clone();
            }
            LlvmType::Array { element, .. } | LlvmType::Vector { element, .. } => {
                ty = (**element).clone();
                offset += &amount * alloc_size(sx, &ty)?;
            }
            _ => return None,
        }
    }
    Some(offset)
}

/// The base of `value` and its constant byte offset, through GEPs and ptradds with constant
/// offsets and through pointer casts, as LLVM's stripAndAccumulateConstantOffsets;
/// `inbounds_only` stops at a GEP that is not inbounds, `invariant_group` looks through the
/// invariant-group intrinsics.
pub fn strip_offsets(
    sx: &Sx<'_>,
    value: ValueId,
    inbounds_only: bool,
    invariant_group: bool,
) -> (ValueId, BigInt) {
    let mut value = value;
    let mut offset = BigInt::zero();
    loop {
        let term = Term::Value(value);
        let found = sx
            .op(value)
            .and_then(|op| GenericOp::from_id(sx.opcode(op)).map(|name| (op, name)))
            .filter(|(_, name)| STRIPPED.contains(name));
        let Some((operation, name)) = found else {
            let returned = if invariant_group {
                returned_argument(sx, &term)
            } else {
                None
            };
            match returned {
                None => return (value, offset),
                Some(returned) => {
                    value = returned;
                    continue;
                }
            }
        };
        if name == GenericOp::Gep {
            let GenericProps::Gep(properties) = sx.generic(operation) else {
                panic!("a GEP without its properties");
            };
            if inbounds_only && !properties.inbounds {
                return (value, offset);
            }
            let Some(constant) = constant_gep_offset(sx, operation) else {
                return (value, offset);
            };
            offset += constant;
        } else if name == GenericOp::PtrAdd {
            if inbounds_only {
                return (value, offset);
            }
            let step = Term::Value(sx.operand(operation, 1));
            let amount = splat(sx, &step);
            let step_type = term_type(sx, &step);
            let (Some(amount), Some(LlvmType::Integer(bits))) =
                (amount, step_type.as_ref().map(scalar))
            else {
                return (value, offset);
            };
            offset += signed(&amount, *bits);
        }
        value = sx.operand(operation, 0);
    }
}

fn constant_power_of_two(sx: &Sx<'_>, term: &Term, or_zero: bool) -> bool {
    let Some(lanes) = as_constant(sx, term).and_then(|c| int_lanes(&c)) else {
        return false;
    };
    let defined: Vec<&IntLane> = lanes.iter().filter(|l| **l != IntLane::Poison).collect();
    !defined.is_empty()
        && defined.iter().all(|lane| {
            lane.int().is_some_and(|value| {
                (value & (value - BigInt::one())).is_zero() && (!value.is_zero() || or_zero)
            })
        })
}

/// LLVM's isKnownToBeAPowerOfTwo (or zero, if `or_zero`).
pub fn is_known_power_of_two(sx: &Sx<'_>, term: &Term, or_zero: bool, depth: usize) -> bool {
    power_of_two_in(sx, term, or_zero, depth, &PowerPhis::default())
}

/// [`is_known_power_of_two`] with the PHIs whose query is in progress on the way here, with its
/// `or_zero`; they count as powers of two: one asked without zero also for a query that allows
/// it, not the other way round.
fn power_of_two_in(
    sx: &Sx<'_>,
    term: &Term,
    or_zero: bool,
    depth: usize,
    phis: &PowerPhis,
) -> bool {
    if constant_power_of_two(sx, term, or_zero) {
        return true;
    }
    let Term::Value(value) = term else {
        return false;
    };
    // 1 << X and SignMask >> X: the bit shifted out would be poison.
    if let Some(shift) = producer(sx, term, GenericOp::Shl)
        && splat(sx, &Term::Value(sx.operand(shift, 0))).is_some_and(|v| v.is_one())
    {
        return true;
    }
    let shift = producer(sx, term, GenericOp::Lshr);
    let bits = match term_type(sx, term).as_ref().map(scalar) {
        Some(LlvmType::Integer(bits)) => Some(*bits),
        _ => None,
    };
    if let (Some(shift), Some(bits)) = (shift, bits)
        && splat(sx, &Term::Value(sx.operand(shift, 0)))
            .is_some_and(|v| v == BigInt::one() << (bits - 1))
    {
        return true;
    }
    {
        let phis = phis.borrow();
        if phis.contains(&(*value, false)) || (or_zero && phis.contains(&(*value, true))) {
            return true;
        }
    }
    if depth >= MAX_DEPTH {
        return false;
    }
    let depth = depth + 1;
    if phi_block(sx, term).is_some() {
        let values: Vec<ValueId> = incoming(sx, *value)
            .into_iter()
            .map(|(_source, v)| v)
            .filter(|v| v != value)
            .collect();
        let key = (*value, or_zero);
        phis.borrow_mut().insert(key);
        let answer = !values.is_empty()
            && values
                .iter()
                .all(|&v| power_of_two_in(sx, &Term::Value(v), or_zero, depth, phis));
        phis.borrow_mut().remove(&key);
        return answer;
    }
    let ValueProducer::Operation(operation) = sx.mir.value(*value).owner else {
        return false;
    };
    let Some(name) = GenericOp::from_id(sx.opcode(operation)) else {
        return false;
    };
    let operands: Vec<Term> = sx
        .operands(operation)
        .into_iter()
        .filter(|&v| !sx.is_state(v))
        .map(Term::Value)
        .collect();
    let flags = property_flags(sx, Props::Op(operation));
    let power = |term: &Term, or_zero: bool| power_of_two_in(sx, term, or_zero, depth, phis);
    use GenericOp::*;
    match name {
        Zext => power(&operands[0], or_zero),
        Trunc => or_zero && power(&operands[0], or_zero),
        Shl => {
            if or_zero || flags & (FLAG_NUW | FLAG_NSW) != 0 {
                return power(&operands[0], or_zero);
            }
            false
        }
        Lshr => {
            if or_zero || flags & FLAG_EXACT != 0 {
                return power(&operands[0], or_zero);
            }
            false
        }
        Udiv => flags & FLAG_EXACT != 0 && power(&operands[0], or_zero),
        Mul => {
            power(&operands[1], or_zero)
                && power(&operands[0], or_zero)
                && (or_zero || is_known_nonzero(sx, term, depth))
        }
        And => {
            if or_zero && (power(&operands[1], true) || power(&operands[0], true)) {
                return true;
            }
            if is_known_negation(sx, &operands[0], &operands[1], false) {
                return or_zero || is_known_nonzero(sx, &operands[0], depth);
            }
            false
        }
        Select => power(&operands[1], or_zero) && power(&operands[2], or_zero),
        Call | BuiltinCall | InlineAsmCall => {
            let Some((base, arguments)) = intrinsic(sx, term) else {
                return false;
            };
            let argument = |index: usize| Term::Value(arguments[index]);
            match base.as_str() {
                "llvm.umax" | "llvm.umin" | "llvm.smax" | "llvm.smin" => {
                    power(&argument(0), or_zero) && power(&argument(1), or_zero)
                }
                "llvm.bitreverse" | "llvm.bswap" => power(&argument(0), or_zero),
                _ => false,
            }
        }
        _ => false,
    }
}
