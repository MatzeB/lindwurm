//! Preheader setup cost of a register, as LLVM's `getSetupCost`.
use super::*;
use crate::llvm_analysis::{lsr_policy::StrengthReductionPolicy, recurrence::Factor};

impl Registers<'_, '_> {
    /// Roughly the instructions the preheader needs: a recurrence costs what
    /// its start does.
    pub fn setup_cost(
        &self,
        value: &Register,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<i64, RecurrenceError> {
        self.check(value)?;
        self.setup(&value.start, value.base.is_some(), policy)
    }
    fn setup(
        &self,
        linear: &Linear,
        mut has_base: bool,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<i64, RecurrenceError> {
        let immediate = |linear: &Linear| {
            let value = linear.constant().to_bigint();
            i64::from(
                policy.immediate_setup_cost(
                    value
                        .to_i64()
                        .unwrap_or(i64::from(value != BigInt::from(0))),
                    linear.bits(),
                ),
            )
        };
        if linear.terms().is_empty() && !has_base {
            return Ok(immediate(linear));
        }
        let mut cost = 0;
        if linear.constant().to_bigint() != BigInt::from(0) {
            cost += immediate(linear);
        }
        for (id, coefficient) in linear.terms() {
            let unit = coefficient.to_bigint() == BigInt::from(1);
            let scale = i64::from(!unit);
            let term = self.analysis.expressions().term(*id)?.clone();
            match term {
                Term::Recurrence { start, .. } => {
                    // The pointer base is part of the recurrence's start.
                    cost += self.setup(&start, has_base, policy)?;
                    has_base = false;
                }
                Term::Quotient { numerator, .. } => {
                    cost += self.setup(&numerator, false, policy)? + 1 + scale;
                }
                Term::Extended { value, .. } => {
                    cost += self.extended_setup(&value, policy)? + scale;
                }
                Term::MinMax { operands, .. } => {
                    for operand in &operands {
                        cost += self.setup(operand, false, policy)?;
                    }
                    cost += scale;
                }
                Term::Product { factors, .. } => {
                    for factor in &factors {
                        cost += match factor {
                            Factor::Sum(linear) => self.setup(linear, false, policy)?,
                            // A lone term, as its own single-term form.
                            Factor::Term(id) => self.setup_term(*id, true, policy)?,
                        };
                    }
                    cost += scale;
                }
                Term::Value(_) => cost += 1 + scale,
            }
        }
        if has_base {
            cost += 1;
        }
        Ok(cost)
    }
    /// The setup of what an extension extends. Python holds a plain value there as the value
    /// itself, which costs 1; as a form, the one-bit value is -1 times its term (`wrap(1, 1)`)
    /// and would count a multiplication.
    fn extended_setup(
        &self,
        value: &Linear,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<i64, RecurrenceError> {
        if value.bits() == 1
            && value.constant().is_zero()
            && let [(id, coefficient)] = value.terms()
            && coefficient.to_bigint() == BigInt::from(-1)
            && matches!(self.analysis.expressions().term(*id)?, Term::Value(_))
        {
            return Ok(1);
        }
        self.setup(value, false, policy)
    }
    fn setup_term(
        &self,
        id: TermId,
        unit: bool,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<i64, RecurrenceError> {
        let scale = i64::from(!unit);
        Ok(match self.analysis.expressions().term(id)?.clone() {
            Term::Recurrence { start, .. } => self.setup(&start, false, policy)?,
            Term::Quotient { numerator, .. } => self.setup(&numerator, false, policy)? + 1 + scale,
            Term::Extended { value, .. } => self.extended_setup(&value, policy)? + scale,
            Term::MinMax { operands, .. } => {
                let mut cost = scale;
                for operand in &operands {
                    cost += self.setup(operand, false, policy)?;
                }
                cost
            }
            Term::Product { factors, .. } => {
                let mut cost = scale;
                for factor in &factors {
                    cost += match factor {
                        Factor::Sum(linear) => self.setup(linear, false, policy)?,
                        Factor::Term(id) => self.setup_term(*id, true, policy)?,
                    };
                }
                cost
            }
            Term::Value(_) => 1 + scale,
        })
    }
}
