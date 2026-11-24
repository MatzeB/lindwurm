//! Nonwrapping mathematical intervals for modular recurrence expressions.
use super::*;
use crate::llvm_ir::{InstructionId, Opcode, ValueKind};
use num_traits::ToPrimitive;
use std::collections::HashSet;

/// Inclusive bounds in the requested signed/unsigned interpretation. None from
/// a range query means no nonwrapping interval was established, never an empty
/// set or an assertion that the expression wraps.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ValueRange {
    pub low: BigInt,
    pub high: BigInt,
}
impl ValueRange {
    pub(super) fn full(bits: u32, signed: bool) -> Self {
        if signed {
            let sign = BigInt::from(1) << (bits - 1);
            Self {
                low: -&sign,
                high: sign - 1,
            }
        } else {
            Self {
                low: BigInt::zero(),
                high: (BigInt::from(1) << bits) - 1,
            }
        }
    }
    /// Whether this mathematical interval fits a nonzero LLVM integer width.
    pub fn fits(&self, bits: u32, signed: bool) -> bool {
        if bits == 0 {
            return false;
        }
        let full = Self::full(bits, signed);
        self.low <= self.high && self.low >= full.low && self.high <= full.high
    }
    /// Scale as mathematical integers, without truncating to an LLVM width.
    pub fn scale(&self, factor: impl Into<BigInt>) -> Self {
        if self.low > self.high {
            return self.clone();
        }
        let factor = factor.into();
        let a = &self.low * &factor;
        let b = &self.high * factor;
        Self {
            low: a.clone().min(b.clone()),
            high: a.max(b),
        }
    }
    pub(super) fn point(value: BigInt) -> Self {
        Self {
            low: value.clone(),
            high: value,
        }
    }
    pub(super) fn intersect(&self, other: &Self) -> Option<Self> {
        let result = Self {
            low: self.low.clone().max(other.low.clone()),
            high: self.high.clone().min(other.high.clone()),
        };
        (result.low <= result.high).then_some(result)
    }
    fn product(&self, other: &Self) -> Self {
        let corners = [
            &self.low * &other.low,
            &self.low * &other.high,
            &self.high * &other.low,
            &self.high * &other.high,
        ];
        Self {
            low: corners.iter().min().unwrap().clone(),
            high: corners.into_iter().max().unwrap(),
        }
    }
}
pub(super) type Guards = HashMap<ValueId, ValueRange>;
pub(super) type Counts = HashMap<BlockId, Option<BigInt>>;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
enum Node {
    Linear(Linear),
    Term(TermId),
}
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
struct Key {
    node: Node,
    signed: bool,
}
impl Key {
    fn form(value: &Linear, signed: bool) -> Self {
        Self {
            node: Node::Linear(value.clone()),
            signed,
        }
    }
    fn term(value: TermId, signed: bool) -> Self {
        Self {
            node: Node::Term(value),
            signed,
        }
    }
}

impl RecurrenceExpressions<'_> {
    /// Bounds without loop-entry guards or trip-count assumptions. The query
    /// walks the term DAG iteratively, including long chains of extensions.
    pub fn value_range(
        &self,
        value: &Linear,
        signed: bool,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        self.range_with(value, signed, &Guards::new(), &Counts::new(), None)
    }
    /// The loops whose backedge counts [`Self::range_with`] asks for with `value`: those of the
    /// recurrences its walk meets, each once, an outer recurrence before those of its start
    /// and step.
    pub(super) fn range_recurrence_headers(
        &self,
        value: &Linear,
        signed: bool,
    ) -> Result<Vec<BlockId>, RecurrenceError> {
        self.check(value)?;
        let mut pending = vec![Key::form(value, signed)];
        let mut seen = HashSet::new();
        let mut headers = Vec::new();
        while let Some(key) = pending.pop() {
            if !seen.insert(key.clone()) {
                continue;
            }
            if let Node::Term(term) = &key.node
                && let Term::Recurrence { header, .. } = self.term(*term)?
                && !headers.contains(header)
            {
                headers.push(*header);
            }
            pending.extend(self.range_dependencies(&key)?.into_iter().rev());
        }
        Ok(headers)
    }
    pub(super) fn range_with(
        &self,
        value: &Linear,
        signed: bool,
        guards: &Guards,
        counts: &Counts,
        // The loop whose guards `guards` are (none for no guards), where the ranges of terms
        // are remembered across queries; no memory for a query without the loops' counts.
        memo: Option<Option<BlockId>>,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        self.check(value)?;
        let root = Key::form(value, signed);
        let mut pending = vec![(root.clone(), false)];
        let mut known: HashMap<Key, Option<ValueRange>> = HashMap::new();
        let remembered = |key: &Key| match (&key.node, memo) {
            (Node::Term(term), Some(guards)) => Some((term.index, key.signed, guards)),
            _ => None,
        };
        while let Some((key, expanded)) = pending.pop() {
            if known.contains_key(&key) {
                continue;
            }
            if let Some(memo_key) = remembered(&key)
                && let Some(range) = self.data.ranges.borrow().get(&memo_key)
            {
                known.insert(key, range.clone());
                continue;
            }
            let dependencies = self.range_dependencies(&key)?;
            if !expanded {
                pending.push((key, true));
                pending.extend(dependencies.into_iter().rev().map(|key| (key, false)));
                continue;
            }
            let inputs: Vec<_> = dependencies.iter().map(|key| known[key].clone()).collect();
            let result = self.finish_range(&key, &inputs, guards, counts)?;
            if let Some(memo_key) = remembered(&key) {
                self.data
                    .ranges
                    .borrow_mut()
                    .insert(memo_key, result.clone());
            }
            known.insert(key, result);
        }
        Ok(known.remove(&root).unwrap())
    }
    fn range_dependencies(&self, key: &Key) -> Result<Vec<Key>, RecurrenceError> {
        Ok(match &key.node {
            Node::Linear(value) => value
                .terms
                .iter()
                .map(|(term, _)| Key::term(*term, key.signed))
                .collect(),
            Node::Term(term) => match self.term(*term)? {
                Term::Value(_) => vec![],
                Term::Extended { value, signed, .. } => vec![Key::form(value, *signed)],
                Term::Recurrence { start, step, .. } => {
                    vec![Key::form(start, key.signed), Key::form(step, true)]
                }
                Term::Quotient { numerator, .. } => vec![Key::form(numerator, false)],
                Term::MinMax { kind, operands, .. } => operands
                    .iter()
                    .map(|value| Key::form(value, kind.is_signed()))
                    .collect(),
                Term::Product { factors, .. } => factors
                    .iter()
                    .map(|factor| match factor {
                        Factor::Term(term) => Key::term(*term, key.signed),
                        Factor::Sum(value) => Key::form(value, key.signed),
                    })
                    .collect(),
            },
        })
    }
    fn finish_range(
        &self,
        key: &Key,
        inputs: &[Option<ValueRange>],
        guards: &Guards,
        counts: &Counts,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        Ok(match &key.node {
            Node::Linear(value) => {
                let constant = if !key.signed && value.is_constant() {
                    Self::unsigned(value.constant.to_bigint(), value.bits)
                } else {
                    value.constant.to_bigint()
                };
                let mut range = ValueRange::point(constant);
                for ((_, coefficient), input) in value.terms.iter().zip(inputs) {
                    let Some(input) = input else {
                        return Ok(None);
                    };
                    let factor = coefficient.to_bigint();
                    let a = &input.low * &factor;
                    let b = &input.high * &factor;
                    range.low += a.clone().min(b.clone());
                    range.high += a.max(b);
                }
                range.fits(value.bits, key.signed).then_some(range)
            }
            Node::Term(term) => match self.term(*term)? {
                Term::Value(value) => self.own_range(*value, key.signed, guards, 0)?,
                Term::Extended { value, signed, .. } => Some(
                    inputs[0]
                        .clone()
                        .unwrap_or_else(|| ValueRange::full(value.bits, *signed)),
                ),
                Term::Quotient { numerator, divisor } => {
                    let numerator = inputs[0]
                        .clone()
                        .unwrap_or_else(|| ValueRange::full(numerator.bits, false));
                    Some(ValueRange {
                        low: numerator.low / divisor,
                        high: numerator.high / divisor,
                    })
                }
                Term::Recurrence { header, .. } => {
                    let Some(Some(count)) = counts.get(header) else {
                        return Ok(None);
                    };
                    let (Some(start), Some(step)) = (&inputs[0], &inputs[1]) else {
                        return Ok(None);
                    };
                    Some(ValueRange {
                        low: start.low.clone().min(&start.low + &step.low * count),
                        high: start.high.clone().max(&start.high + &step.high * count),
                    })
                }
                Term::Product { bits, .. } => {
                    let mut range = ValueRange::point(1.into());
                    for input in inputs {
                        let Some(input) = input else {
                            return Ok(None);
                        };
                        range = range.product(input);
                    }
                    range.fits(*bits, key.signed).then_some(range)
                }
                Term::MinMax { kind, bits, .. } => {
                    let ranges: Vec<_> = inputs
                        .iter()
                        .map(|input| {
                            input
                                .clone()
                                .unwrap_or_else(|| ValueRange::full(*bits, kind.is_signed()))
                        })
                        .collect();
                    let pick = |values: Vec<BigInt>| {
                        if kind.is_maximum() {
                            values.into_iter().max().unwrap()
                        } else {
                            values.into_iter().min().unwrap()
                        }
                    };
                    let result = ValueRange {
                        low: pick(ranges.iter().map(|r| r.low.clone()).collect()),
                        high: pick(ranges.iter().map(|r| r.high.clone()).collect()),
                    };
                    (kind.is_signed() == key.signed
                        || result.low >= BigInt::zero()
                            && result.high < BigInt::from(1) << (bits - 1))
                        .then_some(result)
                }
            },
        })
    }
    fn integer_constant(&self, value: ValueId) -> Result<Option<BigInt>, RecurrenceError> {
        use crate::llvm_ir::IntegerConstantFold;
        if self.module.value(value)?.kind != ValueKind::Constant
            || !matches!(
                self.module.resolve_type(&self.module.value(value)?.ty)?,
                Type::Integer(_) | Type::Byte(_)
            )
        {
            return Ok(None);
        }
        Ok(match self.module.fold_integer_constant(value)? {
            IntegerConstantFold::Value(value) => Some(value.to_bigint()),
            _ => None,
        })
    }
    fn input_value(&self, id: InstructionId, index: usize) -> Result<ValueId, RecurrenceError> {
        let slot = *self
            .module
            .instruction(id)?
            .operands()
            .get(index)
            .ok_or(IrError::InvalidOperandCount)?;
        Ok(self
            .module
            .operand(slot)?
            .value
            .ok_or(IrError::BrokenLink)?)
    }
    pub(super) fn unsigned_maximum(
        &self,
        value: ValueId,
        guards: &Guards,
        depth: usize,
    ) -> Result<Option<BigInt>, RecurrenceError> {
        let Some(bits) = self.value_bits(value)? else {
            return Ok(None);
        };
        if let Some(number) = self.integer_constant(value)? {
            return Ok(Some(Self::unsigned(number, bits)));
        }
        let own = self.instruction_maximum(value, guards, depth)?;
        Ok(match (guards.get(&value), own) {
            (Some(guard), Some(own)) => Some(guard.high.clone().min(own)),
            (Some(guard), None) => Some(guard.high.clone()),
            (None, own) => own,
        })
    }
    fn instruction_maximum(
        &self,
        value: ValueId,
        guards: &Guards,
        depth: usize,
    ) -> Result<Option<BigInt>, RecurrenceError> {
        if depth > 8 {
            return Ok(None);
        }
        let ValueKind::Instruction(id) = self.module.value(value)?.kind else {
            return Ok(None);
        };
        let instruction = self.module.instruction(id)?;
        let Some(bits) = self.value_bits(value)? else {
            return Ok(None);
        };
        Ok(match instruction.opcode {
            Opcode::ZExt => self
                .value_bits(self.input_value(id, 0)?)?
                .map(|bits| (BigInt::from(1) << bits) - 1),
            Opcode::And => {
                let a = self.unsigned_maximum(self.input_value(id, 0)?, guards, depth + 1)?;
                let b = self.unsigned_maximum(self.input_value(id, 1)?, guards, depth + 1)?;
                match (a, b) {
                    (Some(a), Some(b)) => Some(a.min(b)),
                    (a, b) => a.or(b),
                }
            }
            Opcode::Or => {
                let a = self.own_range(self.input_value(id, 0)?, false, guards, depth + 1)?;
                let b = self.own_range(self.input_value(id, 1)?, false, guards, depth + 1)?;
                let (Some(a), Some(b)) = (a, b) else {
                    return Ok(None);
                };
                let full = (BigInt::from(1) << bits) - 1;
                if a.high == full || b.high == full {
                    None
                } else {
                    Some((BigInt::from(1) << a.high.bits().max(b.high.bits())) - 1)
                }
            }
            Opcode::LShr | Opcode::UDiv => {
                let Some(mut divisor) = self
                    .integer_constant(self.input_value(id, 1)?)?
                    .map(|n| Self::unsigned(n, bits))
                else {
                    return Ok(None);
                };
                if instruction.opcode == Opcode::LShr {
                    let Some(shift) = divisor.to_u32().filter(|&n| n < bits) else {
                        return Ok(None);
                    };
                    divisor = BigInt::from(1) << shift;
                }
                if divisor.is_zero() {
                    None
                } else {
                    let maximum = self
                        .unsigned_maximum(self.input_value(id, 0)?, guards, depth + 1)?
                        .unwrap_or_else(|| (BigInt::from(1) << bits) - 1);
                    Some(maximum / divisor)
                }
            }
            _ => None,
        })
    }
    pub(super) fn own_range(
        &self,
        value: ValueId,
        signed: bool,
        guards: &Guards,
        depth: usize,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        if !matches!(
            self.module.resolve_type(&self.module.value(value)?.ty)?,
            Type::Integer(_) | Type::Byte(_)
        ) {
            return Ok(None);
        }
        let bits = self.value_bits(value)?.unwrap();
        if let Some(number) = self.integer_constant(value)? {
            return Ok(Some(ValueRange::point(if signed {
                number
            } else {
                Self::unsigned(number, bits)
            })));
        }
        let instruction = match self.module.value(value)?.kind {
            ValueKind::Instruction(id) => Some((id, self.module.instruction(id)?)),
            _ => None,
        };
        if let Some((id, instruction)) = instruction {
            if instruction.opcode == Opcode::Phi && depth < 4 {
                let mut ranges = Vec::new();
                for incoming in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
                    let input = self
                        .module
                        .operand(incoming.value)?
                        .value
                        .ok_or(IrError::BrokenLink)?;
                    if input != value {
                        ranges.push(self.own_range(input, signed, &Guards::new(), depth + 1)?);
                    }
                }
                if !ranges.is_empty() && ranges.iter().all(Option::is_some) {
                    let mut result = ValueRange {
                        low: ranges
                            .iter()
                            .filter_map(|r| r.as_ref().map(|r| r.low.clone()))
                            .min()
                            .unwrap(),
                        high: ranges
                            .into_iter()
                            .filter_map(|r| r.map(|r| r.high))
                            .max()
                            .unwrap(),
                    };
                    if let Some(guard) = guards.get(&value)
                        && (!signed || result.low >= BigInt::zero())
                        && let Some(narrowed) = result.intersect(guard)
                    {
                        result = narrowed;
                    }
                    return Ok(Some(result));
                }
            }
            if signed
                && instruction.opcode == Opcode::And
                && let Some(mask) = self.integer_constant(self.input_value(id, 1)?)?
                && mask < BigInt::zero()
            {
                let mask = Self::unsigned(mask, bits);
                let zeros = mask.trailing_zeros().unwrap() as u32;
                let sign = BigInt::from(1) << (bits - 1);
                return Ok(Some(ValueRange {
                    low: -&sign,
                    high: sign - (BigInt::from(1) << zeros),
                }));
            }
        }
        let guard = guards.get(&value);
        if let Some(maximum) = self.unsigned_maximum(value, guards, depth)?
            && maximum < BigInt::from(1) << (bits - 1)
        {
            return Ok(Some(ValueRange {
                low: guard.map(|r| r.low.clone()).unwrap_or_default(),
                high: maximum,
            }));
        }
        if !signed && let Some(guard) = guard {
            return Ok(Some(guard.clone()));
        }
        if signed
            && let Some((id, instruction)) = instruction
            && instruction.opcode == Opcode::SExt
        {
            return Ok(self
                .value_bits(self.input_value(id, 0)?)?
                .map(|bits| ValueRange::full(bits, true)));
        }
        Ok(Some(ValueRange::full(bits, signed)))
    }
}
