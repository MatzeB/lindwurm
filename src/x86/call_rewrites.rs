//! Choose and run generic call rewrites at the x86 preparation boundaries (Python's
//! `x86/isel/call_rewrites.py`).
//!
//! Libcalls and memory comparisons run before tail-return duplication, which must see both their
//! remaining cold calls and unexpanded tail memory intrinsics. Each stage runs its families in
//! order, each with its own call snapshot and registry, sharing one context and so one
//! block-name allocator.
use crate::isel::lower_memops::{MemOpAccess, MemoryLoweringPolicy, memory_intrinsic_rule, scalar_accesses};
use crate::isel::memcmp::{MemCmpPolicy, memcmp_rules};
use crate::isel::partial_libcalls::partial_libcall_rule;
use crate::isel::rewrite::{RewriteContext, Rewrites, rewrite_calls, rewrites_of};
use super::features::{
    FeatureAVX, FeatureSSE1, FeatureSSE2, FeatureSSSE3, TuningAllowLight256Bit, TuningPrefer128Bit,
    TuningSlowUAMem16,
};
use super::policy::X86Policy;
use crate::mir::{LlvmType, Module};

/// Whether `sqrtss`/`sqrtsd` compute the square root of the type: SSE2, always present on
/// x86-64 (`X86TTIImpl::haveFastSqrt`).
pub fn x86_fast_sqrt(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Float | LlvmType::Double)
}

fn rewrite_families(
    module: &mut Module,
    function: usize,
    families: &[Rewrites<()>],
) -> Result<bool, String> {
    let Module {
        context,
        functions,
        data,
        target,
        ..
    } = module;
    let layout = {
        let target = crate::llvm_parse::parse_data_layout(&target.data_layout).unwrap_or_default();
        match data.as_ref() {
            Some(data) => crate::llvm_ir::DataLayout::for_module_with_default(data, &target),
            None => target,
        }
    };
    let mut cx = RewriteContext::new(context, &functions[function], data, ()).with_layout(layout);
    let mut changed = false;
    for rewrites in families {
        changed |= rewrite_calls(rewrites, &mut cx)?;
    }
    Ok(changed)
}

/// At most two load pairs (`MaxLoadsPerMemcmp`, also with `optsize`), none with `minsize`.
/// Equality compares 32-byte vectors with AVX and 16 with SSE2 unless the CPU prefers narrower
/// ones; three-way results integers only, as vectors do not order bytes (LLVM's PR33329).
pub fn memcmp_policy(policy: &X86Policy) -> MemCmpPolicy {
    let features = &policy.features;
    let mut vectors: Vec<u64> = Vec::new();
    if features.contains(FeatureSSE2) {
        vectors = vec![16];
        if features.contains(FeatureAVX) && !features.contains(TuningPrefer128Bit) {
            vectors = vec![32, 16];
        }
    }
    MemCmpPolicy {
        max_loads: if policy.expand_memcmp { 2 } else { 0 },
        equality_sizes: vectors.into_iter().chain([8, 4, 2, 1]).collect(),
        ..MemCmpPolicy::default()
    }
}

/// As LLVM's `getOptimalMemOpType()`: 32-byte vectors with AVX unless the CPU prefers 128-bit
/// ones, 16-byte vectors with SSE2, at any alignment unless unaligned 16-byte accesses are slow.
pub fn memory_lowering_policy(policy: &X86Policy) -> MemoryLoweringPolicy {
    let features = &policy.features;
    let mut accesses = scalar_accesses();
    if features.contains(FeatureSSE1) && features.contains(FeatureSSE2) {
        let alignment = if features.contains(TuningSlowUAMem16) { 16 } else { 1 };
        // A memset splats its byte: with SSSE3 one `pshufb` (`vpbroadcastb` with AVX2), as
        // byte lanes. With SSE2 alone the byte would take a shift per lane, the dword one
        // `pshufd`.
        let element: u64 = if features.contains(FeatureSSSE3) { 8 } else { 32 };
        let mut widths = vec![16u64];
        if features.contains(FeatureAVX)
            && (!features.contains(TuningPrefer128Bit) || features.contains(TuningAllowLight256Bit))
        {
            widths.insert(0, 32);
        }
        let vectors = widths.into_iter().map(|width| MemOpAccess {
            ty: LlvmType::Vector {
                count: width * 8 / element,
                scalable: false,
                element: Box::new(LlvmType::Integer(element as u32)),
            },
            minimum_alignment: alignment,
        });
        accesses = vectors.chain(accesses).collect();
    }
    let small = policy.optimize_for_size;
    MemoryLoweringPolicy {
        max_bytes: 512,
        accesses,
        max_copy_stores: if small { 4 } else { 8 },
        max_set_stores: if small { 8 } else { 16 },
        allow_overlap: true,
    }
}

/// Expand memory intrinsics (masked accesses follow, when ported), after tail returns.
pub fn x86_rewrite_memory_calls(module: &mut Module, function: usize) -> Result<bool, String> {
    let policy = X86Policy::from_attributes(module.functions[function].attributes.as_deref())?;
    let memory = rewrites_of(vec![memory_intrinsic_rule(memory_lowering_policy(&policy), true)]);
    rewrite_families(module, function, &[memory])
}

/// Rewrite scalar libcalls, then memcmp, before duplicating tail returns.
pub fn x86_rewrite_libcalls(module: &mut Module, function: usize) -> Result<bool, String> {
    let policy = X86Policy::from_attributes(module.functions[function].attributes.as_deref())?;
    let sqrt = rewrites_of(vec![partial_libcall_rule(x86_fast_sqrt)]);
    let memcmp = rewrites_of(memcmp_rules(memcmp_policy(&policy)));
    rewrite_families(module, function, &[sqrt, memcmp])
}
