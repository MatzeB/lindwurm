//! Orchestration of the migrated LSR stages over innermost natural loops.
use super::{
    CongruentIvReport, ExitConditionPreparation, ExitValueReport, GepPreparationError,
    IncrementPlacementReport, LsrSolutionReport, ShadowInduction, SolutionOutcome,
    StrengthReduceError, form_direct_lcssa, linked_lsr_solution::materialize_lsr_solution_in_loop,
    lower_scalar_geps, place_lsr_increments, prepare_lsr_exit_conditions,
    reduce_scaled_address_in_loop, reduce_shadow_induction_in_loop,
    reduce_simple_countdown_in_loop, remove_trivial_phis, replace_congruent_ivs,
    rewrite_lsr_exit_values, simplify_loop,
};
use crate::llvm_analysis::{lsr_policy::StrengthReductionPolicy, lsr_selection::SelectionOptions};
use crate::llvm_ir::{BlockId, DataLayout, FunctionId, IrError, Module};
use std::collections::HashSet;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LoopStageOutcome {
    Reduced,
    PreparedOnly,
    UnsupportedPreparation,
    UnsupportedLcssa,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LoopStageReport {
    pub header: BlockId,
    pub outcome: LoopStageOutcome,
    pub added_blocks: Vec<BlockId>,
    pub temporary_phis: usize,
    pub removed_phis: usize,
    pub countdown_reduced: bool,
    pub scaled_address_reduced: bool,
    pub shadow_induction: Option<ShadowInduction>,
    pub formula_solution: Option<LsrSolutionReport>,
    pub exit_preparation: Option<ExitConditionPreparation>,
    pub exit_values: Option<ExitValueReport>,
    pub congruent_ivs: Option<CongruentIvReport>,
    pub increment_placement: Option<IncrementPlacementReport>,
}
impl LoopStageReport {
    pub fn changed(&self) -> bool {
        !self.added_blocks.is_empty()
            || self.temporary_phis != 0
            || self.countdown_reduced
            || self.scaled_address_reduced
            || self.shadow_induction.is_some()
            || self.formula_changed()
            || self
                .formula_solution
                .as_ref()
                .is_some_and(|s| !s.prepared_edges.is_empty())
            || self
                .increment_placement
                .as_ref()
                .is_some_and(IncrementPlacementReport::changed)
            || self
                .congruent_ivs
                .as_ref()
                .is_some_and(CongruentIvReport::changed)
            || self
                .exit_values
                .as_ref()
                .is_some_and(ExitValueReport::changed)
            || self
                .exit_preparation
                .as_ref()
                .is_some_and(ExitConditionPreparation::changed)
    }
    fn formula_changed(&self) -> bool {
        self.formula_solution.as_ref().is_some_and(|s| {
            s.poisoned_unreachable_slots != 0
                || s.rewritten_slots != 0
                || s.emitted_instructions != 0
                || s.removed_instructions != 0
        })
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct LsrPipelineReport {
    pub gep_lowered: bool,
    pub loops: Vec<LoopStageReport>,
    /// Final cleanup of enclosing headers affected by inner-loop expansion.
    pub enclosing_congruent_ivs: Vec<(BlockId, CongruentIvReport)>,
    /// DCE after enclosing cleanup, separate from each inner solution's DCE.
    pub enclosing_removed_instructions: usize,
}
impl LsrPipelineReport {
    /// Reports stage edits, including temporary PHI construction/removal.
    pub fn changed(&self) -> bool {
        self.gep_lowered
            || self.loops.iter().any(LoopStageReport::changed)
            || self
                .enclosing_congruent_ivs
                .iter()
                .any(|(_, r)| r.changed())
            || self.enclosing_removed_instructions != 0
    }
}

/// Run the migrated native LSR stages: scalar GEP lowering, then preparation,
/// LCSSA, countdown/scaled-address rewrites and temporary-PHI cleanup for each
/// innermost natural loop. Loop-free functions remain unchanged. All analyses
/// are rebuilt after CFG edits; the header list is an owned handle snapshot.
///
/// Reports unsupported preparation/LCSSA and prepared loops without a migrated
/// reduction. This does not implement the general x86 formula/cost solver.
/// Earlier successful stage edits remain when a later stage declines. Input
/// and completed output undergo verification; decomposition errors propagate.
pub fn run_lsr_stages(
    module: &mut Module,
    function: FunctionId,
    layout: &DataLayout,
) -> Result<LsrPipelineReport, GepPreparationError> {
    run_stages(
        module,
        function,
        layout,
        |module, header| {
            Ok(Reduction {
                countdown: reduce_simple_countdown_in_loop(module, header)?,
                scaled_address: reduce_scaled_address_in_loop(module, header)?,
                shadow: None,
                formula: None,
                exit: None,
                exit_values: None,
                congruent: None,
            })
        },
        |_, _| Ok(()),
    )
}

/// Run preparation, existing counter/address rewrites, general formula
/// selection/application, temporary LCSSA cleanup and DCE. Selection costs are
/// provisional; budget stops and no-solution outcomes remain in the report.
/// Earlier verified stage edits survive a later error. Formula application is
/// transactional, and all analyses are rebuilt after graph mutation. Finally,
/// proven congruent counters in affected enclosing headers are shared; those
/// cleanup counts are reported separately from the innermost stage reports.
pub fn run_lsr_pipeline(
    module: &mut Module,
    function: FunctionId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
    options: SelectionOptions,
) -> Result<LsrPipelineReport, StrengthReduceError> {
    // The steps change only `function`; the driver verifies the whole module after the stage.
    let _scope = crate::llvm_passes::FunctionScope::new(function);
    run_lsr_pipeline_in(module, function, layout, policy, options)
}

fn run_lsr_pipeline_in(
    module: &mut Module,
    function: FunctionId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
    options: SelectionOptions,
) -> Result<LsrPipelineReport, StrengthReduceError> {
    let mut report = run_stages::<StrengthReduceError>(
        module,
        function,
        layout,
        |module, header| {
            let shadow = reduce_shadow_induction_in_loop(module, header, layout, policy)?;
            // Python has no separate countdown or scaled-address rewrite: the
            // general formula solution produces both.
            let (countdown, scaled_address) = (false, false);
            super::python_names::name_new_values(module)?;
            let exit = prepare_lsr_exit_conditions(module, header, layout, policy)?;
            super::python_names::name_new_values(module)?;
            let formula = materialize_lsr_solution_in_loop(
                module,
                header,
                layout,
                policy,
                options,
                Some(&exit),
            )?;
            super::python_names::name_new_values(module)?;
            let congruent = replace_congruent_ivs(module, header, layout)?;
            super::python_names::name_new_values(module)?;
            let exit_values = rewrite_lsr_exit_values(module, header, layout)?;
            Ok(Reduction {
                countdown,
                scaled_address,
                shadow,
                formula: Some(formula),
                exit: Some(exit),
                exit_values: Some(exit_values),
                congruent: Some(congruent),
            })
        },
        |module, entry| {
            // Retired arithmetic users must be gone before they can stop blocking
            // motion. Keep temporary LCSSA handles alive until their own cleanup;
            // place surviving updates only after that cleanup and ordinary DCE.
            if let Some(position) = entry
                .exit_preparation
                .as_ref()
                .and_then(ExitConditionPreparation::increment_position)
            {
                entry.increment_placement =
                    Some(place_lsr_increments(module, entry.header, position)?);
            }
            if entry.removed_phis != 0
                || entry
                    .formula_solution
                    .as_ref()
                    .is_some_and(|s| s.removed_instructions != 0)
                || entry
                    .increment_placement
                    .as_ref()
                    .is_some_and(IncrementPlacementReport::changed)
            {
                // Retired source/LCSSA users or late motion can block reuse
                // during the earlier cleanup. Recheck only current reads now;
                // a successful edit retires an entire redundant counter cycle.
                let (merged, moved) = super::linked_congruent_ivs::reuse_increment_for_current(
                    module,
                    entry.header,
                    layout,
                )?;
                if merged != 0 {
                    let congruent = entry.congruent_ivs.get_or_insert_with(Default::default);
                    congruent.merged_phis += merged;
                    congruent.moved_increments += moved;
                    let function = module.block(entry.header)?.parent;
                    let removed = super::dce::eliminate_dead_lsr_code(module, function)?;
                    if let Some(solution) = &mut entry.formula_solution {
                        solution.removed_instructions += removed;
                    }
                }
            }
            Ok(())
        },
    )?;
    let affected: HashSet<_> = report
        .loops
        .iter()
        .filter(|entry| {
            entry
                .formula_solution
                .as_ref()
                .is_some_and(|s| s.outcome == SolutionOutcome::Applied)
        })
        .map(|entry| entry.header)
        .collect();
    let mut enclosing: Vec<_> = module
        .loop_info(function)?
        .loops()
        .iter()
        .filter(|loop_| {
            affected
                .iter()
                .any(|&h| h != loop_.header() && loop_.contains(h))
        })
        .map(|loop_| (loop_.depth(), loop_.header()))
        .collect();
    // Canonicalize ancestors before their children, so inner initial values
    // see the surviving outer PHIs. The header list owns no analysis borrow.
    enclosing.sort_by_key(|&(depth, _)| depth);
    for (_, header) in enclosing {
        let cleanup = replace_congruent_ivs(module, header, layout)?;
        if cleanup.changed() {
            report.enclosing_congruent_ivs.push((header, cleanup));
        }
    }
    if !report.enclosing_congruent_ivs.is_empty() {
        report.enclosing_removed_instructions =
            super::dce::eliminate_dead_lsr_code(module, function)?;
    }
    crate::llvm_passes::verify_between_passes(module)?;
    Ok(report)
}

struct Reduction {
    countdown: bool,
    scaled_address: bool,
    shadow: Option<ShadowInduction>,
    formula: Option<LsrSolutionReport>,
    exit: Option<ExitConditionPreparation>,
    exit_values: Option<ExitValueReport>,
    congruent: Option<CongruentIvReport>,
}
fn run_stages<E: From<GepPreparationError> + From<IrError>>(
    module: &mut Module,
    function: FunctionId,
    layout: &DataLayout,
    mut reduce: impl FnMut(&mut Module, BlockId) -> Result<Reduction, E>,
    mut finish: impl FnMut(&mut Module, &mut LoopStageReport) -> Result<(), E>,
) -> Result<LsrPipelineReport, E> {
    module.function(function)?;
    crate::llvm_passes::verify_between_passes(module)?;
    let _original = super::lsr_expand::OriginalBlocks::mark(module, function)?;
    let headers = innermost_headers(module, function)?;
    if headers.is_empty() {
        // Python also lowers the GEPs of a function whose only loops are
        // irreducible (no natural loop, but a cycle): there the strength
        // reduction itself finds nothing to reduce.
        return Ok(LsrPipelineReport {
            gep_lowered: has_cycle(module, function)?
                && lower_scalar_geps(module, function, layout)?,
            ..LsrPipelineReport::default()
        });
    }
    let mut report = LsrPipelineReport {
        gep_lowered: lower_scalar_geps(module, function, layout)?,
        loops: Vec::new(),
        ..LsrPipelineReport::default()
    };
    // Python makes its `Namer` after the GEPs are lowered.
    let _naming = super::python_names::Naming::start(module, function)?;
    for header in headers {
        let mut entry = LoopStageReport {
            header,
            outcome: LoopStageOutcome::PreparedOnly,
            added_blocks: Vec::new(),
            temporary_phis: 0,
            removed_phis: 0,
            countdown_reduced: false,
            scaled_address_reduced: false,
            shadow_induction: None,
            formula_solution: None,
            exit_preparation: None,
            exit_values: None,
            congruent_ivs: None,
            increment_placement: None,
        };
        let Some(added) = simplify_loop(module, header)? else {
            entry.outcome = LoopStageOutcome::UnsupportedPreparation;
            report.loops.push(entry);
            continue;
        };
        // Later names are built from these (`{source}.{target}_crit_edge`).
        super::python_names::name_new_values(module)?;
        entry.added_blocks = added;
        let Some(temporary) = form_direct_lcssa(module, header)? else {
            entry.outcome = LoopStageOutcome::UnsupportedLcssa;
            report.loops.push(entry);
            continue;
        };
        super::python_names::name_new_values(module)?;
        entry.temporary_phis = temporary.len();
        let reduction = reduce(module, header)?;
        super::python_names::name_new_values(module)?;
        entry.countdown_reduced = reduction.countdown;
        entry.scaled_address_reduced = reduction.scaled_address;
        entry.shadow_induction = reduction.shadow;
        entry.formula_solution = reduction.formula;
        entry.exit_preparation = reduction.exit;
        entry.exit_values = reduction.exit_values;
        entry.congruent_ivs = reduction.congruent;
        entry.removed_phis = remove_trivial_phis(module, &temporary)?;
        if entry
            .congruent_ivs
            .as_ref()
            .is_some_and(CongruentIvReport::changed)
            || entry.formula_solution.as_ref().is_some_and(|s| {
                s.outcome == SolutionOutcome::Applied || s.poisoned_unreachable_slots != 0
            })
            || entry
                .exit_values
                .as_ref()
                .is_some_and(ExitValueReport::changed)
        {
            let removed = super::dce::eliminate_dead_lsr_code(module, function)?;
            if let Some(solution) = &mut entry.formula_solution {
                solution.removed_instructions = removed;
            }
            if let Some(solution) = &entry.formula_solution
                && !solution.joined_increments.is_empty()
            {
                super::linked_congruent_ivs::sink_joined_increments(
                    module,
                    &solution.joined_increments,
                )?;
            }
        }
        finish(module, &mut entry)?;
        if entry.countdown_reduced
            || entry.scaled_address_reduced
            || entry.shadow_induction.is_some()
            || entry.formula_changed()
            || entry
                .increment_placement
                .as_ref()
                .is_some_and(IncrementPlacementReport::changed)
            || entry
                .congruent_ivs
                .as_ref()
                .is_some_and(CongruentIvReport::changed)
            || entry
                .exit_values
                .as_ref()
                .is_some_and(ExitValueReport::changed)
        {
            entry.outcome = LoopStageOutcome::Reduced;
        }
        report.loops.push(entry);
    }
    crate::llvm_passes::verify_between_passes(module)?;
    Ok(report)
}

fn innermost_headers(
    module: &Module,
    function: FunctionId,
) -> Result<Vec<BlockId>, crate::llvm_ir::IrError> {
    let info = module.loop_info(function)?;
    let parents: HashSet<_> = info.loops().iter().filter_map(|l| l.parent()).collect();
    Ok(info
        .loops()
        .iter()
        .filter(|l| !parents.contains(&l.header()))
        .map(|l| l.header())
        .collect())
}

/// Whether the control flow graph of `function` has a cycle.
fn has_cycle(module: &Module, function: FunctionId) -> Result<bool, crate::llvm_ir::IrError> {
    let Some(&entry) = module.function(function)?.blocks().first() else {
        return Ok(false);
    };
    // 0 = new, 1 = on the stack, 2 = done.
    let mut state: std::collections::HashMap<BlockId, u8> = std::collections::HashMap::new();
    let mut stack = vec![(entry, module.successors(entry)?, 0)];
    state.insert(entry, 1);
    while let Some((block, successors, next)) = stack.pop() {
        if let Some(&successor) = successors.get(next) {
            stack.push((block, successors, next + 1));
            match state.get(&successor).copied().unwrap_or(0) {
                1 => return Ok(true),
                0 => {
                    state.insert(successor, 1);
                    stack.push((successor, module.successors(successor)?, 0));
                }
                _ => {}
            }
        } else {
            state.insert(block, 2);
        }
    }
    Ok(false)
}
