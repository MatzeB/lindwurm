//! Choose and run generic call rewrites at the x86 preparation boundaries (Python's
//! `x86/isel/call_rewrites.py`).
//!
//! Libcalls and memory comparisons run before tail-return duplication, which must see both their
//! remaining cold calls and unexpanded tail memory intrinsics. Each stage runs its families in
//! order, each with its own call snapshot and registry, sharing one context and so one
//! block-name allocator.
use crate::isel::partial_libcalls::partial_libcall_rule;
use crate::isel::rewrite::{RewriteContext, Rewrites, rewrite_calls, rewrites_of};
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
        ..
    } = module;
    let mut cx = RewriteContext::new(context, &functions[function], data, ());
    let mut changed = false;
    for rewrites in families {
        changed |= rewrite_calls(rewrites, &mut cx)?;
    }
    Ok(changed)
}

/// Rewrite scalar libcalls, then (when ported) memcmp, before duplicating tail returns.
pub fn x86_rewrite_libcalls(module: &mut Module, function: usize) -> Result<bool, String> {
    let sqrt = rewrites_of(vec![partial_libcall_rule(x86_fast_sqrt)]);
    rewrite_families(module, function, &[sqrt])
}
