//! Transformation passes over module-owned LLVM values and operand handles.
mod dce;
mod linked_countdown;
mod linked_gep;
mod linked_lcssa;
mod linked_loop_simplify;
mod linked_lsr_solution;
mod linked_phi_cleanup;
mod linked_pipeline;
mod linked_recurrence;
mod linked_scaled_address;
pub mod lsr_expand;
use crate::llvm_ir::{Alignment, DataLayout, FunctionId, ManglingMode, Module, PointerLayout};
pub use dce::{eliminate_dead_code, eliminate_dead_code_in_module};
pub use linked_countdown::{reduce_simple_countdown, reduce_simple_countdown_in_loop};
pub use linked_gep::lower_scalar_geps as prepare_scalar_geps_with_layout;
pub use linked_gep::{GepPreparationError, lower_scalar_geps, lower_scalar_geps_in_module};
pub use linked_lcssa::form_lcssa;
pub use linked_loop_simplify::simplify_loop;
pub use linked_lsr_solution::{
    LsrSolutionError, LsrSolutionReport, SolutionOutcome, apply_lsr_solution_in_loop,
};
pub use linked_phi_cleanup::remove_trivial_phis;
pub use linked_pipeline::{LoopStageOutcome, LoopStageReport, LsrPipelineReport, run_lsr_stages};
pub use linked_recurrence::{AffineRecurrence, analyze_affine_recurrences};
pub use linked_scaled_address::{reduce_scaled_address_in_loop, reduce_scaled_address_loop};

/// Shared x86 target defaults, built from validated semantic properties.
pub fn x86_default_data_layout() -> &'static DataLayout {
    static DEFAULT: std::sync::OnceLock<DataLayout> = std::sync::OnceLock::new();
    DEFAULT.get_or_init(|| {
        let mut layout = DataLayout::default();
        layout.set_mangling_mode(Some(ManglingMode::Elf));
        for (space, bits) in [(270, 32), (271, 32), (272, 64)] {
            layout
                .set_pointer_layout(
                    space,
                    PointerLayout {
                        bits,
                        alignment: Alignment::new(bits / 8, bits / 8),
                        index_bits: bits,
                    },
                )
                .expect("valid x86 pointer layout");
        }
        layout
            .set_integer_alignment(64, Alignment::new(8, 8))
            .expect("valid x86 i64 alignment");
        layout
            .set_integer_alignment(128, Alignment::new(16, 16))
            .expect("valid x86 i128 alignment");
        layout
            .set_float_alignment(80, Alignment::new(16, 16))
            .expect("valid x86 f80 alignment");
        layout
            .set_native_integer_widths(&[8, 16, 32, 64])
            .expect("valid x86 native widths");
        layout
            .set_stack_alignment(Some(16))
            .expect("valid x86 stack alignment");
        layout
    })
}

/// Errors from the native strength-reduction driver, retaining typed causes.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum StrengthReduceError {
    Pipeline(GepPreparationError),
}
impl std::fmt::Display for StrengthReduceError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Pipeline(error) => error.fmt(f),
        }
    }
}
impl std::error::Error for StrengthReduceError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(match self {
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
    let layout = DataLayout::for_module_with_default(module, x86_default_data_layout());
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
