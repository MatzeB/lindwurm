//! `legalize_x86_vectors` (Python's `x86/isel/vector_legalize.py`), as far as it is ported:
//! vector masks as integer lanes.
use super::policy::X86Policy;
use super::vector_masks::X86MaskTarget;
use crate::isel::rewrite::{RewriteContext, module_layout};
use crate::isel::vector_masks::lower_vector_masks;
use crate::mir::Module;
use std::collections::HashSet;

pub fn legalize_x86_vectors(module: &mut Module, function: usize) -> Result<bool, String> {
    let Module { context, functions, data, target, .. } = module;
    let policy = X86Policy::for_function_parts(functions, function, target, data.as_ref())?;
    let layout = module_layout(target, data.as_ref());
    let mut cx = RewriteContext::new(context, &functions[function], data, ()).with_layout(layout);
    let target = X86MaskTarget { features: policy.features.clone() };
    Ok(lower_vector_masks(&mut cx, &target, &HashSet::new()))
}
