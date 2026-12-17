//! Local generic MIR rewrites before target instruction selection (Python's
//! `isel/generic_rewrite.py`).
//!
//! Each rule recognizes a generic operation and may replace it with operations inserted
//! immediately before the original. Replacements use ordinary SSA mutation and leave state edges
//! intact. Rules are run to a fixed point so an expansion's new operations may simplify
//! immediately.
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::graph::loops::LoopInfo;
use crate::hash::HashSet;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::generic_build::build_iconst;
use crate::isel::generic_build::build_values;
use crate::mir::generic::{Cast, Load, Plain};
use crate::mir::generic::{Fields, GenericProps, Predicate};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;

const FLAG_NSW: u32 = 1;
const FLAG_NUW: u32 = 2;
const FLAG_DISJOINT: u32 = 8;

/// What a target tells the generic rules and the combining steps of [`rewrite_generic_mir`]
/// (Python's `GenericRewritePolicy`). One policy serves every run of a function, so a rule reads
/// the same target in whichever registry it is listed.
#[derive(Clone, Debug, Default)]
pub struct GenericRewritePolicy {
    /// Width an integer register operation may be narrowed to for free: its truncation costs
    /// nothing (a register subset) and its result is zero-extended. Zero: none, which disables the
    /// rules that need it.
    pub free_narrow_bits: u32,
    /// Constant factors the target multiplies by in one cheap instruction (x86: 3, 5 and 9, by
    /// LEA); larger products of them and powers of two split into those.
    pub cheap_factors: Vec<i64>,
    /// Whether the target folds an extension into a load: a load with an extension among its
    /// users becomes the extension's alone, the other users truncating it, and an extended load
    /// costs nothing more.
    pub free_load_extensions: bool,
    /// The proofs and work limits of the memory queries (`isel/memory_disambiguate`).
    pub disambiguation: crate::isel::memory_disambiguate::DisambiguationPolicy,
    /// Whether `((x >> c) & m) << s` with c > s becomes `(x >> (c - s)) & (m << s)`, one
    /// instruction fewer where nothing else absorbs the left shift. This needs an immediate
    /// mask as wide as the scaled field.
    pub shift_pair_masks: bool,
    /// Left shifts an address absorbs as its index scale (x86: 1, 2 and 3); such an index keeps
    /// its narrow mask and the scale.
    pub index_scale_shifts: Vec<u32>,
    /// The largest access, in bytes, that may combine narrower ones, also where unaligned
    /// (`combined_halves`, `byte_combine`). Zero: none.
    pub combine_access_bytes: u32,
    /// The widest store, in bytes, that constant stores merge into after GEP expansion
    /// (`store_merging`). Zero: none.
    pub merge_store_bytes: u32,
    /// The size of a zero vector store that runs of zero bytes may merge into, beyond
    /// `merge_store_bytes`.
    pub merge_zero_vector_bytes: u32,
    /// A vector width for repeated runs of scalar constants.
    pub merge_pattern_vector_bytes: u32,
    /// The widest vector, in bytes, that two adjacent field copies may merge into.
    pub merge_copy_bytes: u32,
    /// Whether address-only joins of one common pointer plus constant displacements become a
    /// join of offsets, for 64-bit targets that can address memory with a base and an index
    /// register.
    pub fold_pointer_offsets: bool,
}

/// The generic rules' part of a rewrite context (Python's `GenericRewriteContext`): the policy and
/// what the rules learn on the way.
#[derive(Default)]
pub struct GenericExtra {
    pub policy: GenericRewritePolicy,
    /// The loop tree, computed when a rule first asks; CFG-changing rules invalidate it.
    pub loops: Option<LoopInfo<BlockId>>,
    /// Whether a rule removed an insert, whose scalar may be a load nothing reads any more.
    pub removed_inserts: bool,
}

impl crate::isel::rewrite::CfgAnalyses for GenericExtra {
    fn invalidate_cfg(&mut self) {
        self.loops = None;
    }
}

/// A context for the generic rules over `function` (Python's `GenericRewriteContext(function,
/// layout, policy)`); the memory queries take the policy's disambiguation.
pub fn generic_rewrite_context<'a>(
    context: &'a mut crate::mir::Context,
    function: &'a crate::mir::MIFunction,
    data: &'a mut Option<crate::llvm_ir::Module>,
    layout: crate::llvm_ir::DataLayout,
    policy: &GenericRewritePolicy,
) -> RewriteContext<'a, GenericExtra> {
    let mut cx = RewriteContext::new(
        context,
        function,
        data,
        GenericExtra {
            policy: policy.clone(),
            ..GenericExtra::default()
        },
    )
    .with_layout(layout);
    cx.disambiguation = policy.disambiguation;
    cx
}

/// Rewrite supported generic operations in place; return whether MIR changed (Python's
/// `rewrite_generic_mir`). `rewrites` are the local rules; the policy is the context's.
///
/// Around the fixpoint of the rules run the steps over the whole function: equal and offset
/// block arguments merge before it; after it come pointer offset factoring, vector induction
/// scaling, byte access combining, which assumes profitable unaligned accesses, and the merging
/// of constant stores and field copies.
pub fn rewrite_generic_mir(
    cx: Cx<'_, '_>,
    rewrites: &super::rewrite::Rewrites<GenericExtra>,
) -> Result<bool, String> {
    let policy = cx.extra.policy.clone();
    let mut changed = crate::isel::block_arguments::merge_offset_arguments(cx);
    changed |= crate::isel::block_arguments::merge_congruent_arguments(cx);
    changed |= super::rewrite::apply_rewrites(rewrites, cx, true)?;
    if cx.extra.removed_inserts {
        // The scalars of removed inserts, loaded and read by nothing else.
        crate::isel::unread_loads::remove_unread_loads(cx.context, cx.function);
    }
    if policy.fold_pointer_offsets {
        changed |= crate::isel::address_arguments::factor_address_arguments(cx);
    }
    changed |= crate::isel::block_arguments::scale_vector_inductions(cx);
    changed |= crate::isel::byte_combine::combine_byte_accesses(cx, policy.combine_access_bytes);
    changed |= crate::isel::store_merging::merge_constant_stores(
        cx,
        policy.merge_store_bytes,
        policy.merge_zero_vector_bytes,
        policy.merge_pattern_vector_bytes,
    );
    changed |= crate::isel::store_merging::merge_field_copies(cx, policy.merge_copy_bytes);
    Ok(changed)
}

pub type Cx<'a, 'b> = &'a mut RewriteContext<'b, GenericExtra>;

/// Replace the operation by `result`, which takes over the operation's name unless it has one
/// of its own, and bypass any state on the operation (Python `replace_pure`).
pub fn replace(cx: Cx<'_, '_>, operation: OperationId, result: ValueId) {
    crate::isel::rewrite::builder::replace_pure(cx.context, operation, result);
}

/// `value` as a signed number of `bits` bits: what a multiplication by it does to the low `bits`
/// bits of a product. 255 is -1 in 8 bits.
pub fn signed_low_bits(value: &BigInt, bits: u32) -> BigInt {
    let modulus = BigInt::from(1) << bits;
    let reduced = ((value % &modulus) + &modulus) % &modulus;
    if reduced >= (&modulus >> 1) {
        reduced - modulus
    } else {
        reduced
    }
}

/// Remove the extension and arithmetic a peeled index leaves unread, so that the load it came
/// from has its one user again and folds into the new extension.
fn remove_unread(cx: Cx<'_, '_>, mut value: ValueId) {
    loop {
        if !cx.context.value(value).uses().is_empty() {
            return;
        }
        let crate::ir::ValueProducer::Operation(operation) = cx.context.value(value).owner else {
            return;
        };
        if !matches!(
            GenericOp::from_id(cx.context.opcode(operation)),
            Some(GenericOp::Sext | GenericOp::Add | GenericOp::Sub)
        ) {
            return;
        }
        value = cx.input(value, 0);
        cx.context.invalidate_operation(operation);
    }
}

/// `(rest, constant)` with `value` equal to `rest + constant` as an index of `bits` bits, `rest`
/// already of that width; `(value, 0)` where no constant comes off.
///
/// LLVM's SeparateConstOffsetFromGEP does the same: the constant goes into the GEP's offset, and
/// from there into an address displacement, rather than an add or subtract on the index.
/// `sext(x +nsw c)` is `sext(x) + c` since the add does not wrap; so is a narrower index the GEP
/// extends itself. An index of the full width may wrap: addresses do too.
fn peel_constant(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    value: ValueId,
    width: u32,
    bits: u32,
) -> (ValueId, BigInt) {
    let mut narrow = width < bits;
    let mut source = value;
    if !narrow && matchers::matches(cx.context, value, &[GenericOp::Sext]) {
        source = cx.input(value, 0);
        narrow = true;
    }
    if !matchers::matches(cx.context, source, &[GenericOp::Add, GenericOp::Sub]) {
        return (value, BigInt::from(0));
    }
    let source_op = matchers::defining_op(cx.context, source).expect("an operation");
    let inputs = matchers::data_inputs(cx.context, source_op);
    let (lhs, rhs) = (inputs[0], inputs[1]);
    let Some(mut constant) = matchers::int_constant(cx.context, rhs).cloned() else {
        return (value, BigInt::from(0));
    };
    if constant == BigInt::from(0) {
        return (value, BigInt::from(0));
    }
    if narrow {
        let nsw = matches!(
            matchers::generic(cx.context, source_op),
            GenericProps::BinOp(b) if b.flags.0 & FLAG_NSW != 0
        );
        if !nsw {
            return (value, BigInt::from(0));
        }
    }
    if matchers::matches(cx.context, source, &[GenericOp::Sub]) {
        constant = -constant;
    }
    let mut lhs = lhs;
    if narrow {
        lhs = cx.build_value(
            cx.block_of(anchor),
            GenericOp::Sext,
            LlvmType::Integer(bits),
            &[lhs],
            crate::mir::generic::Cast::new(),
        );
    }
    (lhs, constant)
}

/// The decomposition of a MIR GEP into index terms and a constant byte offset (LLVM's
/// `decompose_gep`): `(index operand position, stride)` for every variable index.
struct GepPlan {
    index_bits: u32,
    terms: Vec<(usize, i128)>,
    constant: i128,
}

fn signed_index(value: i128, bits: u32) -> i128 {
    if bits >= 128 {
        return value;
    }
    let modulus = 1i128 << bits;
    let reduced = value.rem_euclid(modulus);
    if reduced >= modulus >> 1 {
        reduced - modulus
    } else {
        reduced
    }
}

/// An index of a GEP: its integer width and, if it is a constant, its value.
pub struct GepIndex {
    pub bits: u32,
    pub constant: Option<BigInt>,
}

/// The decomposition of a GEP over `source` with the given indices (the first scales by the
/// size of `source`) into variable terms and a constant byte offset; none for GEPs the planner
/// does not handle.
// Python's tuple.
#[allow(clippy::type_complexity)]
pub fn decompose_indices(
    layout: &crate::llvm_ir::DataLayout,
    address_space: u32,
    source: &LlvmType,
    indices: &[GepIndex],
) -> Option<(u32, Vec<(usize, i128)>, i128)> {
    let bits = layout.index_size_bits(address_space).ok()? as u32;
    let mut current = source.clone();
    let size_of = |ty: &LlvmType, store: bool| -> Option<i128> {
        let llvm = ty.to_llvm()?;
        let size = if store {
            layout.store_size(&llvm.types, llvm.get())
        } else {
            layout.alloc_size(&llvm.types, llvm.get())
        };
        size.ok().map(i128::from)
    };
    size_of(&current, false)?; // reject unsized types even with no indices
    let mut terms = Vec::new();
    let mut constant = 0i128;
    for (position, index) in indices.iter().enumerate() {
        let stride;
        if position > 0
            && let LlvmType::Named(_) = &current
            && let Some(llvm) = current.to_llvm()
            && let Ok((types, resolved)) = layout.resolve_named(&llvm.types, llvm.get())
            // A member that is itself an identified structure goes by its name.
            && let Some(body) = LlvmType::from_llvm_in_layout(layout, types, resolved)
        {
            // The member types of a named structure, which may name others.
            current = body;
        }
        if position == 0 {
            stride = size_of(&current, false)?;
        } else if let LlvmType::Struct { fields, .. } = &current {
            let field = index.constant.as_ref()?;
            if index.bits != 32 {
                return None;
            }
            let field = usize::try_from(field).ok()?;
            let llvm = current.to_llvm()?;
            constant += i128::from(
                layout
                    .struct_layout(&llvm.types, llvm.get())
                    .ok()?
                    .field_offsets
                    .get(field)
                    .copied()?,
            );
            let next = fields.get(field)?.clone();
            current = next;
            continue;
        } else if let LlvmType::Array { element, .. } = &current {
            let element = (**element).clone();
            stride = size_of(&element, false)?;
            current = element;
        } else if let LlvmType::Vector { element, .. } = &current {
            let element = (**element).clone();
            stride = size_of(&element, true)?;
            current = element;
        } else {
            return None;
        }
        let stride = signed_index(stride, bits);
        if let Some(value) = &index.constant {
            let value = i128::try_from(value).ok()?;
            constant += signed_index(value, index.bits) * stride;
        } else if stride != 0 {
            terms.push((position + 1, stride));
        }
    }
    Some((bits, terms, signed_index(constant, bits)))
}

fn decompose_gep(cx: &RewriteContext<'_, GenericExtra>, gep: OperationId) -> Option<GepPlan> {
    let result = cx.result(gep);
    let LlvmType::Pointer { address_space } = cx.value_type(result) else {
        return None; // vector-result GEPs are not decomposed
    };
    let inputs = matchers::data_inputs(cx.context, gep);
    if cx.value_type(inputs[0]) != (LlvmType::Pointer { address_space }) {
        return None;
    }
    let GenericProps::Gep(properties) = matchers::generic(cx.context, gep) else {
        return None;
    };
    let Type::Llvm(text) = &properties.source_element_type else {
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
            constant: matchers::int_constant(cx.context, index).cloned(),
        });
    }
    let (index_bits, terms, constant) =
        decompose_indices(&cx.layout, address_space, &source, &indices)?;
    Some(GepPlan {
        index_bits,
        terms,
        constant,
    })
}

fn rewrite_gep(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let Some(plan) = decompose_gep(cx, operation) else {
        // A target may select GEP forms that the scalar byte-offset planner cannot decompose,
        // notably vector-result or scalable forms.
        return false;
    };
    let index_type = LlvmType::Integer(plan.index_bits);
    let bits = plan.index_bits;
    let inputs = matchers::data_inputs(cx.context, operation);
    let (inbounds, nusw, nuw) = match matchers::generic(cx.context, operation) {
        GenericProps::Gep(g) => (g.inbounds, g.nusw, g.nuw),
        _ => return false,
    };
    let pointer_type = cx.value_type(cx.result(operation));
    let mut base = inputs[0];
    let mut total = BigInt::from(plan.constant);
    let mut peeled_indices: Vec<ValueId> = Vec::new();
    for &(position, stride) in &plan.terms {
        let original = inputs[position];
        let LlvmType::Integer(index_bits) = cx.value_type(original) else {
            return false;
        };
        let (mut value, peeled) = peel_constant(cx, operation, original, index_bits, bits);
        total += &peeled * stride;
        let peeled_any = peeled != BigInt::from(0);
        if peeled_any {
            peeled_indices.push(original);
        }
        if index_bits < bits && !peeled_any {
            value = cx.build_value(
                cx.block_of(operation),
                GenericOp::Sext,
                &index_type,
                &[value],
                crate::mir::generic::Cast::new(),
            );
        } else if index_bits > bits {
            value = cx.build_value(
                cx.block_of(operation),
                GenericOp::Trunc,
                &index_type,
                &[value],
                crate::mir::generic::Cast::new(),
            );
        }
        if stride != 1 {
            let factor = build_iconst(cx.context, cx.function, &index_type, stride);
            // The flags describe the original index; without its constant, the product may
            // overflow where that one did not.
            let flags = if peeled_any {
                0
            } else {
                (if inbounds || nusw { FLAG_NSW } else { 0 }) | (if nuw { FLAG_NUW } else { 0 })
            };
            value = cx.build_value(
                cx.block_of(operation),
                GenericOp::Mul,
                &index_type,
                &[value, factor],
                crate::mir::generic::BinOp {
                    flags: crate::mir::generic::Flags(flags),
                    ..crate::mir::generic::BinOp::new()
                },
            );
        }
        base = cx.build_value(
            cx.block_of(operation),
            GenericOp::PtrAdd,
            &pointer_type,
            &[base, value],
            crate::mir::generic::Plain,
        );
    }
    let total = signed_low_bits(&total, bits);
    if total != BigInt::from(0) {
        let offset = build_iconst(cx.context, cx.function, &index_type, total);
        base = cx.build_value(
            cx.block_of(operation),
            GenericOp::PtrAdd,
            &pointer_type,
            &[base, offset],
            crate::mir::generic::Plain,
        );
    }
    replace(cx, operation, base);
    for value in peeled_indices {
        remove_unread(cx, value);
    }
    true
}

pub fn rule_gep() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_GEP", rewrite_gep).on_operations(&[GenericOp::Gep])
}

/// `p + sext(x +nsw c) * s` is `(p + sext(x) * s) + c * s`, the peeling of `rewrite_gep` for the
/// GEPs that `lower_geps()` expanded before strength reduction: its index is `sext(x +nsw c)`,
/// scaled by the element size. LLVM's X86 address matching takes the same constant out of a sign
/// extension into the displacement. Neither the add nor the extension needs to be the index's
/// alone: the original stays for its other readers, and the address gains an extension of `x`
/// that others can share.
fn peel_ptradd_offset(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let inputs = matchers::data_inputs(cx.context, operation);
    let [base, index] = inputs[..] else {
        return false;
    };
    let ty = cx.value_type(index);
    let pointer_type = cx.value_type(cx.result(operation));
    let LlvmType::Pointer { address_space } = pointer_type else {
        return false;
    };
    let LlvmType::Integer(bits) = ty else {
        return false;
    };
    if u64::from(bits) != cx.layout.index_size_bits(address_space).unwrap_or(0) {
        return false;
    }
    let mut scaled = index;
    let mut scale = BigInt::from(1);
    if matchers::matches(cx.context, index, &[GenericOp::Mul, GenericOp::Shl]) {
        let index_op = matchers::defining_op(cx.context, index).expect("an operation");
        let parts = matchers::data_inputs(cx.context, index_op);
        let (mut value, mut amount) = (parts[0], parts[1]);
        let mut factor = matchers::int_constant(cx.context, amount).cloned();
        if factor.is_none() && matchers::matches(cx.context, index, &[GenericOp::Mul]) {
            std::mem::swap(&mut value, &mut amount);
            factor = matchers::int_constant(cx.context, amount).cloned();
        }
        let Some(mut factor) = factor else {
            return false;
        };
        if matchers::matches(cx.context, index, &[GenericOp::Shl]) {
            if factor < BigInt::from(0) || factor >= BigInt::from(bits) {
                return false;
            }
            factor = BigInt::from(1) << u32::try_from(&factor).unwrap();
        }
        scaled = value;
        scale = factor;
    }
    if !matchers::matches(cx.context, scaled, &[GenericOp::Sext]) {
        return false;
    }
    let (rest, constant_part) = peel_constant(cx, operation, scaled, bits, bits);
    let displacement = signed_low_bits(&(&constant_part * &scale), bits);
    let limit: BigInt = BigInt::from(1) << 31u32;
    if constant_part == BigInt::from(0) || displacement < -limit.clone() || displacement >= limit {
        remove_unread(cx, rest);
        return false;
    }
    let mut rest = rest;
    if scaled != index {
        let factor = build_iconst(cx.context, cx.function, &ty, scale);
        rest = cx.build_value(
            cx.block_of(operation),
            GenericOp::Mul,
            &ty,
            &[rest, factor],
            crate::mir::generic::BinOp::new(),
        );
    }
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::PtrAdd,
        &pointer_type,
        &[base, rest],
        crate::mir::generic::Plain,
    );
    let offset = build_iconst(cx.context, cx.function, &ty, displacement);
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::PtrAdd,
        &pointer_type,
        &[result, offset],
        crate::mir::generic::Plain,
    );
    replace(cx, operation, result);
    if scaled != index && cx.context.value(index).uses().is_empty() {
        let index_op = matchers::defining_op(cx.context, index).expect("an operation");
        cx.context.invalidate_operation(index_op);
    }
    remove_unread(cx, scaled);
    true
}

pub fn rule_peel_ptradd_offset() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_PEEL_PTRADD_OFFSET", peel_ptradd_offset).on_operations(&[GenericOp::PtrAdd])
}

/// Wrap the low index-width bits without carrying into higher pointer bits. Integer
/// reconstruction is valid only for integral pointer representations. It must happen before
/// address matching can absorb a PtrAdd into a native full-width memory operand or LEA.
fn narrow_ptradd(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let pointer_type = cx.value_type(cx.result(operation));
    let LlvmType::Pointer { address_space } = pointer_type else {
        return false;
    };
    let bits = cx.layout.index_size_bits(address_space).unwrap_or(64) as u32;
    let pointer_bits = cx.layout.pointer_size_bits(address_space).unwrap_or(64) as u32;
    if bits == pointer_bits
        || cx
            .layout
            .non_integral_address_spaces()
            .contains(&address_space)
    {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (base, mut offset) = (inputs[0], inputs[1]);
    let index_type = LlvmType::Integer(bits);
    let integer_type = LlvmType::Integer(pointer_bits);
    let address = cx.build_value(
        cx.block_of(operation),
        GenericOp::Ptrtoint,
        &integer_type,
        &[base],
        crate::mir::generic::Cast::new(),
    );
    let low = cx.build_value(
        cx.block_of(operation),
        GenericOp::Trunc,
        &index_type,
        &[address],
        crate::mir::generic::Cast::new(),
    );
    let LlvmType::Integer(offset_bits) = cx.value_type(offset) else {
        return false;
    };
    if offset_bits != bits {
        let cast = if offset_bits < bits {
            GenericOp::Sext
        } else {
            GenericOp::Trunc
        };
        offset = cx.build_value(
            cx.block_of(operation),
            cast,
            &index_type,
            &[offset],
            crate::mir::generic::generic_properties(cast, Fields::new())
                .expect("a well-formed record"),
        );
    }
    let low = cx.build_value(
        cx.block_of(operation),
        GenericOp::Add,
        &index_type,
        &[low, offset],
        crate::mir::generic::BinOp::new(),
    );
    let low = cx.build_value(
        cx.block_of(operation),
        GenericOp::Zext,
        &integer_type,
        &[low],
        crate::mir::generic::Cast::new(),
    );
    let mask = build_iconst(
        cx.context,
        cx.function,
        &integer_type,
        -(BigInt::from(1) << bits),
    );
    let high = cx.build_value(
        cx.block_of(operation),
        GenericOp::And,
        &integer_type,
        &[address, mask],
        crate::mir::generic::BinOp::new(),
    );
    let combined = cx.build_value(
        cx.block_of(operation),
        GenericOp::Or,
        &integer_type,
        &[high, low],
        crate::mir::generic::BinOp {
            flags: crate::mir::generic::Flags(FLAG_DISJOINT),
            ..crate::mir::generic::BinOp::new()
        },
    );
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::Inttoptr,
        &pointer_type,
        &[combined],
        crate::mir::generic::Cast::new(),
    );
    replace(cx, operation, result);
    true
}

pub fn rule_narrow_ptradd() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_NARROW_PTRADD", narrow_ptradd).on_operations(&[GenericOp::PtrAdd])
}

/// X * +2.0 is X + X, without fast-math assumptions (LLVM's visitFMUL).
fn double_fmul(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut left, mut right) = (inputs[0], inputs[1]);
    let is_two = |cx: &RewriteContext<'_, GenericExtra>, v| {
        if matchers::float_constant(cx.context, v) == Some("0x1p+1") {
            return true;
        }
        // A vector with +2.0 in every lane.
        if !matchers::matches(cx.context, v, &[GenericOp::Constant]) {
            return false;
        }
        let LlvmType::Vector { count, element, .. } = cx.value_type(v) else {
            return false;
        };
        matches!(*element, LlvmType::Float | LlvmType::Double)
            && count > 0
            && (0..count as usize).all(|lane| {
                matchers::vector_constant_lane(cx.context, v, lane).is_some_and(|(_, text)| {
                    match text.strip_prefix("0x") {
                        Some(hex) if !hex.contains('p') => {
                            u64::from_str_radix(hex, 16).is_ok_and(|b| f64::from_bits(b) == 2.0)
                        }
                        _ => text == "0x1p+1" || text.parse::<f64>().is_ok_and(|f| f == 2.0),
                    }
                })
            })
    };
    if is_two(cx, left) {
        std::mem::swap(&mut left, &mut right);
    }
    if !is_two(cx, right) {
        return false;
    }
    let ty = cx.value_type(cx.result(operation));
    let flags = match matchers::generic(cx.context, operation) {
        GenericProps::BinOp(b) => b.flags.0,
        _ => 0,
    };
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::Fadd,
        &ty,
        &[left, left],
        crate::mir::generic::BinOp {
            flags: crate::mir::generic::Flags(flags),
            ..crate::mir::generic::BinOp::new()
        },
    );
    replace(cx, operation, result);
    true
}

/// Record the carry-free OR fact without prescribing target arithmetic: an `or` whose operands'
/// known-zero bits cover every position is disjoint (Python `_mark_disjoint_or`).
fn mark_disjoint_or(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    use super::generic_analysis::known_bits::value_known_bits as known_bits;
    let GenericProps::BinOp(properties) = matchers::generic(cx.context, operation) else {
        return false;
    };
    if properties.flags.0 & FLAG_DISJOINT != 0 {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (Some(a), Some(b)) = (
        known_bits(cx.context, Some(cx.function), inputs[0], 0),
        known_bits(cx.context, Some(cx.function), inputs[1], 0),
    ) else {
        return false;
    };
    if a.bits != b.bits || (&a.zero | &b.zero) != a.mask() {
        return false;
    }
    let properties = cx
        .context
        .properties_mut::<crate::mir::OperationProperties>(operation)
        .expect("MIR properties");
    if let GenericProps::BinOp(record) = &mut properties.generic {
        record.flags.0 |= FLAG_DISJOINT;
    }
    true
}

pub fn rule_mark_disjoint_or() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_MARK_DISJOINT_OR", mark_disjoint_or).on_operations(&[GenericOp::Or])
}

pub fn rule_double_fmul() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_DOUBLE_FMUL", double_fmul).on_operations(&[GenericOp::Fmul])
}

/// An extension or truncation of an integer constant, which lowering creates for call arguments,
/// is a constant of the new width.
fn fold_constant_cast(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let source = matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
    let Some(value) = matchers::int_constant(cx.context, source).cloned() else {
        return false;
    };
    let (LlvmType::Integer(source_bits), LlvmType::Integer(bits)) =
        (cx.value_type(source), cx.value_type(cx.result(operation)))
    else {
        return false;
    };
    // An i1 constant holds 0 or 1, every other one its signed value.
    let modulus = BigInt::from(1) << source_bits;
    let mut value = ((value % &modulus) + &modulus) % &modulus;
    let sext = cx.context.opcode(operation) == GenericOp::Sext.id();
    if sext && value >= (&modulus >> 1) {
        value -= &modulus;
    }
    let result_modulus = BigInt::from(1) << bits;
    let mut value = ((value % &result_modulus) + &result_modulus) % &result_modulus;
    if bits > 1 && value >= (&result_modulus >> 1) {
        value -= &result_modulus;
    }
    let ty = LlvmType::Integer(bits);
    let folded = build_iconst(cx.context, cx.function, &ty, value);
    replace(cx, operation, folded);
    true
}

pub fn rule_fold_constant_cast() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_FOLD_CONSTANT_CAST", fold_constant_cast).on_operations(&[
        GenericOp::Zext,
        GenericOp::Sext,
        GenericOp::Trunc,
    ])
}

const INVERSE_ICMP: [(Predicate, Predicate); 10] = [
    (Predicate::Eq, Predicate::Ne),
    (Predicate::Ne, Predicate::Eq),
    (Predicate::Slt, Predicate::Sge),
    (Predicate::Sge, Predicate::Slt),
    (Predicate::Sgt, Predicate::Sle),
    (Predicate::Sle, Predicate::Sgt),
    (Predicate::Ult, Predicate::Uge),
    (Predicate::Uge, Predicate::Ult),
    (Predicate::Ugt, Predicate::Ule),
    (Predicate::Ule, Predicate::Ugt),
];
const INVERSE_FCMP: [(Predicate, Predicate); 14] = [
    (Predicate::Oeq, Predicate::Une),
    (Predicate::Une, Predicate::Oeq),
    (Predicate::One, Predicate::Ueq),
    (Predicate::Ueq, Predicate::One),
    (Predicate::Olt, Predicate::Uge),
    (Predicate::Uge, Predicate::Olt),
    (Predicate::Ogt, Predicate::Ule),
    (Predicate::Ule, Predicate::Ogt),
    (Predicate::Ole, Predicate::Ugt),
    (Predicate::Ugt, Predicate::Ole),
    (Predicate::Oge, Predicate::Ult),
    (Predicate::Ult, Predicate::Oge),
    (Predicate::Ord, Predicate::Uno),
    (Predicate::Uno, Predicate::Ord),
];

/// (f, rest): `factor` as a cheap f times a power of two or another cheap factor, largest f
/// first; none if it is neither. A cheap factor stays whole, and so does a power of two, which is
/// a shift.
pub fn split_factor(factor: i64, cheap: &[i64]) -> Option<(i64, i64)> {
    if cheap.contains(&factor) || factor & (factor - 1) == 0 {
        return None;
    }
    let mut sorted = cheap.to_vec();
    sorted.sort_by(|a, b| b.cmp(a));
    for first in sorted {
        if factor % first != 0 {
            continue;
        }
        let rest = factor / first;
        if rest > 1 && (rest & (rest - 1) == 0 || cheap.contains(&rest)) {
            return Some((first, rest));
        }
    }
    None
}

/// Whether multiplying by `magnitude` is a shift or cheap factors.
fn cheap(magnitude: i64, cheap: &[i64]) -> bool {
    magnitude & (magnitude - 1) == 0
        || cheap.contains(&magnitude)
        || split_factor(magnitude, cheap).is_some()
}

/// The comparison computing `condition` and its inverse predicate. A copy with that predicate
/// compares the same operands, which a target's CSE can share with the original if that one stays
/// for other users.
fn inverse_of(cx: Cx<'_, '_>, condition: ValueId) -> Option<(OperationId, Predicate)> {
    if !matchers::matches(cx.context, condition, &[GenericOp::Icmp, GenericOp::Fcmp]) {
        return None;
    }
    let comparison = matchers::defining_op(cx.context, condition)?;
    let table: &[(Predicate, Predicate)] = if cx.context.opcode(comparison) == GenericOp::Icmp.id()
    {
        &INVERSE_ICMP
    } else {
        &INVERSE_FCMP
    };
    let GenericProps::Compare(compare) = matchers::generic(cx.context, comparison) else {
        return None;
    };
    table
        .iter()
        .find(|(from, _)| *from == compare.pred)
        .map(|&(_, to)| (comparison, to))
}

/// A select that bounds a value by 0 or 1, as min/max expand to, without the select: `umax(x, 1)`
/// is `x + zext(x == 0)`, `smax(x, 0)` is `x & ~(x >>s n-1)` and `smin(x, 0)` is
/// `x & (x >>s n-1)`.
fn fold_bound(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let inputs = matchers::data_inputs(cx.context, operation);
    let [condition, if_true, if_false] = inputs[..] else {
        return false;
    };
    let ty = cx.value_type(cx.result(operation));
    let LlvmType::Integer(bits) = ty else {
        return false;
    };
    if !matchers::matches(cx.context, condition, &[GenericOp::Icmp]) {
        return false;
    }
    let comparison = matchers::defining_op(cx.context, condition).expect("an operation");
    let parts = matchers::data_inputs(cx.context, comparison);
    let (lhs, rhs) = (parts[0], parts[1]);
    let GenericProps::Compare(compare) = matchers::generic(cx.context, comparison) else {
        return false;
    };
    let predicate = compare.pred;
    let bound = matchers::int_constant(cx.context, rhs).cloned();
    // Constants are not uniqued: compare the bounds by value.
    let Some(bound) = bound else {
        return false;
    };
    if lhs != if_true || matchers::int_constant(cx.context, if_false) != Some(&bound) {
        return false;
    }
    let value = lhs;
    let result = if predicate == Predicate::Ugt && bound == BigInt::from(1) {
        let zero_value = build_iconst(cx.context, cx.function, &ty, 0);
        let zero = cx.build_value(
            cx.block_of(operation),
            GenericOp::Icmp,
            LlvmType::Integer(1),
            &[value, zero_value],
            crate::mir::generic::Compare::new(Predicate::Eq),
        );
        let extended = cx.build_value(
            cx.block_of(operation),
            GenericOp::Zext,
            &ty,
            &[zero],
            crate::mir::generic::Cast::new(),
        );
        cx.build_value(
            cx.block_of(operation),
            GenericOp::Add,
            &ty,
            &[value, extended],
            crate::mir::generic::BinOp::new(),
        )
    } else if matches!(predicate, Predicate::Sgt | Predicate::Slt) && bound == BigInt::from(0) {
        let shift = build_iconst(cx.context, cx.function, &ty, bits - 1);
        let mut sign = cx.build_value(
            cx.block_of(operation),
            GenericOp::Ashr,
            &ty,
            &[value, shift],
            crate::mir::generic::BinOp::new(),
        );
        if predicate == Predicate::Sgt {
            let ones = build_iconst(cx.context, cx.function, &ty, -1);
            sign = cx.build_value(
                cx.block_of(operation),
                GenericOp::Xor,
                &ty,
                &[sign, ones],
                crate::mir::generic::BinOp::new(),
            );
        }
        cx.build_value(
            cx.block_of(operation),
            GenericOp::And,
            &ty,
            &[value, sign],
            crate::mir::generic::BinOp::new(),
        )
    } else {
        return false;
    };
    replace(cx, operation, result);
    if cx.context.value(condition).uses().is_empty() {
        cx.context.invalidate_operation(comparison);
    }
    true
}

fn signed_value(value: &BigInt, bits: u32) -> BigInt {
    let modulus = BigInt::from(1) << bits;
    let reduced = ((value % &modulus) + &modulus) % &modulus;
    if bits > 1 && reduced >= (&modulus >> 1) {
        reduced - modulus
    } else {
        reduced
    }
}

/// Rewrite `operation` if it selects between two integer constants in a form the module docs
/// list, multiplying only by cheap factors.
fn fold_constant_select(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    if fold_bound(cx, operation) {
        return true;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let [mut condition, if_true, if_false] = inputs[..] else {
        return false;
    };
    let ty = cx.value_type(cx.result(operation));
    let (true_value, false_value) = (
        matchers::int_constant(cx.context, if_true).cloned(),
        matchers::int_constant(cx.context, if_false).cloned(),
    );
    let LlvmType::Integer(bits) = ty else {
        return false;
    };
    let (Some(true_value), Some(false_value)) = (true_value, false_value) else {
        return false;
    };
    if !(2..=64).contains(&bits)
        || cx.value_type(condition) != LlvmType::Integer(1)
        || matchers::int_constant(cx.context, condition).is_some()
    {
        return false;
    }
    let mut difference = signed_value(&(&true_value - &false_value), bits);
    // At most 2^63, as for `c ? 2^63 - 1 : -1` of an i64: a power of two, which is a shift.
    if difference == BigInt::from(0) {
        return false;
    }
    let Ok(magnitude) = u128::try_from(difference.magnitude().clone()) else {
        return false;
    };
    let cheap_magnitude = magnitude & (magnitude - 1) == 0
        || i64::try_from(magnitude).is_ok_and(|m| cheap(m, &cx.extra.policy.cheap_factors));
    if !cheap_magnitude {
        return false;
    }
    let mut base = false_value.clone();
    let negative = difference < BigInt::from(0);
    let inverse = if negative {
        inverse_of(cx, condition)
    } else {
        None
    };
    if negative
        && inverse.is_none()
        && (false_value != BigInt::from(0) || difference != BigInt::from(-1))
    {
        // Subtracting from a base costs more than the conditional move. Only `c ? -1 : 0` gains,
        // as a negation.
        return false;
    }
    let mut inverted: Option<OperationId> = None;
    if let Some((comparison, predicate)) = inverse {
        inverted = Some(comparison);
        let flags = match matchers::generic(cx.context, comparison) {
            GenericProps::Compare(c) => c.flags.0,
            _ => 0,
        };
        let opcode = GenericOp::from_id(cx.context.opcode(comparison)).expect("a comparison");
        let parts = matchers::data_inputs(cx.context, comparison);
        condition = cx.build_value(
            cx.block_of(operation),
            opcode,
            LlvmType::Integer(1),
            &parts,
            crate::mir::generic::generic_properties(
                opcode,
                Fields::new()
                    .flags(crate::mir::generic::Flags(flags))
                    .pred(predicate),
            )
            .expect("a well-formed record"),
        );
        base = true_value.clone();
        difference = -difference;
    }
    let mut term = cx.build_value(
        cx.block_of(operation),
        GenericOp::Zext,
        &ty,
        &[condition],
        crate::mir::generic::Cast::new(),
    );
    let magnitude = u128::try_from(difference.magnitude().clone()).expect("a small difference");
    if magnitude > 1 {
        if magnitude & (magnitude - 1) == 0 {
            let amount = build_iconst(
                cx.context,
                cx.function,
                &ty,
                127 - magnitude.leading_zeros() as i64,
            );
            term = cx.build_value(
                cx.block_of(operation),
                GenericOp::Shl,
                &ty,
                &[term, amount],
                crate::mir::generic::BinOp::new(),
            );
        } else {
            let factor = build_iconst(
                cx.context,
                cx.function,
                &ty,
                i64::try_from(magnitude).expect("a cheap factor"),
            );
            term = cx.build_value(
                cx.block_of(operation),
                GenericOp::Mul,
                &ty,
                &[term, factor],
                crate::mir::generic::BinOp::new(),
            );
        }
    }
    let base = signed_value(&base, bits);
    if difference > BigInt::from(0) {
        if base != BigInt::from(0) {
            let offset = build_iconst(cx.context, cx.function, &ty, base);
            term = cx.build_value(
                cx.block_of(operation),
                GenericOp::Add,
                &ty,
                &[term, offset],
                crate::mir::generic::BinOp::new(),
            );
        }
    } else {
        let from = build_iconst(cx.context, cx.function, &ty, base);
        term = cx.build_value(
            cx.block_of(operation),
            GenericOp::Sub,
            &ty,
            &[from, term],
            crate::mir::generic::BinOp::new(),
        );
    }
    replace(cx, operation, term);
    if let Some(inverted) = inverted {
        let result = cx.result(inverted);
        if cx.context.value(result).uses().is_empty() {
            cx.context.invalidate_operation(inverted);
        }
    }
    true
}

pub fn rule_fold_constant_select() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_FOLD_CONSTANT_SELECT", fold_constant_select)
        .on_operations(&[GenericOp::Select])
}

/// `value` as an integer of the index width: sign extended, or truncated, where it differs.
fn relative_index(cx: Cx<'_, '_>, anchor: OperationId, value: ValueId, index_bits: u32) -> ValueId {
    let LlvmType::Integer(bits) = cx.value_type(value) else {
        panic!("a relative-load index is an integer");
    };
    if bits == index_bits {
        return value;
    }
    let op = if bits < index_bits {
        GenericOp::Sext
    } else {
        GenericOp::Trunc
    };
    cx.build_value(
        cx.block_of(anchor),
        op,
        LlvmType::Integer(index_bits),
        &[value],
        crate::mir::generic::generic_properties(op, Fields::new()).expect("a well-formed record"),
    )
}

/// Expand `llvm.load.relative.iN(base, offset)` before scalar legalization: the signed `i32`
/// displacement at `base + offset` is relative to `base`, not to its own address. The replacement
/// load inherits the call's state dependencies.
fn rewrite_relative_load(cx: Cx<'_, '_>, call: OperationId) -> bool {
    if cx.context.opcode(call) != GenericOp::BuiltinCall.id() {
        return false;
    }
    let Some(record) = matchers::builtin_record(cx.context, call) else {
        return false;
    };
    let target = record.callee_name.clone();
    if !target.starts_with("llvm.load.relative.") {
        return false;
    }
    let Some(view) = matchers::call_view(cx.context, call) else {
        return false;
    };
    let Type::Llvm(text) = view.function_type else {
        return false;
    };
    let LlvmType::Function {
        result, variadic, ..
    } = LlvmType::from_mir_text(text)
    else {
        return false;
    };
    let bundles = !view.bundles.is_empty();
    let arguments = cx.call_arguments(call);
    let offset_type = arguments.get(1).map(|&offset| cx.value_type(offset));
    let pointer_type = LlvmType::Pointer { address_space: 0 };
    let Some(LlvmType::Integer(offset_bits)) = offset_type else {
        panic!("Invalid relative-load intrinsic {}", target.escaped());
    };
    if arguments.len() != 2
        || cx.value_type(arguments[0]) != pointer_type
        || *result != pointer_type
        || target != format!("llvm.load.relative.i{offset_bits}")
        || variadic
        || bundles
    {
        panic!("Invalid relative-load intrinsic {}", target.escaped());
    }
    let (base, offset) = (arguments[0], arguments[1]);
    let index_bits = cx.layout.index_size_bits(0).unwrap_or(64) as u32;
    let displacement_address = {
        let offset = relative_index(cx, call, offset, index_bits);
        cx.build_value(
            cx.block_of(call),
            GenericOp::PtrAdd,
            &pointer_type,
            &[base, offset],
            crate::mir::generic::Plain,
        )
    };
    let state = crate::mir::state::input_state(cx.context, call);
    let block = cx.block_of(call);
    let [loaded, new_state] = build_values(
        cx.context,
        block,
        GenericOp::Load,
        [Type::Llvm(LlvmType::Integer(32).mir_text()), Type::State],
        &[displacement_address, state],
        Load {
            align: 4,
            ..Load::new()
        },
    )[..] else {
        unreachable!("a load's value and state")
    };
    let displacement = relative_index(cx, call, loaded, index_bits);
    let relative = cx.build_value(
        cx.block_of(call),
        GenericOp::PtrAdd,
        &pointer_type,
        &[base, displacement],
        crate::mir::generic::Plain,
    );
    for old in cx.context.operation(call).results().to_vec() {
        let replacement = if matches!(cx.context.value(old).ty, Type::State) {
            new_state
        } else {
            relative
        };
        cx.context.replace_uses_with(old, Some(replacement));
    }
    cx.context.invalidate_operation(call);
    true
}

/// A single term of a big-endian byte composition: a byte, sign or zero extended, optionally
/// shifted left (Python `_ByteTerm`).
struct ByteTerm {
    /// The i8 load's result.
    byte: ValueId,
    /// Whether its own extend is a `sext` (not a `zext`).
    signed: bool,
    /// Bits shifted left, a multiple of 8.
    shift: u32,
    /// The old leaf extend: the insertion point for the new one, so it stays next to its load
    /// for memory-operand folding.
    anchor: OperationId,
}

/// Python `_match_byte_term`: `internal` collects the extend (and shift) to invalidate once the
/// tree is rebuilt.
fn match_byte_term(
    cx: &RewriteContext<'_, GenericExtra>,
    mut value: ValueId,
    internal: &mut Vec<OperationId>,
) -> Option<ByteTerm> {
    let single = |v: ValueId| cx.context.value(v).uses().len() == 1;
    let mut shift = 0;
    if matchers::matches(cx.context, value, &[GenericOp::Shl]) && single(value) {
        let owner = matchers::defining_op(cx.context, value)?;
        let inputs = matchers::data_inputs(cx.context, owner);
        let amount = u32::try_from(matchers::int_constant(cx.context, inputs[1])?).ok()?;
        if !(1..=16).contains(&amount) || amount % 8 != 0 {
            return None;
        }
        shift = amount;
        internal.push(owner);
        value = inputs[0];
    }
    if !(matchers::matches(cx.context, value, &[GenericOp::Sext, GenericOp::Zext]) && single(value))
    {
        return None;
    }
    let owner = matchers::defining_op(cx.context, value)?;
    let byte = matchers::data_inputs(cx.context, owner)[0];
    if cx.value_type(byte) != LlvmType::Integer(8)
        || cx.value_type(value) != LlvmType::Integer(32)
        || !matchers::matches(cx.context, byte, &[GenericOp::Load])
        || !single(byte)
    {
        return None;
    }
    internal.push(owner);
    Some(ByteTerm {
        byte,
        signed: matchers::matches(cx.context, value, &[GenericOp::Sext]),
        shift,
        anchor: owner,
    })
}

/// The terms of a tree of `or`s of byte terms, most deeply nested operand first (Python
/// `_match_byte_compose`).
fn match_byte_compose(
    cx: &RewriteContext<'_, GenericExtra>,
    value: ValueId,
    internal: &mut Vec<OperationId>,
) -> Option<Vec<ByteTerm>> {
    if matchers::matches(cx.context, value, &[GenericOp::Or])
        && cx.context.value(value).uses().len() == 1
    {
        // Parent before children: the tree is torn down root first.
        let owner = matchers::defining_op(cx.context, value)?;
        let inputs = matchers::data_inputs(cx.context, owner);
        internal.push(owner);
        let mut terms = match_byte_compose(cx, inputs[0], internal)?;
        terms.extend(match_byte_compose(cx, inputs[1], internal)?);
        return Some(terms);
    }
    match_byte_term(cx, value, internal).map(|term| vec![term])
}

/// `sext i32 (composed big-endian value) to i64` composes directly at i64, dropping the i32
/// intermediate and its final extend (Python `_rewrite_widen_signed_byte_compose`). A `zext nneg`
/// counts as `sext`; a plain `zext` does not.
///
/// SQLite decodes N-byte (N<4) big-endian signed integers by sign-extending the most significant
/// byte to i32 and zero-extending the rest, shifting each into place and or-ing them together,
/// then sign-extends the i32 result to i64 (`sqlite3VdbeSerialGet`); llc builds the value
/// directly in 64-bit registers from a sign-extending byte load. This holds exactly when the
/// most significant byte, the term with the largest shift, is the one sign-extended and leaves
/// headroom in the i32 (`shift + 8 < 32`, so at most 3 bytes).
fn rewrite_widen_signed_byte_compose(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let opcode = cx.context.opcode(operation);
    // A `zext nneg` is a sign extension of what is not poison; a plain `zext` of a negative
    // composition would keep bits 32 to 63 clear.
    let nneg = matches!(matchers::generic(cx.context, operation),
        GenericProps::Cast(c) if c.flags.0 & FLAG_NNEG != 0);
    if opcode != GenericOp::Sext.id() && !(opcode == GenericOp::Zext.id() && nneg) {
        return false;
    }
    let source = matchers::data_inputs(cx.context, operation)[0];
    if cx.value_type(cx.result(operation)) != LlvmType::Integer(64)
        || cx.value_type(source) != LlvmType::Integer(32)
        || cx.context.value(source).uses().len() != 1
    {
        return false;
    }
    let mut internal = Vec::new();
    let Some(terms) = match_byte_compose(cx, source, &mut internal) else {
        return false;
    };
    if terms.len() < 2 {
        return false;
    }
    // The first of the largest shifts, as Python's max().
    let mut top = 0;
    for (index, term) in terms.iter().enumerate() {
        if term.shift > terms[top].shift {
            top = index;
        }
    }
    if !terms[top].signed
        || terms
            .iter()
            .enumerate()
            .any(|(index, term)| index != top && term.signed)
        || terms[top].shift + 8 >= 32
    {
        return false;
    }
    let bits64 = LlvmType::Integer(64);
    let mut built: Option<ValueId> = None;
    for term in &terms {
        // Anchored at the old leaf extend's position, right after its load: x86 selection only
        // folds a load into an extending move when nothing stateful comes between them.
        let wide = cx.build_value(
            cx.block_of(term.anchor),
            if term.signed {
                GenericOp::Sext
            } else {
                GenericOp::Zext
            },
            &bits64,
            &[term.byte],
            crate::mir::generic::generic_properties(
                if term.signed {
                    GenericOp::Sext
                } else {
                    GenericOp::Zext
                },
                Fields::new(),
            )
            .expect("a well-formed record"),
        );
        let shifted = if term.shift != 0 {
            let amount = build_iconst(cx.context, cx.function, &bits64, BigInt::from(term.shift));
            // A negative signed byte shifts ones out: no `nuw`.
            let flags = if term.signed {
                FLAG_NSW
            } else {
                FLAG_NUW | FLAG_NSW
            };
            cx.build_value(
                cx.block_of(operation),
                GenericOp::Shl,
                &bits64,
                &[wide, amount],
                crate::mir::generic::BinOp {
                    flags: crate::mir::generic::Flags(flags),
                    ..crate::mir::generic::BinOp::new()
                },
            )
        } else {
            wide
        };
        built = Some(match built {
            None => shifted,
            Some(built) => cx.build_value(
                cx.block_of(operation),
                GenericOp::Or,
                &bits64,
                &[built, shifted],
                crate::mir::generic::BinOp::new(),
            ),
        });
    }
    replace(cx, operation, built.expect("two terms"));
    // Top down: a parent has cleared its operand links when its child is reached.
    for dead in internal {
        cx.context.invalidate_operation(dead);
    }
    true
}

/// Python's `R_WIDEN_SIGNED_BYTE_COMPOSE` (combinespec: combine.sext.byte-composition). Backend,
/// target-dependent: it wants an extending byte load to the final width.
pub fn rule_widen_signed_byte_compose() -> RewriteRule<GenericExtra> {
    RewriteRule::new(
        "R_WIDEN_SIGNED_BYTE_COMPOSE",
        rewrite_widen_signed_byte_compose,
    )
    .on_operations(&[GenericOp::Sext, GenericOp::Zext])
}

pub fn rule_relative_load() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_RELATIVE_LOAD", rewrite_relative_load)
        .on_callee_prefixes(&["llvm.load.relative."])
}

/// Normalize scalar bswap intrinsics to the generic width-preserving op.
fn rewrite_bswap(cx: Cx<'_, '_>, call: OperationId) -> bool {
    if cx.context.opcode(call) != GenericOp::BuiltinCall.id() {
        return false;
    }
    let Some(record) = matchers::builtin_record(cx.context, call) else {
        return false;
    };
    let target = record.callee_name.clone();
    if !target.starts_with("llvm.bswap.") {
        return false;
    }
    let Some(view) = matchers::call_view(cx.context, call) else {
        return false;
    };
    let Type::Llvm(text) = view.function_type else {
        return false;
    };
    let LlvmType::Function {
        result, variadic, ..
    } = LlvmType::from_mir_text(text)
    else {
        return false;
    };
    let LlvmType::Integer(bits) = *result else {
        return false;
    };
    if ![16, 32, 64].contains(&bits) {
        return false;
    }
    let bundles = !view.bundles.is_empty();
    let arguments = cx.call_arguments(call);
    if target != format!("llvm.bswap.i{bits}")
        || arguments.len() != 1
        || cx.value_type(arguments[0]) != *result
        || variadic
        || bundles
    {
        panic!("Invalid byte-swap intrinsic {}", target.escaped());
    }
    let block = cx.block_of(call);
    let swapped = cx.build_value(block, GenericOp::Bswap, &*result, &arguments, Plain);
    super::rewrite::builder::replace_pure(cx.context, call, swapped);
    true
}

pub fn rule_bswap() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_BSWAP", rewrite_bswap).on_callee_prefixes(&["llvm.bswap."])
}

/// Python's `R_LOAD_WINDOW`.
pub fn rule_load_window() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_LOAD_WINDOW", super::load_window::rewrite_load_window)
        .on_operations(&[GenericOp::InsertElement, GenericOp::ShuffleVector])
}

/// A shuffle whose mask reads no lane that an `insertelement` at a constant index sets reads the
/// insert's vector instead, through a chain of such inserts. The insert stays for its other
/// readers and goes once it has none, but the shuffle does not read the middle of a chain of
/// inserts that stays. Both operands the same value change together, so that the shuffle keeps
/// one source; an operand no lane reads stays as it is.
fn skip_unread_inserts(cx: Cx<'_, '_>, shuffle: OperationId) -> bool {
    let operands = cx.context.operation(shuffle).operands().to_vec();
    let value_of = |cx: &RewriteContext<'_, GenericExtra>, position: usize| {
        matchers::operand_value(cx.context, operands[position])
    };
    // An undefined mask is no constant.
    if !matchers::matches(cx.context, value_of(cx, 2), &[GenericOp::Constant]) {
        return false;
    }
    let (first, second) = (value_of(cx, 0), value_of(cx, 1));
    let LlvmType::Vector {
        count,
        scalable: false,
        ..
    } = cx.value_type(first)
    else {
        return false;
    };
    let Some(mask) = matchers::vector_mask(cx.context, cx.result(shuffle)) else {
        return false;
    };
    let lanes = count as usize;
    let mut reads: [HashSet<usize>; 2] = [HashSet::default(), HashSet::default()];
    for lane in mask.into_iter().flatten() {
        reads[lane / lanes].insert(lane % lanes);
    }
    let groups: Vec<(Vec<usize>, HashSet<usize>)> = if first == second {
        vec![(vec![0, 1], reads[0].union(&reads[1]).copied().collect())]
    } else {
        let [low, high] = reads;
        vec![(vec![0], low), (vec![1], high)]
    };
    let mut changed = false;
    for (positions, read) in groups {
        let value = value_of(cx, positions[0]);
        if read.is_empty() {
            continue;
        }
        let mut source = value;
        while matchers::matches(cx.context, source, &[GenericOp::InsertElement]) {
            let lane = matchers::int_constant(cx.context, cx.input(source, 2))
                .and_then(|lane| usize::try_from(lane).ok());
            match lane {
                Some(lane) if lane < lanes && !read.contains(&lane) => {}
                _ => break,
            }
            source = cx.input(source, 0);
        }
        if source == value {
            continue;
        }
        // An insert that stays for other readers keeps a chain of inserts whole: reading its
        // middle would build the chain in two parts.
        let kept = cx.context.value(value).uses().iter().any(|&use_| {
            cx.context.operand(use_).owner != crate::ir::OperandOwner::Operation(shuffle)
        });
        if kept && matchers::matches(cx.context, source, &[GenericOp::InsertElement]) {
            continue;
        }
        for position in positions {
            cx.context.set_operand(operands[position], Some(source));
        }
        cx.extra.removed_inserts |= remove_dead_inserts(cx, value);
        changed = true;
    }
    changed
}

/// Remove the chain of inserts that made `value` as far as nothing reads it any more; return
/// whether one went.
fn remove_dead_inserts(cx: Cx<'_, '_>, mut value: ValueId) -> bool {
    let mut removed = false;
    while matchers::matches(cx.context, value, &[GenericOp::InsertElement]) {
        if !cx.context.value(value).uses().is_empty() {
            break;
        }
        let operation = matchers::defining_op(cx.context, value).expect("an insert");
        value = cx.input(value, 0);
        cx.context.invalidate_operation(operation);
        removed = true;
    }
    removed
}

/// Python's `R_SKIP_UNREAD_INSERTS` (combinespec: combine.demanded-elts.shuffle-mask with
/// combine.demanded-elts.insert). Unlike InstCombine this also skips an insert with other
/// readers: the shuffle's operand changes, not the insert.
pub fn rule_skip_unread_inserts() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_SKIP_UNREAD_INSERTS", skip_unread_inserts)
        .on_operations(&[GenericOp::ShuffleVector])
}

/// Python's `R_STORED_LOAD`.
pub fn rule_stored_load() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_STORED_LOAD", |cx, op| {
        let Some(value) = super::memory_disambiguate::stored_load_value(cx, op) else {
            return false;
        };
        super::rewrite::builder::replace_pure(cx.context, op, value);
        true
    })
    .on_operations(&[GenericOp::Load])
}

/// Python's `R_COMBINE_HALVES` (combinespec: combine.load.halves). Backend, target-dependent:
/// the target's `combine_access_bytes` bounds the profitable access width; memory disambiguation
/// separately proves the common snapshot and adjacency.
pub fn rule_combine_halves() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_COMBINE_HALVES", |cx: Cx<'_, '_>, op| {
        let max_bytes = cx.extra.policy.combine_access_bytes;
        super::combined_halves::combine_halves(cx, op, max_bytes)
    })
    .on_operations(&[GenericOp::Or, GenericOp::Add])
}

/// Python's `R_COMBINE_HALF_TEST` (combinespec: combine.load.half-test). Backend,
/// target-dependent: combine.icmp.merge-bit-tests can expose the strict half join; this family
/// additionally proves that the underlying memory accesses can be fused.
pub fn rule_combine_half_test() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_COMBINE_HALF_TEST", |cx: Cx<'_, '_>, op| {
        let max_bytes = cx.extra.policy.combine_access_bytes;
        super::combined_halves::combine_half_test(cx, op, max_bytes)
    })
    .on_operations(&[GenericOp::Icmp])
}

/// Python's `R_LOAD_VECTOR_AS_INTEGER` (combinespec: combine.load.vector-as-integer). Backend,
/// target-dependent: retype a small vector load when every user can use the integer bits.
pub fn rule_load_vector_as_integer() -> RewriteRule<GenericExtra> {
    RewriteRule::new(
        "R_LOAD_VECTOR_AS_INTEGER",
        super::combined_halves::load_vector_as_integer,
    )
    .on_operations(&[GenericOp::Bitcast])
}

/// Python's `R_SELECT_FLOAT_CONSTANT_BITS` (combinespec: combine.select.fp-constant-bits).
/// Backend, target-dependent: a target opts in by listing this rule. Select the bits of floating
/// constants on a non-fcmp condition when only stores read the result; combine.store.value-type
/// exposes integer stores. This opposes combine.bitcast.select-constant, which moves the cast
/// inside.
pub fn rule_select_float_constant_bits() -> RewriteRule<GenericExtra> {
    RewriteRule::new(
        "R_SELECT_FLOAT_CONSTANT_BITS",
        super::float_bits::select_float_constant_bits,
    )
    .on_operations(&[GenericOp::Select])
}

/// Python's `R_STORE_VALUE_TYPE` (combinespec: combine.store.value-type), for unordered stores of
/// scalars.
pub fn rule_store_value_type() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_STORE_VALUE_TYPE", super::float_bits::store_value_type)
        .on_operations(&[GenericOp::Store])
}

/// Python's `R_STORE_FLOAT_CONSTANT_BITS` (combinespec: combine.store.fp-constant-bits).
/// Backend, target-dependent: a target opts in by listing this rule. One immediate writes the
/// exact constant bits at the original store size; on x86 this covers all floats and fitting
/// doubles such as 0.0.
pub fn rule_store_float_constant_bits() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_STORE_FLOAT_CONSTANT_BITS", |cx, op| {
        super::float_bits::store_float_constant_bits(cx, op, 32)
    })
    .on_operations(&[GenericOp::Store])
}

/// Python's `R_INTEGER_SLICES`.
pub fn rule_integer_slices() -> RewriteRule<GenericExtra> {
    RewriteRule::new(
        "R_INTEGER_SLICES",
        super::byte_combine::rewrite_integer_slices,
    )
    .on_operations(&[GenericOp::InsertElement])
}

fn data_noundef(attributes: &[crate::mir::DataValue]) -> bool {
    use crate::mir::DataValue;
    attributes.iter().any(|attribute| {
        let DataValue::Constructor(_, fields) = attribute else {
            return false;
        };
        let field = |name: &str| fields.iter().find(|(k, _)| k == name).map(|(_, v)| v);
        field("name") == Some(&DataValue::String("noundef".into()))
            && field("is_string") != Some(&DataValue::Bool(true))
    })
}

fn llvm_noundef(attributes: &[crate::llvm_ir::Attribute]) -> bool {
    attributes.iter().any(
        |a| matches!(a, crate::llvm_ir::Attribute::Flag(kind) if kind.to_string() == "noundef"),
    )
}

/// The declaration of the function `name` in the module's data.
fn declared_function<'a, X>(
    cx: &'a RewriteContext<'_, X>,
    name: &[u8],
) -> Option<&'a crate::llvm_ir::Function> {
    let data = cx.data.as_ref()?;
    let value = data.named_global(name)?;
    match data.value(value).ok()?.kind {
        crate::llvm_ir::ValueKind::Function(id) => data.function(id).ok(),
        _ => None,
    }
}

/// Whether `value` is an argument of its function that the function's declaration marks
/// `noundef`: neither undef nor poison.
fn noundef_argument<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> bool {
    let crate::ir::ValueProducer::Block(block) = cx.context.value(value).owner else {
        return false;
    };
    if cx.function.entry(cx.context) != Some(block) {
        return false;
    }
    let number = cx.context.value(value).number;
    let Some(index) = number.checked_sub(1) else {
        return false;
    };
    declared_function(cx, &cx.function.name)
        .and_then(|f| f.argument_attributes(index))
        .is_some_and(llvm_noundef)
}

/// Whether `value` is neither undef nor poison by how it is made (Python's
/// `matchers.known_defined`): a `freeze`, a global address, a scalar integer or floating-point
/// constant, a constant without undef or poison in it, a `noundef` argument or the result of a
/// call whose return attributes say `noundef`. Nothing is derived through operations.
pub fn known_defined<X>(cx: &RewriteContext<'_, X>, operand: ValueId) -> bool {
    use GenericOp::*;
    if noundef_argument(cx, operand) {
        return true;
    }
    let crate::ir::ValueProducer::Operation(producer) = cx.context.value(operand).owner else {
        return false;
    };
    let Some(name) = GenericOp::from_id(cx.context.opcode(producer)) else {
        return false;
    };
    match name {
        Freeze | Global | Iconst | Fconst => true,
        Constant => {
            let GenericProps::LlvmSource(source) = matchers::generic(cx.context, producer) else {
                return false;
            };
            let Some(crate::mir::DataValue::String(text)) = source.attributes.get("constant")
            else {
                return false;
            };
            // Integers, floats, null, zeroinitializer and byte strings; not vectors or
            // aggregates of them, nor expressions, undef or poison.
            use crate::isel::simplify::constant::Const;
            text.to_str()
                .and_then(Const::parse_typed)
                .is_some_and(|constant| {
                    matches!(
                        *constant,
                        Const::Int { .. }
                            | Const::Fp { .. }
                            | Const::Null { .. }
                            | Const::Zero { .. }
                            | Const::DataArray { .. }
                    )
                })
        }
        Call | BuiltinCall | InlineAsmCall => {
            let Some(view) = matchers::call_view(cx.context, producer) else {
                return false;
            };
            let mut noundef = data_noundef(view.return_attributes);
            if name == Call {
                if let Some(callee) = matchers::direct_callee(cx.context, producer) {
                    noundef |= declared_function(cx, callee)
                        .is_some_and(|f| llvm_noundef(f.return_attributes()));
                }
            } else if let Some(record) = matchers::builtin_record(cx.context, producer) {
                noundef |= data_noundef(&record.callee_return_attributes);
            }
            noundef
        }
        _ => false,
    }
}

fn rewrite_freeze(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let operand =
        matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
    if !noundef_argument(cx, operand) && !known_defined(cx, operand) {
        return false;
    }
    replace(cx, operation, operand);
    true
}

pub fn rule_freeze() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_FREEZE", rewrite_freeze).on_operations(&[GenericOp::Freeze])
}

/// Keep operands that selection can choose as immediates on that path.
fn bit_choice_immediate(cx: &RewriteContext<'_, GenericExtra>, value: ValueId) -> bool {
    if matchers::int_constant(cx.context, value).is_some()
        || matchers::is_undef_or_poison(cx.context, value)
    {
        return true;
    }
    if !matchers::matches(cx.context, value, &[GenericOp::Freeze])
        || cx.context.value(value).uses().len() != 1
    {
        return false;
    }
    let owner = matchers::defining_op(cx.context, value).expect("a freeze");
    let reader = cx.context.value(value).uses()[0];
    matches!(cx.context.operand(reader).owner, crate::ir::OperandOwner::Operation(user)
        if cx.context.operation(user).block == cx.context.operation(owner).block)
        && matchers::is_undef_or_poison(cx.context, matchers::data_inputs(cx.context, owner)[0])
}

/// `((a ^ b) & mask) ^ b` as `(a & mask) | (~mask & b)`, where AND-not is cheap: two independent
/// ANDs in place of a chain of three (Python `_parallel_bit_choice`, combinespec
/// combine.xor.parallel-bit-choice).
fn parallel_bit_choice(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let ty = cx.value_type(cx.result(operation));
    if !matches!(ty, LlvmType::Integer(32 | 64)) {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    for (masked, base) in [(inputs[0], inputs[1]), (inputs[1], inputs[0])] {
        if !matchers::matches(cx.context, masked, &[GenericOp::And])
            || matchers::data_uses(cx.context, masked).len() != 1
        {
            continue;
        }
        let parts = matchers::data_inputs(
            cx.context,
            matchers::defining_op(cx.context, masked).expect("an and"),
        );
        for (difference, mask) in [(parts[0], parts[1]), (parts[1], parts[0])] {
            if !matchers::matches(cx.context, difference, &[GenericOp::Xor])
                || matchers::data_uses(cx.context, difference).len() != 1
            {
                continue;
            }
            let xor = matchers::data_inputs(
                cx.context,
                matchers::defining_op(cx.context, difference).expect("a xor"),
            );
            let other = if xor[0] == base {
                xor[1]
            } else if xor[1] == base {
                xor[0]
            } else {
                continue;
            };
            if [base, other, mask]
                .iter()
                .any(|&value| bit_choice_immediate(cx, value))
            {
                continue;
            }
            // The new values have the MIR type of the value they replace (a carrier where the
            // function already has them).
            let mir_type = cx.context.value(cx.result(operation)).ty.clone();
            let mut made = Vec::new();
            let mut mask = mask;
            if !known_defined(cx, mask) {
                // One observation shared by both arms, before selection splits undefined
                // reads. An existing freeze stays at its definition.
                mask = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Freeze,
                    &ty,
                    &[mask],
                    crate::mir::generic::Plain,
                );
                made.push(mask);
            }
            let ones = build_iconst(cx.context, cx.function, &ty, -1);
            let complement = cx.build_value(
                cx.block_of(operation),
                GenericOp::Xor,
                &ty,
                &[mask, ones],
                crate::mir::generic::BinOp::new(),
            );
            let negative = cx.build_value(
                cx.block_of(operation),
                GenericOp::And,
                &ty,
                &[complement, base],
                crate::mir::generic::BinOp::new(),
            );
            let positive = cx.build_value(
                cx.block_of(operation),
                GenericOp::And,
                &ty,
                &[other, mask],
                crate::mir::generic::BinOp::new(),
            );
            let result = cx.build_value(
                cx.block_of(operation),
                GenericOp::Or,
                &ty,
                &[positive, negative],
                crate::mir::generic::BinOp::new(),
            );
            made.extend([ones, complement, negative, positive, result]);
            // A value the builder found has its own type.
            for value in made {
                if cx.context.value(value).ty == Type::Llvm(ty.mir_text()) {
                    cx.context.set_value_type(value, mir_type.clone());
                }
            }
            replace(cx, operation, result);
            return true;
        }
    }
    false
}

/// Python's `R_XOR_PARALLEL_BIT_CHOICE`; x86 lists it with BMI's cheap AND-not.
pub fn rule_xor_parallel_bit_choice() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_XOR_PARALLEL_BIT_CHOICE", parallel_bit_choice)
        .on_operations(&[GenericOp::Xor])
}

/// `llvm.abs.iN` as a select on the sign: freeze the input, negate it where negative.
fn rewrite_abs(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
        return false;
    }
    let Some(view) = matchers::call_view(cx.context, operation) else {
        return false;
    };
    let Type::Llvm(text) = view.function_type else {
        return false;
    };
    let LlvmType::Function {
        result, variadic, ..
    } = LlvmType::from_mir_text(text)
    else {
        return false;
    };
    let LlvmType::Integer(bits) = *result else {
        return false;
    };
    let bundles = !view.bundles.is_empty();
    let Some(record) = matchers::builtin_record(cx.context, operation) else {
        return false;
    };
    if record.callee_name != format!("llvm.abs.i{bits}") {
        return false;
    }
    let arguments = cx.call_arguments(operation);
    let poison = arguments
        .get(1)
        .and_then(|&a| matchers::int_constant(cx.context, a))
        .and_then(|c| i64::try_from(c).ok());
    if bundles
        || variadic
        || arguments.len() != 2
        || cx.value_type(arguments[0]) != *result
        || cx.value_type(arguments[1]) != LlvmType::Integer(1)
        || !matches!(poison, Some(0 | 1))
    {
        return false;
    }
    let ty = *result;
    let input = arguments[0];
    let frozen = cx.build_value(
        cx.block_of(operation),
        GenericOp::Freeze,
        &ty,
        &[input],
        crate::mir::generic::Plain,
    );
    let zero = build_iconst(cx.context, cx.function, &ty, 0);
    let negative = cx.build_value(
        cx.block_of(operation),
        GenericOp::Icmp,
        LlvmType::Integer(1),
        &[frozen, zero],
        crate::mir::generic::Compare::new(Predicate::Slt),
    );
    let flags = if poison == Some(1) { FLAG_NSW } else { 0 };
    let negated = cx.build_value(
        cx.block_of(operation),
        GenericOp::Sub,
        &ty,
        &[zero, frozen],
        crate::mir::generic::BinOp {
            flags: crate::mir::generic::Flags(flags),
            ..crate::mir::generic::BinOp::new()
        },
    );
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::Select,
        &ty,
        &[negative, negated, frozen],
        crate::mir::generic::Select::new(),
    );
    let results = cx.context.operation(operation).results().to_vec();
    if results.len() > 1 {
        let state_result = *results.last().unwrap();
        let state_input = matchers::operand_value(
            cx.context,
            *cx.context.operation(operation).operands().last().unwrap(),
        );
        cx.context
            .replace_uses_with(state_result, Some(state_input));
    }
    replace(cx, operation, result);
    true
}

pub fn rule_abs() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_ABS", rewrite_abs).on_callee_prefixes(&["llvm.abs."])
}

fn integer_lane_bits(ty: &LlvmType) -> Option<u32> {
    match ty {
        LlvmType::Integer(bits) => Some(*bits),
        LlvmType::Vector { element, .. } => match **element {
            LlvmType::Integer(bits) => Some(bits),
            _ => None,
        },
        _ => None,
    }
}

/// `(x, c)` if `value` is `x + c` for a constant c, in every lane of a vector.
pub fn constant_add(
    cx: &RewriteContext<'_, GenericExtra>,
    value: ValueId,
) -> Option<(ValueId, BigInt)> {
    if !matchers::matches(cx.context, value, &[GenericOp::Add]) {
        return None;
    }
    let op = matchers::defining_op(cx.context, value)?;
    let inputs = matchers::data_inputs(cx.context, op);
    let (mut left, mut right) = (inputs[0], inputs[1]);
    let mut constant = matchers::splat_int(cx.context, right);
    if constant.is_none() {
        std::mem::swap(&mut left, &mut right);
        constant = matchers::splat_int(cx.context, right);
    }
    constant.map(|c| (left, c))
}

/// `(x + c1) + c2` is `x + (c1 + c2)`, as InstCombine reassociates constants: the inner sum then
/// has one reader fewer, often none, and the lanes of an unrolled vector index `(i + 3) + 4` stay
/// one add from `i`. The flags go.
fn combine_constant_adds(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let Some(result_value) = cx.context.operation(operation).results().first().copied() else {
        return false;
    };
    let Some((outer_value, outer_constant)) = constant_add(cx, result_value) else {
        return false;
    };
    let inner = constant_add(cx, outer_value);
    let ty = cx.value_type(result_value);
    let Some(bits) = integer_lane_bits(&ty) else {
        return false;
    };
    let Some((value, inner_constant)) = inner else {
        return false;
    };
    if bits > 64 || matchers::splat_int(cx.context, value).is_some() {
        return false;
    }
    let total = signed_low_bits(&(inner_constant + outer_constant), bits);
    // Keep a materialized next-iteration value: rebuilding an exit's next+c from old+(step+c)
    // keeps old live alongside the update and costs a copy on each backedge. Complete
    // cancellation still removes the add.
    if total != BigInt::from(0)
        && crate::isel::generic_analysis::loop_values::is_tested_carried_add(
            cx.context,
            outer_value,
        )
    {
        return false;
    }
    let result = if total == BigInt::from(0) {
        value
    } else {
        let amount = crate::isel::generic_build::build_splat(cx.context, cx.function, &ty, total);
        cx.build_value(
            cx.block_of(operation),
            GenericOp::Add,
            &ty,
            &[value, amount],
            crate::mir::generic::BinOp::new(),
        )
    };
    let inner_add = matchers::defining_op(cx.context, outer_value).expect("an add");
    replace(cx, operation, result);
    if cx.context.value(outer_value).uses().is_empty() {
        cx.context.invalidate_operation(inner_add);
    }
    true
}

pub fn rule_combine_constant_adds() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_COMBINE_CONSTANT_ADDS", combine_constant_adds)
        .on_operations(&[GenericOp::Add])
}

/// `(x, m)` where `value` is `x * m` through shifts and multiplications by constants, `(value, 1)`
/// otherwise.
fn multiple(cx: Cx<'_, '_>, value: ValueId, bits: u32, depth: u32) -> (ValueId, BigInt) {
    if depth > 0 && matchers::matches(cx.context, value, &[GenericOp::Shl, GenericOp::Mul]) {
        let operation = matchers::defining_op(cx.context, value).expect("an operation");
        let is_mul = cx.context.opcode(operation) == GenericOp::Mul.id();
        let inputs = matchers::data_inputs(cx.context, operation);
        let (mut left, mut right) = (inputs[0], inputs[1]);
        let mut constant = matchers::int_constant(cx.context, right).cloned();
        if constant.is_none() && is_mul {
            (left, right) = (right, left);
            constant = matchers::int_constant(cx.context, right).cloned();
        }
        if let Some(constant) = constant
            && matchers::int_constant(cx.context, left).is_none()
        {
            let constant = constant & ((BigInt::from(1) << bits) - 1);
            let factor = if is_mul {
                constant
            } else if constant < BigInt::from(bits) {
                BigInt::from(1) << u32::try_from(&constant).expect("below the width")
            } else {
                return (value, BigInt::from(1));
            };
            let (base, multiple) = multiple(cx, left, bits, depth - 1);
            return (base, multiple * factor);
        }
    }
    (value, BigInt::from(1))
}

/// `(y + m*s) + n*s` is `y + (m+n)*s`, and the same of subtractions, where nothing else reads the
/// inner sum: the steps of an unrolled loop that strength reduction left behind once every reader
/// but the next step took `y + k*s` from a multiple of its own. One addition instead of a chain,
/// and the multiple leaves a loop that does not change `s`. The flags go.
fn combine_repeated_adds(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let ty = cx.value_type(cx.result(operation));
    let LlvmType::Integer(bits) = ty else {
        return false;
    };
    if bits > 64 {
        return false;
    }
    let name = if cx.context.opcode(operation) == GenericOp::Sub.id() {
        GenericOp::Sub
    } else {
        GenericOp::Add
    };
    let inputs = matchers::data_inputs(cx.context, operation);
    let (left, right) = (inputs[0], inputs[1]);
    let sides: Vec<(ValueId, ValueId)> = if name == GenericOp::Sub {
        vec![(left, right)]
    } else {
        vec![(left, right), (right, left)]
    };
    let mask = (BigInt::from(1) << bits) - 1;
    for (inner_value, step) in sides {
        if !matchers::matches(cx.context, inner_value, &[name])
            || matchers::int_constant(cx.context, step).is_some()
        {
            continue;
        }
        let inner = matchers::defining_op(cx.context, inner_value).expect("an operation");
        if cx.context.operation(inner).block != cx.context.operation(operation).block
            || cx.context.value(inner_value).uses().len() != 1
        {
            continue;
        }
        let (base, step_multiple) = multiple(cx, step, bits, 3);
        let inner_inputs = matchers::data_inputs(cx.context, inner);
        let (first, second) = (inner_inputs[0], inner_inputs[1]);
        let terms: Vec<(ValueId, ValueId)> = if name == GenericOp::Sub {
            vec![(first, second)]
        } else {
            vec![(first, second), (second, first)]
        };
        for (rest, term) in terms {
            let (term_base, term_multiple) = multiple(cx, term, bits, 3);
            if term_base != base {
                continue;
            }
            let total = (&step_multiple + term_multiple) & &mask;
            let result = if total == BigInt::from(0) {
                rest
            } else {
                let scaled = if total == BigInt::from(1) {
                    base
                } else if (&total & (&total - 1u8)) == BigInt::from(0) {
                    let shift = build_iconst(cx.context, cx.function, &ty, total.bits() - 1);
                    cx.build_value(
                        cx.block_of(operation),
                        GenericOp::Shl,
                        &ty,
                        &[base, shift],
                        crate::mir::generic::BinOp::new(),
                    )
                } else {
                    let factor =
                        build_iconst(cx.context, cx.function, &ty, signed_low_bits(&total, bits));
                    cx.build_value(
                        cx.block_of(operation),
                        GenericOp::Mul,
                        &ty,
                        &[base, factor],
                        crate::mir::generic::BinOp::new(),
                    )
                };
                cx.build_value(
                    cx.block_of(operation),
                    name,
                    &ty,
                    &[rest, scaled],
                    crate::mir::generic::generic_properties(name, Fields::new())
                        .expect("a well-formed record"),
                )
            };
            replace(cx, operation, result);
            cx.context.invalidate_operation(inner);
            for unread in [step, term] {
                if cx.context.value(unread).uses().is_empty()
                    && matchers::matches(cx.context, unread, &[GenericOp::Shl, GenericOp::Mul])
                    && let Some(owner) = matchers::defining_op(cx.context, unread)
                    && cx.context.operation(owner).block.is_some()
                {
                    cx.context.invalidate_operation(owner);
                }
            }
            return true;
        }
    }
    false
}

pub fn rule_combine_repeated_adds() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_COMBINE_REPEATED_ADDS", combine_repeated_adds)
        .on_operations(&[GenericOp::Add, GenericOp::Sub])
}

/// A multiplication by f * 2**k or by f * g, with f and g factors the target multiplies by
/// cheaply, becomes those multiplications and a shift, as in LLVM's x86 combineMul: two LEAs or a
/// LEA and a shift beat `imul`, and an address scales away the shift.
fn split_multiply(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    if cx.extra.policy.cheap_factors.is_empty() {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut value, mut amount) = (inputs[0], inputs[1]);
    let mut factor = matchers::int_constant(cx.context, amount).cloned();
    if factor.is_none() {
        std::mem::swap(&mut value, &mut amount);
        factor = matchers::int_constant(cx.context, amount).cloned();
    }
    let ty = cx.value_type(cx.result(operation));
    let (Some(factor), LlvmType::Integer(bits)) = (factor, &ty) else {
        return false;
    };
    if factor <= BigInt::from(0) {
        return false;
    }
    let masked = &factor & ((BigInt::from(1) << *bits) - 1);
    let Ok(masked) = i64::try_from(&masked) else {
        return false;
    };
    let cheap_factors = cx.extra.policy.cheap_factors.clone();
    let Some((first, rest)) = split_factor(masked, &cheap_factors) else {
        return false;
    };
    if matchers::int_constant(cx.context, value).is_some() {
        return false;
    }
    let first_factor = build_iconst(cx.context, cx.function, &ty, first);
    let product = cx.build_value(
        cx.block_of(operation),
        GenericOp::Mul,
        &ty,
        &[value, first_factor],
        crate::mir::generic::BinOp::new(),
    );
    let result = if rest & (rest - 1) == 0 {
        let amount = build_iconst(
            cx.context,
            cx.function,
            &ty,
            63 - rest.leading_zeros() as i64,
        );
        cx.build_value(
            cx.block_of(operation),
            GenericOp::Shl,
            &ty,
            &[product, amount],
            crate::mir::generic::BinOp::new(),
        )
    } else {
        let second_factor = build_iconst(cx.context, cx.function, &ty, rest);
        cx.build_value(
            cx.block_of(operation),
            GenericOp::Mul,
            &ty,
            &[product, second_factor],
            crate::mir::generic::BinOp::new(),
        )
    };
    replace(cx, operation, result);
    true
}

/// Python's `R_MUL_CHEAP_FACTOR_SPLIT` (combinespec: combine.mul.cheap-factor-split).
pub fn rule_mul_cheap_factor_split() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_MUL_CHEAP_FACTOR_SPLIT", split_multiply).on_operations(&[GenericOp::Mul])
}

/// An extension of an extension is one extension: `sext(sext x)` and `zext(zext x)` of the inner
/// kind, `sext(zext x)` a `zext`; `trunc(ext x)` is `x`, its narrower extension, or its
/// truncation. DAGCombiner folds these; expansions and legalization make them.
fn fold_extension_chain(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let inner = matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
    if !matchers::matches(cx.context, inner, &[GenericOp::Sext, GenericOp::Zext]) {
        return false;
    }
    let inner_operation = matchers::defining_op(cx.context, inner).expect("an extension");
    let source = matchers::operand_value(
        cx.context,
        cx.context.operation(inner_operation).operands()[0],
    );
    let (LlvmType::Integer(source_bits), LlvmType::Integer(result_bits)) =
        (cx.value_type(source), cx.value_type(cx.result(operation)))
    else {
        return false;
    };
    let result_type = LlvmType::Integer(result_bits);
    let name = GenericOp::from_id(cx.context.opcode(operation)).expect("a cast");
    let inner_name = GenericOp::from_id(cx.context.opcode(inner_operation)).expect("a cast");
    let replacement = if name == GenericOp::Trunc {
        if cx.context.value(inner).uses().len() > 1 {
            // The extension stays for its other users, so there is nothing to gain.
            return false;
        }
        if result_bits == source_bits {
            source
        } else if result_bits > source_bits {
            cx.build_value(
                cx.block_of(operation),
                inner_name,
                &result_type,
                &[source],
                crate::mir::generic::generic_properties(inner_name, Fields::new())
                    .expect("a well-formed record"),
            )
        } else {
            cx.build_value(
                cx.block_of(operation),
                GenericOp::Trunc,
                &result_type,
                &[source],
                crate::mir::generic::Cast::new(),
            )
        }
    } else {
        let new_name = if inner_name == GenericOp::Zext {
            GenericOp::Zext
        } else {
            name
        };
        if name == GenericOp::Zext && inner_name == GenericOp::Sext {
            // zext(sext x) keeps the sign bits only up to the inner width.
            return false;
        }
        cx.build_value(
            cx.block_of(operation),
            new_name,
            &result_type,
            &[source],
            crate::mir::generic::generic_properties(new_name, Fields::new())
                .expect("a well-formed record"),
        )
    };
    replace(cx, operation, replacement);
    if cx.context.value(inner).uses().is_empty() {
        cx.context.invalidate_operation(inner_operation);
    }
    true
}

pub fn rule_fold_extension_chain() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_FOLD_EXTENSION_CHAIN", fold_extension_chain).on_operations(&[
        GenericOp::Sext,
        GenericOp::Zext,
        GenericOp::Trunc,
    ])
}

/// Read only the low bytes when every data user masks or truncates them. The access keeps its
/// place in the state chain; arithmetic is not followed, as changing its high input bits could
/// introduce poison through wrap flags.
fn narrow_loaded_bits(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let GenericProps::Load(record) = matchers::generic(cx.context, operation) else {
        return false;
    };
    if !cx.layout.little_endian() || record.volatile || record.ordering.is_some() {
        return false;
    }
    let align = record.align;
    let loaded = cx.result(operation);
    let LlvmType::Integer(width) = cx.value_type(loaded) else {
        return false;
    };
    if ![16, 32, 64].contains(&width) {
        return false;
    }
    let uses: Vec<_> = cx.context.value(loaded).uses().to_vec();
    let user_ops: Vec<_> = uses
        .iter()
        .filter_map(|&u| match cx.context.operand(u).owner {
            crate::ir::OperandOwner::Operation(o) => Some(o),
            _ => None,
        })
        .collect();
    if uses.is_empty()
        || user_ops.len() != uses.len()
        || user_ops.iter().any(|&o| {
            !matches!(
                GenericOp::from_id(cx.context.opcode(o)),
                Some(GenericOp::And | GenericOp::Trunc)
            )
        })
    {
        return false;
    }
    let mut flagged = Vec::new();
    let demanded = super::generic_analysis::demanded_bits::demanded_low_bits_through(
        cx.context,
        loaded,
        1,
        Some(&mut flagged),
    );
    let Some(bits) = [8, 16, 32]
        .into_iter()
        .find(|&n| demanded <= n && n < width)
    else {
        return false;
    };
    if demanded == 0 {
        return false;
    }
    // Restoring the original type with zext changes the high bits; a signed truncation of an
    // originally negative, representable value must not become poison. Dropping the truncation's
    // wrap promises is a valid refinement.
    super::generic_analysis::demanded_bits::drop_poison_flags(cx.context, &flagged);
    let operands = cx.context.operation(operation).operands().to_vec();
    let address = matchers::operand_value(cx.context, operands[0]);
    let state = matchers::operand_value(cx.context, operands[1]);
    let narrow_type = LlvmType::Integer(bits);
    let block = cx.block_of(operation);
    let [value, new_state] = build_values(
        cx.context,
        block,
        GenericOp::Load,
        [Type::Llvm(narrow_type.mir_text()), Type::State],
        &[address, state],
        Load {
            align,
            ..Load::new()
        },
    )[..] else {
        unreachable!("a load's value and state")
    };
    let extended = cx.build_value(
        cx.block_of(operation),
        GenericOp::Zext,
        LlvmType::Integer(width),
        &[value],
        crate::mir::generic::Cast::new(),
    );
    let old_state = cx.context.operation(operation).results()[1];
    cx.context.replace_uses_with(loaded, Some(extended));
    cx.context.replace_uses_with(old_state, Some(new_state));
    cx.context.invalidate_operation(operation);
    true
}

pub fn rule_narrow_loaded_bits() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_NARROW_LOADED_BITS", narrow_loaded_bits).on_operations(&[GenericOp::Load])
}

/// Load just the bytes a right shift of a load by whole bytes brings down, where its users read no
/// more of them: `trunc (lshr (load i16 p), 8)` loads the byte at p+1 (LLVM's `reduceLoadWidth()`
/// of a shift). The load must have no other user and stays at its state position.
fn narrow_shifted_load(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    if !cx.layout.little_endian() {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (shifted, amount) = (inputs[0], inputs[1]);
    let Some(count) =
        matchers::int_constant(cx.context, amount).and_then(|c| u32::try_from(c).ok())
    else {
        return false;
    };
    let Some(load) = matchers::defining_op(cx.context, shifted) else {
        return false;
    };
    if count % 8 != 0
        || cx.context.opcode(load) != GenericOp::Load.id()
        || cx.context.value(shifted).uses().len() != 1
    {
        return false;
    }
    let GenericProps::Load(record) = matchers::generic(cx.context, load) else {
        return false;
    };
    if record.volatile || record.ordering.is_some() {
        return false;
    }
    let align = record.align;
    let LlvmType::Integer(width) = cx.value_type(shifted) else {
        return false;
    };
    if count == 0 || count >= width {
        return false;
    }
    // Above the bytes the shift brings down are zeros, which a zero extension of the narrow load
    // gives as well.
    let demanded = super::generic_analysis::demanded_bits::demanded_low_bits(
        cx.context,
        cx.result(operation),
        super::generic_analysis::demanded_bits::DEMAND_DEPTH,
    )
    .min(width - count);
    let Some(bits) = [8, 16, 32]
        .into_iter()
        .find(|&n| demanded <= n && count + n <= width)
    else {
        return false;
    };
    if demanded == 0 {
        return false;
    }
    let address = matchers::data_inputs(cx.context, load)[0];
    let pointer = cx.value_type(address);
    let LlvmType::Pointer { address_space } = pointer else {
        return false;
    };
    let index = LlvmType::Integer(cx.layout.index_size_bits(address_space).unwrap_or(64) as u32);
    let offset = build_iconst(cx.context, cx.function, &index, count / 8);
    let moved = cx.build_value(
        cx.block_of(load),
        GenericOp::PtrAdd,
        &pointer,
        &[address, offset],
        crate::mir::generic::Plain,
    );
    let byte_offset = i64::from(count / 8);
    let align = (if align == 0 { 1 } else { align }).min(byte_offset & -byte_offset);
    let state = matchers::operand_value(cx.context, cx.context.operation(load).operands()[1]);
    let narrow_type = LlvmType::Integer(bits);
    let block = cx.block_of(load);
    let [value, new_state] = build_values(
        cx.context,
        block,
        GenericOp::Load,
        [Type::Llvm(narrow_type.mir_text()), Type::State],
        &[moved, state],
        Load {
            align,
            ..Load::new()
        },
    )[..] else {
        unreachable!("a load's value and state")
    };
    let old_state = cx.context.operation(load).results()[1];
    cx.context.replace_uses_with(old_state, Some(new_state));
    let extended = cx.build_value(
        cx.block_of(operation),
        GenericOp::Zext,
        LlvmType::Integer(width),
        &[value],
        crate::mir::generic::Cast::new(),
    );
    replace(cx, operation, extended);
    cx.context.invalidate_operation(load);
    true
}

pub fn rule_narrow_shifted_load() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_NARROW_SHIFTED_LOAD", narrow_shifted_load).on_operations(&[GenericOp::Lshr])
}

/// n if `value` is the constant 2**n - 1 of a `bits`-wide type.
fn low_mask_bits(cx: &RewriteContext<'_, GenericExtra>, value: ValueId, bits: u32) -> Option<u32> {
    let mask = matchers::int_constant(cx.context, value)? & ((BigInt::from(1) << bits) - 1);
    let mask: BigInt = mask;
    (mask != BigInt::from(0) && (&mask & (&mask + 1)) == BigInt::from(0))
        .then(|| mask.bits() as u32)
}

/// A low mask covering all bits of a zero-extended value is redundant.
fn fold_masked_extension(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut source, mut mask) = (inputs[0], inputs[1]);
    if !matchers::matches(cx.context, source, &[GenericOp::Zext]) {
        (source, mask) = (mask, source);
    }
    if !matchers::matches(cx.context, source, &[GenericOp::Zext]) {
        return false;
    }
    let (LlvmType::Integer(narrow), LlvmType::Integer(wide)) =
        (cx.value_type(cx.input(source, 0)), cx.value_type(source))
    else {
        return false;
    };
    match low_mask_bits(cx, mask, wide) {
        Some(width) if width >= narrow => {}
        _ => return false,
    }
    replace(cx, operation, source);
    true
}

pub fn rule_fold_masked_extension() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_FOLD_MASKED_EXTENSION", fold_masked_extension)
        .on_operations(&[GenericOp::And])
}

/// Compare a zero extension with an in-range constant at the source width. Signed wide
/// comparisons become unsigned: the extension is nonnegative, but the narrow source may have its
/// sign bit set.
fn narrow_extended_comparison(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let inputs = matchers::data_inputs(cx.context, operation);
    let (first, second) = (inputs[0], inputs[1]);
    let (mut extension, mut constant_value) = (first, second);
    if !matchers::matches(cx.context, extension, &[GenericOp::Zext]) {
        (extension, constant_value) = (second, first);
    }
    if !matchers::matches(cx.context, extension, &[GenericOp::Zext]) {
        return false;
    }
    let source = cx.input(extension, 0);
    let LlvmType::Integer(narrow) = cx.value_type(source) else {
        return false;
    };
    let Some(number) = matchers::int_constant(cx.context, constant_value).cloned() else {
        return false;
    };
    if ![8, 16, 32].contains(&narrow)
        || number < BigInt::from(0)
        || number >= BigInt::from(1) << narrow
    {
        return false;
    }
    let GenericProps::Compare(compare) = matchers::generic(cx.context, operation) else {
        return false;
    };
    let predicate = match compare.pred {
        Predicate::Slt => Predicate::Ult,
        Predicate::Sle => Predicate::Ule,
        Predicate::Sgt => Predicate::Ugt,
        Predicate::Sge => Predicate::Uge,
        other => other,
    };
    let narrow_type = LlvmType::Integer(narrow);
    let small = build_iconst(
        cx.context,
        cx.function,
        &narrow_type,
        signed_low_bits(&number, narrow),
    );
    let operands = if first == extension {
        [source, small]
    } else {
        [small, source]
    };
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::Icmp,
        LlvmType::Integer(1),
        &operands,
        crate::mir::generic::Compare::new(predicate),
    );
    replace(cx, operation, result);
    if cx.context.value(extension).uses().is_empty() {
        let producer = matchers::defining_op(cx.context, extension).expect("an extension");
        cx.context.invalidate_operation(producer);
    }
    true
}

pub fn rule_narrow_extended_comparison() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_NARROW_EXTENDED_COMPARISON", narrow_extended_comparison)
        .on_operations(&[GenericOp::Icmp])
}

/// `x` if `value` is `0 - x` that nothing else reads.
fn negation_operand(cx: &RewriteContext<'_, GenericExtra>, value: ValueId) -> Option<ValueId> {
    if !matchers::matches(cx.context, value, &[GenericOp::Sub])
        || cx.context.value(value).uses().len() != 1
    {
        return None;
    }
    let producer = matchers::defining_op(cx.context, value)?;
    let inputs = matchers::data_inputs(cx.context, producer);
    (matchers::int_constant(cx.context, inputs[0]) == Some(&BigInt::from(0))).then_some(inputs[1])
}

/// `x * -1` is `0 - x` and `x * -2**k` is `0 - (x << k)`; `a - (0 - b)` is `a + b` and
/// `a + (0 - b)` is `a - b`, as DAGCombiner folds them.
fn fold_negation(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let name = GenericOp::from_id(cx.context.opcode(operation)).expect("arithmetic");
    let LlvmType::Integer(bits) = cx.value_type(cx.result(operation)) else {
        return false;
    };
    let result_type = LlvmType::Integer(bits);
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
    if name == GenericOp::Mul {
        if matchers::int_constant(cx.context, lhs).is_some() {
            (lhs, rhs) = (rhs, lhs);
        }
        let Some(factor) = matchers::int_constant(cx.context, rhs).cloned() else {
            return false;
        };
        if bits > 64 {
            return false;
        }
        let magnitude = -signed_low_bits(&factor, bits);
        if magnitude <= BigInt::from(0) || (&magnitude & (&magnitude - 1)) != BigInt::from(0) {
            return false;
        }
        if magnitude > BigInt::from(1) {
            let amount = build_iconst(cx.context, cx.function, &result_type, magnitude.bits() - 1);
            lhs = cx.build_value(
                cx.block_of(operation),
                GenericOp::Shl,
                &result_type,
                &[lhs, amount],
                crate::mir::generic::BinOp::new(),
            );
        }
        let zero = build_iconst(cx.context, cx.function, &result_type, 0);
        let negation = cx.build_value(
            cx.block_of(operation),
            GenericOp::Sub,
            &result_type,
            &[zero, lhs],
            crate::mir::generic::BinOp::new(),
        );
        replace(cx, operation, negation);
        return true;
    }
    if name == GenericOp::Add && negation_operand(cx, rhs).is_none() {
        (lhs, rhs) = (rhs, lhs);
    }
    let Some(negated) = negation_operand(cx, rhs) else {
        return false;
    };
    let new_name = if name == GenericOp::Sub {
        GenericOp::Add
    } else {
        GenericOp::Sub
    };
    let result = cx.build_value(
        cx.block_of(operation),
        new_name,
        &result_type,
        &[lhs, negated],
        crate::mir::generic::generic_properties(new_name, Fields::new())
            .expect("a well-formed record"),
    );
    replace(cx, operation, result);
    if cx.context.value(rhs).uses().is_empty() {
        let producer = matchers::defining_op(cx.context, rhs).expect("a subtraction");
        cx.context.invalidate_operation(producer);
    }
    true
}

pub fn rule_fold_negation() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_FOLD_NEGATION", fold_negation).on_operations(&[
        GenericOp::Mul,
        GenericOp::Sub,
        GenericOp::Add,
    ])
}

/// `-1 - x` is `x ^ -1`, as DAGCombiner's visitSUB and InstCombine's visitSub canonicalize it:
/// the complement that selection and the folds of a NOT recognize, such as x86's `not`. At every
/// integer width and in integer vectors; all ones is width-aware, `true` for `i1`. The constant
/// moves over as it is, so the type and a carrier stay; wrap flags go, as a complement cannot
/// wrap (Python's `_complement_subtraction`).
fn complement_subtraction(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let result = cx.result(operation);
    let ty = cx.value_type(result);
    let element = match &ty {
        LlvmType::Vector { element, .. } => (**element).clone(),
        other => other.clone(),
    };
    let LlvmType::Integer(bits) = element else {
        return false;
    };
    let inputs = matchers::data_inputs(cx.context, operation);
    let (ones, value) = (inputs[0], inputs[1]);
    let all_ones = if let Some(constant) = matchers::int_constant(cx.context, ones) {
        // At every width, of wide integers too.
        let mask = (BigInt::from(1) << bits) - 1;
        constant & &mask == mask
    } else if let Some(lanes) = matchers::int_lanes(cx.context, ones) {
        // The value of every lane, poison lanes aside, as LLVM's constant matchers see it.
        let mask = matchers::IntLane::Value(u128::MAX >> (128 - bits));
        let mut defined = lanes
            .iter()
            .filter(|lane| !matches!(lane, matchers::IntLane::Poison))
            .peekable();
        defined.peek().is_some() && defined.all(|&lane| lane == mask)
    } else {
        false
    };
    if !all_ones {
        return false;
    }
    let complement = cx.build_value(
        cx.block_of(operation),
        GenericOp::Xor,
        &ty,
        &[value, ones],
        crate::mir::generic::BinOp::new(),
    );
    // A new value takes the subtraction's MIR type, a carrier included; one the builder found
    // has its own.
    let carrier = cx.context.value(result).ty.clone();
    if cx.context.value(complement).ty == Type::Llvm(ty.mir_text()) {
        cx.context.set_value_type(complement, carrier);
    }
    super::rewrite::builder::replace_pure(cx.context, operation, complement);
    true
}

pub fn rule_complement_subtraction() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_COMPLEMENT_SUBTRACTION", complement_subtraction)
        .on_operations(&[GenericOp::Sub])
}

/// Match x & m, including a mask narrowed to zext ((trunc x) & m).
fn masked_low_bits(
    cx: &RewriteContext<'_, GenericExtra>,
    value: ValueId,
) -> Option<(ValueId, BigInt)> {
    let extended = matchers::matches(cx.context, value, &[GenericOp::Zext]);
    let masked = if extended { cx.input(value, 0) } else { value };
    if !matchers::matches(cx.context, masked, &[GenericOp::And]) {
        return None;
    }
    let LlvmType::Integer(bits) = cx.value_type(masked) else {
        return None;
    };
    let mask =
        matchers::int_constant(cx.context, cx.input(masked, 1))? & ((BigInt::from(1) << bits) - 1);
    let mut source = cx.input(masked, 0);
    if extended {
        if !matchers::matches(cx.context, source, &[GenericOp::Trunc]) {
            return None;
        }
        source = cx.input(source, 0);
        if cx.value_type(source) != cx.value_type(value) {
            return None;
        }
    }
    Some((source, mask))
}

fn clear_masked_bits(
    cx: Cx<'_, '_>,
    operation: OperationId,
    value: ValueId,
    mask: BigInt,
    bits: u32,
) -> ValueId {
    let ty = LlvmType::Integer(bits);
    let keep = build_iconst(cx.context, cx.function, &ty, signed_low_bits(&!mask, bits));
    cx.build_value(
        cx.block_of(operation),
        GenericOp::And,
        &ty,
        &[value, keep],
        crate::mir::generic::BinOp::new(),
    )
}

/// x - (x & m) clears exactly the selected bits.
fn masked_subtraction(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let LlvmType::Integer(bits) = cx.value_type(cx.result(operation)) else {
        return false;
    };
    let inputs = matchers::data_inputs(cx.context, operation);
    let Some((source, mask)) = masked_low_bits(cx, inputs[1]) else {
        return false;
    };
    if source != inputs[0] {
        return false;
    }
    let result = clear_masked_bits(cx, operation, source, mask, bits);
    replace(cx, operation, result);
    true
}

pub fn rule_masked_subtraction() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_MASKED_SUBTRACTION", masked_subtraction).on_operations(&[GenericOp::Sub])
}

/// Fold p + (0 - (ptrtoint p & m)) only where alias analysis cannot name the
/// base object. The integer round trip would otherwise lose that information.
fn aligned_pointer(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let inputs = matchers::data_inputs(cx.context, operation);
    let (pointer, offset) = (inputs[0], inputs[1]);
    let ty = cx.value_type(pointer);
    if !matches!(ty, LlvmType::Pointer { .. })
        || !matchers::matches(cx.context, offset, &[GenericOp::Sub])
        || matchers::int_constant(cx.context, cx.input(offset, 0)) != Some(&BigInt::from(0))
    {
        return false;
    }
    let Some((integer, mask)) = masked_low_bits(cx, cx.input(offset, 1)) else {
        return false;
    };
    if !matchers::matches(cx.context, integer, &[GenericOp::Ptrtoint])
        || cx.input(integer, 0) != pointer
        || cx.value_type(offset) != cx.value_type(integer)
    {
        return false;
    }
    let LlvmType::Integer(bits) = cx.value_type(integer) else {
        return false;
    };
    let mut base = pointer;
    while matchers::matches(cx.context, base, &[GenericOp::PtrAdd, GenericOp::Gep]) {
        base = cx.input(base, 0);
    }
    if super::memory_disambiguate::has_underlying_object(cx, base) {
        return false;
    }
    let aligned = clear_masked_bits(cx, operation, integer, mask, bits);
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::Inttoptr,
        &ty,
        &[aligned],
        Cast::new(),
    );
    replace(cx, operation, result);
    true
}

pub fn rule_aligned_pointer() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_ALIGNED_POINTER", aligned_pointer).on_operations(&[GenericOp::PtrAdd])
}

const FLAG_NNEG: u32 = 16;

/// `ashr (shl x, c), c` keeps the low bits of `x` and extends their sign. Where those are 8, 16 or
/// 32 bits, it is `sext (trunc x)`, the sign_extend_inreg DAGCombiner makes: one `movsx` for
/// `shl` and `sar`, and one that reads a load from memory.
fn sign_extend_in_register(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let LlvmType::Integer(width) = cx.value_type(cx.result(operation)) else {
        return false;
    };
    if ![16, 32, 64].contains(&width) {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (shifted, amount) = (inputs[0], inputs[1]);
    let Some(count) =
        matchers::int_constant(cx.context, amount).and_then(|c| u32::try_from(c).ok())
    else {
        return false;
    };
    if !matchers::matches(cx.context, shifted, &[GenericOp::Shl]) || count >= width {
        return false;
    }
    let shift = matchers::defining_op(cx.context, shifted).expect("a shift");
    let shift_inputs = matchers::data_inputs(cx.context, shift);
    let (source, inner_amount) = (shift_inputs[0], shift_inputs[1]);
    let bits = width - count;
    if matchers::int_constant(cx.context, inner_amount) != Some(&BigInt::from(count))
        || ![8, 16, 32].contains(&bits)
    {
        return false;
    }
    let narrow = cx.build_value(
        cx.block_of(operation),
        GenericOp::Trunc,
        LlvmType::Integer(bits),
        &[source],
        crate::mir::generic::Cast::new(),
    );
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::Sext,
        LlvmType::Integer(width),
        &[narrow],
        crate::mir::generic::Cast::new(),
    );
    replace(cx, operation, result);
    if cx.context.value(shifted).uses().is_empty() {
        cx.context.invalidate_operation(shift);
    }
    true
}

pub fn rule_sign_extend_in_register() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_SIGN_EXTEND_IN_REGISTER", sign_extend_in_register)
        .on_operations(&[GenericOp::Ashr])
}

/// The block where `value` is defined.
pub fn value_block(cx: &RewriteContext<'_, GenericExtra>, value: ValueId) -> BlockId {
    match cx.context.value(value).owner {
        crate::ir::ValueProducer::Block(block) => block,
        crate::ir::ValueProducer::Operation(operation) => cx.block_of(operation),
    }
}

/// The loop tree, computed when first asked; CFG-changing rules invalidate it.
pub fn ensure_loops(cx: Cx<'_, '_>) {
    if cx.extra.loops.is_some() {
        return;
    }
    let context = &*cx.context;
    let entry = cx.function.entry(context).expect("an entry block");
    let predecessors = |block: BlockId| -> Vec<BlockId> {
        context
            .block(block)
            .incoming()
            .iter()
            .map(|&e| context.edge(e).source)
            .collect()
    };
    let successors = |block: BlockId| -> Vec<BlockId> {
        context
            .block(block)
            .outgoing()
            .iter()
            .map(|&e| context.edge(e).dest)
            .collect()
    };
    let info = crate::graph::loops::compute_loopinfo(entry, predecessors, successors);
    cx.extra.loops = Some(info);
}

/// `source` sign-extended to `wide`, if computed where it dominates every reader of `source`:
/// the truncation's operand where `source` truncates a sign extension, or a `sext` of `source`
/// in its own block.
fn sign_extended(
    cx: &RewriteContext<'_, GenericExtra>,
    source: ValueId,
    wide: &LlvmType,
) -> Option<ValueId> {
    if matchers::matches(cx.context, source, &[GenericOp::Trunc]) {
        let inner = cx.input(source, 0);
        if matchers::matches(cx.context, inner, &[GenericOp::Sext]) && cx.value_type(inner) == *wide
        {
            return Some(inner);
        }
    }
    let home = value_block(cx, source);
    for &use_ in cx.context.value(source).uses() {
        let crate::ir::OperandOwner::Operation(extension) = cx.context.operand(use_).owner else {
            continue;
        };
        if cx.context.opcode(extension) == GenericOp::Sext.id()
            && cx.block_of(extension) == home
            && cx.value_type(cx.result(extension)) == *wide
        {
            return Some(cx.result(extension));
        }
    }
    None
}

/// Whether `value` sign-extended to `wide` costs nothing where `user` runs: the extension is
/// already computed, the value is already zero-extended, the target folds it into the load of
/// `value`, or `value` is defined outside the innermost loop around `user`, so that the extension
/// runs less often than `user`.
fn extends_for_free(cx: Cx<'_, '_>, value: ValueId, user: OperationId, wide: &LlvmType) -> bool {
    if sign_extended(cx, value, wide).is_some()
        || matchers::matches(cx.context, value, &[GenericOp::Zext])
        || can_extend_load(cx, value)
    {
        return true;
    }
    ensure_loops(cx);
    let loops = cx.extra.loops.as_ref().unwrap();
    let Some(&loop_id) = loops.node_to_loop.get(&cx.block_of(user)) else {
        return false;
    };
    if loops.loops[loop_id.0].depth == 0 {
        return false;
    }
    let mut inner = loops.node_to_loop.get(&value_block(cx, value)).copied();
    while let Some(id) = inner {
        if id == loop_id {
            return false;
        }
        inner = loops.loops[id.0].parent;
    }
    true
}

/// Whether the target folds a sign extension of `value` into its load.
fn can_extend_load(cx: &RewriteContext<'_, GenericExtra>, value: ValueId) -> bool {
    cx.extra.policy.free_load_extensions
        && matchers::defining_op(cx.context, value).is_some_and(|load| {
            cx.context.opcode(load) == GenericOp::Load.id()
                && matches!(cx.value_type(value), LlvmType::Integer(8 | 16 | 32))
                && matches!(matchers::generic(cx.context, load), GenericProps::Load(r) if !r.volatile && r.ordering.is_none())
        })
}

/// `value` sign-extended to `wide` where it dominates its readers: the extension at hand, or a
/// new one in the block that defines `value`, where a load folds it and from where it serves
/// all of its loop.
fn extend_at_definition(cx: Cx<'_, '_>, value: ValueId, wide: &LlvmType) -> ValueId {
    if let Some(extended) = sign_extended(cx, value, wide) {
        return extended;
    }
    let block = value_block(cx, value);
    if matchers::matches(cx.context, value, &[GenericOp::Zext]) {
        let operation = matchers::defining_op(cx.context, value).unwrap();
        let source =
            matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
        return cx.build_value(block, GenericOp::Zext, wide, &[source], Cast::new());
    }
    cx.build_value(block, GenericOp::Sext, wide, &[value], Cast::new())
}

/// Whether every use of `value` is the offset of a `ptr_add`, directly or scaled by a constant
/// multiplication or shift.
fn only_indexes(cx: &RewriteContext<'_, GenericExtra>, value: ValueId) -> bool {
    for &use_ in cx.context.value(value).uses() {
        let crate::ir::OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
            return false;
        };
        let operands = cx.context.operation(user).operands();
        let name = GenericOp::from_id(cx.context.opcode(user));
        if name == Some(GenericOp::PtrAdd) && operands[1] == use_ {
            continue;
        }
        if !matches!(name, Some(GenericOp::Mul | GenericOp::Shl))
            || operands[0] != use_
            || matchers::int_constant(cx.context, matchers::operand_value(cx.context, operands[1]))
                .is_none()
            || !only_indexes(cx, cx.result(user))
        {
            return false;
        }
    }
    true
}

/// `sext(x + C)` of an `add nsw` is `sext(x) + C`, and the narrow sum `trunc(sext(x) + C)`, where
/// `sext(x)` is already computed in x's own block: the sum then needs no extension and no narrow
/// copy. An extension that only indexes memory, of a sum that is also used narrow, is left alone.
/// `sext(x + y)` of two values is `sext(x) + sext(y)` where neither extension costs anything in
/// the sum's loop.
fn extend_through_add(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let total = cx.input(cx.result(operation), 0);
    let Some(add) = matchers::defining_op(cx.context, total) else {
        return false;
    };
    let wide = cx.value_type(cx.result(operation));
    if cx.context.opcode(add) != GenericOp::Add.id() || !matches!(wide, LlvmType::Integer(_)) {
        return false;
    }
    if !matches!(matchers::generic(cx.context, add), GenericProps::BinOp(b) if b.flags.0 & FLAG_NSW != 0)
    {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, add);
    let (source, addend) = (inputs[0], inputs[1]);
    let constant_value = matchers::int_constant(cx.context, addend).cloned();
    let LlvmType::Integer(narrow) = cx.value_type(total) else {
        return false;
    };
    let operands = match constant_value {
        None => {
            if !(extends_for_free(cx, source, add, &wide)
                && extends_for_free(cx, addend, add, &wide))
            {
                return false;
            }
            [
                extend_at_definition(cx, source, &wide),
                extend_at_definition(cx, addend, &wide),
            ]
        }
        Some(number) => {
            if only_indexes(cx, cx.result(operation))
                && cx.context.value(total).uses().iter().any(|&u| {
                    cx.context.operand(u).owner != crate::ir::OperandOwner::Operation(operation)
                })
            {
                return false;
            }
            let mut extended = sign_extended(cx, source, &wide);
            if extended.is_none()
                && can_extend_load(cx, source)
                && cx.context.value(source).uses().iter().any(|&use_| {
                    matches!(cx.context.operand(use_).owner,
                        crate::ir::OperandOwner::Operation(user)
                            if cx.context.opcode(user) == GenericOp::Sext.id()
                                && cx.value_type(cx.result(user)) == wide)
                })
            {
                // A later block already wants this extension. Give the promoted add a dominating
                // copy; scalar legalization shares the load.
                extended = Some(extend_at_definition(cx, source, &wide));
            }
            let Some(extended) = extended else {
                return false;
            };
            [
                extended,
                build_iconst(
                    cx.context,
                    cx.function,
                    &wide,
                    signed_low_bits(&number, narrow),
                ),
            ]
        }
    };
    let value = cx.build_value(
        cx.block_of(add),
        GenericOp::Add,
        &wide,
        &operands,
        crate::mir::generic::BinOp {
            flags: crate::mir::generic::Flags(FLAG_NSW),
            ..crate::mir::generic::BinOp::new()
        },
    );
    let truncated = cx.build_value(
        cx.block_of(add),
        GenericOp::Trunc,
        LlvmType::Integer(narrow),
        &[value],
        crate::mir::generic::Cast::new(),
    );
    let old = cx.result(operation);
    cx.context.replace_uses_with(old, Some(value));
    cx.context.invalidate_operation(operation);
    replace(cx, add, truncated);
    true
}

pub fn rule_extend_through_add() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_EXTEND_THROUGH_ADD", extend_through_add).on_operations(&[GenericOp::Sext])
}

/// A multiplication by a constant whose product is read only in its low n bits multiplies by the
/// constant's n-bit signed value where that is smaller: `trunc(x * 255) to i8` is
/// `trunc(x * -1)`, as LLVM's SimplifyDemandedBits shrinks constants. The wrap flags go.
fn narrow_demanded_multiply(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let LlvmType::Integer(bits) = cx.value_type(cx.result(operation)) else {
        return false;
    };
    if bits > 64 {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut value, mut amount) = (inputs[0], inputs[1]);
    let mut number = matchers::int_constant(cx.context, amount).cloned();
    if number.is_none() {
        (value, amount) = (amount, value);
        number = matchers::int_constant(cx.context, amount).cloned();
    }
    let Some(number) = number else { return false };
    let mut flagged = Vec::new();
    let demanded = super::generic_analysis::demanded_bits::demanded_low_bits_through(
        cx.context,
        cx.result(operation),
        super::generic_analysis::demanded_bits::DEMAND_DEPTH,
        Some(&mut flagged),
    );
    if demanded == 0 || demanded >= bits {
        return false;
    }
    let narrow = signed_low_bits(&number, demanded);
    if num_traits::Signed::abs(&narrow) >= num_traits::Signed::abs(&signed_low_bits(&number, bits))
    {
        return false;
    }
    // The poison flags of the users the demand passes through go: the product changes above the
    // bits they pass on.
    super::generic_analysis::demanded_bits::drop_poison_flags(cx.context, &flagged);
    let ty = LlvmType::Integer(bits);
    let product = if narrow == BigInt::from(1) {
        value
    } else if narrow == BigInt::from(0) {
        build_iconst(cx.context, cx.function, &ty, 0)
    } else {
        let factor = build_iconst(cx.context, cx.function, &ty, narrow);
        cx.build_value(
            cx.block_of(operation),
            GenericOp::Mul,
            &ty,
            &[value, factor],
            crate::mir::generic::BinOp::new(),
        )
    };
    replace(cx, operation, product);
    true
}

/// A remainder by a constant `c` read only in its low n bits, where c's n-bit signed value is
/// smaller, is `x - (x / c) * c`: the multiplication then narrows as above, and `x % 255` read as
/// a byte is `x + x / 255`, as LLVM's DAG expands the remainder and shrinks the factor. The
/// poison flags of the users the demand passes through go, `trunc nuw` of the remainder among
/// them, here rather than in instruction selection. A multiple of 2**n leaves the dividend
/// itself. The dividend is read twice, so it is frozen unless known defined, by a freeze already
/// there if there is one. The quotient keeps the full width and the original divisor; only the
/// multiplication and subtraction narrow. Otherwise the remainder stays as it is.
fn narrow_demanded_remainder(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    use num_traits::Signed;
    let LlvmType::Integer(bits) = cx.value_type(cx.result(operation)) else {
        return false;
    };
    if bits > 64 {
        return false;
    }
    let ty = LlvmType::Integer(bits);
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut value, amount) = (inputs[0], inputs[1]);
    let Some(number) = matchers::int_constant(cx.context, amount).cloned() else {
        return false;
    };
    let signed = cx.context.opcode(operation) == GenericOp::Srem.id();
    let divisor = if signed {
        signed_low_bits(&number, bits)
    } else {
        &number & ((BigInt::from(1) << bits) - 1)
    };
    if divisor.abs() <= BigInt::from(1) {
        return false;
    }
    let mut flagged = Vec::new();
    let demanded = super::generic_analysis::demanded_bits::demanded_low_bits_through(
        cx.context,
        cx.result(operation),
        super::generic_analysis::demanded_bits::DEMAND_DEPTH,
        Some(&mut flagged),
    );
    if demanded == 0 || demanded >= bits {
        return false;
    }
    let low = signed_low_bits(&divisor, demanded);
    if low.abs() >= divisor.abs() {
        return false;
    }
    super::generic_analysis::demanded_bits::drop_poison_flags(cx.context, &flagged);
    if low == BigInt::from(0) {
        // A multiple of 2**n: the remainder agrees with the dividend in the low n bits, and no
        // division is needed.
        replace(cx, operation, value);
        return true;
    }
    let division = if signed {
        GenericOp::Sdiv
    } else {
        GenericOp::Udiv
    };
    // A division by this constant cannot trap and is ordered behind nothing, also where the
    // remainder still has the state of an unknown divisor.
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let unordered = crate::mir::state::arbitrary_state(cx.context, entry);
    let mut states = vec![unordered];
    states.extend(
        cx.context
            .operation(operation)
            .operands()
            .iter()
            .filter_map(|&operand| cx.context.operand(operand).value)
            .filter(|&state| cx.context.value(state).ty == Type::State),
    );
    let block = cx.context.operation(operation).block;
    // The users of `value` of opcode `name` in the remainder's block.
    let local_users = |cx: &RewriteContext<'_, GenericExtra>, value: ValueId, name: GenericOp| {
        cx.context
            .value(value)
            .uses()
            .iter()
            .filter_map(|&use_| match cx.context.operand(use_).owner {
                crate::ir::OperandOwner::Operation(user) => Some((use_, user)),
                _ => None,
            })
            .filter(|&(_, user)| {
                cx.context.opcode(user) == name.id() && cx.context.operation(user).block == block
            })
            .collect::<Vec<_>>()
    };
    // Whether `user` is ordered behind nothing but the remainder's states: what reads those
    // can then read its results as well, wherever it stands.
    let reads_no_other_state = |cx: &RewriteContext<'_, GenericExtra>, user: OperationId| {
        cx.context
            .operation(user)
            .operands()
            .iter()
            .filter_map(|&operand| cx.context.operand(operand).value)
            .filter(|&state| cx.context.value(state).ty == Type::State)
            .all(|state| states.contains(&state))
    };
    let mut quotient = None;
    if known_defined(cx, value) {
        // An existing quotient of the same division serves, unless `exact`: that one may be
        // poison where the remainder is defined.
        quotient = local_users(cx, value, division)
            .into_iter()
            .find(|&(use_, user)| {
                reads_no_other_state(cx, user)
                    && cx.context.operation(user).operands()[0] == use_
                    && matches!(
                        matchers::generic(cx.context, user),
                        GenericProps::BinOp(record) if record.flags.0 == 0
                    )
                    && matchers::int_constant(
                        cx.context,
                        matchers::data_inputs(cx.context, user)[1],
                    ) == Some(&number)
            })
            .map(|(_, user)| cx.result(user));
    } else {
        // The division and the subtraction read `value` both: an undef one could be two values,
        // so they read one freeze of it, an existing one where there is.
        value = match local_users(cx, value, GenericOp::Freeze).first() {
            Some(&(_, user)) => cx.result(user),
            None => cx.build_value(
                cx.block_of(operation),
                GenericOp::Freeze,
                &ty,
                &[value],
                crate::mir::generic::Plain,
            ),
        };
    }
    let quotient = match quotient {
        Some(quotient) => quotient,
        None => cx.build_value(
            cx.block_of(operation),
            division,
            &ty,
            &[value, amount, unordered],
            crate::mir::generic::generic_properties(division, Fields::new())
                .expect("a well-formed record"),
        ),
    };
    let product = cx.build_value(
        cx.block_of(operation),
        GenericOp::Mul,
        &ty,
        &[quotient, amount],
        crate::mir::generic::BinOp::new(),
    );
    let difference = cx.build_value(
        cx.block_of(operation),
        GenericOp::Sub,
        &ty,
        &[value, product],
        crate::mir::generic::BinOp::new(),
    );
    replace(cx, operation, difference);
    true
}

/// Python's `R_NARROW_DEMANDED_REMAINDER` (combinespec: combine.rem.demanded-low-bits; backend,
/// target-dependent). A target opts in by registering it, as x86 does.
pub fn rule_narrow_demanded_remainder() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_NARROW_DEMANDED_REMAINDER", narrow_demanded_remainder)
        .on_operations(&[GenericOp::Urem, GenericOp::Srem])
}

pub fn rule_narrow_demanded_multiply() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_NARROW_DEMANDED_MULTIPLY", narrow_demanded_multiply)
        .on_operations(&[GenericOp::Mul])
}

/// Use an all-ones splat where no reader observes a difference: it needs no pool constant, and
/// `x & -1` and `x | -1` need no operation.
fn narrow_demanded_splat(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    use super::generic_analysis::demanded_bits::{DEMAND_DEPTH, drop_poison_flags};
    use super::generic_analysis::vector_demanded_bits::{demanded_lane_bits, low_bits};
    let result = cx.result(operation);
    let ty = cx.value_type(result);
    let LlvmType::Vector {
        scalable: false,
        element,
        ..
    } = &ty
    else {
        return false;
    };
    let LlvmType::Integer(width @ (8 | 16 | 32 | 64)) = **element else {
        return false;
    };
    let full = BigInt::from(low_bits(u64::from(width)));
    let inputs = matchers::data_inputs(cx.context, operation);
    for (index, &operand) in inputs.iter().enumerate() {
        let Some(literal) = matchers::splat_int(cx.context, operand) else {
            continue;
        };
        let literal = literal & &full;
        if literal == BigInt::from(0) || literal == full {
            continue;
        }
        let other = inputs[1 - index];
        if matchers::splat_int(cx.context, other).is_some() {
            return false;
        }
        let name = GenericOp::from_id(cx.context.opcode(operation)).expect("a generic operation");
        if !matches!(name, GenericOp::And | GenericOp::Or)
            && cx.context.value(operand).uses().len() != 1
        {
            return false;
        }
        let mut flagged = vec![operation];
        let mut demanded = demanded_lane_bits(
            cx.context,
            cx.function,
            result,
            &mut flagged,
            DEMAND_DEPTH,
            result,
        );
        if matches!(name, GenericOp::Add | GenericOp::Sub | GenericOp::Mul) {
            // Carries, borrows and partial products include the low bits below any demanded
            // result bit.
            demanded = low_bits(demanded.bits());
        }
        let demanded = BigInt::from(demanded);
        if demanded == BigInt::from(0) || literal & &demanded != demanded {
            return false;
        }
        drop_poison_flags(cx.context, &flagged);
        if name == GenericOp::And {
            replace(cx, operation, other);
        } else {
            let ones = crate::isel::generic_build::build_splat(cx.context, cx.function, &ty, -1);
            if name == GenericOp::Or {
                replace(cx, operation, ones);
            } else {
                let slot = cx.context.operation(operation).operands()[index];
                cx.context.set_operand(slot, Some(ones));
            }
        }
        return true;
    }
    false
}

pub fn rule_narrow_demanded_splat() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_NARROW_DEMANDED_SPLAT", narrow_demanded_splat).on_operations(&[
        GenericOp::Add,
        GenericOp::Sub,
        GenericOp::Mul,
        GenericOp::And,
        GenericOp::Or,
        GenericOp::Xor,
    ])
}

/// Two comparisons of values with the same constant, joined by `and` or `or`, as one comparison
/// of the values joined bitwise (DAGCombiner's foldLogicOfSetCCs): (whether `and`, predicate,
/// constant) -> the join.
fn logic_of_comparisons_join(
    is_and: bool,
    predicate: Predicate,
    constant: i64,
) -> Option<GenericOp> {
    Some(match (is_and, predicate, constant) {
        (true, Predicate::Eq, 0)
        | (false, Predicate::Ne, 0)
        | (true, Predicate::Sgt, -1)
        | (false, Predicate::Slt, 0) => GenericOp::Or,
        (true, Predicate::Eq, -1)
        | (false, Predicate::Ne, -1)
        | (true, Predicate::Slt, 0)
        | (false, Predicate::Sgt, -1) => GenericOp::And,
        _ => return None,
    })
}

fn constant_or_null(cx: &RewriteContext<'_, GenericExtra>, value: ValueId) -> Option<BigInt> {
    if matchers::is_null_pointer(cx.context, value) {
        return Some(BigInt::from(0));
    }
    matchers::int_constant(cx.context, value).cloned()
}

/// The value, predicate and constant of an `icmp` that only `value`'s one user reads, with the
/// constant second.
fn compared_with_constant(
    cx: &RewriteContext<'_, GenericExtra>,
    value: ValueId,
) -> Option<(ValueId, Predicate, BigInt)> {
    if !matchers::matches(cx.context, value, &[GenericOp::Icmp])
        || cx.context.value(value).uses().len() != 1
    {
        return None;
    }
    let comparison = matchers::defining_op(cx.context, value)?;
    let inputs = matchers::data_inputs(cx.context, comparison);
    let (mut first, second) = (inputs[0], inputs[1]);
    let GenericProps::Compare(compare) = matchers::generic(cx.context, comparison) else {
        return None;
    };
    let mut predicate = Some(compare.pred);
    let mut number = constant_or_null(cx, second);
    if number.is_none() {
        number = constant_or_null(cx, first);
        predicate = match compare.pred {
            Predicate::Eq => Some(Predicate::Eq),
            Predicate::Ne => Some(Predicate::Ne),
            Predicate::Slt => Some(Predicate::Sgt),
            Predicate::Sgt => Some(Predicate::Slt),
            _ => None,
        };
        first = second;
    }
    Some((first, predicate?, number?))
}

/// The operation defining `value` if it is a `name` and nothing else reads `value`.
fn single_use_of(
    cx: &RewriteContext<'_, GenericExtra>,
    value: ValueId,
    name: GenericOp,
) -> Option<OperationId> {
    if !matchers::matches(cx.context, value, &[name]) || cx.context.value(value).uses().len() != 1 {
        return None;
    }
    matchers::defining_op(cx.context, value)
}

/// Whether `operation` is an `and` (or else an `or`) of two `i1` values, and the two: bitwise, or
/// as the `select` that keeps the second from deciding when the first does.
fn logic_of_comparisons(
    cx: &RewriteContext<'_, GenericExtra>,
    operation: OperationId,
) -> Option<(bool, ValueId, ValueId)> {
    let name = GenericOp::from_id(cx.context.opcode(operation))?;
    if !matches!(name, GenericOp::And | GenericOp::Or | GenericOp::Select)
        || cx.value_type(cx.result(operation)) != LlvmType::Integer(1)
    {
        return None;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    if name != GenericOp::Select {
        return Some((name == GenericOp::And, inputs[0], inputs[1]));
    }
    let (condition, if_true, if_false) = (inputs[0], inputs[1], inputs[2]);
    let is = |v, n: i64| matchers::int_constant(cx.context, v) == Some(&BigInt::from(n));
    if is(if_true, 1) {
        return Some((false, condition, if_false));
    }
    if is(if_false, 0) {
        return Some((true, condition, if_true));
    }
    None
}

/// `x != 0 || y != 0` is `(x | y) != 0`, `x == 0 && y == 0` is `(x | y) == 0`, and likewise for
/// the signs and for -1: one `or` and one test where each comparison would otherwise set a flag
/// of its own. Two `and`s with one mask join before it: `(x & m) | (y & m)` is `(x | y) & m`. A
/// `select` that is a logical `and` or `or` becomes bitwise with its second value frozen. Pointers
/// compare with null as integers.
fn merge_comparisons(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let Some((is_and, first, second)) = logic_of_comparisons(cx, operation) else {
        return false;
    };
    let (Some((mut x, predicate, number)), Some((mut y, other_predicate, other_number))) = (
        compared_with_constant(cx, first),
        compared_with_constant(cx, second),
    ) else {
        return false;
    };
    let mut ty = cx.value_type(x);
    if other_predicate != predicate || other_number != number || cx.value_type(y) != ty {
        return false;
    }
    let Ok(small) = i64::try_from(&number) else {
        return false;
    };
    let Some(join) = logic_of_comparisons_join(is_and, predicate, small) else {
        return false;
    };
    match ty.clone() {
        LlvmType::Pointer { address_space } => {
            if !matches!(predicate, Predicate::Eq | Predicate::Ne) {
                return false;
            }
            ty = LlvmType::Integer(cx.layout.pointer_size_bits(address_space).unwrap_or(64) as u32);
            x = cx.build_value(
                cx.block_of(operation),
                GenericOp::Ptrtoint,
                &ty,
                &[x],
                crate::mir::generic::Cast::new(),
            );
            y = cx.build_value(
                cx.block_of(operation),
                GenericOp::Ptrtoint,
                &ty,
                &[y],
                crate::mir::generic::Cast::new(),
            );
        }
        LlvmType::Integer(bits) if bits <= 64 => {}
        _ => return false,
    }
    // The two `and`s defining x and y, when nothing else reads them, and the operand they share.
    let masked = single_use_of(cx, x, GenericOp::And)
        .zip(single_use_of(cx, y, GenericOp::And))
        .and_then(|(a, b)| {
            let a_inputs = matchers::data_inputs(cx.context, a);
            let b_inputs = matchers::data_inputs(cx.context, b);
            a_inputs
                .iter()
                .find(|m| b_inputs.contains(m))
                .map(|&m| (a, b, m))
        });
    if let Some((a, b, mask)) = masked {
        let other = |cx: &RewriteContext<'_, GenericExtra>, op| {
            let inputs = matchers::data_inputs(cx.context, op);
            if inputs[0] == mask {
                inputs[1]
            } else {
                inputs[0]
            }
        };
        (x, y) = (other(cx, a), other(cx, b));
    }
    if cx.context.opcode(operation) == GenericOp::Select.id() {
        // The select kept a poison `y` from mattering when the first comparison decided; the join
        // reads it always.
        y = cx.build_value(
            cx.block_of(operation),
            GenericOp::Freeze,
            &ty,
            &[y],
            crate::mir::generic::Plain,
        );
    }
    let mut joined = cx.build_value(
        cx.block_of(operation),
        join,
        &ty,
        &[x, y],
        crate::mir::generic::generic_properties(join, Fields::new()).expect("a well-formed record"),
    );
    if let Some((_, _, mask)) = masked {
        joined = cx.build_value(
            cx.block_of(operation),
            GenericOp::And,
            &ty,
            &[joined, mask],
            crate::mir::generic::BinOp::new(),
        );
    }
    let bound = build_iconst(cx.context, cx.function, &ty, number);
    let compared = cx.build_value(
        cx.block_of(operation),
        GenericOp::Icmp,
        LlvmType::Integer(1),
        &[joined, bound],
        crate::mir::generic::Compare::new(predicate),
    );
    replace(cx, operation, compared);
    for value in [first, second] {
        let producer = matchers::defining_op(cx.context, value).expect("a comparison");
        cx.context.invalidate_operation(producer);
    }
    if let Some((a, b, _)) = masked {
        cx.context.invalidate_operation(a);
        cx.context.invalidate_operation(b);
    }
    true
}

/// Join a zero test and an equality as a single zero test of XOR/OR (Python
/// `_equality_conjunction`). A target choice: it replaces two separately materialized booleans
/// with word operations, letting the zero-test consumer use their flags.
/// The calls of its block that `root` waits for: those it reads a result or a state of, directly
/// or through other operations of the block. None if that takes a walk over more than `limit`
/// operations (Python `_calls_waited_for`).
fn calls_waited_for(
    cx: &RewriteContext<'_, GenericExtra>,
    root: OperationId,
    limit: usize,
) -> Option<HashSet<OperationId>> {
    let block = cx.context.operation(root).block;
    let mut calls: HashSet<OperationId> = HashSet::default();
    let mut seen: HashSet<OperationId> = HashSet::from_iter([root]);
    let mut work = vec![root];
    while let Some(operation) = work.pop() {
        for &operand in cx.context.operation(operation).operands() {
            let Some(value) = cx.context.operand(operand).value else {
                continue;
            };
            let crate::ir::ValueProducer::Operation(definition) = cx.context.value(value).owner
            else {
                continue;
            };
            if cx.context.operation(definition).block != block || seen.contains(&definition) {
                continue;
            }
            if seen.len() >= limit {
                return None;
            }
            seen.insert(definition);
            work.push(definition);
            if matches!(
                GenericOp::from_id(cx.context.opcode(definition)),
                Some(
                    GenericOp::Call
                        | GenericOp::Invoke
                        | GenericOp::BuiltinCall
                        | GenericOp::InlineAsmCall
                )
            ) {
                calls.insert(definition);
            }
        }
    }
    Some(calls)
}

fn equality_conjunction(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let Some((true, first, second)) = logic_of_comparisons(cx, operation) else {
        return false;
    };
    let equal = |cx: &RewriteContext<'_, GenericExtra>, value: ValueId| {
        matchers::matches(cx.context, value, &[GenericOp::Icmp])
            && cx.context.value(value).uses().len() == 1
            && matches!(
                matchers::generic(cx.context, matchers::defining_op(cx.context, value).expect("an icmp")),
                GenericProps::Compare(c) if c.pred == Predicate::Eq
            )
    };
    if !equal(cx, first) || !equal(cx, second) {
        return false;
    }
    // Keep this a local condition rewrite, not a word-residency change across blocks or calls:
    // a comparison ready in front of a call the other one waits for would have its operands
    // carried across instead of its bit.
    let block = cx.context.operation(operation).block;
    let first_op = matchers::defining_op(cx.context, first).expect("an icmp");
    let second_op = matchers::defining_op(cx.context, second).expect("an icmp");
    if cx.context.operation(first_op).block != block
        || cx.context.operation(second_op).block != block
    {
        return false;
    }
    let waited = [
        calls_waited_for(cx, first_op, 256),
        calls_waited_for(cx, second_op, 256),
    ];
    if waited[0].is_none() || waited[0] != waited[1] {
        return false;
    }
    let is_select = cx.context.opcode(operation) == GenericOp::Select.id();
    for (zero_test, equality) in [(first, second), (second, first)] {
        let Some((mut tested, _, constant_value)) = compared_with_constant(cx, zero_test) else {
            continue;
        };
        if constant_value != BigInt::from(0) {
            continue;
        }
        let ty = cx.value_type(tested);
        let LlvmType::Integer(bits @ (32 | 64)) = ty else {
            continue;
        };
        let equality_op = matchers::defining_op(cx.context, equality).expect("an icmp");
        let compared = matchers::data_inputs(cx.context, equality_op);
        let (mut a, mut b) = (compared[0], compared[1]);
        let compared_type = cx.value_type(a);
        if let LlvmType::Pointer { address_space } = compared_type {
            if cx.layout.is_non_integral_address_space(address_space)
                || cx.layout.pointer_size_bits(address_space).ok() != Some(u64::from(bits))
            {
                continue;
            }
            a = cx.build_value(
                cx.block_of(operation),
                GenericOp::Ptrtoint,
                &ty,
                &[a],
                crate::mir::generic::Cast::new(),
            );
            b = cx.build_value(
                cx.block_of(operation),
                GenericOp::Ptrtoint,
                &ty,
                &[b],
                crate::mir::generic::Cast::new(),
            );
        } else if compared_type != ty {
            continue;
        }
        let (mut difference, masked) = equality_difference(cx, operation, a, b, &ty);
        if is_select {
            // The second comparison is ignored when the first is false. Freeze only that term
            // before making its evaluation unconditional.
            if equality == second {
                difference = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Freeze,
                    &ty,
                    &[difference],
                    crate::mir::generic::Plain,
                );
            } else {
                tested = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Freeze,
                    &ty,
                    &[tested],
                    crate::mir::generic::Plain,
                );
            }
        }
        let combined = cx.build_value(
            cx.block_of(operation),
            GenericOp::Or,
            &ty,
            &[difference, tested],
            crate::mir::generic::BinOp::new(),
        );
        let zero = build_iconst(cx.context, cx.function, &ty, 0);
        let result = cx.build_value(
            cx.block_of(operation),
            GenericOp::Icmp,
            LlvmType::Integer(1),
            &[combined, zero],
            crate::mir::generic::Compare::new(Predicate::Eq),
        );
        replace(cx, operation, result);
        cx.context.invalidate_operation(first_op);
        cx.context.invalidate_operation(second_op);
        if let Some(masked) = masked
            && cx.context.value(masked).uses().is_empty()
        {
            let and = matchers::defining_op(cx.context, masked).expect("an and");
            cx.context.invalidate_operation(and);
        }
        return true;
    }
    false
}

/// A word that is zero exactly where `a == b`: `a ^ b`, or `x & ~m` where the equality is a
/// subset test `(x & m) == x`, which `andn` selects as one instruction, with x's load folded
/// (LLVM's InstCombine makes `(x & m) ^ x` the same `x & ~m`). Without BMI, `~m` is one `not` that
/// tests of the same mask share. Also returns the subset test's AND, which the caller removes once
/// the comparison is gone and nothing else reads it: a load of x then folds into `andn` (Python
/// `_equality_difference`).
fn equality_difference(
    cx: Cx<'_, '_>,
    operation: OperationId,
    a: ValueId,
    b: ValueId,
    ty: &LlvmType,
) -> (ValueId, Option<ValueId>) {
    for (masked, subset) in [(a, b), (b, a)] {
        // An AND that stays for other users, or a constant x that `andn` would need in a
        // register, keeps the XOR: one instruction then.
        if !matchers::matches(cx.context, masked, &[GenericOp::And])
            || cx.context.value(masked).uses().len() != 1
            || matchers::matches(cx.context, subset, &[GenericOp::Iconst])
        {
            continue;
        }
        let and = matchers::defining_op(cx.context, masked).expect("an and");
        let inputs = matchers::data_inputs(cx.context, and);
        let (first, second) = (inputs[0], inputs[1]);
        let mask = if first == subset {
            second
        } else if second == subset {
            first
        } else {
            continue;
        };
        let ones = build_iconst(cx.context, cx.function, ty, -1);
        let inverted = cx.build_value(
            cx.block_of(operation),
            GenericOp::Xor,
            ty,
            &[mask, ones],
            crate::mir::generic::BinOp::new(),
        );
        let difference = cx.build_value(
            cx.block_of(operation),
            GenericOp::And,
            ty,
            &[subset, inverted],
            crate::mir::generic::BinOp::new(),
        );
        return (difference, Some(masked));
    }
    let difference = cx.build_value(
        cx.block_of(operation),
        GenericOp::Xor,
        ty,
        &[a, b],
        crate::mir::generic::BinOp::new(),
    );
    (difference, None)
}

/// Python's `R_EQUALITY_CONJUNCTION`. Target-dependent: XOR/OR is profitable when a zero-test
/// consumer uses flags.
pub fn rule_equality_conjunction() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_EQUALITY_CONJUNCTION", equality_conjunction)
        .on_operations(&[GenericOp::And, GenericOp::Select])
}

/// Python's `R_ICMP_MERGE_BIT_TESTS` (combinespec: combine.icmp.merge-bit-tests). Backend,
/// target-dependent: a target opts in by listing this rule; `GENERIC_RULES` is the default set.
pub fn rule_icmp_merge_bit_tests() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_ICMP_MERGE_BIT_TESTS", merge_comparisons).on_operations(&[
        GenericOp::And,
        GenericOp::Or,
        GenericOp::Select,
    ])
}

/// `zext(trunc x to iN)` back to x's width, N no register width, is `x & (2**N - 1)`, which
/// scalar legalization would make of it later; as a mask the shifts around fold into one `and`.
fn mask_odd_truncation(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let truncated = cx.input(cx.result(operation), 0);
    if !matchers::matches(cx.context, truncated, &[GenericOp::Trunc]) {
        return false;
    }
    let source = cx.input(truncated, 0);
    let ty = cx.value_type(cx.result(operation));
    let (LlvmType::Integer(narrow), LlvmType::Integer(bits)) =
        (cx.value_type(truncated), ty.clone())
    else {
        return false;
    };
    if cx.value_type(source) != ty || [1, 8, 16, 32, 64].contains(&narrow) || bits > 64 {
        return false;
    }
    let mask = build_iconst(
        cx.context,
        cx.function,
        &ty,
        (BigInt::from(1) << narrow) - 1,
    );
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::And,
        &ty,
        &[source, mask],
        crate::mir::generic::BinOp::new(),
    );
    replace(cx, operation, result);
    if cx.context.value(truncated).uses().is_empty() {
        let producer = matchers::defining_op(cx.context, truncated).expect("a truncation");
        cx.context.invalidate_operation(producer);
    }
    true
}

pub fn rule_mask_odd_truncation() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_MASK_ODD_TRUNCATION", mask_odd_truncation).on_operations(&[GenericOp::Zext])
}

/// `(x + c1) * c2` is `x * c2 + c1 * c2`, as LLVM's DAG combiner folds it
/// (`isMulAddWithConstProfitable()`): the constant goes into an address displacement or a LEA,
/// and the lanes of an unrolled vector index share one multiplication. Only where the add has no
/// other reader and the product fits a signed 32-bit immediate. Vectors of a constant in every
/// lane distribute alike. Wrapping arithmetic makes the identity exact; the flags go.
fn distribute_multiply(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let ty = cx.value_type(cx.result(operation));
    let Some(bits) = integer_lane_bits(&ty) else {
        return false;
    };
    if bits > 64 {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut sum_value, mut amount) = (inputs[0], inputs[1]);
    let mut factor = matchers::splat_int(cx.context, amount);
    if factor.is_none() {
        (sum_value, amount) = (amount, sum_value);
        factor = matchers::splat_int(cx.context, amount);
    }
    let (Some(factor), Some(add)) = (factor, single_use_of(cx, sum_value, GenericOp::Add)) else {
        return false;
    };
    let add_inputs = matchers::data_inputs(cx.context, add);
    let (mut value, mut addend) = (add_inputs[0], add_inputs[1]);
    let mut number = matchers::splat_int(cx.context, addend);
    if number.is_none() {
        (value, addend) = (addend, value);
        number = matchers::splat_int(cx.context, addend);
    }
    let Some(number) = number else { return false };
    if matchers::splat_int(cx.context, value).is_some() {
        return false;
    }
    let product = signed_low_bits(&(number * &factor), bits);
    if product < BigInt::from(-(1i64 << 31)) || product >= BigInt::from(1i64 << 31) {
        return false;
    }
    let scale = crate::isel::generic_build::build_splat(
        cx.context,
        cx.function,
        &ty,
        signed_low_bits(&factor, bits),
    );
    let scaled = cx.build_value(
        cx.block_of(operation),
        GenericOp::Mul,
        &ty,
        &[value, scale],
        crate::mir::generic::BinOp::new(),
    );
    let offset = crate::isel::generic_build::build_splat(cx.context, cx.function, &ty, product);
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::Add,
        &ty,
        &[scaled, offset],
        crate::mir::generic::BinOp::new(),
    );
    replace(cx, operation, result);
    cx.context.invalidate_operation(add);
    true
}

pub fn rule_distribute_multiply() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_DISTRIBUTE_MULTIPLY", distribute_multiply).on_operations(&[GenericOp::Mul])
}

/// `((x >> c) & m) << s`, with m a low mask, in one shift and a mask (Python
/// `_fold_shifted_mask_scale`).
///
/// With c <= s it is `(x & (m << c)) << (s - c)`: the right shift only made room for a left shift
/// that puts the bits back. A scaled index then needs no shift at all, which LLVM's x86 selection
/// gets from foldMaskedShiftToScaledMask. With c > s and the target's `shift_pair_masks` it is
/// `(x >> (c - s)) & (m << s)`, LLVM's visitSHL folding the shift pair after pulling the mask
/// out: an instruction decoder's `((insn >> 14) & 0xff) * 16` becomes `shr $10; and $0xff0`. That
/// case stays away from an index the address scales anyway, whose narrow mask is the cheaper one.
///
/// Multiplication by 2**s, as GEP expansion scales an index, counts as the shift, and a zero
/// extension of the masked field may lie in between: the field is then rebuilt in its own width
/// and extended. The product is exactly the same integer, so a left shift keeps the flags.
fn fold_shifted_mask_scale(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let name = GenericOp::from_id(cx.context.opcode(operation)).expect("a shift or multiplication");
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut masked, amount) = (inputs[0], inputs[1]);
    let ty = cx.value_type(cx.result(operation));
    let LlvmType::Integer(bits) = ty else {
        return false;
    };
    let Some(factor) = matchers::int_constant(cx.context, amount).cloned() else {
        return false;
    };
    let scale = if name == GenericOp::Shl {
        u32::try_from(&factor).ok().filter(|&f| f < bits)
    } else {
        let factor: BigInt = factor & ((BigInt::from(1) << bits) - 1);
        ((&factor & (&factor - 1)) == BigInt::from(0))
            .then(|| (factor.bits() as u32).wrapping_sub(1))
    };
    let extension = single_use_of(cx, masked, GenericOp::Zext);
    if let Some(extension) = extension {
        masked = matchers::data_inputs(cx.context, extension)[0];
    }
    // combine.shift.opposite-constant: GEP's multiply is also a SHL. Equal shifts need no
    // explicit intermediate field mask; known bits trim the high mask, and the fresh operations
    // drop the original flags.
    if let Some(scale) = scale
        && let LlvmType::Integer(field_bits) = cx.value_type(masked)
        && 0 < scale
        && scale < field_bits
        && let Some(shift_operation) = single_use_of(cx, masked, GenericOp::Lshr)
        && matchers::int_constant(
            cx.context,
            matchers::data_inputs(cx.context, shift_operation)[1],
        ) == Some(&BigInt::from(scale))
    {
        let field_type = LlvmType::Integer(field_bits);
        let source = matchers::data_inputs(cx.context, shift_operation)[0];
        let all: BigInt = (BigInt::from(1) << field_bits) - 1;
        let mut keep = &all ^ ((BigInt::from(1) << scale) - 1);
        if let Some(known) = crate::isel::generic_analysis::known_bits::value_known_bits(
            cx.context,
            Some(cx.function),
            source,
            0,
        ) {
            keep &= BigInt::from(known.maximum());
        }
        let keep = signed_value(&keep, field_bits);
        let constant = build_iconst(cx.context, cx.function, &field_type, keep);
        let mut value = cx.build_value(
            cx.block_of(operation),
            GenericOp::And,
            &field_type,
            &[source, constant],
            crate::mir::generic::BinOp::new(),
        );
        if extension.is_some() {
            // The restored sign bit need not satisfy the old ZExt's nneg.
            value = cx.build_value(
                cx.block_of(operation),
                GenericOp::Zext,
                &ty,
                &[value],
                crate::mir::generic::Cast::new(),
            );
        }
        replace(cx, operation, value);
        if let Some(extension) = extension {
            cx.context.invalidate_operation(extension);
        }
        cx.context.invalidate_operation(shift_operation);
        return true;
    }
    let (Some(scale), Some(mask_operation)) = (scale, single_use_of(cx, masked, GenericOp::And))
    else {
        return false;
    };
    let field_type = cx.value_type(masked);
    let LlvmType::Integer(field_bits) = field_type else {
        return false;
    };
    let mask_inputs = matchers::data_inputs(cx.context, mask_operation);
    let (shifted, mask) = (mask_inputs[0], mask_inputs[1]);
    let width = low_mask_bits(cx, mask, field_bits);
    let (Some(mask_value), Some(shift_operation)) = (
        matchers::int_constant(cx.context, mask).cloned(),
        single_use_of(cx, shifted, GenericOp::Lshr),
    ) else {
        return false;
    };
    let shift_inputs = matchers::data_inputs(cx.context, shift_operation);
    let (source, count) = (shift_inputs[0], shift_inputs[1]);
    let Some(shift) = matchers::int_constant(cx.context, count).and_then(|c| u32::try_from(c).ok())
    else {
        return false;
    };
    if shift == 0 || shift >= field_bits {
        return false;
    }
    let mut value;
    let remaining;
    if shift <= scale {
        let moved = signed_low_bits(&(mask_value << shift), field_bits);
        let bound = build_iconst(cx.context, cx.function, &field_type, moved);
        value = cx.build_value(
            cx.block_of(operation),
            GenericOp::And,
            &field_type,
            &[source, bound],
            crate::mir::generic::BinOp::new(),
        );
        remaining = scale - shift;
    } else if folds_shift_pair(cx, operation, scale, width, shift, field_bits) {
        let width = width.expect("a low mask");
        let amount = build_iconst(
            cx.context,
            cx.function,
            &field_type,
            BigInt::from(shift - scale),
        );
        value = cx.build_value(
            cx.block_of(operation),
            GenericOp::Lshr,
            &field_type,
            &[source, amount],
            crate::mir::generic::BinOp::new(),
        );
        let bound = build_iconst(
            cx.context,
            cx.function,
            &field_type,
            ((BigInt::from(1) << width) - 1) << scale,
        );
        value = cx.build_value(
            cx.block_of(operation),
            GenericOp::And,
            &field_type,
            &[value, bound],
            crate::mir::generic::BinOp::new(),
        );
        remaining = 0;
    } else {
        return false;
    }
    if let Some(extension) = extension {
        let flags = match matchers::generic(cx.context, extension) {
            GenericProps::Cast(cast) => cast.flags.0,
            _ => 0,
        };
        value = cx.build_value(
            cx.block_of(operation),
            GenericOp::Zext,
            &ty,
            &[value],
            crate::mir::generic::Cast {
                flags: crate::mir::generic::Flags(flags),
                ..crate::mir::generic::Cast::new()
            },
        );
    }
    if remaining != 0 {
        let flags = match matchers::generic(cx.context, operation) {
            GenericProps::BinOp(b) => b.flags.0,
            _ => 0,
        };
        let amount = build_iconst(cx.context, cx.function, &ty, BigInt::from(remaining));
        value = cx.build_value(
            cx.block_of(operation),
            GenericOp::Shl,
            &ty,
            &[value, amount],
            crate::mir::generic::BinOp {
                flags: crate::mir::generic::Flags(flags),
                ..crate::mir::generic::BinOp::new()
            },
        );
    }
    replace(cx, operation, value);
    if let Some(extension) = extension {
        cx.context.invalidate_operation(extension);
    }
    cx.context.invalidate_operation(mask_operation);
    cx.context.invalidate_operation(shift_operation);
    true
}

/// Whether `((x >> shift) & (2**width - 1)) << scale` with shift > scale becomes a right shift and
/// a mask: the target asks for it, the field is a low mask that fits its width after scaling,
/// below a 32-bit signed immediate, and no address absorbs the scale anyway.
fn folds_shift_pair(
    cx: Cx<'_, '_>,
    operation: OperationId,
    scale: u32,
    width: Option<u32>,
    shift: u32,
    field_bits: u32,
) -> bool {
    let Some(width) = width else {
        return false;
    };
    if !cx.extra.policy.shift_pair_masks || scale == 0 {
        return false;
    }
    if shift + width >= field_bits || scale + width > field_bits.min(31) {
        return false;
    }
    let result = cx.result(operation);
    !cx.extra.policy.index_scale_shifts.contains(&scale)
        || !cx.context.value(result).uses().iter().all(|&u| {
            let operand = cx.context.operand(u);
            matches!(operand.owner, crate::ir::OperandOwner::Operation(owner)
                if cx.context.opcode(owner) == GenericOp::PtrAdd.id() && operand.number == 1)
        })
}

/// Python's `R_SHIFT_SCALED_FIELD_MASK` (combinespec: combine.shift.scaled-field-mask); it also
/// handles c <= scale.
pub fn rule_shift_scaled_field_mask() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_SHIFT_SCALED_FIELD_MASK", fold_shifted_mask_scale)
        .on_operations(&[GenericOp::Shl, GenericOp::Mul])
}

/// `(x >> c) & (2**n - 1)` of a wide x, with c + n the free narrow width, is that narrow shift
/// extended: it leaves n bits, so it needs no mask (DES's S-box indices `(x >> 26) & 63` become
/// one `shrl $26`).
fn narrow_masked_shift(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let narrow = cx.extra.policy.free_narrow_bits;
    let LlvmType::Integer(bits) = cx.value_type(cx.result(operation)) else {
        return false;
    };
    if narrow == 0 || bits <= narrow {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut shifted, mut mask) = (inputs[0], inputs[1]);
    let mut shift_operation = single_use_of(cx, shifted, GenericOp::Lshr);
    if shift_operation.is_none() {
        (shifted, mask) = (mask, shifted);
        shift_operation = single_use_of(cx, shifted, GenericOp::Lshr);
    }
    let (Some(width), Some(shift_operation)) = (low_mask_bits(cx, mask, bits), shift_operation)
    else {
        return false;
    };
    let shift_inputs = matchers::data_inputs(cx.context, shift_operation);
    let (source, count) = (shift_inputs[0], shift_inputs[1]);
    let Some(shift) = matchers::int_constant(cx.context, count).and_then(|c| u32::try_from(c).ok())
    else {
        return false;
    };
    if shift >= narrow || shift + width != narrow {
        return false;
    }
    let narrow_type = LlvmType::Integer(narrow);
    let low = cx.build_value(
        cx.block_of(operation),
        GenericOp::Trunc,
        &narrow_type,
        &[source],
        crate::mir::generic::Cast::new(),
    );
    let amount = build_iconst(cx.context, cx.function, &narrow_type, shift);
    let value = cx.build_value(
        cx.block_of(operation),
        GenericOp::Lshr,
        &narrow_type,
        &[low, amount],
        crate::mir::generic::BinOp::new(),
    );
    let extended = cx.build_value(
        cx.block_of(operation),
        GenericOp::Zext,
        LlvmType::Integer(bits),
        &[value],
        crate::mir::generic::Cast::new(),
    );
    replace(cx, operation, extended);
    cx.context.invalidate_operation(shift_operation);
    true
}

/// Python's `R_SHIFT_FREE_WIDTH_MASK` (combinespec: combine.shift.free-width-mask).
pub fn rule_shift_free_width_mask() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_SHIFT_FREE_WIDTH_MASK", narrow_masked_shift)
        .on_operations(&[GenericOp::And])
}

/// Read a low word, reusing an existing word before its zero extension.
fn free_width_value(
    cx: Cx<'_, '_>,
    operation: OperationId,
    value: ValueId,
    ty: &LlvmType,
) -> ValueId {
    if matchers::matches(cx.context, value, &[GenericOp::Zext]) {
        let source = cx.input(value, 0);
        if cx.value_type(source) == *ty {
            return source;
        }
    }
    cx.build_value(
        cx.block_of(operation),
        GenericOp::Trunc,
        ty,
        &[value],
        crate::mir::generic::Cast::new(),
    )
}

/// Use the target's free word width for bitwise integer operations.
///
/// Discarded bits must be known zero or unobserved by every user. Right shifts additionally need
/// zero source high bits or a demand that never reaches those bits. All shift counts must remain
/// in range. New operations drop overflow/exact/disjoint flags.
fn narrow_bitwise(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    use super::generic_analysis::known_bits::value_known_bits as known_bits;
    let bits = cx.extra.policy.free_narrow_bits;
    let ty = cx.value_type(cx.result(operation));
    let LlvmType::Integer(width) = ty else {
        return false;
    };
    if bits == 0 || width <= bits {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (first, second) = (inputs[0], inputs[1]);
    let result = cx.result(operation);
    let demanded = super::generic_analysis::demanded_bits::demanded_low_bits(
        cx.context,
        result,
        super::generic_analysis::demanded_bits::DEMAND_DEPTH,
    );
    let opcode = cx.context.opcode(operation);
    let name = [
        GenericOp::And,
        GenericOp::Or,
        GenericOp::Xor,
        GenericOp::Shl,
        GenericOp::Lshr,
    ]
    .into_iter()
    .find(|op| op.id() == opcode)
    .expect("a bitwise operation");
    let fits = |cx: &RewriteContext<'_, GenericExtra>, value: ValueId| {
        known_bits(cx.context, Some(cx.function), value, 0)
            .is_some_and(|known| known.count_max_active_bits() <= bits)
    };
    if matches!(name, GenericOp::Shl | GenericOp::Lshr) {
        let Some(count) = matchers::int_constant(cx.context, second)
            .and_then(|count| u32::try_from(count).ok())
            .filter(|&count| count < bits)
        else {
            return false;
        };
        if name == GenericOp::Lshr && demanded + count > bits && !fits(cx, first) {
            return false;
        }
    }
    if demanded > bits && !fits(cx, result) {
        return false;
    }
    let narrow = LlvmType::Integer(bits);
    let left = free_width_value(cx, operation, first, &narrow);
    let right = if first == second {
        left
    } else {
        free_width_value(cx, operation, second, &narrow)
    };
    let all_ones = (BigInt::from(1) << bits) - 1;
    let is_mask = |cx: &RewriteContext<'_, GenericExtra>, value: ValueId| {
        matchers::int_constant(cx.context, value) == Some(&all_ones)
    };
    let value = if name == GenericOp::And && is_mask(cx, second) {
        left
    } else if name == GenericOp::And && is_mask(cx, first) {
        right
    } else {
        cx.build_value(
            cx.block_of(operation),
            name,
            &narrow,
            &[left, right],
            crate::mir::generic::generic_properties(name, Fields::new())
                .expect("a well-formed record"),
        )
    };
    let extended = cx.build_value(
        cx.block_of(operation),
        GenericOp::Zext,
        &ty,
        &[value],
        crate::mir::generic::Cast::new(),
    );
    replace(cx, operation, extended);
    // Cast wrappers left unread here must not give the new shifts apparent extra users: the
    // selector folds a one-use pair into a rotate/funnel.
    let mut operands = vec![first];
    if second != first {
        operands.push(second);
    }
    for operand in operands {
        if cx.context.value(operand).uses().is_empty()
            && matchers::matches(cx.context, operand, &[GenericOp::Zext])
        {
            let definition = matchers::defining_op(cx.context, operand).expect("a zext");
            cx.context.invalidate_operation(definition);
        }
    }
    true
}

/// Python's `R_NARROW_BITWISE` (combinespec: combine.bitwise.free-width; backend,
/// target-dependent). A target opts in via `free_narrow_bits`.
pub fn rule_narrow_bitwise() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_NARROW_BITWISE", narrow_bitwise).on_operations(&[
        GenericOp::And,
        GenericOp::Or,
        GenericOp::Xor,
        GenericOp::Shl,
        GenericOp::Lshr,
    ])
}

/// Python's `FREE_WIDTH_REWRITES`. Run after whole-word load/store and vector-slice recognition:
/// demoting a byte-extraction shift first would hide its common word from those matchers.
pub fn free_width_rules() -> Vec<RewriteRule<GenericExtra>> {
    vec![
        rule_narrow_bitwise(),
        rule_fold_constant_cast(),
        rule_fold_extension_chain(),
        rule_fold_masked_extension(),
        rule_narrow_extended_comparison(),
        rule_narrow_loaded_bits(),
    ]
}
