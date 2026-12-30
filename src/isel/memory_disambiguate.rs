//! Bounded byte-address and read-preservation queries in unscheduled generic MIR (Python's
//! `isel/memory_disambiguate.py`).
//!
//! An address is one pointer base plus same-width affine integer terms and a modular
//! displacement. Only PtrAdd, Add/Sub, constant Mul/Shl and constants are opened; other values
//! remain opaque identity terms. Distinct copies of one global share a base. Narrow pointer-index
//! arithmetic stays opaque.
//!
//! `accesses_disjoint` is the one alias query: two byte ranges are disjoint when the same base
//! gives them a known distance that keeps them apart, or when their bases are different objects in
//! LLVM's sense (BasicAA's isIdentifiedObject): allocas, globals other than aliases, results of
//! `noalias` calls and `noalias` or `byval` arguments of the function, including through block
//! arguments and selects based on one object. Each of these cannot be
//! reached from another, and none of the function's own objects can be reached from a plain
//! argument. No object bounds or capture facts are used; anything else may alias.
//!
//! `load_unchanged_at` proves that an ordinary load's byte range retains its contents at another
//! explicit state. Every required path must reach its original input through ordinary reads or
//! proven-disjoint ordinary stores in one block. Unknown effects, synchronization and the work
//! budget reject the query. `stored_load_value` uses the same walk to find a same-type reaching
//! value on every required path. Both queries share byte-address disambiguation. This proves
//! contents only: consumers must separately preserve
//! outgoing observations and check dependency cycles when contracting or moving memory
//! operations.
use super::alias_metadata;
use super::memory_effects::{self, MemoryEffects};
use super::rewrite::{RewriteContext, matchers};

/// Which proofs the queries may use and how far their searches go (Python's
/// `DisambiguationPolicy`).
///
/// A target chooses one for its functions (x86: `X86Policy::disambiguation`); the generic
/// rewrites and instruction selection pass it to every query here and to moving a load
/// (`mir_state`). Turning a proof off makes the query answer "may alias" where only that proof
/// would separate two accesses; a work limit makes a search give up, which answers the same.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DisambiguationPolicy {
    /// Two addresses on one base at a known distance.
    pub same_base: bool,
    /// Different underlying objects, by LLVM's BasicAA rules.
    pub distinct_objects: bool,
    /// Values `memory_address` may open for one pointer.
    pub address_work: i64,
    /// State references one walk over the state graph may visit, duplicate join edges included.
    pub state_work: i64,
    /// Incoming edges `pointer_difference` compares for two block arguments.
    pub argument_edges: usize,
    /// Values each dependency walk of moving a load may visit.
    pub move_work: i64,
    /// Calls whose memory attributes keep them off the bytes (`call_may_modify`).
    pub calls: bool,
    /// The size of the C `int` errno is: no wider access can be errno.
    pub errno_bytes: u64,
    /// LLVM's type-based alias metadata, `!tbaa`.
    pub tbaa: bool,
    /// LLVM's scoped alias metadata, `!alias.scope` and `!noalias`.
    pub scopes: bool,
}

impl Default for DisambiguationPolicy {
    fn default() -> Self {
        Self {
            same_base: true,
            distinct_objects: true,
            address_work: 64,
            state_work: 64,
            argument_edges: 32,
            move_work: 256,
            calls: true,
            errno_bytes: 4,
            tbaa: true,
            scopes: true,
        }
    }
}

impl DisambiguationPolicy {
    /// The named sets of proofs of `cg_test --disambiguation` (Python's `DISAMBIGUATION_CHOICES`).
    pub fn named(name: &str) -> Option<Self> {
        let all = Self::default();
        Some(match name {
            "all" => all,
            "no-calls" => Self {
                calls: false,
                ..all
            },
            "no-metadata" => Self {
                tbaa: false,
                scopes: false,
                ..all
            },
            "same-base" => Self {
                distinct_objects: false,
                calls: false,
                tbaa: false,
                scopes: false,
                ..all
            },
            "objects" => Self {
                same_base: false,
                calls: false,
                tbaa: false,
                scopes: false,
                ..all
            },
            "metadata" => Self {
                same_base: false,
                distinct_objects: false,
                calls: false,
                ..all
            },
            "none" => Self {
                same_base: false,
                distinct_objects: false,
                calls: false,
                tbaa: false,
                scopes: false,
                ..all
            },
            _ => return None,
        })
    }
}

/// What the queries read: the function's MIR, its declaration's module data, the data layout and
/// the disambiguation policy. Generic rewrites pass their [`RewriteContext`]; selection a
/// [`MemoryView`].
pub trait MemoryCx {
    fn policy(&self) -> &DisambiguationPolicy;
    fn context(&self) -> &crate::mir::Context;
    fn function(&self) -> &crate::mir::MIFunction;
    fn data(&self) -> Option<&crate::llvm_ir::Module>;
    fn layout(&self) -> &crate::llvm_ir::DataLayout;
    fn value_type(&self, value: ValueId) -> LlvmType {
        matchers::value_type(self.context(), value)
    }
    fn result(&self, op: OperationId) -> ValueId {
        matchers::result_value(self.context(), op)
    }
    fn input(&self, value: ValueId, index: usize) -> ValueId {
        matchers::input_value(self.context(), value, index)
    }
}

impl<X> MemoryCx for RewriteContext<'_, X> {
    fn policy(&self) -> &DisambiguationPolicy {
        &self.disambiguation
    }
    fn context(&self) -> &crate::mir::Context {
        self.context
    }
    fn function(&self) -> &crate::mir::MIFunction {
        self.function
    }
    fn data(&self) -> Option<&crate::llvm_ir::Module> {
        self.data.as_ref()
    }
    fn layout(&self) -> &crate::llvm_ir::DataLayout {
        &self.layout
    }
}

/// The queries' view of a function outside a rewrite, as selection has it.
pub struct MemoryView<'a> {
    pub context: &'a crate::mir::Context,
    pub function: &'a crate::mir::MIFunction,
    pub data: Option<&'a crate::llvm_ir::Module>,
    pub layout: &'a crate::llvm_ir::DataLayout,
    pub policy: DisambiguationPolicy,
}

impl MemoryCx for MemoryView<'_> {
    fn policy(&self) -> &DisambiguationPolicy {
        &self.policy
    }
    fn context(&self) -> &crate::mir::Context {
        self.context
    }
    fn function(&self) -> &crate::mir::MIFunction {
        self.function
    }
    fn data(&self) -> Option<&crate::llvm_ir::Module> {
        self.data
    }
    fn layout(&self) -> &crate::llvm_ir::DataLayout {
        self.layout
    }
}
use crate::hash::HashSet;
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::mir::generic::GenericProps;
use crate::mir::state::{input_state, optional_input_state};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{Signed, ToPrimitive, Zero};
use std::collections::BTreeMap;

pub struct MemoryAddress {
    pub base: ValueId,
    pub bits: u32,
    pub address_space: u32,
    pub offset: BigInt,
    pub terms: BTreeMap<ValueId, BigInt>,
}

fn index_terms(
    cx: &impl MemoryCx,
    address: &mut MemoryAddress,
    value: ValueId,
    mut budget: i64,
    scale: BigInt,
) -> Option<i64> {
    let mut pending = vec![(value, scale)];
    while let Some((value, scale)) = pending.pop() {
        budget -= 1;
        if budget < 0 || cx.value_type(value) != LlvmType::Integer(address.bits) {
            return None;
        }
        if let Some(constant) = matchers::int_constant(cx.context(), value) {
            address.offset += &scale * constant;
            continue;
        }
        if matchers::matches(cx.context(), value, &[GenericOp::Add, GenericOp::Sub]) {
            let (left, right) = (cx.input(value, 0), cx.input(value, 1));
            let negated = matchers::matches(cx.context(), value, &[GenericOp::Sub]);
            pending.push((left, scale.clone()));
            pending.push((right, if negated { -scale } else { scale }));
            continue;
        }
        if matchers::matches(cx.context(), value, &[GenericOp::Mul, GenericOp::Shl]) {
            let (mut left, mut right) = (cx.input(value, 0), cx.input(value, 1));
            let shift = matchers::matches(cx.context(), value, &[GenericOp::Shl]);
            let mut amount = matchers::int_constant(cx.context(), right).cloned();
            if amount.is_none() && !shift {
                std::mem::swap(&mut left, &mut right);
                amount = matchers::int_constant(cx.context(), right).cloned();
            }
            if let Some(mut amount) = amount {
                if shift {
                    if amount.is_negative() || amount >= BigInt::from(address.bits) {
                        return None;
                    }
                    amount = BigInt::from(1) << amount.to_u32().expect("a shift below the width");
                }
                pending.push((left, scale * amount));
                continue;
            }
        }
        *address.terms.entry(value).or_default() += scale;
    }
    Some(budget)
}

/// The variable indices of a scalar GEP with their byte strides, and its constant offset; none
/// for a GEP the layout cannot decompose.
fn gep_terms(cx: &impl MemoryCx, gep: OperationId) -> Option<(Vec<(ValueId, BigInt)>, BigInt)> {
    use crate::isel::generic_rewrite::{GepIndex, decompose_indices};
    let LlvmType::Pointer { address_space } = cx.value_type(cx.result(gep)) else {
        return None; // vector-result GEPs are not decomposed
    };
    let inputs = matchers::data_inputs(cx.context(), gep);
    if cx.value_type(inputs[0]) != (LlvmType::Pointer { address_space }) {
        return None;
    }
    let GenericProps::Gep(properties) = matchers::generic(cx.context(), gep) else {
        return None;
    };
    let crate::mir::Type::Llvm(text) = &properties.source_element_type else {
        return None;
    };
    let source = LlvmType::from_mir_text(text);
    let mut indices = Vec::new();
    for &index in &inputs[1..] {
        let LlvmType::Integer(bits) = cx.value_type(index) else {
            return None;
        };
        indices.push(GepIndex {
            bits,
            constant: matchers::int_constant(cx.context(), index).cloned(),
        });
    }
    let (_, terms, constant) = decompose_indices(cx.layout(), address_space, &source, &indices)?;
    let terms = terms
        .into_iter()
        .map(|(position, stride)| (inputs[position], BigInt::from(stride)))
        .collect();
    Some((terms, BigInt::from(constant)))
}

/// The pointer's bounded affine address, or None when the budget runs out.
pub fn memory_address(cx: &impl MemoryCx, pointer: ValueId) -> Option<MemoryAddress> {
    let LlvmType::Pointer { address_space } = cx.value_type(pointer) else {
        panic!("a memory address needs a pointer");
    };
    let bits = cx
        .layout()
        .pointer_size_bits(address_space)
        .expect("a pointer width") as u32;
    let mut address = MemoryAddress {
        base: pointer,
        bits,
        address_space,
        offset: BigInt::zero(),
        terms: BTreeMap::new(),
    };
    if cx.layout().index_size_bits(address_space).ok() != Some(u64::from(bits)) {
        return Some(address);
    }
    let mut budget = cx.policy().address_work;
    while matchers::matches(
        cx.context(),
        address.base,
        &[GenericOp::PtrAdd, GenericOp::Gep],
    ) {
        let operation = matchers::defining_op(cx.context(), address.base).expect("a definition");
        if budget < cx.context().operation(operation).operands().len() as i64 {
            return None;
        }
        let base = cx.input(address.base, 0);
        let terms = if matchers::matches(cx.context(), address.base, &[GenericOp::PtrAdd]) {
            vec![(cx.input(address.base, 1), BigInt::from(1))]
        } else {
            let Some((terms, constant)) = gep_terms(cx, operation) else {
                break;
            };
            // A narrow index wraps before being added to the pointer. Leave the entire GEP
            // opaque rather than treating it as pointer-width.
            if terms
                .iter()
                .any(|(index, _)| cx.value_type(*index) != LlvmType::Integer(bits))
            {
                break;
            }
            address.offset += constant;
            terms
        };
        budget -= 1;
        for (index, stride) in terms {
            budget = index_terms(cx, &mut address, index, budget, stride)?;
        }
        if budget < 0 {
            return None;
        }
        address.base = base;
    }
    let mask = (BigInt::from(1) << bits) - 1;
    address.offset &= &mask;
    address.terms = std::mem::take(&mut address.terms)
        .into_iter()
        .map(|(value, coefficient)| (value, coefficient & &mask))
        .filter(|(_, coefficient)| !coefficient.is_zero())
        .collect();
    Some(address)
}

/// Second minus first modulo their pointer width, if the bases/terms agree.
pub fn address_difference(
    cx: &impl MemoryCx,
    first: &MemoryAddress,
    second: &MemoryAddress,
) -> Option<BigInt> {
    if first.bits != second.bits
        || first.address_space != second.address_space
        || first.terms != second.terms
    {
        return None;
    }
    if first.base != second.base {
        let symbol = matchers::global_symbol(cx.context(), first.base)?;
        if matchers::global_symbol(cx.context(), second.base) != Some(symbol) {
            return None;
        }
    }
    Some((&second.offset - &first.offset) & ((BigInt::from(1) << first.bits) - 1))
}

/// Prove two byte ranges disjoint, including modular address wraparound.
pub fn disjoint_ranges(
    cx: &impl MemoryCx,
    first: &MemoryAddress,
    first_size: u64,
    second: &MemoryAddress,
    second_size: u64,
) -> bool {
    address_difference(cx, first, second).is_some_and(|distance| {
        BigInt::from(first_size) <= distance
            && distance <= (BigInt::from(1) << first.bits) - second_size
    })
}

/// A load that may go when its value is unread: neither volatile nor atomic (Python's
/// `unordered_load`).
pub fn unordered_load(cx: &impl MemoryCx, operation: OperationId) -> bool {
    cx.context().opcode(operation) == GenericOp::Load.id()
        && matches!(
            matchers::generic(cx.context(), operation),
            GenericProps::Load(load) if !load.volatile && load.ordering.is_none()
        )
}

/// The bytes a value of the type occupies in memory, where the layout knows.
pub fn store_size(cx: &impl MemoryCx, ty: &LlvmType) -> Option<u64> {
    {
        let t = ty.to_llvm()?;
        cx.layout().store_size(&t.types, t.get())
    }
    .ok()
}

/// The bytes a load reads or a store writes: its explicit memory width, else the store size of
/// its value (Python's `memory_access_size` of `isel/matchers.py`).
pub fn memory_access_size(cx: &impl MemoryCx, operation: OperationId) -> Option<u64> {
    let width = match matchers::generic(cx.context(), operation) {
        GenericProps::Load(record) => record.memory_bits,
        GenericProps::Store(record) => record.memory_bits,
        _ => None,
    };
    if let Some(width) = width {
        return Some((width as u64).div_ceil(8));
    }
    let opcode = cx.context().opcode(operation);
    let value = if opcode == GenericOp::Load.id() {
        cx.result(operation)
    } else {
        assert_eq!(opcode, GenericOp::Store.id());
        matchers::data_inputs(cx.context(), operation)[0]
    };
    store_size(cx, &cx.value_type(value))
}

/// Whether `load` extends what it reads (Python's `LoadProperties.extension`).
pub fn extending_load(cx: &impl MemoryCx, load: OperationId) -> bool {
    matches!(matchers::generic(cx.context(), load), GenericProps::Load(record) if record.extension.is_some())
}

/// The kind of an underlying object. An `Identified` object is distinct from every other
/// identified object; a `Local` one (an alloca, a fresh allocation, a `noalias` or `byval`
/// argument) also from whatever a plain `Argument` points to, since the caller cannot pass in what
/// the function itself creates or what `noalias` keeps to itself.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum ObjectKind {
    Argument,
    Global,
    Local,
}

/// The identity of an underlying object.
#[derive(Clone, PartialEq, Eq, Debug)]
enum ObjectId {
    Value(ValueId),
    Operation(OperationId),
    Symbol(crate::bytes::ByteString),
}

/// The attribute names of the LLVM argument an entry block argument stands for, while the entry
/// block's arguments still correspond to them (Python `_argument_attribute_names`).
fn argument_attribute_names(cx: &impl MemoryCx, argument: ValueId) -> Option<Vec<String>> {
    let data = cx.data()?;
    let global = data.named_global(cx.function().name.as_bytes())?;
    let crate::llvm_ir::ValueKind::Function(id) = data.value(global).ok()?.kind else {
        return None;
    };
    let declaration = data.function(id).ok()?;
    let entry = cx.function().entry(cx.context())?;
    let value = cx.context().value(argument);
    if value.owner != ValueProducer::Block(entry) || value.number() == 0 {
        return None;
    }
    if cx.context().block(entry).arguments().len() - 1 != declaration.arguments().len() {
        return None;
    }
    let source = declaration.arguments()[value.number() - 1];
    if !matches!(
        data.resolve_type(data.value_type(source).ok()?).ok()?,
        crate::llvm_ir::Type::Pointer { .. }
    ) {
        return None;
    }
    Some(
        declaration
            .argument_attributes(value.number() - 1)
            .unwrap_or(&[])
            .iter()
            .filter_map(|a| a.kind().map(|k| k.to_string()))
            .collect(),
    )
}

/// Whether the call returns a `noalias` pointer (Python `_noalias_call`).
fn noalias_call(cx: &impl MemoryCx, operation: OperationId) -> bool {
    use crate::mir::DataValue;
    let noalias = |attributes: &[DataValue]| {
        attributes.iter().any(|attribute| {
            let DataValue::Constructor(_, fields) = attribute else {
                return false;
            };
            let field = |name: &str| fields.iter().find(|(k, _)| k == name).map(|(_, v)| v);
            field("name") == Some(&DataValue::String("noalias".into()))
                && field("is_string") != Some(&DataValue::Bool(true))
        })
    };
    // LLVM's `isNoAliasCall()`: a call or invoke, such as `operator new[]` invoked where
    // cleanups follow.
    let opcode = cx.context().opcode(operation);
    let called = opcode == GenericOp::Call.id() || opcode == GenericOp::Invoke.id();
    if !called && opcode != GenericOp::BuiltinCall.id() {
        return false;
    }
    let (returned, callee) = match matchers::generic(cx.context(), operation) {
        GenericProps::Call(call) => (&call.return_attributes, &call.callee_return_attributes),
        GenericProps::BuiltinCall(call) => {
            (&call.return_attributes, &call.callee_return_attributes)
        }
        _ => return false,
    };
    if noalias(returned) || noalias(callee) {
        return true;
    }
    if !called {
        return false;
    }
    // An invoke keeps its callee as first operand, as a call does.
    let Some(&target) = cx.context().operation(operation).operands().first() else {
        return false;
    };
    let target = matchers::operand_value(cx.context(), target);
    let Some(name) = matchers::global_symbol(cx.context(), target) else {
        return false;
    };
    let Some(data) = cx.data() else {
        return false;
    };
    let Some(global) = data.named_global(name.as_bytes()) else {
        return false;
    };
    match data.value(global).map(|v| v.kind) {
        Ok(crate::llvm_ir::ValueKind::Function(id)) => data.function(id).is_ok_and(|f| {
            f.return_attributes()
                .iter()
                .any(|a| a.kind().is_some_and(|k| k.to_string() == "noalias"))
        }),
        _ => false,
    }
}

/// Whether replacing the pointer with an integer would lose a known object.
pub(super) fn has_underlying_object(cx: &impl MemoryCx, base: ValueId) -> bool {
    underlying_object(cx, base).is_some()
}

/// The kind and identity of the object an address base points into, if LLVM's alias rules name
/// one; none for a pointer from anywhere (Python `underlying_object`).
fn underlying_object(cx: &impl MemoryCx, base: ValueId) -> Option<(ObjectKind, ObjectId)> {
    direct_object(cx, base).or_else(|| {
        if joins(cx, base) {
            joined_object(cx, base)
        } else {
            None
        }
    })
}

const OBJECT_WORK: usize = 32;

fn joins(cx: &impl MemoryCx, value: ValueId) -> bool {
    let c = cx.context();
    match c.value(value).owner {
        ValueProducer::Block(b) => !c.block(b).incoming().is_empty(),
        ValueProducer::Operation(op) => c.opcode(op) == GenericOp::Select.id(),
    }
}

/// All seeds must name the same object. A cycle alone proves nothing, and
/// incoming operands do not supply the arguments of landing pads or abnormal entries.
/// Identity here says nothing about offsets or distinct iterations of a loop.
fn joined_object(cx: &impl MemoryCx, value: ValueId) -> Option<(ObjectKind, ObjectId)> {
    let c = cx.context();
    let mut found = None;
    let mut pending = vec![value];
    let mut seen = HashSet::default();
    seen.insert(value);
    let mut work = OBJECT_WORK;
    while let Some(mut value) = pending.pop() {
        work = work.checked_sub(1)?;
        while matchers::matches(c, value, &[GenericOp::PtrAdd, GenericOp::Gep]) {
            value = cx.input(value, 0);
        }
        let mut add = |input| {
            if seen.insert(input) {
                pending.push(input);
            }
        };
        match c.value(value).owner {
            ValueProducer::Block(b) if !c.block(b).incoming().is_empty() => {
                if c.block(b).properties.landing_pad || c.block(b).properties.abnormal_entry {
                    return None;
                }
                let number = c.value(value).number();
                for &edge in c.block(b).incoming() {
                    add(matchers::operand_value(c, c.edge(edge).operands()[number]));
                }
            }
            ValueProducer::Operation(op) if c.opcode(op) == GenericOp::Select.id() => {
                add(cx.input(value, 1));
                add(cx.input(value, 2));
            }
            _ => {
                let seed = direct_object(cx, value)?;
                if found.as_ref().is_some_and(|previous| previous != &seed) {
                    return None;
                }
                found = Some(seed);
            }
        }
    }
    found
}

fn direct_object(cx: &impl MemoryCx, base: ValueId) -> Option<(ObjectKind, ObjectId)> {
    let owner = match cx.context().value(base).owner {
        ValueProducer::Block(_) => {
            let names = argument_attribute_names(cx, base)?;
            let kind = if names.iter().any(|n| n == "noalias" || n == "byval") {
                ObjectKind::Local
            } else {
                ObjectKind::Argument
            };
            return Some((kind, ObjectId::Value(base)));
        }
        ValueProducer::Operation(owner) => owner,
    };
    let opcode = cx.context().opcode(owner);
    if opcode == GenericOp::Alloca.id() {
        return Some((ObjectKind::Local, ObjectId::Operation(owner)));
    }
    if opcode == GenericOp::ThreadLocal.id() {
        let name = matchers::thread_local_variable(cx.context(), base)?;
        return Some((ObjectKind::Global, ObjectId::Symbol(name.clone())));
    }
    if let Some(name) = matchers::global_symbol(cx.context(), base) {
        let alias = cx.data().is_some_and(|data| {
            data.named_global(name.as_bytes()).is_some_and(|global| {
                matches!(
                    data.value(global).map(|v| v.kind),
                    Ok(crate::llvm_ir::ValueKind::IndirectSymbol(id))
                        if data.indirect_symbol(id).is_ok_and(|symbol| {
                            symbol.kind == crate::llvm_ir::IndirectSymbolKind::Alias
                        })
                )
            })
        });
        if alias {
            return None;
        }
        return Some((ObjectKind::Global, ObjectId::Symbol(name.clone())));
    }
    if noalias_call(cx, owner) {
        return Some((ObjectKind::Local, ObjectId::Operation(owner)));
    }
    None
}

/// Whether the two address bases point into different objects (Python `distinct_objects`).
fn distinct_objects(cx: &impl MemoryCx, first: ValueId, second: ValueId) -> bool {
    let (Some(a), Some(b)) = (underlying_object(cx, first), underlying_object(cx, second)) else {
        return false;
    };
    if a.1 == b.1 {
        return false;
    }
    if a.0 == ObjectKind::Argument && b.0 == ObjectKind::Argument {
        return false;
    }
    if a.0 == ObjectKind::Argument || b.0 == ObjectKind::Argument {
        return a.0 == ObjectKind::Local || b.0 == ObjectKind::Local;
    }
    true
}

/// The alias facts of a load or store: its TBAA tag and scope lists.
fn alias_facts(
    cx: &impl MemoryCx,
    access: OperationId,
) -> Option<(
    Option<&alias_metadata::TbaaTag>,
    Option<&alias_metadata::Scopes>,
    Option<&alias_metadata::Scopes>,
)> {
    let (tbaa, scopes, noalias) = match matchers::generic(cx.context(), access) {
        GenericProps::Load(record) => (&record.tbaa, &record.alias_scopes, &record.noalias_scopes),
        GenericProps::Store(record) => (&record.tbaa, &record.alias_scopes, &record.noalias_scopes),
        _ => return None,
    };
    Some((tbaa.as_deref(), scopes.as_deref(), noalias.as_deref()))
}

/// Whether LLVM's alias metadata of the two accesses keeps them apart, by the proofs the policy
/// allows (Python `_metadata_disjoint`).
fn metadata_disjoint(cx: &impl MemoryCx, first: OperationId, second: OperationId) -> bool {
    let (Some(a), Some(b)) = (alias_facts(cx, first), alias_facts(cx, second)) else {
        return false;
    };
    let policy = cx.policy();
    if policy.tbaa
        && let (Some(x), Some(y)) = (a.0, b.0)
        && alias_metadata::tbaa_disjoint(x, y)
    {
        return true;
    }
    policy.scopes && alias_metadata::scopes_disjoint(a.1, a.2, b.1, b.2)
}

/// Whether accesses of these sizes at two pointers never share a byte (Python
/// `accesses_disjoint`).
///
/// `accesses` are the load or store operations of the two accesses, whose LLVM alias metadata is
/// a proof too, where the caller has them.
pub fn accesses_disjoint(
    cx: &impl MemoryCx,
    first: ValueId,
    first_size: u64,
    second: ValueId,
    second_size: u64,
    accesses: Option<(OperationId, OperationId)>,
) -> bool {
    // As Python, a known distance decides before the alias metadata.
    if cx.policy().same_base
        && let Some(distance) = pointer_difference(cx, first, second)
    {
        let LlvmType::Pointer { address_space } = cx.value_type(first) else {
            return false;
        };
        let Ok(bits) = cx.layout().pointer_size_bits(address_space) else {
            return false;
        };
        return BigInt::from(first_size) <= distance
            && distance <= (BigInt::from(1) << bits) - second_size;
    }
    if let Some((a, b)) = accesses
        && metadata_disjoint(cx, a, b)
    {
        return true;
    }
    if !cx.policy().distinct_objects {
        return false;
    }
    match (memory_address(cx, first), memory_address(cx, second)) {
        (Some(a), Some(b)) => distinct_objects(cx, a.base, b.base),
        _ => false,
    }
}

/// The LLVM declaration of the function a call calls directly, from the module's data.
fn callee_declaration(cx: &impl MemoryCx, call: OperationId) -> Option<&crate::llvm_ir::Function> {
    let name = matchers::direct_callee(cx.context(), call)?;
    let data = cx.data()?;
    let global = data.named_global(name.as_bytes())?;
    match data.value(global).ok()?.kind {
        crate::llvm_ir::ValueKind::Function(id) => data.function(id).ok(),
        _ => None,
    }
}

/// The callee's function attributes as effects, or none for an unknown callee: an intrinsic's
/// from the table, a declaration's inline and grouped ones; an intrinsic declared with string
/// attributes only takes the table's (Python `_callee_attributes`, `function_attributes`).
fn callee_effects(cx: &impl MemoryCx, call: OperationId) -> Option<MemoryEffects> {
    use crate::llvm_ir::IntrinsicAttributes;
    if let GenericProps::BuiltinCall(record) = matchers::generic(cx.context(), call) {
        let intrinsic = record
            .callee_name
            .to_str()
            .and_then(IntrinsicAttributes::lookup)?;
        return Some(memory_effects::ir_function_effects(
            &intrinsic.function_attributes(),
        ));
    }
    let data = cx.data()?;
    let name = matchers::direct_callee(cx.context(), call)?;
    let global = data.named_global(name.as_bytes())?;
    let crate::llvm_ir::ValueKind::Function(id) = data.value(global).ok()?.kind else {
        return None;
    };
    let attributes = data.function_attributes(id).ok()?;
    if name.starts_with("llvm.")
        && attributes
            .iter()
            .all(|a| matches!(a, crate::llvm_ir::Attribute::String { .. }))
        && let Some(intrinsic) = name.to_str().and_then(IntrinsicAttributes::lookup)
    {
        return Some(memory_effects::ir_function_effects(
            &intrinsic.function_attributes(),
        ));
    }
    Some(memory_effects::ir_function_effects(attributes))
}

/// What the call may do to memory: its call site's attributes with its callee's. Operand bundles
/// may add effects, so a call with any is unknown (Python `call_effects`).
pub fn call_effects(cx: &impl MemoryCx, call: OperationId) -> MemoryEffects {
    let Some(view) = matchers::call_view(cx.context(), call) else {
        return MemoryEffects::default();
    };
    if !view.bundles.is_empty() {
        return MemoryEffects::default();
    }
    let effects = memory_effects::record_effects(view.attributes);
    match callee_effects(cx, call) {
        Some(callee) => effects.intersect(callee),
        None => effects,
    }
}

fn argument_mod_ref(cx: &impl MemoryCx, call: OperationId, index: usize) -> memory_effects::ModRef {
    let mut kind = memory_effects::MODREF;
    let callee_arguments = match matchers::generic(cx.context(), call) {
        GenericProps::Call(record) => Some(&record.callee_argument_attributes),
        GenericProps::BuiltinCall(record) => Some(&record.callee_argument_attributes),
        _ => None,
    };
    if let Some(view) = matchers::call_view(cx.context(), call)
        && let Some(attributes) = view.argument_attributes.get(index)
    {
        kind &= memory_effects::record_argument_mod_ref(attributes);
    }
    if let Some(attributes) = callee_arguments.and_then(|a| a.get(index)) {
        kind &= memory_effects::record_argument_mod_ref(attributes);
    }
    if cx.context().opcode(call) == GenericOp::Call.id()
        && let Some(function) = callee_declaration(cx, call)
        && index < function.arguments().len()
    {
        kind &=
            memory_effects::ir_argument_mod_ref(function.argument_attributes(index).unwrap_or(&[]));
    }
    kind
}

const ESCAPE_WORK: i64 = 64;

/// Whether the pointer is only ever an address of loads and stores, so no other code can reach
/// its object through it (Python `never_escapes`).
pub fn never_escapes(cx: &impl MemoryCx, base: ValueId) -> bool {
    let context = cx.context();
    let mut pending = vec![base];
    let mut seen = HashSet::default();
    let mut remaining = ESCAPE_WORK;
    while let Some(value) = pending.pop() {
        if !seen.insert(value) {
            continue;
        }
        for &use_ in context.value(value).uses() {
            remaining -= 1;
            if remaining < 0 {
                return false;
            }
            let operand = context.operand(use_);
            let crate::ir::OperandOwner::Operation(owner) = operand.owner else {
                return false;
            };
            let opcode = context.opcode(owner);
            if (opcode == GenericOp::Load.id() && operand.number() == 0)
                || (opcode == GenericOp::Store.id() && operand.number() == 1)
            {
                continue;
            }
            if opcode == GenericOp::PtrAdd.id() && operand.number() == 0 {
                pending.push(context.operation(owner).results()[0]);
                continue;
            }
            return false;
        }
    }
    true
}

/// Only the object itself shows all its uses. A join can hide an escape.
fn unescaped_local(cx: &impl MemoryCx, base: ValueId) -> bool {
    direct_object(cx, base).is_some_and(|(kind, _)| kind == ObjectKind::Local)
        && never_escapes(cx, base)
}

fn local_object(cx: &impl MemoryCx, base: ValueId) -> bool {
    underlying_object(cx, base).is_some_and(|(kind, _)| kind == ObjectKind::Local)
}

/// Whether a pointer argument the callee may write through may point into the object of `base`.
fn argument_reaches(cx: &impl MemoryCx, call: OperationId, base: ValueId) -> bool {
    for (index, argument) in matchers::call_arguments(cx.context(), call)
        .into_iter()
        .enumerate()
    {
        match cx.value_type(argument) {
            LlvmType::Vector { element, .. } if matches!(*element, LlvmType::Pointer { .. }) => {
                return true;
            }
            LlvmType::Pointer { .. } => {}
            _ => continue,
        }
        if argument_mod_ref(cx, call, index) & memory_effects::MOD == 0 {
            continue;
        }
        match memory_address(cx, argument) {
            Some(address)
                if cx.policy().distinct_objects && distinct_objects(cx, address.base, base) => {}
            _ => return true,
        }
    }
    false
}

/// Whether the call may write some of the `size` bytes at `pointer`, as LLVM's
/// AAResults::getModRefInfo() asks of a call's memory effects (Python `call_may_modify`).
///
/// `inaccessiblemem` and the target locations are no memory the program names. `argmem` is
/// reached only through pointer arguments the callee may write through, none of which may point
/// into the bytes' object. `errnomem` is no access wider than an `int` and no object the function
/// owns (BasicAA's aliasErrno()). And `other` cannot reach an object whose address never escapes.
pub fn call_may_modify(cx: &impl MemoryCx, call: OperationId, pointer: ValueId, size: u64) -> bool {
    if !cx.policy().calls {
        return true;
    }
    // Stack restoration is a barrier regardless of mod/ref: a read can lose its storage. A
    // second return of a returns-twice call needs no rule: the state its arrival takes joins those
    // of the calls that may jump there (doc/returns_twice.md).
    if let GenericProps::BuiltinCall(record) = matchers::generic(cx.context(), call)
        && record.callee_name.starts_with("llvm.stackrestore")
    {
        return true;
    }
    let effects = call_effects(cx, call);
    if !effects.writes() {
        return false;
    }
    let Some(address) = memory_address(cx, pointer) else {
        return true;
    };
    let base = address.base;
    for (location, kind) in memory_effects::LOCATIONS.iter().zip(effects.0) {
        if kind & memory_effects::MOD == 0
            || matches!(*location, "inaccessiblemem" | "target_mem0" | "target_mem1")
        {
            continue;
        }
        let reaches = match *location {
            "argmem" => argument_reaches(cx, call, base),
            "errnomem" => size <= cx.policy().errno_bytes && !local_object(cx, base),
            _ => !unescaped_local(cx, base),
        };
        if reaches {
            return true;
        }
    }
    false
}

/// Whether an ordinary load would read the same bytes at `after`.
///
/// This proves contents, not permission to rewire state outputs. Every required path must reach
/// the original input without a possible clobber.
pub fn load_unchanged_at(cx: &impl MemoryCx, load: OperationId, after: ValueId) -> bool {
    if !unordered_load(cx, load) {
        return false;
    }
    let Some(before) = optional_input_state(cx.context(), load) else {
        return false;
    };
    if before == after {
        return true;
    }
    reaching_stores(cx, load, after, Some(before)).is_some_and(|stores| stores.is_empty())
}

/// First possible writes on every state path, or None for unknown history.
///
/// A known `before` ends a path without a clobber. With no such frontier, every path must reach
/// an ordinary store. Only proven-disjoint stores are crossed. Both public queries use this
/// same bounded traversal.
fn reaching_stores(
    cx: &impl MemoryCx,
    load: OperationId,
    after: ValueId,
    before: Option<ValueId>,
) -> Option<Vec<OperationId>> {
    let pointer = matchers::data_inputs(cx.context(), load)[0];
    let size = memory_access_size(cx, load)?;
    let block = cx.context().operation(load).block;
    let mut pending = vec![after];
    let mut seen = HashSet::default();
    let mut stores = Vec::new();
    let mut remaining = cx.policy().state_work;
    while !pending.is_empty() {
        remaining -= 1;
        if remaining < 0 {
            return None;
        }
        let state = pending.pop().expect("a pending state");
        if Some(state) == before || !seen.insert(state) {
            continue;
        }
        let ValueProducer::Operation(owner) = cx.context().value(state).owner else {
            return None;
        };
        if cx.context().operation(owner).block != block {
            return None;
        }
        if cx.context().opcode(owner) == GenericOp::StateJoin.id() {
            let operands = cx.context().operation(owner).operands();
            if (pending.len() + operands.len()) as i64 > remaining {
                return None;
            }
            for &operand in operands {
                pending.push(matchers::operand_value(cx.context(), operand));
            }
            continue;
        }
        if unordered_load(cx, owner) {
            pending.push(optional_input_state(cx.context(), owner)?);
            continue;
        }
        let opcode = cx.context().opcode(owner);
        if opcode == GenericOp::Call.id() || opcode == GenericOp::BuiltinCall.id() {
            let previous = optional_input_state(cx.context(), owner)?;
            if call_may_modify(cx, owner, pointer, size) {
                return None;
            }
            pending.push(previous);
            continue;
        }
        if opcode != GenericOp::Store.id() {
            return None;
        }
        let GenericProps::Store(record) = matchers::generic(cx.context(), owner) else {
            return None;
        };
        if record.volatile || record.ordering.is_some() {
            return None;
        }
        let destination = matchers::data_inputs(cx.context(), owner)[1];
        let written_size = memory_access_size(cx, owner)?;
        if accesses_disjoint(
            cx,
            pointer,
            size,
            destination,
            written_size,
            Some((load, owner)),
        ) {
            pending.push(input_state(cx.context(), owner));
        } else {
            stores.push(owner);
        }
    }
    Some(stores)
}

/// Byte ranges `(start, end)`, relative to `pointer` and clipped to `[0, size)`, that ordinary
/// stores of `state`'s block write last before it, one range per store and contiguous run of its
/// bytes, in order (Python `stored_ranges`).
///
/// The walk goes back from `state` over reads, joins, disjoint stores and calls that cannot write
/// the bytes, and records the bytes of each store at a known distance that no store found before
/// (a younger one, on a linear chain) wrote. Unlike `reaching_stores()` it does not stop at the
/// first such store, as an earlier one may write other bytes, and an effect it cannot see past
/// ends only its own path: the result is the stores it found, never a proof that no other write
/// happened.
pub fn stored_ranges(
    cx: &impl MemoryCx,
    pointer: ValueId,
    size: u64,
    state: ValueId,
) -> Vec<(u64, u64)> {
    let context = cx.context();
    let block = match context.value(state).owner {
        ValueProducer::Operation(owner) => context.operation(owner).block,
        ValueProducer::Block(_) => None,
    };
    let mut pending = vec![state];
    let mut seen = HashSet::default();
    let mut ranges: Vec<(u64, u64, OperationId)> = Vec::new();
    let mut covered = vec![false; size as usize];
    let mut remaining = cx.policy().state_work;
    while remaining > 0 {
        let Some(current) = pending.pop() else {
            break;
        };
        remaining -= 1;
        if !seen.insert(current) {
            continue;
        }
        let ValueProducer::Operation(owner) = context.value(current).owner else {
            continue;
        };
        if block.is_none() || context.operation(owner).block != block {
            continue;
        }
        let opcode = context.opcode(owner);
        if opcode == GenericOp::StateJoin.id() {
            for &operand in context.operation(owner).operands() {
                pending.push(matchers::operand_value(context, operand));
            }
            continue;
        }
        let Some(previous) = optional_input_state(context, owner) else {
            continue;
        };
        if unordered_load(cx, owner) {
            pending.push(previous);
            continue;
        }
        if opcode == GenericOp::Call.id() || opcode == GenericOp::BuiltinCall.id() {
            if !call_may_modify(cx, owner, pointer, size) {
                pending.push(previous);
            }
            continue;
        }
        if opcode != GenericOp::Store.id() {
            continue;
        }
        let GenericProps::Store(record) = matchers::generic(context, owner) else {
            continue;
        };
        if record.volatile || record.ordering.is_some() {
            continue;
        }
        let destination = matchers::data_inputs(context, owner)[1];
        let Some(written) = memory_access_size(cx, owner) else {
            continue;
        };
        if let Some(distance) = pointer_difference(cx, pointer, destination) {
            let LlvmType::Pointer { address_space } = cx.value_type(pointer) else {
                unreachable!("a pointer");
            };
            let bits = cx.layout().pointer_size_bits(address_space).unwrap_or(64);
            let mut distance = distance;
            if distance >= BigInt::from(1) << (bits - 1) {
                distance -= BigInt::from(1) << bits;
            }
            // Only the youngest store of a byte matters: an older one shows only where no store
            // found before covers it.
            let start = distance.clone().max(BigInt::zero());
            let end = (distance + written).min(BigInt::from(size));
            let (start, end) = (
                start.to_u64().unwrap_or(u64::MAX),
                end.to_i128().unwrap_or(-1),
            );
            let mut byte = start;
            while (byte as i128) < end {
                if !covered[byte as usize] {
                    covered[byte as usize] = true;
                    match ranges.last_mut() {
                        Some(last) if last.1 == byte && last.2 == owner => last.1 = byte + 1,
                        _ => ranges.push((byte, byte + 1, owner)),
                    }
                }
                byte += 1;
            }
            if covered.iter().all(|&c| c) {
                break;
            }
            pending.push(previous);
        } else if accesses_disjoint(cx, pointer, size, destination, written, None) {
            pending.push(previous);
        }
    }
    let mut result: Vec<(u64, u64)> = ranges.into_iter().map(|(s, e, _)| (s, e)).collect();
    result.sort();
    result
}

fn forwardable_type(ty: &LlvmType) -> bool {
    let element = match ty {
        LlvmType::Vector { scalable: true, .. } => return false,
        LlvmType::Vector { element, .. } => element,
        other => other,
    };
    matches!(
        element,
        LlvmType::Float | LlvmType::Double | LlvmType::Integer(8 | 16 | 32 | 64)
    )
}

/// A same-type SSA value every required reaching store wrote, if known.
///
/// Native byte-sized integer and float/double scalars or fixed vectors are supported, without
/// byte reinterpretation or aggregate-padding reasoning. This is a query; ordinary load
/// elimination remains the caller's job.
pub fn stored_load_value(cx: &impl MemoryCx, load: OperationId) -> Option<ValueId> {
    if !unordered_load(cx, load) || extending_load(cx, load) {
        return None;
    }
    let ty = cx.value_type(cx.result(load));
    let after = optional_input_state(cx.context(), load)?;
    if !forwardable_type(&ty) {
        return None;
    }
    let size = store_size(cx, &ty)?;
    if memory_access_size(cx, load) != Some(size) {
        return None;
    }
    let stores = reaching_stores(cx, load, after, None)?;
    let pointer = matchers::data_inputs(cx.context(), load)[0];
    let mut replacement: Option<ValueId> = None;
    for store in stores {
        let inputs = matchers::data_inputs(cx.context(), store);
        let (value, destination) = (inputs[0], inputs[1]);
        if cx.value_type(value) != ty
            || memory_access_size(cx, store) != Some(size)
            || !pointer_difference(cx, pointer, destination).is_some_and(|d| d.is_zero())
            || replacement.is_some_and(|replacement| replacement != value)
        {
            return None;
        }
        replacement = Some(value);
    }
    replacement
}

/// Second minus first, including seeded, equal-step pointer arguments.
///
/// Only a pair in one block is considered. Every incoming edge either proves the same concrete
/// displacement or passes that pair on with equal affine increments. At least one concrete seed
/// is required; no cyclic assumption alone proves a displacement. This is a query, not a
/// pointer/Phi rewrite.
pub fn pointer_difference(cx: &impl MemoryCx, first: ValueId, second: ValueId) -> Option<BigInt> {
    let (a, b) = (memory_address(cx, first)?, memory_address(cx, second)?);
    if let Some(known) = address_difference(cx, &a, &b) {
        return Some(known);
    }
    if a.bits != b.bits || a.address_space != b.address_space || a.terms != b.terms {
        return None;
    }
    let (first_base, second_base) = (a.base, b.base);
    let ValueProducer::Block(block) = cx.context().value(first_base).owner else {
        return None;
    };
    if cx.context().value(second_base).owner != ValueProducer::Block(block)
        || cx.context().block(block).incoming().len() > cx.policy().argument_edges
    {
        return None;
    }
    let (first_number, second_number) = (
        cx.context().value(first_base).number(),
        cx.context().value(second_base).number(),
    );
    let mut displacement: Option<BigInt> = None;
    let modulus = (BigInt::from(1) << a.bits) - 1;
    for &edge in cx.context().block(block).incoming() {
        let operands = cx.context().edge(edge).operands();
        let x = memory_address(
            cx,
            matchers::operand_value(cx.context(), operands[first_number]),
        )?;
        let y = memory_address(
            cx,
            matchers::operand_value(cx.context(), operands[second_number]),
        )?;
        if let Some(delta) = address_difference(cx, &x, &y) {
            if displacement.as_ref().is_some_and(|known| *known != delta) {
                return None;
            }
            displacement = Some(delta);
        } else if !(x.base == first_base
            && y.base == second_base
            && x.terms == y.terms
            && x.offset == y.offset)
        {
            return None;
        }
    }
    Some((displacement? + &b.offset - &a.offset) & modulus)
}
