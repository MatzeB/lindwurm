//! Loop strength reduction, in the shape of Python's `llvm_transform/strength_reduction.py`:
//! [`strength_reduce`] gives the innermost loops of a function LoopSimplify form and then takes
//! them one by one: [`prepare`] gives a loop LCSSA phis and its analysis, [`Instance::plan`]
//! decides and [`Instance::implement`] carries the decision out.
//!
//! The steps keep the files of the staged implementation they came from (`linked_*`,
//! `lsr_expand`); the output after the pass is Python's.
//!
//! # Where the Rust code is built differently from Python's
//!
//! These are adaptations to Rust, not behaviour of their own. A change in Python that touches
//! one of them is ported with the adaptation in mind.
//!
//! - **The analysis is put down while the module changes.** Python's `LoopRecurrences`
//!   holds references into the IR and lives through plan and rewrite. Here the analysis
//!   borrows the module, so it is suspended before each change and taken up again
//!   (`super::loop_analysis`); its descriptions and term ranks carry over as Python's do.
//! - **The rewrite works from a snapshot.** The expander needs the module mutably, so what
//!   it needs from the analysis is taken right before it runs: `ApplicationPlan` (per fixup:
//!   where to expand, the compare's existing value, the counter it may reuse) and
//!   `ExpansionInputs` (the expression table, the existing counters, the tested values).
//!   Python asks its analysis during the rewrite instead. One consequence is handled
//!   explicitly: a reused counter's update loses its wrap flags only when the expansion is
//!   done, and until then counts as the plain instruction it will be (`plain_soon`).
//! - **Critical edges are split before the fixups are expanded**, all of them, once the
//!   formulas are chosen. Python splits each when `_rewrite_phi` reaches its entry.
//! - **Names are given at sync points, not at creation** (`python_names`). Python's `Namer`
//!   makes a name unique when a value is made; here the new values are named in creation
//!   order by `name_new_values`, which must run before any of them can be deleted.
//! - **What is deleted is found, not listed.** Python collects the operands its rewrite
//!   replaced (`dead`) and deletes from them. `dce::delete_dead` starts from every unused
//!   instruction except those that were unused before the plan (`Plan::unused`).
//! - **Unreachable counter uses are poisoned at the start of the plan**
//!   (`plan_lsr_solution`); Python does it first thing in `implement()`.
//! - **A loop for which no formulas are found has a plan here**, where Python has none:
//!   `implement` then only cleans up, as Python does for a loop without a plan.
use crate::hash::HashSet;

use super::linked_loop_simplify::{LoopEntry, enter_loop, simplify_loop_of};
use super::{
    ExitConditionPreparation, ExitValueReport, SolutionOutcome, StrengthReduceError, form_lcssa,
    lower_scalar_geps, place_lsr_increments, prepare_lsr_exit_conditions,
    reduce_shadow_induction_in_loop, rewrite_lsr_exit_values,
};
use crate::llvm_analysis::{lsr_policy::StrengthReductionPolicy, lsr_selection::SelectionOptions};
use crate::llvm_ir::{
    BlockId, DataLayout, FunctionId, InstructionId, IrError, Module, Opcode, ValueId,
};

/// Python's `_Instance`: the strength reduction of one loop.
pub struct Instance<'a, P> {
    header: BlockId,
    function: FunctionId,
    layout: &'a DataLayout,
    policy: &'a P,
    options: SelectionOptions,
    /// The LCSSA phis made for the loop, removed again where they stayed trivial.
    lcssa_phis: Vec<InstructionId>,
    /// The loop's recurrence analysis lives as long as the instance (Python's `manager`).
    _analysis: super::loop_analysis::Scope,
}

/// What `plan` decided.
pub struct Plan {
    exit: ExitConditionPreparation,
    /// What nothing read before the plan changed anything. Python deletes the values its
    /// rewrite made dead (`_delete_dead` of its `dead` list, `_delete_dead_phis` of the
    /// header) and no others: code that was dead already stays.
    unused: Vec<InstructionId>,
    /// The formula chosen for each use, and the chains.
    solution: super::linked_lsr_solution::Solution,
}

/// LCSSA phis and the analyses for the loop of `header`, which is in LoopSimplify form (Python's
/// `_prepare`); none where the loop cannot be given the phis.
pub fn prepare<'a, P: StrengthReductionPolicy>(
    module: &mut Module,
    header: BlockId,
    layout: &'a DataLayout,
    policy: &'a P,
    options: SelectionOptions,
) -> Result<Option<Instance<'a, P>>, StrengthReduceError> {
    let function = module.block(header)?.parent;
    let Some(lcssa_phis) = form_lcssa(module, header)? else {
        return Ok(None);
    };
    super::python_names::name_new_values(module)?;
    Ok(Some(Instance {
        header,
        function,
        layout,
        policy,
        options,
        lcssa_phis,
        _analysis: super::loop_analysis::Scope::enter(),
    }))
}

impl<P: StrengthReductionPolicy> Instance<'_, P> {
    /// Python's `plan()`: none for a loop with too many counter uses, which is left as it is;
    /// otherwise the shadow induction variable and the exit test are settled, the uses
    /// collected and a formula chosen for each.
    pub fn plan(&mut self, module: &mut Module) -> Result<Option<Plan>, StrengthReduceError> {
        // Python's `plan` gives up on a loop with too many counter uses before it changes
        // anything, the shadow induction variable and the exit test included.
        if super::linked_unreachable_uses::reachable_counter_use_count(
            module,
            self.header,
            self.layout,
        )
        .map_err(crate::llvm_transform::LsrSolutionError::from)?
            > super::linked_unreachable_uses::MAX_IV_USERS
        {
            return Ok(None);
        }
        // The counter uses as first collected, each a user and its operand: the order Python
        // keeps them in through the rest of the plan.
        let use_order: Vec<(InstructionId, ValueId)> = {
            let mut analysis = super::loop_analysis::open(module, self.function, self.layout)
                .map_err(crate::llvm_transform::LsrSolutionError::from)?;
            crate::llvm_analysis::iv_users::collect_counter_uses(&mut analysis, self.header)
                .map_err(crate::llvm_transform::LsrSolutionError::from)?
                .uses
                .iter()
                .map(|use_| (use_.user, use_.operand))
                .collect()
        };
        let mut unused = Vec::new();
        for &block in module.function(self.function)?.blocks() {
            for &id in module.block(block)?.instructions() {
                let instruction = module.instruction(id)?;
                if instruction.opcode == Opcode::Phi && block == self.header {
                    continue;
                }
                if let Some(result) = instruction.result
                    && module.uses(result)?.is_empty()
                {
                    unused.push(id);
                }
            }
        }
        reduce_shadow_induction_in_loop(module, self.header, self.layout, self.policy)?;
        super::python_names::name_new_values(module)?;
        let exit = prepare_lsr_exit_conditions(module, self.header, self.layout, self.policy)?;
        super::python_names::name_new_values(module)?;
        let solution = super::linked_lsr_solution::plan_lsr_solution(
            module,
            self.header,
            self.layout,
            self.policy,
            self.options,
            Some(&exit),
            &use_order,
        )?;
        Ok(Some(Plan {
            exit,
            unused,
            solution,
        }))
    }

    /// Python's `implement()`: rewrite the fixups and chains with the chosen formulas, then
    /// the cleanup of the loop.
    pub fn implement(self, module: &mut Module, plan: Plan) -> Result<(), StrengthReduceError> {
        let formula = super::linked_lsr_solution::implement_lsr_solution(
            module,
            self.header,
            self.layout,
            self.policy,
            Some(&plan.exit),
            plan.solution,
        )?;
        super::python_names::name_new_values(module)?;
        // Python's order from here: what the rewrite left unused goes, the joined increments
        // sink, the increments move, and the dead phis of the header go after each step
        // that can leave one.
        super::dce::delete_dead(module, self.function, &plan.unused)?;
        if formula.outcome == SolutionOutcome::Applied {
            if !formula.joined_increments.is_empty() {
                super::linked_congruent_ivs::sink_joined_increments(
                    module,
                    &formula.joined_increments,
                )?;
            }
            if let Some(position) = plan.exit.increment_position() {
                place_lsr_increments(module, self.header, position)?;
            }
            super::dce::delete_dead_phis(module, self.header)?;
            super::linked_congruent_ivs::merge_reduced_congruent_phis(
                module,
                self.header,
                self.layout,
            )?;
            super::python_names::name_new_values(module)?;
            // Python leaves a replaced phi in the header, and it goes here with the
            // increment that fed it; `replace_congruent_ivs` took the phi already.
            super::dce::delete_dead(module, self.function, &plan.unused)?;
            super::dce::delete_dead_phis(module, self.header)?;
            let exit_values = rewrite_lsr_exit_values(module, self.header, self.layout)?;
            if ExitValueReport::changed(&exit_values) {
                super::dce::delete_dead_phis(module, self.header)?;
            }
            super::python_names::name_new_values(module)?;
        }
        super::linked_phi_cleanup::remove_trivial_phis_in_order(module, &self.lcssa_phis)?;
        Ok(())
    }

    /// What Python does for a loop without a plan: the LCSSA phis that stayed trivial go.
    pub fn abandon(self, module: &mut Module) -> Result<(), StrengthReduceError> {
        super::python_names::name_new_values(module)?;
        super::linked_phi_cleanup::remove_trivial_phis_in_order(module, &self.lcssa_phis)?;
        Ok(())
    }
}

/// The headers and blocks of the innermost loops of `function`, in the order of its loops.
fn innermost_loops(
    module: &Module,
    function: FunctionId,
) -> Result<Vec<(BlockId, Vec<BlockId>)>, IrError> {
    let info = module.loop_info(function)?;
    let parents: HashSet<_> = info.loops().iter().filter_map(|l| l.parent()).collect();
    Ok(info
        .loops()
        .iter()
        .filter(|l| !parents.contains(&l.header()))
        .map(|l| (l.header(), l.blocks().to_vec()))
        .collect())
}

/// See that code can go in front of each loop around another, where the expander puts what does not
/// vary in it (Python's `_enter_outer_loops`): whether that added blocks, and the blocks of the
/// loops that cannot be entered that way. Those in them are left alone.
fn enter_outer_loops(
    module: &mut Module,
    function: FunctionId,
) -> Result<(bool, HashSet<BlockId>), IrError> {
    let outer: Vec<(BlockId, HashSet<BlockId>)> = {
        let info = module.loop_info(function)?;
        let parents: HashSet<_> = info.loops().iter().filter_map(|l| l.parent()).collect();
        let loops = info.loops().iter();
        loops
            .filter(|l| parents.contains(&l.header()))
            .map(|l| (l.header(), l.blocks().iter().copied().collect()))
            .collect()
    };
    let mut changed = false;
    let mut closed = HashSet::default();
    for (header, blocks) in outer {
        match enter_loop(module, header, &blocks)? {
            LoopEntry::Present => {}
            LoopEntry::Added => {
                changed = true;
                super::python_names::name_new_values(module)?;
            }
            LoopEntry::Closed => closed.extend(blocks),
        }
    }
    Ok((changed, closed))
}

/// Strength-reduce the innermost loops of `function` (Python's `strength_reduce`); whether a
/// loop was prepared or the GEPs were lowered.
pub fn strength_reduce(
    module: &mut Module,
    function: FunctionId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
    options: SelectionOptions,
) -> Result<bool, StrengthReduceError> {
    // The steps change only `function`; the driver verifies the whole module after the stage.
    let _scope = crate::llvm_transform::FunctionScope::new(function);
    module.function(function)?;
    crate::llvm_transform::verify_between_passes(module)?;
    // The loops of Python's `function_loops`, in its order.
    let _loops = crate::llvm_ir::CycleLoops::enable();
    let mut loops = innermost_loops(module, function)?;
    if loops.is_empty() {
        // A function without loops needs no preparation, not even of its GEPs.
        return Ok(false);
    }
    let mut changed = lower_scalar_geps(module, function, layout)?;
    // Python makes its `Namer` after the GEPs are lowered.
    let _naming = super::python_names::Naming::start(module, function)?;
    let (entered, closed) = enter_outer_loops(module, function)?;
    if entered {
        changed = true;
        loops = innermost_loops(module, function)?;
    }
    // LLVM runs LoopSimplify before. All loops first, so that one analysis of the graph serves
    // them all: innermost loops do not share blocks, and the blocks one gets are in no other.
    let mut simplified = Vec::new();
    for (header, blocks) in loops {
        if closed.contains(&header) {
            continue;
        }
        if simplify_loop_of(module, header, &blocks)?.is_some() {
            simplified.push(header);
        }
        // Later names are built from these (`{source}.{target}_crit_edge`).
        super::python_names::name_new_values(module)?;
    }
    crate::llvm_transform::verify_between_passes(module)?;
    let _graph = crate::llvm_ir::KeptGraph::enable();
    for header in simplified {
        let Some(mut instance) = prepare(module, header, layout, policy, options)? else {
            continue;
        };
        changed = true;
        match instance.plan(module)? {
            Some(plan) => instance.implement(module, plan)?,
            None => instance.abandon(module)?,
        }
    }
    if super::linked_congruent_ivs::replace_outer_congruent_phis(module, function, layout)? != 0 {
        changed = true;
    }
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(changed)
}
