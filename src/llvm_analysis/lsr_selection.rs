//! Iterative reference-style formula search with deliberately provisional costs.
use super::{
    lsr_candidates::CandidatePlan,
    lsr_fixups::FixupGroup,
    lsr_formula::Formula,
    lsr_policy::{
        AddressMode, Cost, StrengthReductionPolicy, am_completely_folded,
        am_completely_folded_range,
    },
    lsr_registers::{Register, Registers},
    lsr_uses::UseKind,
    recurrence::{LoopRecurrences, RecurrenceError, Term},
};
use crate::llvm_ir::Type;
use std::collections::{HashMap, HashSet};
mod bounds;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SelectionOptions {
    /// Candidate attempts, including candidates rejected by reuse/cost pruning.
    /// A limit returns the best complete solution found, or the initial formulas.
    pub max_states: usize,
}
impl Default for SelectionOptions {
    fn default() -> Self {
        Self {
            max_states: 100_000,
        }
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SelectionStatus {
    Complete,
    LimitReached,
}
#[derive(Clone, Debug)]
pub struct Selection {
    header: crate::llvm_ir::BlockId,
    indices: Vec<usize>,
    selected: Vec<(FixupGroup, Formula)>,
    cost: Cost,
    status: SelectionStatus,
    examined: usize,
}
impl Selection {
    pub fn header(&self) -> crate::llvm_ir::BlockId {
        self.header
    }
    pub fn indices(&self) -> &[usize] {
        &self.indices
    }
    pub fn selected(&self) -> &[(FixupGroup, Formula)] {
        &self.selected
    }
    pub fn cost(&self) -> Cost {
        self.cost
    }
    pub fn status(&self) -> SelectionStatus {
        self.status
    }
    pub fn examined(&self) -> usize {
        self.examined
    }
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SelectionError {
    Recurrence(RecurrenceError),
    InvalidFormula,
}
impl From<RecurrenceError> for SelectionError {
    fn from(e: RecurrenceError) -> Self {
        Self::Recurrence(e)
    }
}
impl From<crate::llvm_ir::IrError> for SelectionError {
    fn from(e: crate::llvm_ir::IrError) -> Self {
        Self::Recurrence(e.into())
    }
}
impl std::fmt::Display for SelectionError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for SelectionError {}
#[derive(Default)]
struct RatedFormula {
    registers: Vec<usize>,
    local: Cost,
    /// The scaled register and its scale, for `NarrowSearchSpaceByFilterSameScaledReg`.
    scaled: Option<(usize, i64)>,
    /// How many of `registers` are base registers.
    base_regs: usize,
}
struct Use {
    registers: HashSet<usize>,
    formulas: Vec<RatedFormula>,
    /// Index of each remaining formula in the candidate plan's list.
    original: Vec<usize>,
}
struct Problem {
    uses: Vec<Use>,
    registers: Vec<Cost>,
    /// General purpose registers left after the stack pointer.
    available: i64,
}
/// Pressure beyond the available registers costs an instruction per register
/// over the limit that this formula added.
fn spill(problem: &Problem, previous: i64, mut rated: Cost) -> Cost {
    if rated.num_regs > problem.available {
        rated.insns = rated.insns.saturating_add(if previous > problem.available {
            rated.num_regs - previous
        } else {
            rated.num_regs - problem.available
        });
    }
    rated
}
fn plus(a: Cost, b: Cost) -> Cost {
    Cost {
        insns: a.insns.saturating_add(b.insns),
        num_regs: a.num_regs.saturating_add(b.num_regs),
        addrec_cost: a.addrec_cost.saturating_add(b.addrec_cost),
        num_iv_muls: a.num_iv_muls.saturating_add(b.num_iv_muls),
        num_base_adds: a.num_base_adds.saturating_add(b.num_base_adds),
        imm_cost: a.imm_cost.saturating_add(b.imm_cost),
        setup_cost: a.setup_cost.saturating_add(b.setup_cost),
        scale_cost: a.scale_cost.saturating_add(b.scale_cost),
    }
}
/// Python's `Cost.RateFormula`, split into what depends on the formula alone
/// and what depends on the registers a solution already holds. The latter are
/// the registers' own costs; only the pressure beyond the available registers
/// is charged while searching. A step that is itself a register is rated with
/// its recurrence even where the solution holds it too.
fn problem(
    analysis: &mut LoopRecurrences<'_>,
    plan: &CandidatePlan,
    policy: &impl StrengthReductionPolicy,
) -> Result<Problem, SelectionError> {
    Registers::new(analysis, plan.header())?;
    for register in plan.chain_registers() {
        Registers::new(analysis, plan.header())?.check(register)?;
    }
    let mut ids = HashMap::<Register, usize>::new();
    let mut registers = Vec::new();
    let mut uses = Vec::new();
    for use_ in plan.uses() {
        Registers::new(analysis, plan.header())?.check(&use_.group.expression)?;
        let mut formulas = Vec::new();
        let mut inventory = HashSet::new();
        for formula in use_.formulas() {
            if !formula.is_canonical()
                || !formula.legal_for(analysis, plan.header(), &use_.group, policy)?
            {
                return Err(SelectionError::InvalidFormula);
            }
            let mut list = Vec::new();
            // Python rates the scaled register before the base registers.
            let ordered: Vec<_> = formula
                .scaled
                .iter()
                .map(|scaled| &scaled.register)
                .chain(formula.base_regs.iter())
                .collect();
            for register in ordered {
                let id = match ids.get(register) {
                    Some(&id) => id,
                    None => {
                        let id = registers.len();
                        registers.push(if plan.chain_registers().contains(register) {
                            Cost::default()
                        } else {
                            register_cost(analysis, plan.header(), register, policy)?
                        });
                        ids.insert(register.clone(), id);
                        id
                    }
                };
                list.push(id);
                inventory.insert(id);
            }
            let group = &use_.group;
            let mode = AddressMode {
                base_global: formula.base_global,
                offset: formula.base_offset,
                has_base_reg: formula.has_base_reg(),
                scale: formula.scale(),
            };
            let folded = am_completely_folded_range(
                policy,
                analysis.module(),
                group.min_offset..=group.max_offset,
                group.kind,
                group.access.as_ref(),
                mode,
            )?;
            let parts = formula.num_regs();
            let mut base_adds = if parts > 1 {
                parts - (1 + usize::from(formula.scaled.is_some() && folded))
            } else {
                0
            } + usize::from(formula.unfolded_offset != 0);
            let mut imm_cost = 0;
            for fixup in &group.fixups {
                let offset = fixup.offset.wrapping_add(formula.base_offset);
                if formula.base_global.is_some() {
                    imm_cost += 64;
                } else if offset != 0 {
                    imm_cost += i64::from(
                        (if offset >= 0 { offset } else { !offset })
                            .checked_ilog2()
                            .map_or(0, |bits| bits + 1)
                            + 1,
                    );
                }
                if group.kind == UseKind::Address
                    && offset != 0
                    && !am_completely_folded(
                        policy,
                        analysis.module(),
                        UseKind::Address,
                        group.access.as_ref(),
                        AddressMode { offset, ..mode },
                    )?
                {
                    base_adds += 1;
                }
            }
            let scale_cost = if formula.scale() == 0 {
                0
            } else if !folded {
                i64::from(formula.scale() != 1)
            } else if group.kind != UseKind::Address {
                0
            } else {
                let mut cost = 0;
                for offset in [group.min_offset, group.max_offset] {
                    cost = cost.max(
                        policy
                            .scaling_factor_cost(
                                analysis.module(),
                                group.access.as_ref(),
                                AddressMode {
                                    offset: formula.base_offset.wrapping_add(offset),
                                    ..mode
                                },
                            )?
                            .map_or(0, i64::from),
                    );
                }
                cost
            };
            let base_adds = i64::try_from(base_adds).unwrap_or(i64::MAX);
            let mut insns = 0;
            if group.kind == UseKind::IcmpZero {
                insns += i64::from(!formula.has_zero_end() && !policy.can_macro_fuse_compare());
            } else {
                insns += base_adds;
            }
            formulas.push(RatedFormula {
                scaled: formula
                    .scaled
                    .as_ref()
                    .map(|scaled| (list[0], scaled.scale.get())),
                base_regs: formula.base_regs.len(),
                registers: list,
                local: Cost {
                    insns,
                    num_base_adds: base_adds,
                    imm_cost,
                    scale_cost,
                    ..Default::default()
                },
            });
        }
        if formulas.is_empty() {
            return Err(SelectionError::InvalidFormula);
        }
        let original = (0..formulas.len()).collect();
        uses.push(Use {
            registers: inventory,
            formulas,
            original,
        });
    }
    let mut problem = Problem {
        uses,
        registers,
        available: i64::from(policy.number_of_registers()) - 1,
    };
    filter_out_undesirable_dedicated_registers(&mut problem, |a, b| policy.cost_less(a, b));
    narrow_search_space(analysis, plan, policy, &ids, &mut problem)?;
    Ok(problem)
}
/// Python's `COMPLEXITY_LIMIT`.
const COMPLEXITY_LIMIT: u64 = (1 << 16) - 1;
fn complexity(problem: &Problem) -> u64 {
    let mut power = 1_u64;
    for use_ in &problem.uses {
        let size = use_.formulas.len() as u64;
        if size >= COMPLEXITY_LIMIT {
            return COMPLEXITY_LIMIT;
        }
        power *= size;
        if power >= COMPLEXITY_LIMIT {
            break;
        }
    }
    power
}
/// `NarrowSearchSpace` for a search space of `COMPLEXITY_LIMIT` or more
/// combinations: filter again, keep one formula per scaled register, and pick
/// winner registers until the space is small enough. Not ported: the steps
/// that merge uses (supersets, collapsing unrolled code, merging uses outside
/// the loop).
fn narrow_search_space(
    analysis: &mut LoopRecurrences<'_>,
    plan: &CandidatePlan,
    policy: &impl StrengthReductionPolicy,
    ids: &HashMap<Register, usize>,
    problem: &mut Problem,
) -> Result<(), SelectionError> {
    if complexity(problem) < COMPLEXITY_LIMIT {
        return Ok(());
    }
    filter_out_undesirable_dedicated_registers(problem, |a, b| policy.cost_less(a, b));
    narrow_by_filter_same_scaled_reg(problem, |a, b| policy.cost_less(a, b));
    let by_id: HashMap<usize, &Register> =
        ids.iter().map(|(register, &id)| (id, register)).collect();
    let order: Vec<usize> = plan
        .register_uses()
        .registers()
        .iter()
        .filter_map(|register| ids.get(register).copied())
        .collect();
    let mut taken = HashSet::new();
    while complexity(problem) >= COMPLEXITY_LIMIT {
        let count = |problem: &Problem, id: usize| {
            problem
                .uses
                .iter()
                .filter(|use_| use_.registers.contains(&id))
                .count()
        };
        let mut best: Option<(usize, usize)> = None;
        for &id in &order {
            if taken.contains(&id) {
                continue;
            }
            let here = count(problem, id);
            let Some((current, current_count)) = best else {
                best = Some((id, here));
                continue;
            };
            if here > current_count {
                best = Some((id, here));
            }
            if here == current_count {
                let first = problem
                    .uses
                    .iter()
                    .position(|use_| use_.registers.contains(&id));
                if let Some(first) = first
                    && plan.uses()[first].group.kind == UseKind::Address
                    && simpler_base_for_target(
                        analysis,
                        policy,
                        by_id[&current],
                        by_id[&id],
                        plan.uses()[first].group.access.as_ref(),
                    )?
                {
                    best = Some((id, here));
                }
            }
        }
        let Some((winner, _)) = best else { break };
        taken.insert(winner);
        for use_ in &mut problem.uses {
            if !use_.registers.contains(&winner) {
                continue;
            }
            let mut position = 0;
            while position < use_.formulas.len() {
                if use_.formulas[position].registers.contains(&winner) {
                    position += 1;
                } else {
                    use_.formulas.swap_remove(position);
                    use_.original.swap_remove(position);
                }
            }
            use_.registers = use_
                .formulas
                .iter()
                .flat_map(|formula| formula.registers.iter().copied())
                .collect();
        }
    }
    Ok(())
}
fn simpler_base_for_target(
    analysis: &mut LoopRecurrences<'_>,
    policy: &impl StrengthReductionPolicy,
    best: &Register,
    register: &Register,
    access: Option<&Type>,
) -> Result<bool, SelectionError> {
    if best.ty != register.ty || best.base != register.base || best.step != register.step {
        return Ok(false);
    }
    let difference = analysis
        .expressions_mut()
        .add(&best.start, &register.start, -1)?;
    if !difference.terms().is_empty() {
        return Ok(false);
    }
    let value = num_traits::ToPrimitive::to_i64(&difference.constant().to_bigint()).unwrap_or(0);
    let mode = |offset: i64| AddressMode {
        has_base_reg: true,
        offset,
        ..Default::default()
    };
    Ok(
        policy.legal_addressing_mode(analysis.module(), access, mode(value))?
            && !policy.legal_addressing_mode(
                analysis.module(),
                access,
                mode(value.wrapping_neg()),
            )?,
    )
}
/// `NarrowSearchSpaceByFilterSameScaledReg`.
fn narrow_by_filter_same_scaled_reg(problem: &mut Problem, less: impl Fn(Cost, Cost) -> bool) {
    let count = problem.uses.len();
    for index in 0..count {
        let users: HashMap<usize, usize> = {
            let mut users = HashMap::new();
            for use_ in &problem.uses {
                for &id in &use_.registers {
                    *users.entry(id).or_default() += 1;
                }
            }
            users
        };
        let rate = |problem: &Problem, formula: &RatedFormula| {
            let mut cost = formula.local;
            let mut seen = HashSet::new();
            for &id in &formula.registers {
                if seen.insert(id) {
                    cost = plus(cost, problem.registers[id]);
                }
            }
            spill(problem, 0, cost)
        };
        let weight = |formula: &RatedFormula| -> usize {
            // Base registers follow the scaled register in `registers`.
            let skip = usize::from(formula.scaled.is_some());
            formula.registers[skip..]
                .iter()
                .take(formula.base_regs)
                .map(|id| count + 1 - users.get(id).copied().unwrap_or(0))
                .sum()
        };
        let mut formulas = std::mem::take(&mut problem.uses[index].formulas);
        let mut original = std::mem::take(&mut problem.uses[index].original);
        let mut best: HashMap<(usize, i64), usize> = HashMap::new();
        let mut position = 0;
        while position < formulas.len() {
            let Some(key) = formulas[position].scaled else {
                position += 1;
                continue;
            };
            let Some(&first) = best.get(&key) else {
                best.insert(key, position);
                position += 1;
                continue;
            };
            let (a, b) = (weight(&formulas[position]), weight(&formulas[first]));
            let better = if a != b {
                a < b
            } else {
                less(
                    rate(problem, &formulas[position]),
                    rate(problem, &formulas[first]),
                )
            };
            if better {
                formulas.swap(position, first);
                original.swap(position, first);
            }
            formulas.swap_remove(position);
            original.swap_remove(position);
        }
        let use_ = &mut problem.uses[index];
        use_.registers = formulas
            .iter()
            .flat_map(|formula| formula.registers.iter().copied())
            .collect();
        use_.formulas = formulas;
        use_.original = original;
    }
}
/// `FilterOutUndesirableDedicatedRegisters`: of the formulas of a use that
/// share the same registers with other uses (the same number of times each),
/// only the cheapest one on its own stays, in the place of the first. Python
/// runs it before every search.
fn filter_out_undesirable_dedicated_registers(
    problem: &mut Problem,
    less: impl Fn(Cost, Cost) -> bool,
) {
    for index in 0..problem.uses.len() {
        let others: HashSet<usize> = problem
            .uses
            .iter()
            .enumerate()
            .filter(|&(other, _)| other != index)
            .flat_map(|(_, use_)| use_.registers.iter().copied())
            .collect();
        let mut formulas = std::mem::take(&mut problem.uses[index].formulas);
        let mut original = std::mem::take(&mut problem.uses[index].original);
        let mut best: HashMap<Vec<(usize, usize)>, usize> = HashMap::new();
        let mut position = 0;
        while position < formulas.len() {
            let mut cost = formulas[position].local;
            let mut seen = HashSet::new();
            let mut shared = HashMap::<usize, usize>::new();
            for &id in &formulas[position].registers {
                if seen.insert(id) {
                    cost = plus(cost, problem.registers[id]);
                }
                if others.contains(&id) {
                    *shared.entry(id).or_default() += 1;
                }
            }
            let cost = spill(problem, 0, cost);
            let mut key: Vec<_> = shared.into_iter().collect();
            key.sort_unstable();
            match best.get(&key).copied() {
                None => {
                    best.insert(key, position);
                    position += 1;
                    continue;
                }
                Some(first) => {
                    let mut best_cost = formulas[first].local;
                    let mut seen = HashSet::new();
                    for &id in &formulas[first].registers {
                        if seen.insert(id) {
                            best_cost = plus(best_cost, problem.registers[id]);
                        }
                    }
                    if less(cost, spill(problem, 0, best_cost)) {
                        formulas.swap(position, first);
                        original.swap(position, first);
                    }
                }
            }
            // LLVM's DeleteFormula: the last formula takes the place.
            formulas.swap_remove(position);
            original.swap_remove(position);
        }
        let use_ = &mut problem.uses[index];
        use_.registers = formulas
            .iter()
            .flat_map(|formula| formula.registers.iter().copied())
            .collect();
        use_.formulas = formulas;
        use_.original = original;
    }
}
/// `_rate_register`: one register on its own, with the step it needs.
fn register_cost(
    analysis: &mut LoopRecurrences<'_>,
    header: crate::llvm_ir::BlockId,
    register: &Register,
    policy: &impl StrengthReductionPolicy,
) -> Result<Cost, SelectionError> {
    let mut cost = Cost::default();
    let mut registers = Registers::new(analysis, header)?;
    if let Some(term) = registers.outer_recurrence(register)? {
        // An enclosing loop's recurrence has no setup of its own, and is free
        // where a PHI of that loop computes it already.
        drop(registers);
        let Term::Recurrence {
            header: outer,
            start,
            step,
        } = analysis.expressions().term(term)?.clone()
        else {
            return Err(SelectionError::InvalidFormula);
        };
        let module = analysis.module();
        let mut phis = Vec::new();
        for &id in module.block(outer)?.instructions() {
            let instruction = module.instruction(id)?;
            if instruction.opcode != crate::llvm_ir::Opcode::Phi {
                break;
            }
            phis.extend(instruction.result);
        }
        let mut existing = false;
        for phi in phis {
            if let Some(described) = analysis.describe(outer, phi)?
                && described.base == register.base
                && described.start == start
                && described.step == step
            {
                existing = true;
                break;
            }
        }
        cost.num_regs = i64::from(!existing);
        return Ok(cost);
    }
    if !register.has_zero_step() {
        cost.addrec_cost += 1;
        cost.insns += 1;
        if !register.step.is_constant() {
            let step = Register {
                ty: Type::Integer(register.step.bits()),
                start: register.step.clone(),
                step: registers_zero(&mut registers, register.step.bits())?,
                base: None,
            };
            let inner = register_cost(analysis, header, &step, policy)?;
            cost = plus(cost, inner);
            registers = Registers::new(analysis, header)?;
        }
    }
    cost.num_regs += 1;
    cost.setup_cost = cost
        .setup_cost
        .saturating_add(registers.setup_cost(register, policy)?)
        .min(1 << 16);
    Ok(cost)
}
fn registers_zero(
    registers: &mut Registers<'_, '_>,
    bits: u32,
) -> Result<crate::llvm_analysis::recurrence::Linear, SelectionError> {
    Ok(registers.constant(bits, 0)?.start)
}
struct Answer {
    indices: Vec<usize>,
    cost: Cost,
    status: SelectionStatus,
    examined: usize,
}
enum Work {
    Search {
        index: usize,
        next: usize,
        cost: Cost,
        mark: usize,
    },
    Leave {
        mark: usize,
        visited: Option<usize>,
    },
}
fn trim(registers: &mut Vec<usize>, present: &mut [bool], mark: usize) {
    for id in registers.drain(mark..) {
        present[id] = false;
    }
}
fn initial(problem: &Problem) -> (Vec<usize>, Cost) {
    let mut present = vec![false; problem.registers.len()];
    let mut cost = Cost::default();
    for use_ in &problem.uses {
        let formula = &use_.formulas[0];
        let previous = cost.num_regs;
        cost = plus(cost, formula.local);
        for &id in &formula.registers {
            if !present[id] {
                present[id] = true;
                cost = plus(cost, problem.registers[id]);
            }
        }
        cost = spill(problem, previous, cost);
    }
    (vec![0; problem.uses.len()], cost)
}
fn solve(
    problem: &Problem,
    options: SelectionOptions,
    less: impl Fn(Cost, Cost) -> bool,
) -> Option<Answer> {
    if problem.uses.is_empty() {
        return Some(Answer {
            indices: Vec::new(),
            cost: Cost::default(),
            status: SelectionStatus::Complete,
            examined: 0,
        });
    }
    let bounds = bounds::LowerBounds::new(problem);
    let mut work = vec![Work::Search {
        index: 0,
        next: 0,
        cost: Cost::default(),
        mark: 0,
    }];
    let mut workspace = Vec::new();
    let mut current = Vec::new();
    let mut present = vec![false; problem.registers.len()];
    let mut visited = vec![false; problem.registers.len()];
    let mut best: Option<(Vec<usize>, Cost)> = None;
    let mut examined = 0;
    while let Some(task) = work.pop() {
        match task {
            Work::Leave {
                mark,
                visited: root,
            } => {
                workspace.pop();
                trim(&mut current, &mut present, mark);
                if let Some(id) = root {
                    visited[id] = true;
                }
            }
            Work::Search {
                index,
                next,
                cost,
                mark,
            } => {
                let use_ = &problem.uses[index];
                if next == use_.formulas.len() {
                    continue;
                }
                if examined == options.max_states {
                    let (indices, cost) = best.unwrap_or_else(|| initial(problem));
                    return Some(Answer {
                        indices,
                        cost,
                        status: SelectionStatus::LimitReached,
                        examined,
                    });
                }
                examined += 1;
                work.push(Work::Search {
                    index,
                    next: next + 1,
                    cost,
                    mark,
                });
                let formula = &use_.formulas[next];
                let required: Vec<_> = current
                    .iter()
                    .copied()
                    .filter(|id| use_.registers.contains(id))
                    .collect();
                let needed = formula.registers.len().min(required.len());
                if required
                    .iter()
                    .filter(|id| formula.registers.contains(id))
                    .count()
                    < needed
                    || formula.registers.iter().any(|&id| visited[id])
                {
                    continue;
                }
                let mut rated = plus(cost, formula.local);
                for &id in &formula.registers {
                    if !present[id] {
                        present[id] = true;
                        current.push(id);
                        rated = plus(rated, problem.registers[id]);
                    }
                }
                let rated = spill(problem, cost.num_regs, rated);
                if best.as_ref().is_some_and(|(_, cost)| !less(rated, *cost)) {
                    trim(&mut current, &mut present, mark);
                    continue;
                }
                if index + 1 == problem.uses.len() {
                    let mut indices = workspace.clone();
                    indices.push(next);
                    best = Some((indices, rated));
                    trim(&mut current, &mut present, mark);
                } else {
                    if let (Some(bounds), Some((_, best_cost))) = (&bounds, &best)
                        && !less(
                            plus(rated, bounds.remaining(problem, index + 1, &present)),
                            *best_cost,
                        )
                    {
                        trim(&mut current, &mut present, mark);
                        if index == 0 && formula.registers.len() == 1 {
                            visited[formula.registers[0]] = true;
                        }
                        continue;
                    }
                    workspace.push(next);
                    work.push(Work::Leave {
                        mark,
                        visited: if index == 0 && formula.registers.len() == 1 {
                            Some(formula.registers[0])
                        } else {
                            None
                        },
                    });
                    work.push(Work::Search {
                        index: index + 1,
                        next: 0,
                        cost: rated,
                        mark: current.len(),
                    });
                }
            }
        }
    }
    best.map(|(indices, cost)| Answer {
        indices,
        cost,
        status: SelectionStatus::Complete,
        examined,
    })
}
/// Choose one formula per group using reference reuse/pruning order. Costs are
/// provisional, not instruction scheduling or a proof of global optimality.
/// Exhausting the reference reuse search can return None; a work-limit result
/// always contains a complete solution and reports LimitReached explicitly.
pub fn select_formulas(
    analysis: &mut LoopRecurrences<'_>,
    plan: &CandidatePlan,
    policy: &impl StrengthReductionPolicy,
    options: SelectionOptions,
) -> Result<Option<Selection>, SelectionError> {
    let problem = problem(analysis, plan, policy)?;
    Ok(
        solve(&problem, options, |a, b| policy.cost_less(a, b)).map(|answer| {
            let indices: Vec<_> = answer
                .indices
                .iter()
                .enumerate()
                .map(|(i, &index)| problem.uses[i].original[index])
                .collect();
            Selection {
                header: plan.header(),
                selected: indices
                    .iter()
                    .enumerate()
                    .map(|(i, &index)| {
                        (
                            plan.uses()[i].group.clone(),
                            plan.uses()[i].formulas()[index].clone(),
                        )
                    })
                    .collect(),
                indices,
                cost: answer.cost,
                status: answer.status,
                examined: answer.examined,
            }
        }),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::llvm_analysis::lsr_policy::X86StrengthReductionPolicy;
    fn use_(choices: &[&[usize]]) -> Use {
        Use {
            original: (0..choices.len()).collect(),
            registers: choices.iter().flat_map(|r| r.iter().copied()).collect(),
            formulas: choices
                .iter()
                .map(|r| RatedFormula {
                    registers: r.to_vec(),
                    local: Cost::default(),
                    ..Default::default()
                })
                .collect(),
        }
    }
    fn less(a: Cost, b: Cost) -> bool {
        X86StrengthReductionPolicy::default().cost_less(a, b)
    }
    fn pair() -> Problem {
        Problem {
            available: i64::MAX,
            uses: vec![use_(&[&[0], &[1]]), use_(&[&[0], &[1]])],
            registers: vec![
                Cost {
                    insns: 2,
                    num_regs: 1,
                    ..Default::default()
                },
                Cost {
                    insns: 1,
                    num_regs: 1,
                    ..Default::default()
                },
            ],
        }
    }
    #[test]
    fn shared_register_bounds_find_the_backprop_solution_within_the_default_budget() {
        // Captured at the solver boundary, independently of IR emission and
        // target cost tuning. The prior search needs 175,174 attempts to find
        // the two-counter solution, and 308,279 to finish.
        let cost = |c: &str| {
            let c: Vec<i64> = c.split(',').map(|c| c.parse().unwrap()).collect();
            assert_eq!(c.len(), 8);
            Cost {
                insns: c[0],
                num_regs: c[1],
                addrec_cost: c[2],
                num_iv_muls: c[3],
                num_base_adds: c[4],
                scale_cost: c[5],
                imm_cost: c[6],
                setup_cost: c[7],
            }
        };
        let mut registers = Vec::new();
        let mut uses = Vec::new();
        for line in include_str!("../../tests/fixtures/lsr_backprop_search.tsv")
            .lines()
            .filter(|l| !l.starts_with('#'))
        {
            let (kind, data) = line.split_once('\t').unwrap();
            match kind {
                "register" => registers.push(cost(data)),
                "use" => {
                    let formulas: Vec<_> = data
                        .split('|')
                        .map(|f| {
                            let (registers, local) = f.split_once('~').unwrap();
                            RatedFormula {
                                registers: registers
                                    .split(',')
                                    .filter(|s| !s.is_empty())
                                    .map(|r| r.parse().unwrap())
                                    .collect(),
                                local: cost(local),
                                ..Default::default()
                            }
                        })
                        .collect();
                    uses.push(Use {
                        original: (0..formulas.len()).collect(),
                        registers: formulas
                            .iter()
                            .flat_map(|f| f.registers.iter().copied())
                            .collect(),
                        formulas,
                    });
                }
                _ => panic!("unknown search fixture row"),
            }
        }
        let problem = Problem {
            registers,
            uses,
            available: i64::MAX,
        };
        let limited = solve(&problem, SelectionOptions::default(), less).unwrap();
        let complete = solve(
            &problem,
            SelectionOptions {
                max_states: 1_000_000,
            },
            less,
        )
        .unwrap();
        assert_eq!(complete.status, SelectionStatus::Complete);
        assert!(complete.examined < 308_279);
        assert_eq!(complete.indices, [0, 11, 11, 5, 11, 11, 11, 11, 4, 4, 5]);
        assert_eq!(complete.cost.insns, 2);
        assert_eq!(complete.cost.num_regs, 12);
        assert_eq!(limited.cost, complete.cost);
        assert_eq!(limited.indices, complete.indices);
        assert!(limited.examined <= SelectionOptions::default().max_states);
    }

    #[test]
    fn sharing_pruning_and_backtracking_keep_reference_order() {
        let answer = solve(&pair(), SelectionOptions::default(), less).unwrap();
        assert_eq!(answer.indices, vec![1, 1]);
        assert_eq!(answer.cost.insns, 1);
        assert_eq!(answer.cost.num_regs, 1);
        assert_eq!(answer.examined, 6);
        assert_eq!(answer.status, SelectionStatus::Complete);
        let repeated = Problem {
            available: i64::MAX,
            uses: vec![use_(&[&[0, 0], &[1]]), use_(&[&[0], &[1]])],
            registers: vec![
                Cost {
                    num_regs: 1,
                    ..Default::default()
                };
                2
            ],
        };
        let answer = solve(&repeated, SelectionOptions::default(), less).unwrap();
        assert_eq!(answer.indices, vec![0, 0]);
        assert_eq!(answer.cost.num_regs, 1);
    }
    #[test]
    fn work_limits_return_complete_solutions_and_never_partial_workspaces() {
        for limit in 0..=6 {
            let answer = solve(&pair(), SelectionOptions { max_states: limit }, less).unwrap();
            assert_eq!(answer.indices.len(), 2);
            assert!(answer.examined <= limit);
            assert_eq!(
                answer.status,
                if limit < 6 {
                    SelectionStatus::LimitReached
                } else {
                    SelectionStatus::Complete
                }
            );
            if limit < 6 {
                assert_eq!(answer.indices, vec![0, 0]);
                assert_eq!(answer.cost.insns, 2);
            } else {
                assert_eq!(answer.indices, vec![1, 1]);
            }
        }
    }
    #[test]
    fn exhausted_reuse_heuristic_and_empty_inputs_are_explicit() {
        let problem = Problem {
            available: i64::MAX,
            uses: vec![use_(&[&[0, 1]]), use_(&[&[0, 2], &[1, 3]])],
            registers: vec![
                Cost {
                    num_regs: 1,
                    ..Default::default()
                };
                4
            ],
        };
        assert!(solve(&problem, SelectionOptions::default(), less).is_none());
        let fallback = solve(&problem, SelectionOptions { max_states: 1 }, less).unwrap();
        assert_eq!(fallback.indices, vec![0, 0]);
        assert_eq!(fallback.cost.num_regs, 3);
        assert_eq!(fallback.status, SelectionStatus::LimitReached);
        let empty = solve(
            &Problem {
                available: i64::MAX,
                uses: vec![],
                registers: vec![],
            },
            SelectionOptions { max_states: 0 },
            less,
        )
        .unwrap();
        assert!(empty.indices.is_empty());
        assert_eq!(empty.cost, Cost::default());
        assert_eq!(empty.status, SelectionStatus::Complete);
    }
    #[test]
    fn deep_use_lists_search_and_drop_without_recursive_frames() {
        let problem = Problem {
            available: i64::MAX,
            uses: (0..8192).map(|_| use_(&[&[0]])).collect(),
            registers: vec![Cost {
                insns: 1,
                num_regs: 1,
                ..Default::default()
            }],
        };
        let answer = solve(&problem, SelectionOptions { max_states: 8192 }, less).unwrap();
        assert_eq!(answer.indices, vec![0; 8192]);
        assert_eq!(answer.examined, 8192);
        assert_eq!(answer.cost.num_regs, 1);
        assert_eq!(answer.status, SelectionStatus::Complete);
    }
}
