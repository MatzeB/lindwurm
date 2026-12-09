//! Transformation passes over module-owned LLVM values and operand handles.
mod dce;
mod linked_congruent_ivs;
mod linked_exit_conditions;
mod linked_exit_values;
mod linked_gep;
mod python_names;
pub mod returns_twice;
pub mod stack_protector;
pub mod strength_reduction;
pub use python_names::{snapshot_values, uniquify_new_names};
mod linked_increment_placement;
mod linked_lcssa;
mod linked_loop_simplify;
mod linked_lsr_solution;
mod linked_maximum_bounds;
mod linked_phi_cleanup;
mod linked_phi_edges;
mod linked_recurrence;
mod linked_shadow_iv;
mod linked_unreachable_uses;
mod loop_analysis;
mod lsr_debug;
pub mod lsr_expand;
/// Whole-module verification between the steps of an LLVM pass pipeline: the same choice as for
/// MIR (on in debug builds, off in release builds unless `LLPARSE_VERIFY=1`). The module is
/// verified once when it is loaded.
///
/// Within a pass that changes one function, such as strength reduction (`FunctionScope`), the
/// steps verify only that function: whole-module verification after each step of each loop costs
/// loops x module size. The scope's end verifies the whole module once.
pub(crate) fn verify_between_passes(module: &Module) -> Result<(), crate::llvm_ir::IrError> {
    if !crate::driver::verify_between_passes() {
        return Ok(());
    }
    match VERIFY_SCOPE.with(std::cell::Cell::get) {
        Some(function) if module.function(function).is_ok() => module.verify_function(function),
        _ => module.verify(),
    }
}

/// Whole-module verification, also inside a `FunctionScope`.
pub(crate) fn verify_module_between_passes(module: &Module) -> Result<(), crate::llvm_ir::IrError> {
    if crate::driver::verify_between_passes() {
        module.verify()
    } else {
        Ok(())
    }
}

thread_local! {
    static VERIFY_SCOPE: std::cell::Cell<Option<FunctionId>> = const { std::cell::Cell::new(None) };
}

/// While alive, `verify_between_passes` verifies only `function`.
pub(crate) struct FunctionScope(Option<FunctionId>);

impl FunctionScope {
    pub(crate) fn new(function: FunctionId) -> Self {
        Self(VERIFY_SCOPE.with(|scope| scope.replace(Some(function))))
    }
}

impl Drop for FunctionScope {
    fn drop(&mut self) {
        VERIFY_SCOPE.with(|scope| scope.set(self.0));
    }
}

use crate::llvm_ir::{Alignment, DataLayout, FunctionId, ManglingMode, Module, PointerLayout};
pub use dce::{eliminate_dead_code, eliminate_dead_code_in_module};
pub use linked_congruent_ivs::{CongruentIvError, CongruentIvReport, replace_congruent_ivs};
pub use linked_exit_conditions::{
    ExitConditionPreparation, ExitPreparationError, prepare_lsr_exit_conditions,
};
pub use linked_exit_values::{ExitValueError, ExitValueReport, rewrite_lsr_exit_values};
pub use linked_gep::lower_scalar_geps as prepare_scalar_geps_with_layout;
pub use linked_gep::{GepPreparationError, lower_scalar_geps, lower_scalar_geps_in_module};
pub use linked_increment_placement::{
    IncrementPlacementError, IncrementPlacementReport, place_lsr_increments,
};
pub use linked_lcssa::form_lcssa;
pub use linked_loop_simplify::simplify_loop;
pub use linked_lsr_solution::{
    LsrSolutionError, LsrSolutionReport, SolutionOutcome, apply_lsr_solution_in_loop,
};
pub use linked_maximum_bounds::{MaximumBoundRewrite, simplify_lsr_maximum_bounds};
pub use linked_phi_cleanup::remove_trivial_phis;
pub use linked_phi_edges::{prepare_lsr_phi_edges, prepare_lsr_phi_edges_reading};
pub use linked_recurrence::{AffineRecurrence, analyze_affine_recurrences};
pub use linked_shadow_iv::{
    ShadowInduction, ShadowInductionError, reduce_shadow_induction_in_loop,
};
pub use linked_unreachable_uses::poison_unreachable_counter_uses;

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
    Solution(LsrSolutionError),
    ExitPreparation(ExitPreparationError),
    ShadowInduction(ShadowInductionError),
    ExitValues(ExitValueError),
    CongruentIvs(CongruentIvError),
    IncrementPlacement(IncrementPlacementError),
    /// The function is no longer IR LLVM accepts (`llvm_ir::verify`).
    InvalidIr(String),
}
impl From<IncrementPlacementError> for StrengthReduceError {
    fn from(error: IncrementPlacementError) -> Self {
        Self::IncrementPlacement(error)
    }
}
impl From<GepPreparationError> for StrengthReduceError {
    fn from(error: GepPreparationError) -> Self {
        Self::Pipeline(error)
    }
}
impl From<crate::llvm_ir::IrError> for StrengthReduceError {
    fn from(error: crate::llvm_ir::IrError) -> Self {
        Self::Pipeline(error.into())
    }
}
impl From<LsrSolutionError> for StrengthReduceError {
    fn from(error: LsrSolutionError) -> Self {
        Self::Solution(error)
    }
}
impl From<CongruentIvError> for StrengthReduceError {
    fn from(error: CongruentIvError) -> Self {
        Self::CongruentIvs(error)
    }
}
impl From<ExitValueError> for StrengthReduceError {
    fn from(error: ExitValueError) -> Self {
        Self::ExitValues(error)
    }
}
impl From<ShadowInductionError> for StrengthReduceError {
    fn from(error: ShadowInductionError) -> Self {
        Self::ShadowInduction(error)
    }
}
impl From<ExitPreparationError> for StrengthReduceError {
    fn from(error: ExitPreparationError) -> Self {
        Self::ExitPreparation(error)
    }
}
impl std::fmt::Display for StrengthReduceError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Pipeline(error) => error.fmt(f),
            Self::Solution(error) => error.fmt(f),
            Self::ExitPreparation(error) => error.fmt(f),
            Self::ShadowInduction(error) => error.fmt(f),
            Self::ExitValues(error) => error.fmt(f),
            Self::CongruentIvs(error) => error.fmt(f),
            Self::IncrementPlacement(error) => error.fmt(f),
            Self::InvalidIr(message) => f.write_str(message),
        }
    }
}
impl std::error::Error for StrengthReduceError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(match self {
            Self::Pipeline(error) => error,
            Self::Solution(error) => error,
            Self::ExitPreparation(error) => error,
            Self::ShadowInduction(error) => error,
            Self::ExitValues(error) => error,
            Self::CongruentIvs(error) => error,
            Self::IncrementPlacement(error) => error,
            Self::InvalidIr(_) => return None,
        })
    }
}

/// Run the native pipeline, including general formula selection/application,
/// with the module layout or the x86 default. Costs are provisional. Reports
/// every considered innermost loop, including unsupported preparation and
/// selection limits. See [`strength_reduction::strength_reduce`].
pub fn x86_strength_reduce(
    module: &mut Module,
    function: FunctionId,
) -> Result<bool, StrengthReduceError> {
    module
        .function(function)
        .map_err(|e| StrengthReduceError::Pipeline(e.into()))?;
    let layout = DataLayout::for_module_with_default(module, x86_default_data_layout());
    x86_strength_reduce_with_layout(module, function, &layout)
}

/// Run the migrated native stages with an explicit target layout.
pub fn x86_strength_reduce_with_layout(
    module: &mut Module,
    function: FunctionId,
    layout: &DataLayout,
) -> Result<bool, StrengthReduceError> {
    // Python's strength reduction takes its loops from `function_loops`, in its order.
    let _loops = crate::llvm_ir::CycleLoops::enable();
    // As in Python, narrow index arithmetic must not carry into the upper
    // pointer bits: leave such functions to the layout-aware MIR GEP rewrite.
    for space in [0, 256, 257, 258] {
        if layout.index_size_bits(space).is_ok_and(|bits| bits != 64) {
            return Ok(false);
        }
    }
    let changed = strength_reduction::strength_reduce(
        module,
        function,
        layout,
        &crate::llvm_analysis::lsr_policy::X86StrengthReductionPolicy::default(),
        crate::llvm_analysis::lsr_selection::SelectionOptions::default(),
    )?;
    if changed {
        // The transfer reads blocks in order and would take an instruction among the phis
        // without complaint.
        crate::llvm_ir::verify::verify_function(module, function)
            .map_err(StrengthReduceError::InvalidIr)?;
    }
    Ok(changed)
}
