//! Exact coefficient division through enclosing recurrences, with an explicit
//! work stack and memoization over the expression DAG.
use super::*;
use num_traits::Zero;
use std::collections::HashMap;

impl Registers<'_, '_> {
    /// A register whose product with divisor equals value modulo its width.
    /// This follows signed coefficient divisibility, not modular inversion.
    pub fn exact_divide(
        &mut self,
        value: &Register,
        divisor: impl Into<BigInt>,
    ) -> Result<Option<Register>, RecurrenceError> {
        self.check(value)?;
        let divisor = divisor.into();
        if divisor == BigInt::from(1) {
            return Ok(Some(value.clone()));
        }
        if divisor.is_zero() || self.is_pointer(value)? {
            return Ok(None);
        }
        let mut memo: HashMap<Linear, Option<Linear>> = HashMap::new();
        let mut pending = vec![(value.step.clone(), false), (value.start.clone(), false)];
        while let Some((form, finish)) = pending.pop() {
            if memo.contains_key(&form) {
                continue;
            }
            if !finish {
                let mut children = Vec::new();
                let mut divisible = (&form.constant().to_bigint() % &divisor).is_zero();
                for (term, coefficient) in form.terms() {
                    if coefficient.to_bigint() == BigInt::from(1)
                        && let Term::Recurrence { start, step, .. } =
                            self.analysis.expressions().term(*term)?
                    {
                        children.push((start.clone(), false));
                        children.push((step.clone(), false));
                    } else {
                        divisible &= (coefficient.to_bigint() % &divisor).is_zero();
                    }
                }
                if !divisible {
                    memo.insert(form, None);
                    continue;
                }
                pending.push((form, true));
                pending.extend(children);
                continue;
            }
            let mut constant = form.constant().to_bigint() / &divisor;
            let mut terms = Vec::new();
            let mut divisible = true;
            for (term, coefficient) in form.terms() {
                if coefficient.to_bigint() == BigInt::from(1)
                    && let Term::Recurrence {
                        header,
                        start,
                        step,
                    } = self.analysis.expressions().term(*term)?.clone()
                {
                    let (Some(start), Some(step)) = (&memo[&start], &memo[&step]) else {
                        divisible = false;
                        break;
                    };
                    let rest = self
                        .analysis
                        .expressions_mut()
                        .recurrence(header, start, step)?;
                    constant += rest.constant().to_bigint();
                    terms.extend(rest.terms().iter().map(|(term, c)| (*term, c.to_bigint())));
                } else {
                    terms.push((*term, coefficient.to_bigint() / &divisor));
                }
            }
            let quotient = if divisible {
                Some(
                    self.analysis
                        .expressions_mut()
                        .linear(form.bits(), constant, terms)?,
                )
            } else {
                None
            };
            memo.insert(form, quotient);
        }
        let (Some(start), Some(step)) = (&memo[&value.start], &memo[&value.step]) else {
            return Ok(None);
        };
        Ok(Some(Expression {
            ty: Type::Integer(value.start.bits()),
            start: start.clone(),
            step: step.clone(),
            base: None,
        }))
    }
}
