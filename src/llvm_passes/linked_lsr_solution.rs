//! General formula selection/application for a prepared native loop.
use super::lsr_expand::{
    ApplicationError, ApplicationPlan, ChainExpansionError, ChainExpansionPlan, ExpansionInputs,
    ExpressionExpander,
};
use crate::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_candidates::{CandidateInputs, CandidatePlan, GenerationError},
    lsr_chains::collect_chains,
    lsr_fixups::group_fixups,
    lsr_policy::{Cost, StrengthReductionPolicy},
    lsr_selection::{SelectionError, SelectionOptions, SelectionStatus, select_formulas},
    lsr_uses::classify_counter_uses,
    recurrence::RecurrenceError,
};
use crate::llvm_ir::{BlockId, DataLayout, InstructionId, IrError, Module, OperandId, ValueId};
use std::collections::HashSet;
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum LsrSolutionError {
    Ir(IrError),
    Recurrence(RecurrenceError),
    Generation(GenerationError),
    Selection(SelectionError),
    Application(ApplicationError),
    Chain(ChainExpansionError),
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
impl From<ChainExpansionError> for LsrSolutionError {
    fn from(e: ChainExpansionError) -> Self {
        Self::Chain(e)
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
    pub chains: usize,
    pub declined_chains: usize,
    pub poisoned_unreachable_slots: usize,
    pub rewritten_slots: usize,
    pub emitted_instructions: usize,
    pub removed_instructions: usize,
    pub prepared_edges: Vec<BlockId>,
    /// Reused counters whose update joins branch updates: (PHI, join).
    pub joined_increments: Vec<(ValueId, ValueId)>,
}
/// Generate candidates, select using provisional costs, apply one whole solution
/// and remove dead instructions. Input loops must already have the required GEP,
/// preheader/latch preparation. Selected PHI edges are prepared automatically;
/// analyses and formula selection are rebuilt after those CFG edits. The x86
/// pipeline shares materialization but defers DCE until its temporary LCSSA
/// handles have been cleaned up.
/// Unreachable counter operands are first replaced with poison in a verified
/// preparation step. Formula no-use/no-solution outcomes retain these edits;
/// their count is separate from solution rewrites. A new selection after edge
/// preparation may decline; prepared edges also remain in the report.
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
        materialize_lsr_solution_in_loop(module, header, layout, policy, options, None, &[])?;
    if report.outcome == SolutionOutcome::Applied || report.poisoned_unreachable_slots != 0 {
        let function = module.block(header)?.parent;
        report.removed_instructions = super::dce::delete_dead(module, function, &[])?
            + super::dce::delete_dead_phis(module, header)?;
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
    // The counter uses in the order Python has them: as collected before the exit test was
    // settled, each a user and its operand. Empty for the order of a collection made now.
    use_order: &[(InstructionId, ValueId)],
) -> Result<LsrSolutionReport, LsrSolutionError> {
    let poisoned_unreachable_slots =
        super::poison_unreachable_counter_uses(module, header, layout)?;
    let mut prepared_edges = Vec::new();
    let mut context = PlanningContext {
        allow_chains: true,
        inside_edges: HashSet::new(),
        use_order: use_order.to_vec(),
    };
    let mut declined_chains = 0;
    loop {
        match select_and_materialize(module, header, layout, policy, options, exit, &context)? {
            Materialization::WithoutChains(count) => {
                context.allow_chains = false;
                declined_chains += count;
            }
            Materialization::Prepare(slots) => {
                prepared_edges.extend(context.prepare_edges(module, header, &slots)?);
            }
            Materialization::Done(mut report) => {
                report.prepared_edges = prepared_edges;
                report.declined_chains = declined_chains;
                report.poisoned_unreachable_slots = poisoned_unreachable_slots;
                return Ok(report);
            }
        }
    }
}

/// Automatic splitting changes placement but must not turn an original in-loop
/// PHI edge into an outside-only use for profitability. Preserve that planning
/// context across retries; independently supplied outside-loop blocks keep
/// their ordinary classification. Dominance and expansion still use the CFG.
struct PlanningContext {
    allow_chains: bool,
    inside_edges: HashSet<BlockId>,
    use_order: Vec<(InstructionId, ValueId)>,
}
impl PlanningContext {
    fn prepare_edges(
        &mut self,
        module: &mut Module,
        header: BlockId,
        slots: &[OperandId],
    ) -> Result<Vec<BlockId>, IrError> {
        let function = module.block(header)?.parent;
        let inside: HashSet<_> = module
            .loop_info(function)?
            .loop_for_header(header)?
            .ok_or(IrError::BrokenLink)?
            .blocks()
            .iter()
            .copied()
            .collect();
        let added = super::prepare_lsr_phi_edges(module, function, slots)?;
        let loops = module.loop_info(function)?;
        // Specialized unwind splitting can create several forwarding blocks;
        // propagate through them independent of the splitter's output order.
        loop {
            let mut changed = false;
            for &block in &added {
                if !self.inside_edges.contains(&block)
                    && loops
                        .control_flow_graph()
                        .predecessors(block)?
                        .iter()
                        .any(|p| inside.contains(p) || self.inside_edges.contains(p))
                {
                    self.inside_edges.insert(block);
                    changed = true;
                }
            }
            if !changed {
                break;
            }
        }
        Ok(added)
    }
}

enum Materialization {
    WithoutChains(usize),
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
    context: &PlanningContext,
) -> Result<Materialization, LsrSolutionError> {
    crate::llvm_passes::verify_between_passes(module)?;
    let function = module.block(header)?.parent;
    let mut analysis = super::loop_analysis::open(module, function, layout)?;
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
    if !context.use_order.is_empty() {
        // Python collects the uses once, before it settles the exit test, and appends the
        // use of a compare it clones for a branch; a compare it moves keeps its place.
        let cloned: Vec<InstructionId> = exit
            .map(|exit| exit.cloned().iter().map(|&(_, clone)| clone).collect())
            .unwrap_or_default();
        let place = |use_: &crate::llvm_analysis::iv_users::CounterUse| match context
            .use_order
            .iter()
            .position(|&key| key == (use_.user, use_.operand))
        {
            Some(at) => (0, at),
            None => (
                1,
                cloned
                    .iter()
                    .position(|&clone| clone == use_.user)
                    .unwrap_or(usize::MAX),
            ),
        };
        raw.uses.sort_by_key(place);
    }
    let chains = if context.allow_chains {
        collect_chains(&mut analysis, header, &raw.processed)?
    } else {
        None
    };
    let chain_count = chains.as_ref().map_or(0, |c| {
        c.chains
            .iter()
            .filter(|c| c.profitable && c.source.is_some())
            .count()
    });
    let chain_plan = match chains.as_ref().filter(|_| chain_count != 0) {
        Some(chains) => match ChainExpansionPlan::prepare(&mut analysis, chains, policy) {
            Ok(plan) => Some(plan),
            // A symbolic increment across widths has no proven extension yet.
            // Retain the ordinary solution instead of suppressing its fixups.
            Err(ChainExpansionError::InvalidChain) => {
                return Ok(Materialization::WithoutChains(chain_count));
            }
            Err(error) => return Err(error.into()),
        },
        None => None,
    };
    let reserved: Vec<_> = chain_plan
        .as_ref()
        .map_or_else(Vec::new, |p| p.slots().collect());
    let reserved_set: std::collections::HashSet<_> = reserved.iter().copied().collect();
    let mut uses = classify_counter_uses(&mut analysis, header, &raw.uses)?;
    for use_ in &mut uses {
        for operand in &mut use_.operands {
            if context
                .inside_edges
                .contains(&module.operand_use_block(operand.slot)?)
            {
                operand.fully_outside_loop = false;
            }
        }
    }
    // Interesting factors and widths include chained uses, as in the reference.
    let inputs = CandidateInputs::collect_unchained(&mut analysis, header, &uses, |u| {
        u.counter_use.slots.iter().all(|s| reserved_set.contains(s))
    })?;
    let ordinary: Vec<_> = uses
        .into_iter()
        .filter(|u| !u.counter_use.slots.iter().all(|s| reserved_set.contains(s)))
        .collect();
    let groups = group_fixups(&mut analysis, header, &ordinary, policy)?;
    let mut candidates = CandidatePlan::new(&mut analysis, &groups, inputs, policy)?;
    if let Some(chains) = &chains {
        let registers: Vec<_> = chains
            .chains
            .iter()
            .filter(|c| c.profitable && c.source.is_some())
            .map(|c| c.increments[0].increment.clone())
            .collect();
        candidates.set_chain_registers(&mut analysis, &registers)?;
    }
    candidates.set_inside_edges(&context.inside_edges);
    candidates.collect_invariant_fixups_excluding(&mut analysis, policy, &reserved)?;
    // The dump is printed once the loop is decided: a loop whose phi edges are prepared first
    // comes here again.
    let mut dump = String::new();
    if super::lsr_debug::enabled() && !candidates.uses().is_empty() {
        dump = super::lsr_debug::uses_text(&analysis, &candidates);
    }
    candidates.generate_all(&mut analysis, policy)?;
    let Some(selection) = select_formulas(&mut analysis, &candidates, policy, options)? else {
        print!("{dump}");
        return Ok(Materialization::Done(LsrSolutionReport {
            outcome: SolutionOutcome::NoSolution,
            selection_status: SelectionStatus::Complete,
            examined: None,
            formula_indices: vec![],
            cost: None,
            chains: 0,
            declined_chains: 0,
            poisoned_unreachable_slots: 0,
            rewritten_slots: 0,
            emitted_instructions: 0,
            removed_instructions: 0,
            prepared_edges: vec![],
            joined_increments: vec![],
        }));
    };
    let mut report = LsrSolutionReport {
        outcome: if selection.selected().is_empty() && chain_count == 0 {
            SolutionOutcome::NoUses
        } else {
            SolutionOutcome::Applied
        },
        selection_status: selection.status(),
        examined: Some(selection.examined()),
        formula_indices: selection.indices().to_vec(),
        cost: Some(selection.cost()),
        chains: 0,
        declined_chains: 0,
        poisoned_unreachable_slots: 0,
        rewritten_slots: 0,
        emitted_instructions: 0,
        removed_instructions: 0,
        prepared_edges: vec![],
        joined_increments: vec![],
    };
    if selection.selected().is_empty() && chain_count == 0 {
        print!("{dump}");
        return Ok(Materialization::Done(report));
    }
    if super::lsr_debug::enabled() && !selection.selected().is_empty() {
        let name = module
            .function(function)
            .ok()
            .and_then(|f| module.name(f.value).ok().flatten())
            .unwrap_or("None")
            .to_string();
        dump += &super::lsr_debug::plan_text(
            &analysis,
            &name,
            header,
            &selection.cost(),
            selection.selected(),
        );
    }
    let mut slots: Vec<_> = selection
        .selected()
        .iter()
        .flat_map(|(group, _)| {
            group
                .fixups
                .iter()
                .flat_map(|fixup| fixup.slots.iter().copied())
        })
        .collect();
    slots.extend(reserved);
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
    let inputs = ExpansionInputs::capture_for_loop(analysis.into_inner(), header)?;
    let expander = ExpressionExpander::new(module, function, layout, &inputs)?;
    let applied = if let Some(chains) = &chain_plan {
        expander.apply_with_chains(&plan, chains)?
    } else {
        expander.apply(&plan)?
    };
    report.chains = applied.chains;
    report.rewritten_slots = applied.rewritten_slots;
    report.emitted_instructions = applied.inserted.len();
    print!("{dump}");
    report.joined_increments = applied.joined_increments;
    // The analysis goes back to its scope: what follows takes it up, as Python's passes
    // all use the one manager of the loop.
    drop(inputs);
    super::linked_congruent_ivs::share_chain_tails(module, header, layout, &applied.chain_tails)?;
    Ok(Materialization::Done(report))
}
