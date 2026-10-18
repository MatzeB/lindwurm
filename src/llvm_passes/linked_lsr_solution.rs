//! General formula selection/application for a prepared native loop.
use super::{
    eliminate_dead_code,
    lsr_expand::{ApplicationError, ApplicationPlan, ExpansionInputs, ExpressionExpander},
};
use crate::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_candidates::{CandidateInputs, CandidatePlan, GenerationError},
    lsr_fixups::group_fixups,
    lsr_policy::{Cost, StrengthReductionPolicy},
    lsr_selection::{SelectionError, SelectionOptions, SelectionStatus, select_formulas},
    lsr_uses::classify_counter_uses,
    recurrence::{LoopRecurrences, RecurrenceError},
};
use crate::llvm_ir::{BlockId, DataLayout, IrError, Module, OperandId};
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum LsrSolutionError {
    Ir(IrError),
    Recurrence(RecurrenceError),
    Generation(GenerationError),
    Selection(SelectionError),
    Application(ApplicationError),
}
impl From<IrError> for LsrSolutionError {
    fn from(e: IrError) -> Self {
        Self::Ir(e)
    }
}
impl From<RecurrenceError> for LsrSolutionError {
    fn from(e: RecurrenceError) -> Self {
        Self::Recurrence(e)
    }
}
impl From<GenerationError> for LsrSolutionError {
    fn from(e: GenerationError) -> Self {
        Self::Generation(e)
    }
}
impl From<SelectionError> for LsrSolutionError {
    fn from(e: SelectionError) -> Self {
        Self::Selection(e)
    }
}
impl From<ApplicationError> for LsrSolutionError {
    fn from(e: ApplicationError) -> Self {
        Self::Application(e)
    }
}
impl From<super::lsr_expand::ExpansionError> for LsrSolutionError {
    fn from(e: super::lsr_expand::ExpansionError) -> Self {
        Self::Application(e.into())
    }
}
impl std::fmt::Display for LsrSolutionError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for LsrSolutionError {}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SolutionOutcome {
    NoUses,
    NoSolution,
    Applied,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LsrSolutionReport {
    pub outcome: SolutionOutcome,
    pub selection_status: SelectionStatus,
    pub examined: Option<usize>,
    pub formula_indices: Vec<usize>,
    pub cost: Option<Cost>,
    pub rewritten_slots: usize,
    pub emitted_instructions: usize,
    pub removed_instructions: usize,
    pub prepared_edges: Vec<BlockId>,
}
/// Generate candidates, select using provisional costs, apply one whole solution
/// and remove dead instructions. Input loops must already have the required GEP,
/// preheader/latch preparation. Selected PHI edges are prepared automatically;
/// analyses and formula selection are rebuilt after those CFG edits. The x86
/// pipeline shares materialization but defers DCE until its temporary LCSSA
/// handles have been cleaned up.
/// Initial no-use/no-solution outcomes leave the graph untouched. A new selection
/// after edge preparation may decline; prepared edges remain in the report.
/// Application verifies its operand transaction; subsequent DCE is a separate
/// verified transformation.
pub fn apply_lsr_solution_in_loop(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
    options: SelectionOptions,
) -> Result<LsrSolutionReport, LsrSolutionError> {
    let mut report =
        materialize_lsr_solution_in_loop(module, header, layout, policy, options, None)?;
    if report.outcome == SolutionOutcome::Applied {
        let function = module.block(header)?.parent;
        report.removed_instructions = eliminate_dead_code(module, function)?;
    }
    Ok(report)
}

/// Materialize without DCE so the pipeline can first dispose of its temporary
/// LCSSA handles. Application itself never deletes existing instructions.
pub(super) fn materialize_lsr_solution_in_loop(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
    options: SelectionOptions,
    exit: Option<&super::ExitConditionPreparation>,
) -> Result<LsrSolutionReport, LsrSolutionError> {
    let mut prepared_edges = Vec::new();
    loop {
        match select_and_materialize(module, header, layout, policy, options, exit)? {
            Materialization::Prepare(slots) => {
                let function = module.block(header)?.parent;
                prepared_edges.extend(super::prepare_lsr_phi_edges(module, function, &slots)?);
            }
            Materialization::Done(mut report) => {
                report.prepared_edges = prepared_edges;
                return Ok(report);
            }
        }
    }
}

enum Materialization {
    Prepare(Vec<OperandId>),
    Done(LsrSolutionReport),
}

fn select_and_materialize(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
    options: SelectionOptions,
    exit: Option<&super::ExitConditionPreparation>,
) -> Result<Materialization, LsrSolutionError> {
    module.verify()?;
    let function = module.block(header)?.parent;
    let mut analysis = LoopRecurrences::new(module, function, layout)?;
    let mut raw = collect_counter_uses(&mut analysis, header)?;
    if let Some(exit) = exit {
        if exit.header() != header {
            return Err(IrError::BrokenLink.into());
        }
        let mut pending: std::collections::HashSet<_> =
            exit.post_increment_uses().iter().copied().collect();
        for use_ in &mut raw.uses {
            if pending.remove(&(use_.user, use_.operand)) {
                use_.post_increment = true;
            }
        }
        if !pending.is_empty() {
            return Err(IrError::BrokenLink.into());
        }
    }
    let uses = classify_counter_uses(&mut analysis, header, &raw.uses)?;
    let groups = group_fixups(&mut analysis, header, &uses, policy)?;
    let inputs = CandidateInputs::collect(&mut analysis, header, &uses)?;
    let mut candidates = CandidatePlan::new(&mut analysis, &groups, inputs, policy)?;
    candidates.collect_invariant_fixups(&mut analysis, policy)?;
    while candidates.generate_next(&mut analysis, policy)?.is_some() {}
    let Some(selection) = select_formulas(&mut analysis, &candidates, policy, options)? else {
        return Ok(Materialization::Done(LsrSolutionReport {
            outcome: SolutionOutcome::NoSolution,
            selection_status: SelectionStatus::Complete,
            examined: None,
            formula_indices: vec![],
            cost: None,
            rewritten_slots: 0,
            emitted_instructions: 0,
            removed_instructions: 0,
            prepared_edges: vec![],
        }));
    };
    let mut report = LsrSolutionReport {
        outcome: if selection.selected().is_empty() {
            SolutionOutcome::NoUses
        } else {
            SolutionOutcome::Applied
        },
        selection_status: selection.status(),
        examined: Some(selection.examined()),
        formula_indices: selection.indices().to_vec(),
        cost: Some(selection.cost()),
        rewritten_slots: 0,
        emitted_instructions: 0,
        removed_instructions: 0,
        prepared_edges: vec![],
    };
    if selection.selected().is_empty() {
        return Ok(Materialization::Done(report));
    }
    let slots: Vec<_> = selection
        .selected()
        .iter()
        .flat_map(|(group, _)| group.fixups.iter().map(|fixup| fixup.slot))
        .collect();
    let pending = super::linked_phi_edges::phi_edges_to_prepare(module, function, &slots)?;
    if !pending.is_empty() {
        return Ok(Materialization::Prepare(pending));
    }
    let plan = if let Some(position) = exit.and_then(|e| e.increment_position()) {
        ApplicationPlan::prepare_with_increment_position(
            &mut analysis,
            header,
            selection.selected(),
            policy,
            position,
        )?
    } else {
        ApplicationPlan::prepare(&mut analysis, header, selection.selected(), policy)?
    };
    let inputs = ExpansionInputs::capture(analysis)?;
    let applied = ExpressionExpander::new(module, function, layout, &inputs)?.apply(&plan)?;
    report.rewritten_slots = applied.rewritten_slots;
    report.emitted_instructions = applied.inserted.len();
    Ok(Materialization::Done(report))
}
