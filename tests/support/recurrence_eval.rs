//! Independent modular evaluation for expression identities. Opaque SSA values
//! are arbitrary bitvectors; tests may override them before evaluation.
use llparse::llvm_analysis::recurrence::{
    Expression, Factor, Linear, LoopRecurrences, Term, TermId,
};
use llparse::llvm_ir::ValueId;
use num_bigint::BigInt;
use std::{
    collections::HashMap,
    hash::{Hash, Hasher},
};
pub struct Evaluator<'a, 'm> {
    analysis: &'a LoopRecurrences<'m>,
    seed: u64,
    iteration: u64,
    pub values: HashMap<ValueId, BigInt>,
    terms: HashMap<TermId, BigInt>,
}
pub fn unsigned(value: BigInt, bits: u32) -> BigInt {
    value & ((BigInt::from(1) << bits) - 1)
}
fn signed(value: BigInt, bits: u32) -> BigInt {
    let value = unsigned(value, bits);
    let sign = BigInt::from(1) << (bits - 1);
    if value >= sign {
        value - (BigInt::from(1) << bits)
    } else {
        value
    }
}
impl<'a, 'm> Evaluator<'a, 'm> {
    pub fn new(analysis: &'a LoopRecurrences<'m>, seed: u64, iteration: u64) -> Self {
        Self {
            analysis,
            seed,
            iteration,
            values: HashMap::default(),
            terms: HashMap::default(),
        }
    }
    fn value(&self, value: ValueId) -> BigInt {
        let bits = self
            .analysis
            .expressions()
            .value_bits(value)
            .unwrap()
            .unwrap();
        if let Some(value) = self.values.get(&value) {
            return unsigned(value.clone(), bits);
        }
        if self.seed == 0 {
            return BigInt::from(0);
        }
        if self.seed == 1 {
            return (BigInt::from(1) << bits) - 1;
        }
        let mut hash = std::collections::hash_map::DefaultHasher::new();
        value.hash(&mut hash);
        self.seed.hash(&mut hash);
        let number = hash.finish();
        unsigned(
            (BigInt::from(number) << (bits / 2)) | BigInt::from(number.rotate_left(17)),
            bits,
        )
    }
    pub fn form(&mut self, form: &Linear) -> BigInt {
        let mut sum = form.constant().to_bigint();
        for (term, coefficient) in form.terms() {
            sum += coefficient.to_bigint() * self.term(*term);
        }
        unsigned(sum, form.bits())
    }
    fn term(&mut self, term: TermId) -> BigInt {
        if let Some(value) = self.terms.get(&term) {
            return value.clone();
        }
        let result = match self.analysis.expressions().term(term).unwrap().clone() {
            Term::Value(value) => self.value(value),
            Term::Extended {
                value,
                signed: sign,
                ..
            } => {
                let result = self.form(&value);
                if sign {
                    signed(result, value.bits())
                } else {
                    result
                }
            }
            Term::Recurrence { start, step, .. } => {
                self.form(&start) + BigInt::from(self.iteration) * self.form(&step)
            }
            Term::Quotient { numerator, divisor } => self.form(&numerator) / divisor,
            Term::Product { factors, .. } => {
                let mut product = BigInt::from(1);
                for factor in factors {
                    product *= match factor {
                        Factor::Term(term) => self.term(term),
                        Factor::Sum(form) => self.form(&form),
                    };
                }
                product
            }
            Term::MinMax {
                kind,
                bits,
                operands,
            } => {
                let mut values = Vec::new();
                for form in operands {
                    let value = self.form(&form);
                    values.push(if kind.is_signed() {
                        signed(value, bits)
                    } else {
                        value
                    });
                }
                if kind.is_maximum() {
                    values.into_iter().max().unwrap()
                } else {
                    values.into_iter().min().unwrap()
                }
            }
        };
        let result = unsigned(result, self.analysis.expressions().term_bits(term).unwrap());
        self.terms.insert(term, result.clone());
        result
    }
    pub fn expression(&mut self, value: &Expression) -> BigInt {
        let base = value
            .base
            .map(|b| self.value(b))
            .unwrap_or_else(|| BigInt::from(0));
        let start = self.form(&value.start);
        let step = self.form(&value.step);
        unsigned(
            base + start + BigInt::from(self.iteration) * step,
            value.start.bits(),
        )
    }
}
