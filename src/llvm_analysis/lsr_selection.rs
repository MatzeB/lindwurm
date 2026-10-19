//! Iterative reference-style formula search with deliberately provisional costs.
use super::{
    lsr_candidates::CandidatePlan,
    lsr_fixups::FixupGroup,
    lsr_formula::Formula,
    lsr_policy::{AddressMode, Cost, StrengthReductionPolicy, am_completely_folded_range},
    lsr_registers::{Register, Registers},
    recurrence::{LoopRecurrences, RecurrenceError},
};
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
struct RatedFormula {
    registers: Vec<usize>,
    local: Cost,
}
struct Use {
    registers: HashSet<usize>,
    formulas: Vec<RatedFormula>,
}
struct Problem {
    uses: Vec<Use>,
    registers: Vec<Cost>,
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
/// TODO: detailed setup/expansion/spill costs belong with the x86 backend.
/// For now count each distinct register once, its current-loop counter update,
/// and local additions/nonfolded scales. All increments are nonnegative, as
/// required for pruning partial solutions against the best complete cost.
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
            for register in formula.registers() {
                let id = *ids.entry(register.clone()).or_insert_with(|| {
                    let id = registers.len();
                    let addrec = i64::from(!register.has_zero_step());
                    registers.push(if plan.chain_registers().contains(register) {
                        Cost::default()
                    } else {
                        Cost {
                            num_regs: 1,
                            addrec_cost: addrec,
                            insns: addrec,
                            ..Default::default()
                        }
                    });
                    id
                });
                list.push(id);
                inventory.insert(id);
            }
            let folded = am_completely_folded_range(
                policy,
                analysis.module(),
                use_.group.min_offset..=use_.group.max_offset,
                use_.group.kind,
                use_.group.access.as_ref(),
                AddressMode {
                    base_global: formula.base_global,
                    offset: formula.base_offset,
                    has_base_reg: formula.has_base_reg(),
                    scale: formula.scale(),
                },
            )?;
            let additions = formula
                .num_regs()
                .saturating_sub(1 + usize::from(formula.scaled.is_some() && folded))
                + usize::from(formula.unfolded_offset != 0);
            let multiply = i64::from(!matches!(formula.scale(), 0 | 1) && !folded);
            let additions = i64::try_from(additions).unwrap_or(i64::MAX);
            let local = Cost {
                insns: additions.saturating_add(multiply),
                num_base_adds: additions,
                scale_cost: multiply,
                num_iv_muls: if formula
                    .scaled
                    .as_ref()
                    .is_some_and(|r| !r.register.has_zero_step())
                {
                    multiply
                } else {
                    0
                },
                ..Default::default()
            };
            formulas.push(RatedFormula {
                registers: list,
                local,
            });
        }
        if formulas.is_empty() {
            return Err(SelectionError::InvalidFormula);
        }
        uses.push(Use {
            registers: inventory,
            formulas,
        });
    }
    Ok(Problem { uses, registers })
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
        cost = plus(cost, formula.local);
        for &id in &formula.registers {
            if !present[id] {
                present[id] = true;
                cost = plus(cost, problem.registers[id]);
            }
        }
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
        solve(&problem, options, |a, b| policy.cost_less(a, b)).map(|answer| Selection {
            header: plan.header(),
            selected: answer
                .indices
                .iter()
                .enumerate()
                .map(|(i, &index)| {
                    (
                        plan.uses()[i].group.clone(),
                        plan.uses()[i].formulas()[index].clone(),
                    )
                })
                .collect(),
            indices: answer.indices,
            cost: answer.cost,
            status: answer.status,
            examined: answer.examined,
        }),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::llvm_analysis::lsr_policy::X86StrengthReductionPolicy;
    fn use_(choices: &[&[usize]]) -> Use {
        Use {
            registers: choices.iter().flat_map(|r| r.iter().copied()).collect(),
            formulas: choices
                .iter()
                .map(|r| RatedFormula {
                    registers: r.to_vec(),
                    local: Cost::default(),
                })
                .collect(),
        }
    }
    fn less(a: Cost, b: Cost) -> bool {
        X86StrengthReductionPolicy::default().cost_less(a, b)
    }
    fn pair() -> Problem {
        Problem {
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
                            }
                        })
                        .collect();
                    uses.push(Use {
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
        let problem = Problem { registers, uses };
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
