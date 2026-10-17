//! Transformation passes over module-owned LLVM values and operand handles.
//! Legacy source-retaining passes are isolated under [`syntax`] for comparison.
mod dce;
mod linked_countdown;
mod linked_gep;
mod linked_lcssa;
mod linked_loop_simplify;
mod linked_phi_cleanup;
mod linked_pipeline;
mod linked_recurrence;
mod linked_scaled_address;
pub mod syntax;
use crate::llvm_ir::{DataLayout, FunctionId, LayoutError, Module};
pub use dce::{eliminate_dead_code, eliminate_dead_code_in_module};
pub use linked_countdown::{reduce_simple_countdown, reduce_simple_countdown_in_loop};
pub use linked_gep::lower_scalar_geps as prepare_scalar_geps_with_layout;
pub use linked_gep::{GepPreparationError, lower_scalar_geps, lower_scalar_geps_in_module};
pub use linked_lcssa::form_lcssa;
pub use linked_loop_simplify::simplify_loop;
pub use linked_phi_cleanup::remove_trivial_phis;
pub use linked_pipeline::{LoopStageOutcome, LoopStageReport, LsrPipelineReport, run_lsr_stages};
pub use linked_recurrence::{AffineRecurrence, analyze_affine_recurrences};
pub use linked_scaled_address::{reduce_scaled_address_in_loop, reduce_scaled_address_loop};

pub const X86_DEFAULT_DATA_LAYOUT: &str =
    "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128";

/// Errors from the native strength-reduction driver, retaining typed causes.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum StrengthReduceError {
    Layout(LayoutError),
    Pipeline(GepPreparationError),
}
impl std::fmt::Display for StrengthReduceError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Layout(error) => error.fmt(f),
            Self::Pipeline(error) => error.fmt(f),
        }
    }
}
impl std::error::Error for StrengthReduceError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(match self {
            Self::Layout(error) => error,
            Self::Pipeline(error) => error,
        })
    }
}

/// Run the migrated native stages with the module layout or the x86 default.
/// Reports every considered innermost loop, including prepared-only/unsupported
/// stages. This is not yet the general Python x86 formula/cost solver. Earlier
/// successful edits survive a later reported decline; see [`run_lsr_stages`].
pub fn x86_strength_reduce(
    module: &mut Module,
    function: FunctionId,
) -> Result<LsrPipelineReport, StrengthReduceError> {
    module
        .function(function)
        .map_err(|e| StrengthReduceError::Pipeline(e.into()))?;
    let layout = DataLayout::for_module_with_default(module, X86_DEFAULT_DATA_LAYOUT)
        .map_err(StrengthReduceError::Layout)?;
    x86_strength_reduce_with_layout(module, function, &layout)
        .map_err(StrengthReduceError::Pipeline)
}

/// Run the migrated native stages with an explicit target layout.
pub fn x86_strength_reduce_with_layout(
    module: &mut Module,
    function: FunctionId,
    layout: &DataLayout,
) -> Result<LsrPipelineReport, GepPreparationError> {
    run_lsr_stages(module, function, layout)
}
