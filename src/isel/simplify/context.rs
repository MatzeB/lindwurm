//! What every simplification rule shares: the context, recursive queries, and reading operands,
//! flags and constants (Python's `isel/simplify/context.py`).
//!
//! A rule gets [`Term`]s: MIR values, or LLVM constants a recursive query returned for an
//! operation that was never built. Helpers here accept both, so rules need not care which they
//! have. Constants are not uniqued, so [`same`] compares constants by content where LLVM
//! compares pointers.
use super::constant::{C, Const};
use crate::bytes::ByteStrExt;
use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use crate::hash::HashMap;
use crate::ir::{BlockId, OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::invoke_results::{invoke_result_reaches, is_invoke_result};
use crate::mir::{Context, DataValue, GenericOp, LlvmType, MIFunction, Type};
use num_bigint::BigInt;
use num_traits::{One, Signed, Zero};
use std::cell::RefCell;
use std::rc::Rc;

/// How deep LLVM's InstructionSimplify recurses from a public entry point.
pub const RECURSION_LIMIT: u32 = 3;

/// A MIR value or a constant.
#[derive(Clone, Debug)]
pub enum Term {
    Value(ValueId),
    Const(C),
}

impl From<ValueId> for Term {
    fn from(value: ValueId) -> Self {
        Self::Value(value)
    }
}
impl From<C> for Term {
    fn from(constant: C) -> Self {
        Self::Const(constant)
    }
}

impl Term {
    pub fn value(&self) -> Option<ValueId> {
        match self {
            Self::Value(value) => Some(*value),
            Self::Const(_) => None,
        }
    }
    /// Python's `is`: the same value, or the same constant object.
    pub fn is(&self, other: &Term) -> bool {
        match (self, other) {
            (Self::Value(a), Self::Value(b)) => a == b,
            (Self::Const(a), Self::Const(b)) => Rc::ptr_eq(a, b),
            _ => false,
        }
    }
}

/// What a rule returns: an existing value, or a constant the caller materializes.
pub type Simplified = Term;

/// The properties of an operation a query asks about: what LLVM passes to simplifyBinOp,
/// simplifyICmpInst and the like besides operands.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct QueryProperties {
    pub flags: u32,
    pub predicate: Option<Predicate>,
}

/// What a rule knows of the properties of the operation: those of an existing operation, those
/// a query asks about, or none (Python's `properties: object`).
#[derive(Clone, Copy, Debug, Default)]
pub enum Props {
    #[default]
    None,
    Op(OperationId),
    Query(QueryProperties),
    /// The property record of an existing operation, where Python passes
    /// `operation.properties` rather than the operation: neither an `Operation` nor
    /// `QueryProperties`, so it has no flags and no predicate, and rules that want an
    /// `Operation` do not see one; only what reads the record itself (`builtin_name()`) does.
    Record(OperationId),
}

impl From<QueryProperties> for Props {
    fn from(properties: QueryProperties) -> Self {
        Self::Query(properties)
    }
}

pub type SimplifyRule = fn(&mut Sx<'_>, &[Term], &LlvmType, Props) -> Option<Simplified>;

/// The LLVM function the MIR came from, for argument attributes.
#[derive(Clone, Copy, Debug)]
pub struct Source {
    pub function: crate::llvm_ir::FunctionId,
}

/// Python's `SimplifyContext`, with the MIR it reads.
pub struct Sx<'a> {
    pub mir: &'a Context,
    pub layout: &'a crate::llvm_ir::DataLayout,
    /// The module's data: globals, declarations, intrinsic declarations.
    pub data: Option<&'a crate::llvm_ir::Module>,
    /// The function's `null_pointer_is_valid`: null may then be dereferenced.
    pub null_pointer_is_valid: bool,
    /// The rule table; [`query`] dispatches through it.
    pub rules: fn(GenericOp) -> Option<SimplifyRule>,
    /// Set once scalar operations are legalized: new constants then take the forms legalization
    /// gives them.
    pub legalized: bool,
    /// LLVM's MaxRecurse: how many more levels of queries a rule may start.
    pub recurse: u32,
    /// The block of the operation simplified, for rules that use dominating conditions.
    pub block: Option<BlockId>,
    /// Whether undef may be refined (LLVM's CanUseUndef).
    pub use_undef: bool,
    /// The function simplified in, for dominance; without it, rules that need dominance do not
    /// apply (the construction-time simplifier has none).
    pub function: Option<&'a MIFunction>,
    /// The LLVM function the MIR came from, for argument attributes.
    pub source: Option<Source>,
    /// The function the MIR belongs to, whatever the context (Python's `block.parent`): its exit
    /// block has no PHIs, and its declaration marks `noundef` arguments.
    pub home: Option<&'a MIFunction>,
    /// The LLVM declaration of `home` (Python's `function.declaration`).
    pub home_source: Option<Source>,
    /// The operation simplified, if it exists.
    pub position: Option<OperationId>,
    pub state: &'a SimplifyState,
}

/// What a simplification context computes once and keeps across operations: the dominator tree
/// (the simplifier never changes control flow) and the constants read from MIR, so that each
/// `g.constant` reads as one object as in Python.
#[derive(Default)]
pub struct SimplifyState {
    pub dominators: RefCell<Option<Rc<DominatorTree<BlockId>>>>,
    /// The result-less assume calls, indexed by what they compare; this context cannot rewrite
    /// them (`conditions.rs`).
    pub assumptions: RefCell<Option<super::conditions::AssumptionIndex>>,
    constants: RefCell<HashMap<OperationId, Option<C>>>,
    /// The constants of all other operations, for [`same`] alone: a constant read there is
    /// compared and dropped, so sharing one cannot be seen.
    compared: RefCell<HashMap<OperationId, Option<C>>>,
    types: RefCell<HashMap<ValueId, Option<LlvmType>>>,
    /// The constants Python's constant pool owns (`pooled`), by their text: there, every
    /// `g.constant` of one such literal holds the same LLVM object, and [`same`] compares
    /// identities.
    pooled: RefCell<HashMap<crate::bytes::ByteString, C>>,
    /// The initializers of globals read for load folding, read once (`load.rs`): for the module,
    /// where the state shares them ([`Self::sharing`]).
    pub initializers: Initializers,
}

/// The initializers of a module's globals as constants, read once. Printing one names the values
/// of the whole module, and a large module has many functions that load from many of its globals;
/// the initializers do not change once the module's functions are MIR
/// (`mir::Module::initializers`), and neither do the names and constants they print with.
pub type Initializers = std::rc::Rc<RefCell<InitializerCache>>;

#[derive(Default, Debug)]
pub struct InitializerCache {
    pub constants: HashMap<crate::llvm_ir::GlobalId, Option<C>>,
    /// The printer's naming of the module: the transfer's, where the driver transfers LLVM
    /// functions (the stripped definitions keep the labels a `blockaddress` names), else made
    /// for the first initializer read.
    pub printing: Option<crate::llvm_print::PrintState>,
}

impl SimplifyState {
    /// A state that reads the initializers into `initializers`, if given, and into its own map
    /// otherwise.
    pub fn sharing(initializers: Option<&Initializers>) -> Self {
        Self {
            initializers: initializers.cloned().unwrap_or_default(),
            ..Self::default()
        }
    }
    /// Forget the constants and types read, once operations may have changed.
    pub fn forget(&self) {
        self.constants.borrow_mut().clear();
        self.compared.borrow_mut().clear();
        self.types.borrow_mut().clear();
    }
}

impl<'a> Sx<'a> {
    pub fn op(&self, value: ValueId) -> Option<OperationId> {
        matchers::defining_op(self.mir, value)
    }
    pub fn opcode(&self, op: OperationId) -> crate::ir::OpId {
        self.mir.opcode(op)
    }
    /// The operand values of an operation, state included.
    pub fn operands(&self, op: OperationId) -> Vec<ValueId> {
        self.mir
            .operation(op)
            .operands()
            .iter()
            .map(|&o| matchers::operand_value(self.mir, o))
            .collect()
    }
    pub fn operand(&self, op: OperationId, index: usize) -> ValueId {
        matchers::operand_value(self.mir, self.mir.operation(op).operands()[index])
    }
    pub fn generic(&self, op: OperationId) -> &'a GenericProps {
        matchers::generic(self.mir, op)
    }
    pub fn is_state(&self, value: ValueId) -> bool {
        self.mir.value(value).ty == Type::State
    }
}

/// The dominator tree of the context's function, computed once.
pub fn dominator_tree(sx: &Sx<'_>) -> Option<Rc<DominatorTree<BlockId>>> {
    let function = sx.function?;
    let mut cached = sx.state.dominators.borrow_mut();
    if cached.is_none() {
        let entry = function.entry(sx.mir)?;
        let mir = sx.mir;
        *cached = Some(Rc::new(compute_dominator_tree(
            entry,
            |b| mir.predecessors(b),
            |b| mir.successors(b),
        )));
    }
    cached.clone()
}

/// Simplify an operation that does not exist, unflagged unless `properties` say otherwise,
/// with `recurse` levels left below it (LLVM's simplifyBinOp, simplifyCmpInst and
/// simplifyCastInst). `block` replaces the context block; `use_undef = false` forbids undef
/// refinement below.
pub fn query(
    sx: &mut Sx<'_>,
    name: GenericOp,
    operands: &[Term],
    ty: &LlvmType,
    recurse: u32,
    properties: Props,
) -> Option<Simplified> {
    query_in(sx, name, operands, ty, recurse, properties, None, true)
}

#[allow(clippy::too_many_arguments)] // Python's query() with its keyword arguments
pub fn query_in(
    sx: &mut Sx<'_>,
    name: GenericOp,
    operands: &[Term],
    ty: &LlvmType,
    recurse: u32,
    properties: Props,
    block: Option<BlockId>,
    use_undef: bool,
) -> Option<Simplified> {
    let rule = (sx.rules)(name)?;
    let saved = (sx.recurse, sx.block, sx.use_undef);
    sx.recurse = recurse;
    if block.is_some() {
        sx.block = block;
    }
    sx.use_undef = sx.use_undef && use_undef;
    let result = rule(sx, operands, ty, properties);
    (sx.recurse, sx.block, sx.use_undef) = saved;
    result
}

/// The LLVM type of a generic MIR value type, legalized or not.
pub fn logical_type(ty: &Type) -> Option<LlvmType> {
    match ty.unconstrained() {
        Type::Llvm(text) => Some(LlvmType::from_mir_text(text)),
        Type::Scalar {
            source: None, bits, ..
        } => Some(LlvmType::Integer(*bits)),
        Type::Scalar {
            source: Some(source),
            ..
        } => Some(LlvmType::from_mir_text(source)),
        _ => None,
    }
}

/// The logical type of a value, read once.
pub fn value_type(sx: &Sx<'_>, value: ValueId) -> Option<LlvmType> {
    if let Some(known) = sx.state.types.borrow().get(&value) {
        return known.clone();
    }
    let ty = logical_type(&sx.mir.value(value).ty);
    sx.state.types.borrow_mut().insert(value, ty.clone());
    ty
}

pub fn term_type(sx: &Sx<'_>, term: &Term) -> Option<LlvmType> {
    match term {
        Term::Const(constant) => Some(constant.ty().clone()),
        Term::Value(value) => value_type(sx, *value),
    }
}

/// The constant a generic MIR value is, or None if it is not one. The constant of a
/// `g.constant` or `g.global` is read once, so that it is one object as in Python.
pub fn constant_value(sx: &Sx<'_>, value: ValueId) -> Option<C> {
    let op = sx.op(value)?;
    let opcode = GenericOp::from_id(sx.opcode(op))?;
    if matches!(opcode, GenericOp::Constant | GenericOp::Global) {
        if let Some(known) = sx.state.constants.borrow().get(&op) {
            return known.clone();
        }
        let constant = read_constant(sx.mir, value).map(|constant| pool(sx, op, constant));
        sx.state.constants.borrow_mut().insert(op, constant.clone());
        return constant;
    }
    read_constant(sx.mir, value)
}

/// [`constant_value`] without a simplification context: every read makes a new constant.
pub fn read_constant(mir: &Context, value: ValueId) -> Option<C> {
    let op = matchers::defining_op(mir, value)?;
    let opcode = GenericOp::from_id(mir.opcode(op))?;
    let value_type = || logical_type(&mir.value(value).ty);
    match opcode {
        GenericOp::Constant | GenericOp::Global => read_source(mir, op, value_type()),
        GenericOp::Iconst => {
            let GenericProps::IConst(record) = matchers::generic(mir, op) else {
                return None;
            };
            match value_type()? {
                ty @ LlvmType::Pointer { .. } => record.value.is_zero().then(|| Const::null(ty)),
                ty @ LlvmType::Integer(_) => Some(Const::int(ty, record.value.clone())),
                _ => None,
            }
        }
        GenericOp::Fconst => {
            let GenericProps::FConst(record) = matchers::generic(mir, op) else {
                return None;
            };
            let ty = value_type()?;
            let bits =
                crate::llvm_text::floating::parse_value_literal(ty.to_llvm()?.get(), &record.text)?;
            Some(Const::fp(ty, bits))
        }
        // ARBITRARY is legalized undef and poison: no use may rely on its bits.
        GenericOp::Poison => Some(Const::poison(value_type()?)),
        GenericOp::Undef | GenericOp::Arbitrary => Some(Const::undef(value_type()?)),
        _ => None,
    }
}

/// The shared object for a `g.constant` that Python's constant pool owns, else `constant`.
fn pool(sx: &Sx<'_>, op: OperationId, constant: C) -> C {
    if !pooled(&constant) {
        return constant;
    }
    let GenericProps::LlvmSource(source) = matchers::generic(sx.mir, op) else {
        return constant;
    };
    let Some(DataValue::String(text)) = source.attributes.get("constant") else {
        return constant;
    };
    sx.state
        .pooled
        .borrow_mut()
        .entry(text.clone())
        .or_insert(constant)
        .clone()
}

/// Whether Python's constant pool owns a constant like this one (`llvm_ir/constant_pool.py`):
/// literals, and aggregates and expressions whose operands it owns. An expression over a global
/// is a value of its own wherever the IR text writes it.
fn pooled(constant: &Const) -> bool {
    match constant {
        Const::Int { .. }
        | Const::Fp { .. }
        | Const::Null { .. }
        | Const::Zero { .. }
        | Const::Undef { .. }
        | Const::Poison { .. }
        | Const::DataArray { .. } => true,
        Const::Vector { lanes: items, .. }
        | Const::Array {
            elements: items, ..
        }
        | Const::Struct { fields: items, .. } => items.iter().all(|item| pooled(item)),
        Const::Expr(expr) => expr.operands.iter().all(|operand| pooled(operand)),
        Const::Splat { .. } | Const::Global { .. } | Const::Other { .. } => false,
    }
}

fn read_source(mir: &Context, op: OperationId, ty: Option<LlvmType>) -> Option<C> {
    let GenericProps::LlvmSource(source) = matchers::generic(mir, op) else {
        return None;
    };
    match &source.payload {
        DataValue::Symbol(name) | DataValue::TypedSymbol(_, name) => {
            return Some(Rc::new(Const::Global {
                ty: ty?,
                name: name.clone(),
            }));
        }
        _ => {}
    }
    let Some(DataValue::String(text)) = source.attributes.get("constant") else {
        return None;
    };
    Const::parse_typed(text.to_str()?)
}

pub fn as_constant(sx: &Sx<'_>, term: &Term) -> Option<C> {
    match term {
        Term::Const(constant) => Some(constant.clone()),
        Term::Value(value) => constant_value(sx, *value),
    }
}

/// The `name` operation defining `term`, if one does.
pub fn producer(sx: &Sx<'_>, term: &Term, name: GenericOp) -> Option<OperationId> {
    let value = term.value()?;
    let op = sx.op(value)?;
    (sx.opcode(op) == name.id()).then_some(op)
}

/// The instruction flags (`FLAG_NUW`, ...) of an operation, or of the properties a query asks
/// about.
pub fn property_flags(sx: &Sx<'_>, subject: Props) -> u32 {
    match subject {
        Props::Op(op) => match sx.generic(op) {
            GenericProps::BinOp(r) => r.flags.0,
            GenericProps::Cast(r) => r.flags.0,
            GenericProps::Compare(r) => r.flags.0,
            GenericProps::Call(r) => r.flags.0,
            GenericProps::BuiltinCall(r) => r.flags.0,
            GenericProps::InlineAsmCall(r) => r.flags.0,
            GenericProps::FNeg(r) => r.flags.0,
            GenericProps::Select(r) => r.flags.0,
            _ => 0,
        },
        Props::Query(query) => query.flags,
        Props::None | Props::Record(_) => 0,
    }
}

/// The comparison predicate of an operation, or of a query.
pub fn property_predicate(sx: &Sx<'_>, subject: Props) -> Option<Predicate> {
    match subject {
        Props::Op(op) => match sx.generic(op) {
            GenericProps::Compare(r) => Some(r.pred),
            _ => None,
        },
        Props::Query(query) => query.predicate,
        Props::None | Props::Record(_) => None,
    }
}

pub fn scalar(ty: &LlvmType) -> &LlvmType {
    match ty {
        LlvmType::Vector { element, .. } => element,
        other => other,
    }
}

/// The element count of a vector type, or 1.
pub fn lane_count(ty: &LlvmType) -> usize {
    match ty {
        LlvmType::Vector { count, .. } => *count as usize,
        _ => 1,
    }
}

/// `2^bits - 1`.
pub fn mask(bits: u32) -> BigInt {
    (BigInt::one() << bits) - 1
}

/// `value` modulo 2^bits.
pub fn modulo(value: &BigInt, bits: u32) -> BigInt {
    if value.sign() != num_bigint::Sign::Minus && value.bits() <= u64::from(bits) {
        return value.clone();
    }
    value & mask(bits)
}

/// `value` modulo 2^bits as the constant of an iN holds it: signed, except that an i1 holds 0
/// or 1.
pub fn signed(value: &BigInt, bits: u32) -> BigInt {
    let mut value = modulo(value, bits);
    if bits > 1 && value >= BigInt::one() << (bits - 1) {
        value -= BigInt::one() << bits;
    }
    value
}

/// An integer lane: its value modulo 2^bits, or the undef or poison it is.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum IntLane {
    Int(BigInt),
    Undef,
    Poison,
}

impl IntLane {
    /// Python's `isinstance(lane, UndefValue)`.
    pub fn is_undef(&self) -> bool {
        !matches!(self, Self::Int(_))
    }
    pub fn int(&self) -> Option<&BigInt> {
        match self {
            Self::Int(value) => Some(value),
            _ => None,
        }
    }
}

/// The lanes of an integer or fixed integer vector constant; a scalar is one lane. None for
/// other constants, also for undef and poison as a whole.
pub fn int_lanes(constant: &Const) -> Option<Vec<IntLane>> {
    let ty = constant.ty();
    let LlvmType::Integer(bits) = scalar(ty) else {
        return None;
    };
    let bits = *bits;
    if let Const::Int { value, .. } = constant {
        return Some(vec![IntLane::Int(modulo(value, bits))]);
    }
    let LlvmType::Vector {
        count,
        scalable: false,
        ..
    } = ty
    else {
        return None;
    };
    match constant {
        Const::Zero { .. } => Some(vec![IntLane::Int(BigInt::zero()); *count as usize]),
        Const::Vector { lanes, .. } => lanes
            .iter()
            .map(|lane| match &**lane {
                Const::Poison { .. } => Some(IntLane::Poison),
                Const::Undef { .. } => Some(IntLane::Undef),
                Const::Int { value, .. } => Some(IntLane::Int(modulo(value, bits))),
                _ => None,
            })
            .collect(),
        _ => None,
    }
}

fn lane_constant(lane: &IntLane, ty: &LlvmType) -> C {
    match lane {
        IntLane::Poison => Const::poison(ty.clone()),
        IntLane::Undef => Const::undef(ty.clone()),
        IntLane::Int(value) => {
            let bits = ty.integer_bits().expect("an integer type");
            Const::int(ty.clone(), signed(value, bits))
        }
    }
}

/// The constant of integer or integer vector type `ty` with these lanes, in the form LLVM's
/// uniquing would give it.
pub fn int_constant(lanes: &[IntLane], ty: &LlvmType) -> C {
    let element = scalar(ty);
    if !ty.is_vector() {
        assert_eq!(lanes.len(), 1);
        return lane_constant(&lanes[0], ty);
    }
    if lanes.iter().all(|lane| *lane == IntLane::Poison) {
        return Const::poison(ty.clone());
    }
    if lanes.iter().all(IntLane::is_undef) {
        return Const::undef(ty.clone());
    }
    if lanes
        .iter()
        .all(|lane| matches!(lane, IntLane::Int(v) if v.is_zero()))
    {
        return Const::zero_aggregate(ty.clone());
    }
    Rc::new(Const::Vector {
        ty: ty.clone(),
        lanes: lanes
            .iter()
            .map(|lane| lane_constant(lane, element))
            .collect(),
    })
}

/// Constant::getNullValue: zero, null, +0.0 or a zero aggregate.
pub fn null_of(ty: &LlvmType) -> Option<C> {
    match ty {
        LlvmType::Vector { .. } | LlvmType::Struct { .. } | LlvmType::Array { .. } => {
            Some(Const::zero_aggregate(ty.clone()))
        }
        LlvmType::Integer(_) => Some(Const::int(ty.clone(), 0)),
        LlvmType::Pointer { .. } => Some(Const::null(ty.clone())),
        ty if is_float_format(ty) => Some(Const::fp(ty.clone(), 0)),
        _ => None,
    }
}

/// Python's `typ in FORMATS`: the IEEE-like formats and x87's, not `ppc_fp128`.
pub fn is_float_format(ty: &LlvmType) -> bool {
    matches!(
        ty,
        LlvmType::Half
            | LlvmType::BFloat
            | LlvmType::Float
            | LlvmType::Double
            | LlvmType::X86Fp80
            | LlvmType::Fp128
    )
}

/// The lanes of a fixed vector constant as constants of the element type; a scalar is its own
/// single lane.
pub fn constant_elements(constant: &C) -> Option<Vec<C>> {
    let ty = constant.ty();
    let LlvmType::Vector {
        count,
        scalable,
        element,
    } = ty
    else {
        return Some(vec![constant.clone()]);
    };
    if *scalable {
        return None;
    }
    let count = *count as usize;
    match &**constant {
        Const::Poison { .. } => Some(
            (0..count)
                .map(|_| Const::poison((**element).clone()))
                .collect(),
        ),
        Const::Undef { .. } => Some(
            (0..count)
                .map(|_| Const::undef((**element).clone()))
                .collect(),
        ),
        Const::Zero { .. } => {
            let null = null_of(element)?;
            Some(vec![null; count])
        }
        Const::Vector { lanes, .. } => Some(lanes.clone()),
        _ => None,
    }
}

/// The constant with these lanes, in the form LLVM's uniquing gives it.
pub fn vector_constant(elements: Vec<C>, ty: &LlvmType) -> C {
    if !ty.is_vector() {
        assert_eq!(elements.len(), 1);
        return elements.into_iter().next().unwrap();
    }
    if elements.iter().all(|e| e.is_poison()) {
        return Const::poison(ty.clone());
    }
    if elements.iter().all(|e| e.is_undef_or_poison()) {
        return Const::undef(ty.clone());
    }
    if elements.iter().all(|e| is_null_constant(e)) {
        return Const::zero_aggregate(ty.clone());
    }
    Rc::new(Const::Vector {
        ty: ty.clone(),
        lanes: elements,
    })
}

fn is_null_constant(constant: &Const) -> bool {
    match constant {
        Const::Int { value, .. } => value.is_zero(),
        Const::Fp { bits, .. } => *bits == 0,
        Const::Null { .. } => true,
        _ => false,
    }
}

/// The value modulo 2^bits of every lane of an integer constant, poison lanes aside, as LLVM's
/// constant matchers see it.
pub fn splat(sx: &Sx<'_>, term: &Term) -> Option<BigInt> {
    let constant = as_constant(sx, term)?;
    splat_of(&constant)
}

pub fn splat_of(constant: &Const) -> Option<BigInt> {
    if let Const::Int { value, .. } = constant
        && let LlvmType::Integer(bits) = scalar(constant.ty())
    {
        return Some(modulo(value, *bits));
    }
    let lanes = int_lanes(constant)?;
    let mut defined: Option<&IntLane> = None;
    for lane in &lanes {
        if *lane == IntLane::Poison {
            continue;
        }
        match defined {
            None => defined = Some(lane),
            Some(seen) if seen == lane => {}
            Some(_) => return None,
        }
    }
    defined?.int().cloned()
}

pub fn is_zero(sx: &Sx<'_>, term: &Term) -> bool {
    splat(sx, term).is_some_and(|v| v.is_zero())
}

pub fn is_all_ones(sx: &Sx<'_>, term: &Term) -> bool {
    let Some(value) = splat(sx, term) else {
        return false;
    };
    let ty = term_type(sx, term).unwrap_or(LlvmType::Integer(1));
    match scalar(&ty) {
        LlvmType::Integer(bits) => value == mask(*bits),
        _ => false,
    }
}

pub fn is_poison(sx: &Sx<'_>, term: &Term) -> bool {
    as_constant(sx, term).is_some_and(|c| c.is_poison())
}

/// Undef or poison: both are undefined values LLVM may refine.
pub fn is_undef(sx: &Sx<'_>, term: &Term) -> bool {
    as_constant(sx, term).is_some_and(|c| c.is_undef_or_poison())
}

/// LLVM's Q.isUndefValue: undef or poison, if undef may be refined.
pub fn undef(sx: &Sx<'_>, term: &Term) -> bool {
    sx.use_undef && is_undef(sx, term)
}

pub fn zero(ty: &LlvmType) -> C {
    int_constant(&vec![IntLane::Int(BigInt::zero()); lane_count(ty)], ty)
}

pub fn all_ones(ty: &LlvmType) -> C {
    let LlvmType::Integer(bits) = scalar(ty) else {
        panic!("all ones of a non-integer type");
    };
    int_constant(&vec![IntLane::Int(mask(*bits)); lane_count(ty)], ty)
}

pub fn one(ty: &LlvmType) -> C {
    int_constant(&vec![IntLane::Int(BigInt::one()); lane_count(ty)], ty)
}

/// Python's `_constant_key`.
#[derive(PartialEq)]
enum ConstantKey<'a> {
    Lanes(&'a LlvmType, Vec<IntLane>),
    Fp(&'a LlvmType, u128),
    Kind(&'a LlvmType, u8),
    Object(*const Const),
}

fn constant_key(constant: &C) -> ConstantKey<'_> {
    if let Some(lanes) = int_lanes(constant) {
        return ConstantKey::Lanes(constant.ty(), lanes);
    }
    match &**constant {
        Const::Fp { ty, bits } => ConstantKey::Fp(ty, *bits),
        Const::Null { ty } => ConstantKey::Kind(ty, 0),
        Const::Undef { ty } => ConstantKey::Kind(ty, 1),
        Const::Poison { ty } => ConstantKey::Kind(ty, 2),
        _ => ConstantKey::Object(Rc::as_ptr(constant)),
    }
}

/// Whether two constants are the same, as LLVM's uniqued constants make equal constants the
/// same.
pub fn same_constant(left: &C, right: &C) -> bool {
    Rc::ptr_eq(left, right) || constant_key(left) == constant_key(right)
}

/// Whether two terms are the same value, as LLVM's uniqued constants make equal constants the
/// same.
pub fn same(sx: &Sx<'_>, first: &Term, second: &Term) -> bool {
    if first.is(second) {
        return true;
    }
    match (compared_constant(sx, first), compared_constant(sx, second)) {
        (Some(left), Some(right)) => same_constant(&left, &right),
        _ => false,
    }
}

/// [`as_constant`] for [`same`], reading each operation once.
fn compared_constant(sx: &Sx<'_>, term: &Term) -> Option<C> {
    let Term::Value(value) = term else {
        return as_constant(sx, term);
    };
    let op = sx.op(*value)?;
    if let Some(known) = sx.state.compared.borrow().get(&op) {
        return known.clone();
    }
    let constant = constant_value(sx, *value);
    sx.state.compared.borrow_mut().insert(op, constant.clone());
    constant
}

/// X if `term` is `xor X, AllOne`, in either operand order. Poison lanes may stand in for all
/// ones unless the mask must be `complete`.
pub fn not_operand(sx: &Sx<'_>, term: &Term, complete: bool) -> Option<Term> {
    let xor = producer(sx, term, GenericOp::Xor)?;
    let first = Term::Value(sx.operand(xor, 0));
    let second = Term::Value(sx.operand(xor, 1));
    for (mask, other) in [(&second, &first), (&first, &second)] {
        if is_all_ones(sx, mask) && (!complete || complete_lanes(sx, mask)) {
            return Some(other.clone());
        }
    }
    None
}

fn complete_lanes(sx: &Sx<'_>, term: &Term) -> bool {
    as_constant(sx, term)
        .and_then(|c| int_lanes(&c))
        .is_some_and(|lanes| !lanes.iter().any(IntLane::is_undef))
}

/// The block of which `term` is a data argument fed by edges, LLVM's PHI; None for anything
/// else, function arguments included.
pub fn phi_block(sx: &Sx<'_>, term: &Term) -> Option<BlockId> {
    phi_block_in(sx.mir, sx.home, term)
}

/// [`phi_block`] without a simplification context; `function` tells the exit block, whose
/// arguments are the function's results.
pub fn phi_block_in(mir: &Context, function: Option<&MIFunction>, term: &Term) -> Option<BlockId> {
    let value = term.value()?;
    let data = mir.value(value);
    let ValueProducer::Block(block) = data.owner else {
        return None;
    };
    // Unwinding and a second return supply their own values. Their edge
    // placeholders would let a reader fold the argument to undef.
    let properties = &mir.block(block).properties;
    if data.number() == 0
        || properties.landing_pad
        || properties.abnormal_entry
        || mir.block(block).incoming().is_empty()
    {
        return None;
    }
    if let Some(function) = function
        && function.exit(mir) == Some(block)
    {
        return None;
    }
    // An argument a pass is still adding, which some edge does not feed yet: the builders ask
    // the simplifier in the middle of a pass.
    for &edge in mir.block(block).incoming() {
        let operands = mir.edge(edge).operands();
        if operands.len() <= data.number() || mir.operand(operands[data.number()]).value.is_none() {
            return None;
        }
    }
    Some(block)
}

/// The predecessors of a block argument and what each edge feeds it.
pub fn incoming(sx: &Sx<'_>, argument: ValueId) -> Vec<(BlockId, ValueId)> {
    let data = sx.mir.value(argument);
    let ValueProducer::Block(block) = data.owner else {
        panic!("not a block argument");
    };
    sx.mir
        .block(block)
        .incoming()
        .iter()
        .map(|&edge| {
            let edge = sx.mir.edge(edge);
            (
                edge.source,
                matchers::operand_value(sx.mir, edge.operands()[data.number()]),
            )
        })
        .collect()
}

/// The block that defines a value: its block, or the block of its operation.
pub fn defining_block(sx: &Sx<'_>, value: ValueId) -> BlockId {
    match sx.mir.value(value).owner {
        ValueProducer::Block(block) => block,
        ValueProducer::Operation(op) => sx.mir.operation(op).block.expect("a placed operation"),
    }
}

/// Whether the same value is available on every incoming edge of `phi`.
/// Constants and function arguments are always available. Other definitions must strictly
/// dominate the PHI's block. Its arguments take their inputs simultaneously, so a back edge
/// reads the previous iteration even for an earlier argument. An invoke's result needs its
/// normal edge to dominate.
pub fn dominates_phi(sx: &Sx<'_>, term: &Term, phi: ValueId) -> bool {
    let Term::Value(value) = term else {
        return true;
    };
    if constant_value(sx, *value).is_some() {
        return true;
    }
    let ValueProducer::Block(phi_owner) = sx.mir.value(phi).owner else {
        panic!("not a PHI");
    };
    let block = defining_block(sx, *value);
    if block == phi_owner {
        return false;
    }
    if matches!(sx.mir.value(*value).owner, ValueProducer::Block(_))
        && sx.mir.block(block).incoming().is_empty()
    {
        // The construction-time simplifier has a home even without a dominator tree.
        return sx.home.is_some_and(|function| {
            function.body == sx.mir.block(phi_owner).parent && function.entry(sx.mir) == Some(block)
        });
    }
    let Some(tree) = dominator_tree(sx) else {
        return false;
    };
    if !tree.is_reachable(block) || !tree.is_reachable(phi_owner) {
        return false;
    }
    if is_invoke_result(sx.mir, *value) {
        return invoke_result_reaches(sx.mir, &tree, block, phi_owner);
    }
    tree.dominates(block, phi_owner)
}

/// The name of an intrinsic without its type suffixes.
/// A name that is no UTF-8 is no intrinsic's: its base is its spelling in messages, which
/// matches none.
pub fn intrinsic_base(name: impl AsRef<[u8]>) -> String {
    let name = name.as_ref();
    let Some(name) = name.to_str() else {
        return name.escaped().to_string();
    };
    let mut parts: Vec<&str> = name.split('.').collect();
    while parts.len() > 2 && is_type_suffix(parts[parts.len() - 1]) {
        parts.pop();
    }
    parts.join(".")
}

/// Python's `_TYPE_SUFFIX`: `(nx)?(v\d+)?(i\d+|f\d+|bf16|p\d+|ppcf128)`.
fn is_type_suffix(part: &str) -> bool {
    let mut rest = part.strip_prefix("nx").unwrap_or(part);
    if let Some(after) = rest.strip_prefix('v') {
        let digits = after.bytes().take_while(u8::is_ascii_digit).count();
        if digits > 0 {
            rest = &after[digits..];
        }
    }
    let numbered = |prefix: &str| {
        rest.strip_prefix(prefix)
            .is_some_and(|d| !d.is_empty() && d.bytes().all(|c| c.is_ascii_digit()))
    };
    rest == "bf16" || rest == "ppcf128" || numbered("i") || numbered("f") || numbered("p")
}

/// The intrinsic base name and data arguments of the builtin call defining `term`.
pub fn intrinsic(sx: &Sx<'_>, term: &Term) -> Option<(String, Vec<ValueId>)> {
    let call = producer(sx, term, GenericOp::BuiltinCall)?;
    let GenericProps::BuiltinCall(record) = sx.generic(call) else {
        return None;
    };
    Some((
        intrinsic_base(&record.callee_name),
        matchers::call_arguments(sx.mir, call),
    ))
}

/// The LLVM declaration of a function named `name` in the module's data.
pub fn declared_function(
    sx: &Sx<'_>,
    name: impl AsRef<[u8]>,
) -> Option<crate::llvm_ir::FunctionId> {
    let data = sx.data?;
    let global = data.named_global(name.as_ref())?;

    match data.value(global).ok()?.kind {
        crate::llvm_ir::ValueKind::Function(id) => Some(id),
        _ => None,
    }
}

/// The LLVM argument (its index) a function argument of the MIR comes from, while the entry
/// block's arguments still correspond to the LLVM function's: one per argument, of its type.
pub fn entry_argument(sx: &Sx<'_>, term: &Term) -> Option<usize> {
    let value = term.value()?;
    let source = sx.source?;
    let function = sx.function?;
    let data = sx.data?;
    let entry = function.entry(sx.mir)?;
    let info = sx.mir.value(value);
    if info.owner != ValueProducer::Block(entry) || info.number() == 0 {
        return None;
    }
    let declaration = data.function(source.function).ok()?;
    let arguments = declaration.arguments();
    if sx.mir.block(entry).arguments().len() - 1 != arguments.len() {
        return None;
    }
    let index = info.number() - 1;
    let argument_type = data.value(arguments[index]).ok()?.ty;
    let argument_type = LlvmType::from_llvm(data.types(), data.resolve_type(&argument_type).ok()?)?;
    (value_type(sx, value)? == argument_type).then_some(index)
}

/// The operands of the binary `name` operation defining `term`.
pub fn binary_operands(sx: &Sx<'_>, term: &Term, name: GenericOp) -> Option<(Term, Term)> {
    let op = producer(sx, term, name)?;
    // A division that may trap takes state after its two operands.
    Some((
        Term::Value(sx.operand(op, 0)),
        Term::Value(sx.operand(op, 1)),
    ))
}

/// The signed value of an integer: `value` as a BigInt that is negative for set top bits.
pub fn to_signed(value: &BigInt, bits: u32) -> BigInt {
    let value = modulo(value, bits);
    if bits > 0 && value >= BigInt::one() << (bits - 1) {
        value - (BigInt::one() << bits)
    } else {
        value
    }
}

/// Whether a value is negative as a signed integer of `bits`.
pub fn is_negative(value: &BigInt, bits: u32) -> bool {
    to_signed(value, bits).is_negative()
}

// LLVM instruction flags (`FLAG_KEYWORDS`).
pub const FLAG_NSW: u32 = 1;
pub const FLAG_NUW: u32 = 2;
pub const FLAG_EXACT: u32 = 4;
pub const FLAG_DISJOINT: u32 = 8;
pub const FLAG_NNEG: u32 = 16;
pub const FLAG_SAMESIGN: u32 = 32;
pub const FLAG_REASSOC: u32 = 64;
pub const FLAG_NNAN: u32 = 128;
pub const FLAG_NINF: u32 = 256;
pub const FLAG_NSZ: u32 = 512;
pub const FLAG_ARCP: u32 = 1024;
pub const FLAG_CONTRACT: u32 = 2048;
pub const FLAG_AFN: u32 = 4096;
pub const FLAG_NONNULL: u32 = 8192;

/// The attributes of the LLVM argument `index` of the function simplified in.
pub fn argument_attributes<'a>(
    sx: &Sx<'a>,
    index: usize,
) -> Option<&'a [crate::llvm_ir::Attribute]> {
    let data = sx.data?;
    let declaration = data.function(sx.source?.function).ok()?;
    if index >= declaration.arguments().len() {
        return None;
    }
    Some(declaration.argument_attributes(index).unwrap_or(&[]))
}

/// Whether an attribute list has the flag attribute `name` (not a string attribute).
pub fn has_flag_attribute(attributes: &[crate::llvm_ir::Attribute], name: &str) -> bool {
    attributes.iter().any(|a| {
        !matches!(a, crate::llvm_ir::Attribute::String { .. })
            && a.kind().is_some_and(|kind| kind.to_string() == name)
    })
}

/// Whether `value` is an argument of its function that the function's declaration marks
/// `noundef`: neither undef nor poison (Python's `matchers.noundef_argument`).
pub fn noundef_argument(sx: &Sx<'_>, value: ValueId) -> bool {
    let info = sx.mir.value(value);
    let ValueProducer::Block(block) = info.owner else {
        return false;
    };
    let Some(function) = sx.home else {
        return false;
    };
    if function.entry(sx.mir) != Some(block) {
        return false;
    }
    let Some(index) = info.number().checked_sub(1) else {
        return false;
    };
    let (Some(data), Some(source)) = (sx.data, sx.home_source) else {
        return false;
    };
    let Ok(declaration) = data.function(source.function) else {
        return false;
    };
    index < declaration.arguments().len()
        && has_flag_attribute(
            declaration.argument_attributes(index).unwrap_or(&[]),
            "noundef",
        )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scalar_splats_are_unsigned_at_their_own_width() {
        for bits in [1, 8, 64, 129] {
            let modulus = BigInt::one() << bits as usize;
            for value in [
                BigInt::from(-1),
                BigInt::zero(),
                BigInt::one(),
                &modulus - 1,
                modulus.clone(),
                &modulus + 1,
            ] {
                let expected = &value & (&modulus - 1);
                assert_eq!(
                    splat_of(&Const::int(LlvmType::Integer(bits), value)),
                    Some(expected)
                );
            }
        }
    }

    #[test]
    fn vector_splats_skip_only_poison_lanes() {
        let ty = LlvmType::from_mir_text("<2 x i8>");
        assert_eq!(splat_of(&Const::poison(ty.clone())), None);
        assert_eq!(splat_of(&Const::undef(ty.clone())), None);
        assert_eq!(
            splat_of(&Const::zero_aggregate(ty.clone())),
            Some(BigInt::zero())
        );
        let lane = IntLane::Int(255.into());
        for (other, expected) in [
            (lane.clone(), Some(255.into())),
            (IntLane::Poison, Some(255.into())),
            (IntLane::Undef, None),
            (IntLane::Int(0.into()), None),
        ] {
            assert_eq!(
                splat_of(&int_constant(&[lane.clone(), other], &ty)),
                expected
            );
        }
    }
}
