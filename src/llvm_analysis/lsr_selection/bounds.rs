//! Admissible remaining costs without changing target weights or search order.
//!
//! Divide a register's cost among all uses that could reference it. Each future
//! use contributes the smallest discounted formula cost, independently for each
//! component. Their sum cannot charge any register more than once. Round shares
//! down, then round the final bound up because real costs are integers.
use super::{Cost, Problem};

const SCALE: u128 = 1 << 20;
type Credits = [u128; 8];

fn components(c: Cost) -> [i64; 8] {
    [
        c.insns,
        c.num_regs,
        c.addrec_cost,
        c.num_iv_muls,
        c.num_base_adds,
        c.imm_cost,
        c.setup_cost,
        c.scale_cost,
    ]
}
fn cost(c: [i64; 8]) -> Cost {
    Cost {
        insns: c[0],
        num_regs: c[1],
        addrec_cost: c[2],
        num_iv_muls: c[3],
        num_base_adds: c[4],
        imm_cost: c[5],
        setup_cost: c[6],
        scale_cost: c[7],
    }
}
fn credits(c: Cost) -> Option<Credits> {
    let mut result = [0; 8];
    for (target, source) in result.iter_mut().zip(components(c)) {
        *target = u128::try_from(source).ok()? * SCALE;
    }
    Some(result)
}

pub(super) struct LowerBounds {
    registers: Vec<Credits>,
    locals: Vec<Vec<Credits>>,
}
impl LowerBounds {
    pub fn new(problem: &Problem) -> Option<Self> {
        let mut counts = vec![0usize; problem.registers.len()];
        for use_ in &problem.uses {
            for &id in &use_.registers {
                counts[id] += 1;
            }
        }
        let registers = problem
            .registers
            .iter()
            .zip(counts)
            .map(|(&c, count)| Some(credits(c)?.map(|credit| credit / count.max(1) as u128)))
            .collect::<Option<Vec<_>>>()?;
        let locals = problem
            .uses
            .iter()
            .map(|u| {
                u.formulas
                    .iter()
                    .map(|f| credits(f.local))
                    .collect::<Option<Vec<_>>>()
            })
            .collect::<Option<Vec<_>>>()?;
        Some(Self { registers, locals })
    }
    pub fn remaining(&self, problem: &Problem, first: usize, present: &[bool]) -> Cost {
        let mut sum = [0u128; 8];
        for (use_, locals) in problem.uses[first..].iter().zip(&self.locals[first..]) {
            let mut minimum = [u128::MAX; 8];
            for (formula, local) in use_.formulas.iter().zip(locals) {
                let mut candidate = *local;
                for (position, &id) in formula.registers.iter().enumerate() {
                    if present[id] || formula.registers[..position].contains(&id) {
                        continue;
                    }
                    for (value, credit) in candidate.iter_mut().zip(self.registers[id]) {
                        *value = value.saturating_add(credit);
                    }
                }
                for (value, candidate) in minimum.iter_mut().zip(candidate) {
                    *value = (*value).min(candidate);
                }
            }
            for (value, minimum) in sum.iter_mut().zip(minimum) {
                *value = value.saturating_add(minimum);
            }
        }
        cost(sum.map(|value| {
            i64::try_from(value.saturating_add(SCALE - 1) / SCALE).unwrap_or(i64::MAX)
        }))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::llvm_analysis::lsr_selection::{RatedFormula, Use, plus};

    #[test]
    fn large_costs_saturate_and_negative_weights_disable_the_bound() {
        let maximum = cost([i64::MAX; 8]);
        let mut problem = Problem {
            available: i64::MAX,
            registers: vec![maximum],
            uses: (0..3)
                .map(|_| Use {
                    registers: [0].into_iter().collect(),
                    formulas: vec![RatedFormula {
                        registers: vec![0, 0],
                        local: maximum,
                        ..Default::default()
                    }],
                    original: vec![0],
                    source: 0,
                    group: None,
                })
                .collect(),
        };
        let bounds = LowerBounds::new(&problem).unwrap();
        assert_eq!(bounds.remaining(&problem, 0, &[false]), maximum);
        assert_eq!(bounds.remaining(&problem, 0, &[true]), maximum);
        assert_eq!(bounds.remaining(&problem, 3, &[false]), Cost::default());
        for component in 0..8 {
            let mut c = [0; 8];
            c[component] = -1;
            problem.registers[0] = cost(c);
            assert!(LowerBounds::new(&problem).is_none());
        }
    }

    #[test]
    fn discounted_bounds_never_exceed_any_completion_with_shared_or_repeated_registers() {
        let mut seed = 13u64;
        let mut next = || {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            seed >> 32
        };
        for _ in 0..32 {
            let registers = (0..4)
                .map(|_| cost(std::array::from_fn(|_| (next() % 5) as i64)))
                .collect();
            let uses = (0..3)
                .map(|_| {
                    let formulas: Vec<_> = (0..2)
                        .map(|_| RatedFormula {
                            registers: (0..1 + next() % 3).map(|_| (next() % 4) as usize).collect(),
                            local: cost(std::array::from_fn(|_| (next() % 3) as i64)),
                            ..Default::default()
                        })
                        .collect();
                    Use {
                        registers: formulas
                            .iter()
                            .flat_map(|f| f.registers.iter().copied())
                            .collect(),
                        original: (0..formulas.len()).collect(),
                        formulas,
                        source: 0,
                        group: None,
                    }
                })
                .collect();
            let problem = Problem {
                registers,
                uses,
                available: i64::MAX,
            };
            let bounds = LowerBounds::new(&problem).unwrap();
            for first in 0..=3 {
                for mask in 0..16 {
                    let present: Vec<_> = (0..4).map(|r| mask & (1 << r) != 0).collect();
                    let bound = bounds.remaining(&problem, first, &present);
                    for choices in 0..1usize << (3 - first) {
                        let mut actual = Cost::default();
                        let mut used = present.clone();
                        for (i, u) in problem.uses[first..].iter().enumerate() {
                            let f = &u.formulas[(choices >> i) & 1];
                            actual = plus(actual, f.local);
                            for &id in &f.registers {
                                if !used[id] {
                                    used[id] = true;
                                    actual = plus(actual, problem.registers[id]);
                                }
                            }
                        }
                        assert!(
                            components(bound)
                                .iter()
                                .zip(components(actual))
                                .all(|(&a, b)| a <= b)
                        );
                    }
                }
            }
        }
    }
}
