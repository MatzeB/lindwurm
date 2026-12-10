//! General formula selection/application for a prepared native loop.
use super::lsr_expand::{
    ApplicationError, ApplicationPlan, ChainExpansionError, ChainExpansionPlan, ExpansionInputs,
    ExpressionExpander,
};
use crate::bytes::ByteStrExt;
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
use crate::llvm_ir::{BlockId, DataLayout, InstructionId, IrError, Module, Opcode, ValueId};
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
    // One analysis for the plan and the rewrite, as the pipeline has it for each loop.
    let _analysis = super::loop_analysis::Scope::enter();
    let mut report =
        materialize_lsr_solution_in_loop(module, header, layout, policy, options, None, &[])?;
    if report.outcome == SolutionOutcome::Applied || report.poisoned_unreachable_slots != 0 {
        let function = module.block(header)?.parent;
        report.removed_instructions = super::dce::delete_dead(module, function, &[])?
            + super::dce::delete_dead_phis(module, header)?;
    }
    Ok(report)
}

/// The plan and its rewrite in one step, for the standalone entry point.
pub(super) fn materialize_lsr_solution_in_loop(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
    options: SelectionOptions,
    exit: Option<&super::ExitConditionPreparation>,
    use_order: &[(InstructionId, ValueId)],
) -> Result<LsrSolutionReport, LsrSolutionError> {
    let solution = plan_lsr_solution(module, header, layout, policy, options, exit, use_order)?;
    implement_lsr_solution(module, header, layout, policy, exit, solution)
}

/// What the plan of a loop decided (the second half of Python's `plan()`): the formula of
/// each use and the chains, or that there is nothing to rewrite.
pub(super) struct Solution {
    report: LsrSolutionReport,
    /// The debug dump of the plan, printed when the loop is rewritten.
    dump: String,
    rewrite: Option<Rewrite>,
}
struct Rewrite {
    selected: Vec<(
        crate::llvm_analysis::lsr_fixups::FixupGroup,
        crate::llvm_analysis::lsr_formula::Formula,
    )>,
    /// The operand slots the chains rewrite.
    reserved: Vec<crate::llvm_ir::OperandId>,
    chains: Option<ChainExpansionPlan>,
}
/// Collect the uses, generate the formulas and choose among them. The unreachable counter
/// uses are replaced with poison first; nothing else changes.
pub(super) fn plan_lsr_solution(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
    options: SelectionOptions,
    exit: Option<&super::ExitConditionPreparation>,
    // The counter uses in the order Python has them: as collected before the exit test was
    // settled, each a user and its operand. Empty for the order of a collection made now.
    use_order: &[(InstructionId, ValueId)],
) -> Result<Solution, LsrSolutionError> {
    let poisoned_unreachable_slots =
        super::poison_unreachable_counter_uses(module, header, layout)?;
    let mut context = PlanningContext {
        allow_chains: true,
        use_order: use_order.to_vec(),
    };
    let mut declined_chains = 0;
    loop {
        match select(module, header, layout, policy, options, exit, &context)? {
            Selected::WithoutChains(count) => {
                context.allow_chains = false;
                declined_chains += count;
            }
            Selected::Done(mut solution) => {
                solution.report.declined_chains = declined_chains;
                solution.report.poisoned_unreachable_slots = poisoned_unreachable_slots;
                return Ok(solution);
            }
        }
    }
}

/// What a second attempt at the plan keeps from the first: Python has no chain whose
/// increment cannot be expanded, here the plan is made again without chains.
struct PlanningContext {
    allow_chains: bool,
    use_order: Vec<(InstructionId, ValueId)>,
}

// One per planning attempt: boxing the solution would buy nothing.
#[allow(clippy::large_enum_variant)]
enum Selected {
    WithoutChains(usize),
    Done(Solution),
}

fn select(
    module: &Module,
    header: BlockId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
    options: SelectionOptions,
    exit: Option<&super::ExitConditionPreparation>,
    context: &PlanningContext,
) -> Result<Selected, LsrSolutionError> {
    crate::llvm_transform::verify_between_passes(module)?;
    let function = module.block(header)?.parent;
    let mut analysis = super::loop_analysis::open(module, function, layout)?;
    let mut raw = collect_counter_uses(&mut analysis, header)?;
    if let Some(exit) = exit {
        if exit.header() != header {
            return Err(IrError::BrokenLink.into());
        }
        let mut pending: crate::hash::HashSet<_> =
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
                return Ok(Selected::WithoutChains(chain_count));
            }
            Err(error) => return Err(error.into()),
        },
        None => None,
    };
    let reserved: Vec<_> = chain_plan
        .as_ref()
        .map_or_else(Vec::new, |p| p.slots().collect());
    let reserved_set: crate::hash::HashSet<_> = reserved.iter().copied().collect();
    let uses = classify_counter_uses(&mut analysis, header, &raw.uses)?;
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
    candidates.collect_invariant_fixups_excluding(&mut analysis, policy, &reserved)?;
    // The dump is printed once the loop is decided: a loop whose phi edges are prepared first
    // comes here again.
    let mut dump = String::new();
    if super::lsr_debug::enabled() && !candidates.uses().is_empty() {
        dump = super::lsr_debug::uses_text(&analysis, &candidates);
    }
    candidates.generate_all(&mut analysis, policy)?;
    let Some(selection) = select_formulas(&mut analysis, &candidates, policy, options)? else {
        let report = LsrSolutionReport {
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
        };
        return Ok(Selected::Done(Solution {
            report,
            dump,
            rewrite: None,
        }));
    };
    let report = LsrSolutionReport {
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
        return Ok(Selected::Done(Solution {
            report,
            dump,
            rewrite: None,
        }));
    }
    if super::lsr_debug::enabled() && !selection.selected().is_empty() {
        let name = module
            .function(function)
            .ok()
            .and_then(|f| module.name(f.value).ok().flatten())
            .map_or_else(|| "None".to_string(), |name| name.escaped().to_string());

        dump += &super::lsr_debug::plan_text(
            &analysis,
            &name,
            header,
            &selection.cost(),
            selection.selected(),
        );
    }
    Ok(Selected::Done(Solution {
        report,
        dump,
        rewrite: Some(Rewrite {
            selected: selection.selected().to_vec(),
            reserved,
            chains: chain_plan,
        }),
    }))
}

/// Python's rewrite of the fixups and chains (the first half of `implement()`): expand each
/// fixup's formula and set its operands, then the chains.
pub(super) fn implement_lsr_solution(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
    exit: Option<&super::ExitConditionPreparation>,
    solution: Solution,
) -> Result<LsrSolutionReport, LsrSolutionError> {
    let Solution {
        mut report,
        dump,
        rewrite,
    } = solution;
    let Some(Rewrite {
        mut selected,
        reserved,
        chains: chain_plan,
    }) = rewrite
    else {
        print!("{dump}");
        return Ok(report);
    };
    let function = module.block(header)?.parent;
    // A phi fixup whose value comes over a critical edge has that edge split
    // (`_rewrite_phi`, `_split_edge`).
    let mut slots: Vec<_> = selected
        .iter()
        .flat_map(|(group, _)| {
            group
                .fixups
                .iter()
                .flat_map(|fixup| fixup.slots.iter().copied())
        })
        .collect();
    slots.extend(reserved);
    // Python's `_formula_reads`: a formula that reads the result of the invoke ending a phi's
    // incoming block cannot be expanded in front of it.
    let mut reads_invoke = crate::hash::HashSet::default();
    {
        let analysis = super::loop_analysis::open(module, function, layout)?;
        for (group, formula) in &selected {
            let mut values = Vec::new();
            for register in formula
                .base_regs
                .iter()
                .chain(formula.scaled.iter().map(|s| &s.register))
            {
                values.extend(crate::llvm_analysis::poison::expression_values(
                    analysis.expressions(),
                    register,
                )?);
            }
            for fixup in &group.fixups {
                if module.instruction(fixup.user)?.opcode != Opcode::Phi {
                    continue;
                }
                for &slot in &fixup.slots {
                    let source = module.phi_incoming_edge(slot)?.source;
                    let &terminator = module
                        .block(source)?
                        .instructions()
                        .last()
                        .ok_or(IrError::BrokenLink)?;
                    let terminator = module.instruction(terminator)?;
                    if terminator.opcode == Opcode::Invoke
                        && let Some(result) = terminator.result
                        && values
                            .contains(&crate::llvm_analysis::poison::PoisonInput::Value(result))
                    {
                        reads_invoke.insert(slot);
                    }
                }
            }
        }
    }
    let pending =
        super::linked_phi_edges::phi_edges_to_prepare(module, function, &slots, &reads_invoke)?;
    if !pending.is_empty() {
        report.prepared_edges = super::linked_phi_edges::prepare_lsr_phi_edges_reading(
            module,
            function,
            &pending,
            &reads_invoke,
        )?;
        // A merge of parallel edges makes the entries of the target's phis anew: a fixup of
        // a phi finds its entries again by the value they hold.
        for (group, _) in &mut selected {
            for fixup in &mut group.fixups {
                let user = module.instruction(fixup.user)?;
                if user.opcode != Opcode::Phi {
                    continue;
                }
                let mut found = Vec::new();
                for incoming in user.phi_incomings().ok_or(IrError::InvalidPhi)? {
                    if module.operand(incoming.value)?.value == Some(fixup.operand) {
                        found.push(incoming.value);
                    }
                }
                fixup.slot = *found.first().ok_or(IrError::InvalidPhi)?;
                fixup.slots = found;
            }
        }
    }
    let mut analysis = super::loop_analysis::open(module, function, layout)?;
    let plan = if let Some(position) = exit.and_then(|e| e.increment_position()) {
        ApplicationPlan::prepare_with_increment_position(
            &mut analysis,
            header,
            &selected,
            policy,
            position,
        )?
    } else {
        ApplicationPlan::prepare(&mut analysis, header, &selected, policy)?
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
    Ok(report)
}
