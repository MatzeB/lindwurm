//! Choose and run generic call rewrites at the x86 preparation boundaries (Python's
//! `x86/isel/call_rewrites.py`).
//!
//! Libcalls and memory comparisons run before tail-return duplication, which must see both their
//! remaining cold calls and unexpanded tail memory intrinsics. Each stage runs its families in
//! order, each with its own call snapshot and registry, sharing one context and so one
//! block-name allocator.
use super::features::{
    Feature, FeatureAVX, FeatureAVX2, FeatureAVX512, FeatureBWI, FeatureSSE1, FeatureSSE2,
    FeatureSSE3, FeatureSSSE3, FeatureVLX, Features, TuningAllowLight256Bit, TuningFastGather,
    TuningPrefer128Bit, TuningPreferNoGather, TuningPreferNoScatter, TuningSlowUAMem16,
    TuningSlowUAMem32,
};
use super::policy::X86Policy;
use crate::isel::lower_memops::{
    MEMORY_INTRINSICS, MemOpAccess, MemoryLoweringPolicy, memory_intrinsic_rule,
    rewrite_memory_intrinsic, scalar_accesses,
};
use crate::isel::masked_memory::{MaskedAccess, MaskedKind, masked_memory_rules};
use crate::isel::memcmp::{MemCmpPolicy, memcmp_rules};
use crate::isel::partial_libcalls::partial_libcall_rule;
use crate::isel::pointer_classes::{Object, PointerClasses, is_pointer, pointer_classes};
use crate::isel::rewrite::{
    RewriteContext, RewriteRule, Rewrites, matchers, module_layout, rewrite_calls, rewrites_of,
};
use crate::mir::{Context, GenericOp, LlvmType, MIFunction, Module, Type};

/// The widest load the loaded-bytes combine of vector legalization makes.
pub const COMBINED_LOAD_BYTES: usize = 32;

/// Whether `sqrtss`/`sqrtsd` compute the square root of the type: SSE2, always present on
/// x86-64 (`X86TTIImpl::haveFastSqrt`).
pub fn x86_fast_sqrt(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Float | LlvmType::Double)
}

/// `pass` on the generic MIR of `function`.
fn with_context(
    module: &mut Module,
    function: usize,
    pass: impl FnOnce(&mut RewriteContext<'_, ()>) -> Result<bool, String>,
) -> Result<bool, String> {
    let Module {
        contexts,
        functions,
        data,
        target,
        ..
    } = module;
    let context = &mut contexts[function];
    let layout = module_layout(target, data.as_ref());
    let mut cx = RewriteContext::new(context, &functions[function], data, ()).with_layout(layout);
    pass(&mut cx)
}

fn rewrite_families(
    module: &mut Module,
    function: usize,
    families: &[Rewrites<()>],
) -> Result<bool, String> {
    with_context(module, function, |cx| {
        let mut changed = false;
        for rewrites in families {
            changed |= rewrite_calls(rewrites, cx)?;
        }
        Ok(changed)
    })
}

fn prefers_256_bit_memory(policy: &X86Policy) -> bool {
    if policy.prefer_vector_width != 0 {
        policy.prefer_vector_width >= 256
    } else {
        !policy.features.contains(TuningPrefer128Bit)
    }
}

/// At most two load pairs (`MaxLoadsPerMemcmp`, also with `optsize`), none with `minsize`.
/// Equality compares 32-byte vectors with AVX and 16 with SSE2 unless the CPU prefers narrower
/// ones; three-way results integers only, as vectors do not order bytes (LLVM's PR33329).
pub fn memcmp_policy(policy: &X86Policy) -> MemCmpPolicy {
    let features = &policy.features;
    let mut vectors: Vec<u64> = Vec::new();
    if features.contains(FeatureSSE2) {
        vectors = vec![16];
        if features.contains(FeatureAVX) && prefers_256_bit_memory(policy) {
            vectors = vec![32, 16];
        }
    }
    MemCmpPolicy {
        max_loads: if policy.expand_memcmp { 2 } else { 0 },
        equality_sizes: vectors.into_iter().chain([8, 4, 2, 1]).collect(),
        ..MemCmpPolicy::default()
    }
}

/// What may take a pointer to memory it reads or writes as a vector.
const ACCESSES: [GenericOp; 4] = [
    GenericOp::Load,
    GenericOp::Store,
    GenericOp::Call,
    GenericOp::BuiltinCall,
];

/// Expands `llvm.memcpy`, `memmove` and `memset`, with 64-byte accesses where the function also
/// accesses the object with vectors of 512 bits (Python's `x86_memory_intrinsic_rule()`).
///
/// A load of 64 bytes does not get them from two 32-byte stores in the store buffer, it waits until
/// both have retired. LLVM decides by the CPU alone: 64 bytes wherever it prefers 512 bits, never on
/// Skylake. Here a function without such accesses never starts to use ZMM registers for its copies,
/// and one with them gets its 64-byte stores on Skylake too. Not seen are accesses in a caller or
/// callee, and those through a pointer that was itself loaded.
fn x86_memory_intrinsic_rule(
    policy: &X86Policy,
    context: &Context,
    function: &MIFunction,
    layout: &crate::llvm_ir::DataLayout,
) -> RewriteRule<()> {
    let narrow = memory_lowering_policy(policy);
    if !super::vector_policy::zmm_registers(policy)
        || !has_512_bit_vectors(context, function, layout)
    {
        return memory_intrinsic_rule(narrow, true);
    }
    let wide = memory_lowering_policy_of(policy, true);
    let mut classes = pointer_classes(context, function);
    let wide_classes = wide_classes(context, function, layout, &mut classes);
    let classes = std::cell::RefCell::new(classes);
    RewriteRule::new("rewrite_memory_intrinsic", move |cx, call| {
        let found = matchers::call_arguments(cx.context, call)
            .into_iter()
            .any(|argument| {
                is_pointer(cx.context, argument)
                    && wide_classes.contains(&classes.borrow_mut().find(cx.context, argument))
            });
        rewrite_memory_intrinsic(cx, call, if found { &wide } else { &narrow }, true)
    })
    .on_callee_prefixes(&MEMORY_INTRINSICS)
}

/// The classes of the pointers that a load, store or call takes together with a vector of 512 bits or
/// more, or for one.
fn wide_classes(
    context: &Context,
    function: &MIFunction,
    layout: &crate::llvm_ir::DataLayout,
    classes: &mut PointerClasses,
) -> crate::hash::HashSet<Object> {
    let mut found = crate::hash::HashSet::default();
    for &block in function.blocks(context) {
        for &operation in context.block(block).operations() {
            let opcode = context.opcode(operation);
            if !ACCESSES.iter().any(|access| access.id() == opcode) {
                continue;
            }
            let operation = context.operation(operation);
            let values: Vec<_> = operation
                .operands()
                .iter()
                .map(|&operand| matchers::operand_value(context, operand))
                .collect();
            if values
                .iter()
                .chain(operation.results())
                .any(|&value| is_512_bit(context, value, layout))
            {
                for &value in &values {
                    if is_pointer(context, value) {
                        found.insert(classes.find(context, value));
                    }
                }
            }
        }
    }
    found
}

/// Whether a value of `function` is a fixed vector of 512 bits or more. The
/// `min-legal-vector-width` attribute does not say: without it LLVM assumes 512, and inlining keeps
/// it when the vectors are gone.
fn has_512_bit_vectors(
    context: &Context,
    function: &MIFunction,
    layout: &crate::llvm_ir::DataLayout,
) -> bool {
    function.blocks(context).iter().any(|&block| {
        let block = context.block(block);
        let results = block
            .operations()
            .iter()
            .flat_map(|&operation| context.operation(operation).results());
        block
            .arguments()
            .iter()
            .chain(results)
            .any(|&value| is_512_bit(context, value, layout))
    })
}

fn is_512_bit(
    context: &Context,
    value: crate::ir::ValueId,
    layout: &crate::llvm_ir::DataLayout,
) -> bool {
    // Most values are no vectors, and a type is text here.
    let Type::Llvm(text) = context.value(value).ty.unconstrained() else {
        return false;
    };
    if !text.starts_with('<') {
        return false;
    }
    let ty = matchers::value_type(context, value);
    matches!(
        ty,
        LlvmType::Vector {
            scalable: false,
            ..
        }
    ) && ty.to_llvm().is_some_and(|llvm| {
        layout
            .size_in_bits(&llvm.types, llvm.get())
            .is_ok_and(|bits| bits >= 512)
    })
}

/// As LLVM's `getOptimalMemOpType()` without its 64-byte vectors: 32-byte ones with AVX unless the CPU
/// prefers 128-bit ones, 16-byte ones with SSE2, at any alignment unless unaligned accesses of that
/// width are slow.
pub fn memory_lowering_policy(policy: &X86Policy) -> MemoryLoweringPolicy {
    memory_lowering_policy_of(policy, false)
}

/// [`memory_lowering_policy`]; `wide` offers 64-byte vectors first, for the memory that
/// [`x86_memory_intrinsic_rule`] finds accessed that way.
fn memory_lowering_policy_of(policy: &X86Policy, wide: bool) -> MemoryLoweringPolicy {
    let features = &policy.features;
    let mut accesses = scalar_accesses();
    if features.contains(FeatureSSE1) && features.contains(FeatureSSE2) {
        let alignment = if features.contains(TuningSlowUAMem16) {
            16
        } else {
            1
        };
        // A memset splats its byte: with SSSE3 one `pshufb` (`vpbroadcastb` with AVX2), as
        // byte lanes. With SSE2 alone the byte would take a shift per lane, the dword one
        // `pshufd`.
        let element: u64 = if features.contains(FeatureSSSE3) {
            8
        } else {
            32
        };
        let mut widths = vec![16u64];
        if features.contains(FeatureAVX)
            && (prefers_256_bit_memory(policy) || features.contains(TuningAllowLight256Bit))
        {
            widths.insert(0, 32);
        }
        let slow32 = features.contains(TuningSlowUAMem32);
        let access = |width: u64, lane: u64, minimum_alignment| MemOpAccess {
            ty: LlvmType::Vector {
                count: width * 8 / lane,
                scalable: false,
                element: Box::new(LlvmType::Integer(lane as u32)),
            },
            minimum_alignment,
        };
        // Byte lanes in a ZMM register are AVX512BW's.
        let lane = if features.contains(FeatureBWI) {
            element
        } else {
            32
        };
        let zmm = wide.then(|| access(64, lane, alignment));
        let vectors = widths.into_iter().map(|width| {
            let minimum = if width == 32 && slow32 { 32 } else { 1 };
            access(width, element, alignment.max(minimum))
        });
        accesses = zmm.into_iter().chain(vectors).chain(accesses).collect();
    }
    MemoryLoweringPolicy {
        // The store budgets decide alone, as LLVM has no byte limit: with 64-byte accesses they
        // cover a 512-byte copy and a 1024-byte set, which this limit admits.
        max_bytes: 1024,
        accesses,
        max_copy_stores: policy.memory_inline_max_stores,
        max_set_stores: policy.memset_inline_max_stores,
        allow_overlap: true,
        disambiguation: Some(policy.disambiguation),
    }
}

/// Whether EVEX byte and word masked moves are available in XMM and YMM registers.
pub fn has_narrow_masked_moves(features: &Features) -> bool {
    [FeatureAVX512, FeatureBWI, FeatureVLX]
        .iter()
        .all(|&feature| features.contains(feature))
}

/// `vmaskmovps`/`vmaskmovpd` with AVX, `vpmaskmovd`/`vpmaskmovq` with AVX2, for whole XMM or YMM
/// registers of 32- or 64-bit integer or floating-point lanes, as `X86TTIImpl::isLegalMaskedLoad`
/// allows them without AVX-512. Vector legalization splits a wider vector of a power of two of
/// such registers into them, and a 256-bit vector into two halves where its graph keeps to XMM
/// registers. AVX-512BW and VL also keep byte and word accesses.
///
/// An odd number of lanes is asked for again widened to the next power of two, the added lanes
/// masked off, as LLVM widens them. A variable mask takes that wherever the widened access is
/// legal, as each of its lanes would need a branch. A constant mask takes it only with AVX-512,
/// which masks with a k register made by one `kmov` of an immediate, and only where some 128-bit
/// chunk holds two active lanes or more: otherwise each masked piece reads a single lane, which a
/// scalar load does with less. Without AVX-512 a constant mask keeps its scalar accesses, a vector
/// mask constant costing more than they do. Nor does a constant mask whose active lanes complete a
/// byte tiling that the loaded-bytes combine of vector legalization reads as one plain load
/// (`byte_tiling`, up to `COMBINED_LOAD_BYTES`).
fn legal_masked_load_store(features: &Features, access: &MaskedAccess) -> bool {
    if !features.contains(FeatureAVX) {
        return false;
    }
    let LlvmType::Vector { count, element, .. } = &access.ty else {
        return false;
    };
    if access.widened
        && let Some(mask) = &access.mask
    {
        if !(features.contains(FeatureAVX512) && features.contains(FeatureVLX)) {
            return false;
        }
        if (1..=COMBINED_LOAD_BYTES).contains(&access.byte_tiling) {
            return false;
        }
        let bits = match **element {
            LlvmType::Integer(bits) => bits as usize,
            LlvmType::Float => 32,
            _ => 64,
        };
        if mask
            .chunks((128 / bits).max(1))
            .all(|chunk| chunk.iter().filter(|&&active| active).count() < 2)
        {
            return false;
        }
    }
    if let LlvmType::Integer(bits @ (8 | 16)) = **element {
        let size = u64::from(bits) * count;
        return has_narrow_masked_moves(features) && size >= 64 && size & (size - 1) == 0;
    }
    let bits = match **element {
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        LlvmType::Integer(bits) if bits == 32 || bits == 64 => u64::from(bits),
        _ => return false,
    };
    let size = bits * count;
    size >= 128 && size & (size - 1) == 0
}

/// Qword-index scatters. Every piece is selectable even after splitting.
fn legal_scatter(features: &Features, ty: &LlvmType) -> bool {
    // The shared opmask copy/spill support uses KMOVQ (AVX-512BW).
    if !(features.contains(FeatureAVX512)
        && features.contains(FeatureBWI)
        && features.contains(FeatureVLX))
        || features.contains(TuningPreferNoScatter)
    {
        return false;
    }
    let LlvmType::Vector {
        count,
        scalable,
        element,
    } = ty
    else {
        return false;
    };
    if *scalable || *count < 2 || count & (count - 1) != 0 {
        return false;
    }
    matches!(
        **element,
        LlvmType::Float | LlvmType::Double | LlvmType::Pointer { address_space: 0 }
    ) || matches!(**element, LlvmType::Integer(bits) if bits == 32 || bits == 64)
}

/// AVX2's gathers, as LLVM's `isLegalMaskedGather()` keeps them: on a CPU with fast gathers, or
/// AVX-512 for at least a YMM of data, without explicit gather avoidance, for float, double, i32,
/// i64 and pointer lanes, a power of two and more than one. CPUs with AVX-512 still take the AVX2
/// gather forms here.
fn legal_gather(features: &Features, access: &MaskedAccess) -> bool {
    if access.kind != MaskedKind::Gather
        || !features.contains(FeatureAVX2)
        || !(features.contains(TuningFastGather) || features.contains(FeatureAVX512))
        || features.contains(TuningPreferNoGather)
    {
        return false;
    }
    let LlvmType::Vector {
        count,
        scalable,
        element,
    } = &access.ty
    else {
        return false;
    };
    if *scalable || *count < 2 || count & (count - 1) != 0 {
        return false;
    }
    let bits = match **element {
        LlvmType::Pointer { address_space: 0 } => 64,
        LlvmType::Integer(bits) if bits == 32 || bits == 64 => u64::from(bits),
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        _ => return false,
    };
    // These are AVX2 forms even on AVX-512 CPUs. Without fast-gather tuning, sub-XMM data still
    // needs fast-gather tuning. A full XMM keeps table lookups in vector registers instead of
    // extracting every index and repacking every result.
    features.contains(TuningFastGather) || count * bits >= 128
}

/// The masked accesses x86 selects as they are.
pub fn masked_memory_legality(policy: &X86Policy) -> impl Fn(&MaskedAccess) -> bool + use<> {
    let features = policy.features.clone();
    let zen = policy.tune_cpu.starts_with("znver");
    move |access| match access.kind {
        MaskedKind::Load | MaskedKind::Store => legal_masked_load_store(&features, access),
        // On Zen, native scatters cost more than lane extracts and stores in hot loops.
        MaskedKind::Scatter => !zen && legal_scatter(&features, &access.ty),
        MaskedKind::Gather => legal_gather(&features, access),
    }
}

/// Expand memory intrinsics, then masked accesses, after tail returns, taking the AVX masked moves
/// and the AVX-512 gathers as `llvm.masked.*` (`x86/maskmov_intrinsics.rs`,
/// `x86/gather_intrinsics.rs`), the masked AVX-512 conversions to their canonical form
/// (`x86/masked_conversions.rs`) and the AVX2 gather intrinsics as `g.gather`
/// (`x86/gather_intrinsics.rs`) and gathering the bytes of wide masked byte loads through ZMM
/// pieces first where the CPU can (`x86/masked_byte_gather.rs`); then rewrite `lddqu`, constant
/// PMADDUBSW and lane-independent ZMM intrinsics.
pub fn x86_rewrite_memory_calls(module: &mut Module, function: usize) -> Result<bool, String> {
    let policy = X86Policy::of_function(&module.functions[function])?;
    let layout = module_layout(&module.target, module.data.as_ref());
    let memory = rewrites_of(vec![x86_memory_intrinsic_rule(
        &policy,
        &module.contexts[function],
        &module.functions[function],
        &layout,
    )]);
    let legal: std::rc::Rc<crate::isel::masked_memory::MaskedMemoryLegality> =
        std::rc::Rc::new(masked_memory_legality(&policy));
    let refused = std::rc::Rc::new(std::cell::RefCell::new(None));
    let intrinsics = rewrites_of(vec![
        super::maskmov_intrinsics::maskmov_intrinsic_rule(policy.clone()),
        super::gather_intrinsics::avx512_gather_intrinsic_rule(policy.clone()),
        super::masked_conversions::masked_conversion_rule(policy.clone()),
        super::masked_conversions::classify_rule(policy.clone()),
        super::masked_conversions::narrow_masked_bfloat_rule(),
        super::generic_intrinsics::generic_intrinsic_rule(policy.clone()),
        super::lower_generic::rule_expand_is_fpclass_f80(),
    ]);
    let mut masked_rules = vec![
        super::gather_intrinsics::gather_intrinsic_rule(policy.clone(), refused.clone()),
        super::masked_byte_gather::masked_byte_gather_rule(policy.clone()),
    ];
    masked_rules.extend(masked_memory_rules(legal));
    let masked = rewrites_of(masked_rules);
    let unaligned = rewrites_of(vec![
        unaligned_load_rule(&policy, refused.clone()),
        super::pmaddubsw::pmaddubsw_rule(policy.features.clone(), refused.clone()),
        super::wide_intrinsics::split_wide_intrinsic_rule(policy.clone(), refused.clone()),
    ]);
    let changed = rewrite_families(module, function, &[memory, intrinsics, masked, unaligned])?;
    match refused.take() {
        Some(message) => Err(message),
        None => Ok(changed),
    }
}

/// `lddqu` by intrinsic: the feature LLVM selects it with, by its name.
const UNALIGNED_LOADS: [(&str, Feature, &str); 2] = [
    ("llvm.x86.sse3.ldu.dq", FeatureSSE3, "sse3"),
    ("llvm.x86.avx.ldu.dq.256", FeatureAVX, "avx"),
];

/// `llvm.x86.sse3.ldu.dq(p)` and `llvm.x86.avx.ldu.dq.256(p)`, which clang's `_mm_lddqu_si128`
/// and `_mm256_lddqu_si256` call, become an unaligned load of 16 or 32 bytes at `p`, at the
/// call's state, before vector legalization (Python's `unaligned_load_rule()`). A target
/// intrinsic stays whole and needs a legal type, so a graph without YMM pieces could not take the
/// 256-bit one; the load splits like any other. LLVM selects them with SSE3 and AVX, and so does
/// this: without the feature the rule leaves its message in `refused`.
fn unaligned_load_rule(
    policy: &X86Policy,
    refused: std::rc::Rc<std::cell::RefCell<Option<String>>>,
) -> crate::isel::rewrite::RewriteRule<()> {
    let features = policy.features.clone();
    let names: Vec<&str> = UNALIGNED_LOADS.iter().map(|(name, ..)| *name).collect();
    crate::isel::rewrite::RewriteRule::new("lddqu as an unaligned load", move |cx, call| {
        let name = cx.callee_name(call).unwrap_or_default();
        let (_, feature, spelling) = UNALIGNED_LOADS
            .iter()
            .find(|(n, ..)| *n == name)
            .expect("an lddqu intrinsic");
        if !features.contains(*feature) {
            refused
                .borrow_mut()
                .get_or_insert_with(|| format!("{name} requires the {spelling} target feature"));
            return false;
        }
        let pointer = cx.call_arguments(call)[0];
        let result = crate::isel::rewrite::matchers::result_value(cx.context, call);
        let ty = cx.value_type(result);
        let block = cx.context.operation(call).block.expect("a placed call");
        let state = crate::mir::state::input_state(cx.context, call);
        let [loaded, new] = crate::isel::generic_build::build_values(
            cx.context,
            block,
            crate::mir::GenericOp::Load,
            [
                crate::isel::generic_build::ResultType::result_type(&ty),
                crate::mir::Type::State,
            ],
            &[pointer, state],
            crate::mir::generic::Load {
                align: 1,
                ..crate::mir::generic::Load::new()
            },
        )[..] else {
            unreachable!("a load's value and state")
        };
        cx.context.replace_uses_with(result, Some(loaded));
        let old = crate::mir::state::state_result(cx.context, call);
        cx.context.replace_uses_with(old, Some(new));
        cx.context.invalidate_operation(call);
        true
    })
    .on_callees(&names)
}

/// Rewrite math intrinsics while their types are whole, then `fp128` arithmetic into libcalls (`isel/quad.rs`), scalar libcalls, then memcmp, before
/// duplicating tail returns.
pub fn x86_rewrite_libcalls(module: &mut Module, function: usize) -> Result<bool, String> {
    let policy = X86Policy::of_function(&module.functions[function])?;
    let sqrt = rewrites_of(vec![partial_libcall_rule(x86_fast_sqrt)]);
    let memcmp = rewrites_of(memcmp_rules(memcmp_policy(&policy)));
    let math = rewrites_of(crate::isel::math_intrinsics::math_intrinsic_rules(
        !policy.long_powi_products,
    ));
    let mut changed = rewrite_families(module, function, &[math])?;
    changed |= with_context(module, function, |cx| {
        crate::isel::quad::lower_fp128(cx, "f128")
    })?;
    Ok(rewrite_families(module, function, &[sqrt, memcmp])? || changed)
}
