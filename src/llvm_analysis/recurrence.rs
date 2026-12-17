//! Shared modular expression algebra for recurrence analysis and LSR formulas.
//!
//! Forms are exact modulo their width. They carry neither no-wrap facts nor
//! termination proofs. The context borrows the module, preventing graph edits
//! during analysis. Consuming it into ExpressionData releases that borrow
//! while retaining owned terms for expansion.
use crate::hash::HashMap;
use crate::llvm_ir::{
    BlockId, DataLayout, FunctionId, IntegerValue, IrError, LayoutError, LoopInfo, Module, Type,
    TypeQueryError, ValueId,
};
use num_bigint::BigInt;
use num_traits::Zero;
use std::sync::atomic::{AtomicU64, Ordering};
mod analysis;
mod enclosing;
mod ranges;
pub use analysis::{Expression, LoopRecurrences, RecurrenceCaches, RecurrenceState};
pub use ranges::ValueRange;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RecurrenceError {
    Ir(IrError),
    Layout(LayoutError),
    Type(TypeQueryError),
    InvalidWidth(u32),
    EmptyOperands,
    InvalidLoop(crate::llvm_ir::BlockId),
    VariantRecurrence(BlockId),
    WidthMismatch { left: u32, right: u32 },
    ForeignExpression,
    InvalidExtension { from: u32, to: u32 },
}
impl std::fmt::Display for RecurrenceError {
    fn fmt(&self, out: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(out, "{self:?}")
    }
}
impl std::error::Error for RecurrenceError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::Ir(error) => Some(error),
            Self::Layout(error) => Some(error),
            Self::Type(error) => Some(error),
            _ => None,
        }
    }
}
impl From<IrError> for RecurrenceError {
    fn from(error: IrError) -> Self {
        Self::Ir(error)
    }
}
impl From<LayoutError> for RecurrenceError {
    fn from(error: LayoutError) -> Self {
        Self::Layout(error)
    }
}
impl From<TypeQueryError> for RecurrenceError {
    fn from(error: TypeQueryError) -> Self {
        Self::Type(error)
    }
}

/// A context-owned expression term. IDs from different contexts never alias.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct TermId {
    owner: u64,
    index: usize,
}

/// The four scalar integer min/max operations, independent of source spelling.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum MinMaxKind {
    SMax,
    UMax,
    SMin,
    UMin,
}
impl MinMaxKind {
    pub const ALL: &'static [Self] = &[Self::SMax, Self::UMax, Self::SMin, Self::UMin];
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::SMax => "smax",
            Self::UMax => "umax",
            Self::SMin => "smin",
            Self::UMin => "umin",
        }
    }
    pub const fn is_signed(self) -> bool {
        matches!(self, Self::SMax | Self::SMin)
    }
    pub const fn is_maximum(self) -> bool {
        matches!(self, Self::SMax | Self::UMax)
    }
    pub const fn opposite(self) -> Self {
        match self {
            Self::SMax => Self::SMin,
            Self::SMin => Self::SMax,
            Self::UMax => Self::UMin,
            Self::UMin => Self::UMax,
        }
    }
}

/// A product factor. A sum stays whole instead of distributing multiplication.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Factor {
    Term(TermId),
    Sum(Linear),
}

/// Interned recurrence-analysis terms. Extensions
/// retain the *whole* source form and its width; extending a truncated value
/// must not accidentally recover the original wider value.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Term {
    Value(ValueId),
    /// The value of an enclosing loop at its current iteration.
    Recurrence {
        header: BlockId,
        start: Linear,
        step: Linear,
    },
    MinMax {
        kind: MinMaxKind,
        bits: u32,
        operands: Vec<Linear>,
    },
    Quotient {
        numerator: Linear,
        divisor: BigInt,
    },
    Product {
        bits: u32,
        factors: Vec<Factor>,
    },
    Extended {
        value: Linear,
        signed: bool,
        bits: u32,
        /// Python has two extensions of one value that are not the same term: `Extended` of
        /// the value itself (an opaque value read wider, `plain`) and `Extended` of the form
        /// that is that value alone.
        plain: bool,
    },
}

/// `constant + sum(coefficient * term)` modulo 2^bits. Coefficients and the
/// constant are signed canonical representatives, with zero terms removed.
/// A term wider than the form denotes its low bits, as in Python llparse.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct Linear {
    owner: u64,
    bits: u32,
    constant: IntegerValue,
    terms: Vec<(TermId, IntegerValue)>,
}
impl Linear {
    pub fn bits(&self) -> u32 {
        self.bits
    }
    pub fn constant(&self) -> &IntegerValue {
        &self.constant
    }
    pub fn terms(&self) -> &[(TermId, IntegerValue)] {
        &self.terms
    }
    pub fn is_constant(&self) -> bool {
        self.terms.is_empty()
    }
    pub fn is_zero(&self) -> bool {
        self.is_constant() && self.constant.is_zero()
    }
}

/// Owned term arena retained after analysis, for expansion with a mutable
/// module. Handles remain snapshots: callers must revalidate/recompute after
/// edits that change or retire the values being described.
#[derive(Clone)]
pub struct ExpressionData {
    owner: u64,
    terms: Vec<Term>,
    widths: Vec<u32>,
    interned: HashMap<Term, TermId>,
    ranks: HashMap<Factor, usize>,
    /// Whether a term has one value throughout a loop, by term and header, across queries
    /// (Python's `LoopRecurrences._invariant`). Terms share subterms, and a product of
    /// products would otherwise be walked again for every query that reaches it.
    invariant: std::cell::RefCell<HashMap<(usize, BlockId), bool>>,
    /// The range of a term, by term, reading and the loop whose guards narrow it (none
    /// without guards), across queries (Python's `LoopRecurrences._ranges`).
    // Keyed as Python's cache.
    #[allow(clippy::type_complexity)]
    ranges: std::cell::RefCell<HashMap<(usize, bool, Option<BlockId>), Option<ValueRange>>>,
}
impl ExpressionData {
    /// An empty arena that belongs to no analysis: what is left where the terms were moved out.
    pub(crate) fn detached() -> Self {
        Self {
            owner: 0,
            terms: vec![],
            widths: vec![],
            interned: HashMap::default(),
            ranks: HashMap::default(),
            invariant: Default::default(),
            ranges: Default::default(),
        }
    }
    pub fn term_count(&self) -> usize {
        self.terms.len()
    }
    pub fn term(&self, id: TermId) -> Result<&Term, RecurrenceError> {
        if id.owner != self.owner {
            return Err(RecurrenceError::ForeignExpression);
        }
        self.terms
            .get(id.index)
            .ok_or(RecurrenceError::ForeignExpression)
    }
    pub fn term_bits(&self, id: TermId) -> Result<u32, RecurrenceError> {
        self.term(id)?;
        Ok(self.widths[id.index])
    }
    pub fn owns(&self, value: &Linear) -> bool {
        value.owner == self.owner
    }
}

/// One shared ordering/interner for the linear forms of a function's loops.
/// Names and spelling are never keys. Nested expression terms reference arena
/// IDs rather than recursively owning expression trees.
pub struct RecurrenceExpressions<'m> {
    module: &'m Module,
    layout: &'m DataLayout,
    data: ExpressionData,
    loop_forests: HashMap<FunctionId, LoopInfo<'m>>,
    additions: Option<HashMap<(Linear, Linear, BigInt), Linear>>,
}
impl<'m> RecurrenceExpressions<'m> {
    pub fn module(&self) -> &'m Module {
        self.module
    }
    pub fn new(module: &'m Module, layout: &'m DataLayout) -> Self {
        static NEXT_OWNER: AtomicU64 = AtomicU64::new(1);
        let owner = NEXT_OWNER
            .fetch_update(Ordering::Relaxed, Ordering::Relaxed, |owner| {
                owner.checked_add(1)
            })
            .expect("recurrence context IDs exhausted");
        Self {
            module,
            layout,
            data: ExpressionData {
                owner,
                terms: vec![],
                widths: vec![],
                interned: HashMap::default(),
                ranks: HashMap::default(),
                invariant: Default::default(),
                ranges: Default::default(),
            },
            loop_forests: HashMap::default(),
            additions: None,
        }
    }
    /// Consume the context, releasing its module/layout borrows and moving the
    /// term arena without cloning it. Existing owned Linear roots stay valid.
    pub fn into_data(self) -> ExpressionData {
        self.data
    }
    /// Resume a private expansion fork while preserving the source term IDs
    /// and canonical ordering. Newly interned forms stay within that fork;
    /// expansion exposes native SSA results, not its private term IDs.
    pub(crate) fn for_expansion(
        module: &'m Module,
        layout: &'m DataLayout,
        data: ExpressionData,
    ) -> Self {
        Self {
            module,
            layout,
            data,
            loop_forests: HashMap::default(),
            additions: None,
        }
    }
    pub fn term_count(&self) -> usize {
        self.data.term_count()
    }
    pub fn term(&self, id: TermId) -> Result<&Term, RecurrenceError> {
        self.data.term(id)
    }
    pub fn term_bits(&self, id: TermId) -> Result<u32, RecurrenceError> {
        self.data.term_bits(id)
    }
    fn check(&self, value: &Linear) -> Result<(), RecurrenceError> {
        if value.owner != self.data.owner {
            return Err(RecurrenceError::ForeignExpression);
        }
        Ok(())
    }
    fn width(bits: u32) -> Result<(), RecurrenceError> {
        if (1..=Type::MAX_INTEGER_BITS).contains(&bits) {
            Ok(())
        } else {
            Err(RecurrenceError::InvalidWidth(bits))
        }
    }
    fn normalized(value: BigInt, bits: u32) -> IntegerValue {
        IntegerValue::from_bigint(&value)
            .normalized_to_bits(bits)
            .expect("checked integer width")
    }
    fn intern(&mut self, term: Term, bits: u32) -> TermId {
        if let Some(&id) = self.data.interned.get(&term) {
            return id;
        }
        let id = TermId {
            owner: self.data.owner,
            index: self.data.terms.len(),
        };
        self.data.interned.insert(term.clone(), id);
        self.data.terms.push(term);
        self.data.widths.push(bits);
        id
    }
    /// Scalar integer and pointer widths use native types and the supplied
    /// target layout. Other types are outside this expression domain.
    pub fn value_bits(&self, value: ValueId) -> Result<Option<u32>, RecurrenceError> {
        self.type_bits(self.module.value_type(value)?)
    }
    /// Scalar widths of a native type in this context's target layout.
    pub fn type_bits(&self, ty: &Type) -> Result<Option<u32>, RecurrenceError> {
        let ty = self.module.resolve_type(ty)?;
        let bits = match ty {
            Type::Integer(bits) | Type::Byte(bits) => *bits,
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                u32::try_from(self.layout.pointer_size_bits(*address_space)?)
                    .map_err(|_| RecurrenceError::InvalidWidth(u32::MAX))?
            }
            _ => return Ok(None),
        };
        Self::width(bits)?;
        Ok(Some(bits))
    }
    /// An opaque native value, without assuming that it is loop invariant or
    /// folding it. Repeated requests recover the same term and form.
    pub fn unknown(&mut self, value: ValueId) -> Result<Option<Linear>, RecurrenceError> {
        let Some(bits) = self.value_bits(value)? else {
            return Ok(None);
        };
        let term = self.intern(Term::Value(value), bits);
        self.linear(bits, BigInt::zero(), [(term, BigInt::from(1))])
            .map(Some)
    }
    /// The form of an opaque value that is only the inside of an extension. Python makes
    /// the extension's term from the value itself (`_term_expression`), with no form of the
    /// value: the value gets no rank here.
    pub(crate) fn unknown_inside(
        &mut self,
        value: ValueId,
    ) -> Result<Option<Linear>, RecurrenceError> {
        let Some(bits) = self.value_bits(value)? else {
            return Ok(None);
        };
        let term = self.intern(Term::Value(value), bits);
        Ok(Some(Linear {
            owner: self.data.owner,
            bits,
            constant: Self::normalized(BigInt::zero(), bits),
            terms: vec![(term, Self::normalized(BigInt::from(1), bits))],
        }))
    }
    /// Python's `Extended(value, signed, bits)` of an opaque value itself, as `_term_expression`
    /// makes it: the extension gets a rank, the value none, and it stays an extension at its
    /// own width too.
    pub(crate) fn extended_value(
        &mut self,
        value: ValueId,
        signed: bool,
        bits: u32,
    ) -> Result<Linear, RecurrenceError> {
        let source = self.unknown_inside(value)?.expect("a scalar value");
        let term = self.intern(
            Term::Extended {
                value: source,
                signed,
                bits,
                plain: true,
            },
            bits,
        );
        self.linear(bits, BigInt::zero(), [(term, BigInt::from(1))])
    }
    pub fn constant(
        &mut self,
        bits: u32,
        value: impl Into<BigInt>,
    ) -> Result<Linear, RecurrenceError> {
        self.linear(bits, value.into(), [])
    }
    /// Canonicalize coefficients in context order. Duplicate terms combine
    /// before wrapping; modulo-zero coefficients disappear. All links/widths
    /// are checked even for terms whose coefficients eventually vanish.
    /// Narrower terms require an explicit extension, never an implicit cast.
    pub fn linear(
        &mut self,
        bits: u32,
        constant: BigInt,
        terms: impl IntoIterator<Item = (TermId, BigInt)>,
    ) -> Result<Linear, RecurrenceError> {
        Self::width(bits)?;
        let mut combined: Vec<(TermId, BigInt)> = Vec::new();
        let mut indices = HashMap::default();
        for (term, factor) in terms {
            self.term(term)?;
            let term_bits = self.data.widths[term.index];
            if bits > term_bits {
                return Err(RecurrenceError::InvalidExtension {
                    from: term_bits,
                    to: bits,
                });
            }
            let index = *indices.entry(term).or_insert_with(|| {
                combined.push((term, BigInt::zero()));
                combined.len() - 1
            });
            combined[index].1 += factor;
        }
        // Python's order: the terms that are no recurrence are factorized, and then the
        // innermost recurrence takes in what does not vary in its loop. A term a product
        // took in as a factor is no longer there to go into the recurrence's start.
        let (recurrences, others): (Vec<_>, Vec<_>) = combined
            .into_iter()
            .partition(|(term, _)| matches!(self.data.terms[term.index], Term::Recurrence { .. }));
        let mut combined = self.factorize(bits, others)?;
        combined.extend(recurrences);
        let (constant, combined) = self.normalize_recurrences(bits, constant, combined)?;
        let mut terms: Vec<_> = combined
            .into_iter()
            .filter_map(|(term, coefficient)| {
                let coefficient = Self::normalized(coefficient, bits);
                (!coefficient.is_zero()).then_some((term, coefficient))
            })
            .collect();
        let mut ranked: Vec<_> = terms
            .drain(..)
            .map(|(term, coefficient)| (self.rank(Factor::Term(term)), term, coefficient))
            .collect();
        ranked.sort_by_key(|(rank, _, _)| *rank);
        terms.extend(
            ranked
                .into_iter()
                .map(|(_, term, coefficient)| (term, coefficient)),
        );
        Ok(Linear {
            owner: self.data.owner,
            bits,
            constant: Self::normalized(constant, bits),
            terms,
        })
    }
    /// `left + factor * right`, with exactly matching modular widths.
    pub fn add(
        &mut self,
        left: &Linear,
        right: &Linear,
        factor: impl Into<BigInt>,
    ) -> Result<Linear, RecurrenceError> {
        let factor = factor.into();
        let Some(cache) = &self.additions else {
            return self.add_uncached(left, right, factor);
        };
        let key = (left.clone(), right.clone(), factor);
        if let Some(result) = cache.get(&key) {
            return Ok(result.clone());
        }
        let result = self.add_uncached(left, right, key.2.clone())?;
        let cache = self.additions.as_mut().unwrap();
        if cache.len() == 16_384 {
            cache.clear();
        }
        cache.insert(key, result.clone());
        Ok(result)
    }

    fn add_uncached(
        &mut self,
        left: &Linear,
        right: &Linear,
        factor: BigInt,
    ) -> Result<Linear, RecurrenceError> {
        self.check(left)?;
        self.check(right)?;
        if left.bits != right.bits {
            return Err(RecurrenceError::WidthMismatch {
                left: left.bits,
                right: right.bits,
            });
        }
        self.linear(
            left.bits,
            left.constant.to_bigint() + &factor * right.constant.to_bigint(),
            left.terms
                .iter()
                .map(|(term, coefficient)| (*term, coefficient.to_bigint()))
                .chain(
                    right
                        .terms
                        .iter()
                        .map(|(term, coefficient)| (*term, &factor * coefficient.to_bigint())),
                ),
        )
    }
    pub fn scale(
        &mut self,
        value: &Linear,
        factor: impl Into<BigInt>,
    ) -> Result<Linear, RecurrenceError> {
        self.check(value)?;
        let factor = factor.into();
        if factor == BigInt::from(1) {
            return Ok(value.clone());
        }
        self.linear(
            value.bits,
            value.constant.to_bigint() * &factor,
            value
                .terms
                .iter()
                .map(|(term, coefficient)| (*term, coefficient.to_bigint() * &factor)),
        )
    }
    fn rank(&mut self, factor: Factor) -> usize {
        let next = self.data.ranks.len();
        *self.data.ranks.entry(factor).or_insert(next)
    }
    fn factors(&mut self, value: &Linear) -> Result<(BigInt, Vec<Factor>), RecurrenceError> {
        if !value.constant.is_zero() || value.terms.len() != 1 {
            return Ok((BigInt::from(1), vec![Factor::Sum(value.clone())]));
        }
        let (term, coefficient) = &value.terms[0];
        if let Term::Product { bits, factors } = self.term(*term)?
            && *bits == value.bits
        {
            return Ok((coefficient.to_bigint(), factors.clone()));
        }
        let factor = if self.data.term_bits(*term)? != value.bits
            || matches!(
                self.term(*term)?,
                Term::Product { .. } | Term::Recurrence { .. }
            ) {
            Factor::Sum(self.linear(value.bits, BigInt::zero(), [(*term, BigInt::from(1))])?)
        } else {
            Factor::Term(*term)
        };
        Ok((coefficient.to_bigint(), vec![factor]))
    }
    /// Multiplication keeps nonconstant sums as factors and flattens products;
    /// only a constant distributes into a sum, as in Python's SCEV-like algebra.
    pub fn multiply(&mut self, a: &Linear, b: &Linear) -> Result<Linear, RecurrenceError> {
        self.check(a)?;
        self.check(b)?;
        if a.bits != b.bits {
            return Err(RecurrenceError::WidthMismatch {
                left: a.bits,
                right: b.bits,
            });
        }
        if a.is_constant() {
            return self.scale(b, a.constant.to_bigint());
        }
        if b.is_constant() {
            return self.scale(a, b.constant.to_bigint());
        }
        // Python's `multiply` puts the operand with a recurrence first, also where the
        // product stays a product: its factors then come first and get their ranks first.
        let (a, b) = if self.contains_recurrence(b) {
            (b, a)
        } else {
            (a, b)
        };
        if let Some(result) = self.multiply_recurrence(a, b)? {
            return Ok(result);
        }
        let (ac, mut factors) = self.factors(a)?;
        let (bc, rest) = self.factors(b)?;
        factors.extend(rest);
        let mut ordered = Vec::with_capacity(factors.len());
        for factor in factors {
            let complexity = match &factor {
                Factor::Term(term) if matches!(self.term(*term)?, Term::Quotient { .. }) => 2,
                Factor::Sum(value) if self.contains_recurrence(value) => 3,
                Factor::Sum(_) => 1,
                Factor::Term(term) if matches!(self.term(*term)?, Term::Extended { .. }) => 0,
                _ => 4,
            };
            let rank = self.rank(factor.clone());
            ordered.push((complexity, rank, factor));
        }
        ordered.sort_by_key(|(complexity, rank, _)| (*complexity, *rank));
        let term = self.intern(
            Term::Product {
                bits: a.bits,
                factors: ordered.into_iter().map(|(_, _, factor)| factor).collect(),
            },
            a.bits,
        );
        self.linear(a.bits, BigInt::zero(), [(term, ac * bc)])
    }
    fn without(
        &mut self,
        bits: u32,
        factors: &[Factor],
        common: &Factor,
    ) -> Result<Linear, RecurrenceError> {
        let mut rest = factors.to_vec();
        rest.remove(
            rest.iter()
                .position(|factor| factor == common)
                .expect("existing product factor"),
        );
        match rest.as_slice() {
            [Factor::Sum(value)] => Ok(value.clone()),
            [Factor::Term(term)] => self.linear(bits, BigInt::zero(), [(*term, BigInt::from(1))]),
            _ => {
                let term = self.intern(
                    Term::Product {
                        bits,
                        factors: rest,
                    },
                    bits,
                );
                self.linear(bits, BigInt::zero(), [(term, BigInt::from(1))])
            }
        }
    }
    fn factorize(
        &mut self,
        bits: u32,
        mut terms: Vec<(TermId, BigInt)>,
    ) -> Result<Vec<(TermId, BigInt)>, RecurrenceError> {
        loop {
            terms.retain(|(_, coefficient)| !Self::normalized(coefficient.clone(), bits).is_zero());
            if terms.len() < 2 {
                return Ok(terms);
            }
            let products: Vec<_> = terms
                .iter()
                .filter_map(|(term, coefficient)| match &self.data.terms[term.index] {
                    Term::Product {
                        bits: width,
                        factors,
                    } if *width == bits => Some((*term, coefficient.clone(), factors.clone())),
                    _ => None,
                })
                .collect();
            let mut rewrite = None;
            'products: for (product, coefficient, factors) in &products {
                for common in factors {
                    let Factor::Term(common_term) = common else {
                        continue;
                    };
                    let other = if !matches!(self.term(*common_term)?, Term::Product { .. }) {
                        terms
                            .iter()
                            .find(|(term, _)| term == common_term)
                            .map(|(_, coefficient)| (*common_term, coefficient.clone(), None))
                    } else {
                        None
                    };
                    let other = other.or_else(|| {
                        products
                            .iter()
                            .find(|(term, _, factors)| term != product && factors.contains(common))
                            .map(|(term, coefficient, factors)| {
                                (*term, coefficient.clone(), Some(factors.clone()))
                            })
                    });
                    let Some((other, other_coefficient, other_factors)) = other else {
                        continue;
                    };
                    let rest = self.without(bits, factors, common)?;
                    let other_rest = match other_factors {
                        Some(factors) => self.without(bits, &factors, common)?,
                        None => self.constant(bits, 1)?,
                    };
                    let left = self.scale(&rest, coefficient.clone())?;
                    let right = self.scale(&other_rest, other_coefficient)?;
                    let inner = self.add(&left, &right, 1)?;
                    if self.contains_recurrence(&inner) {
                        continue;
                    }
                    rewrite = Some((*product, other, *common_term, inner));
                    break 'products;
                }
            }
            let Some((product, other, common, inner)) = rewrite else {
                return Ok(terms);
            };
            terms.retain(|(term, _)| *term != product && *term != other);
            let single = self.linear(bits, BigInt::zero(), [(common, BigInt::from(1))])?;
            let result = self.multiply(&single, &inner)?;
            for (term, coefficient) in result.terms {
                if let Some((_, previous)) = terms.iter_mut().find(|(current, _)| *current == term)
                {
                    *previous += coefficient.to_bigint();
                } else {
                    terms.push((term, coefficient.to_bigint()));
                }
            }
        }
    }

    /// Flatten same-kind, same-width min/max forms, combine constants and
    /// remove duplicate operands. A truncation is a semantic flattening barrier.
    pub fn min_max(
        &mut self,
        kind: MinMaxKind,
        operands: &[Linear],
    ) -> Result<Linear, RecurrenceError> {
        let first = operands.first().ok_or(RecurrenceError::EmptyOperands)?;
        let bits = first.bits;
        for operand in operands {
            self.check(operand)?;
            if operand.bits != bits {
                return Err(RecurrenceError::WidthMismatch {
                    left: bits,
                    right: operand.bits,
                });
            }
        }
        let mut flat = Vec::new();
        let mut seen = crate::hash::HashSet::default();
        let mut constant: Option<BigInt> = None;
        for operand in operands {
            let nested = match operand.terms.as_slice() {
                [(term, coefficient)]
                    if operand.constant.is_zero() && coefficient.to_bigint() == BigInt::from(1) =>
                {
                    match self.term(*term)? {
                        Term::MinMax {
                            kind: nested_kind,
                            bits: nested_bits,
                            operands,
                        } if *nested_kind == kind && *nested_bits == bits => Some(operands.clone()),
                        _ => None,
                    }
                }
                _ => None,
            };
            for item in nested.unwrap_or_else(|| vec![operand.clone()]) {
                if !item.is_constant() {
                    if seen.insert(item.clone()) {
                        flat.push(item);
                    }
                } else {
                    let number = if kind.is_signed() {
                        item.constant.to_bigint()
                    } else {
                        Self::unsigned(item.constant.to_bigint(), bits)
                    };
                    if constant.as_ref().is_none_or(|old| {
                        if kind.is_maximum() {
                            number > *old
                        } else {
                            number < *old
                        }
                    }) {
                        constant = Some(number);
                    }
                }
            }
        }
        let mut ordered = Vec::new();
        if let Some(constant) = constant {
            ordered.push(self.constant(bits, constant)?);
        }
        if flat.len() + ordered.len() == 1 {
            return Ok(flat.into_iter().chain(ordered).next().expect("one operand"));
        }
        let mut ranked: Vec<_> = flat
            .into_iter()
            .map(|value| (self.rank(Factor::Sum(value.clone())), value))
            .collect();
        ranked.sort_by_key(|(rank, _)| *rank);
        ordered.extend(ranked.into_iter().map(|(_, value)| value));
        let term = self.intern(
            Term::MinMax {
                kind,
                bits,
                operands: ordered,
            },
            bits,
        );
        self.linear(bits, BigInt::zero(), [(term, BigInt::from(1))])
    }

    fn unsigned(value: BigInt, bits: u32) -> BigInt {
        value & ((BigInt::from(1) << bits) - 1)
    }
    /// Unsigned division by an integer encoded at the numerator's width.
    /// Zero divisors return None; no value is invented for undefined division.
    /// Division by one is a no-op; other symbolic numerators retain a quotient.
    pub fn unsigned_divide(
        &mut self,
        numerator: &Linear,
        divisor: impl Into<BigInt>,
    ) -> Result<Option<Linear>, RecurrenceError> {
        self.check(numerator)?;
        let divisor = Self::unsigned(divisor.into(), numerator.bits);
        if divisor.is_zero() {
            return Ok(None);
        }
        if divisor == BigInt::from(1) {
            return Ok(Some(numerator.clone()));
        }
        if numerator.is_constant() {
            return self
                .constant(
                    numerator.bits,
                    Self::unsigned(numerator.constant.to_bigint(), numerator.bits) / divisor,
                )
                .map(Some);
        }
        let term = self.intern(
            Term::Quotient {
                numerator: numerator.clone(),
                divisor,
            },
            numerator.bits,
        );
        self.linear(numerator.bits, BigInt::zero(), [(term, BigInt::from(1))])
            .map(Some)
    }
    /// A logical right shift with a source-width integer count. Out-of-range
    /// counts return None; a valid shift uses the same unsigned quotient term.
    pub fn logical_shift_right(
        &mut self,
        numerator: &Linear,
        shift: impl Into<BigInt>,
    ) -> Result<Option<Linear>, RecurrenceError> {
        use num_traits::ToPrimitive;
        self.check(numerator)?;
        let Some(shift) = Self::unsigned(shift.into(), numerator.bits)
            .to_u32()
            .filter(|shift| *shift < numerator.bits)
        else {
            return Ok(None);
        };
        self.unsigned_divide(numerator, BigInt::from(1) << shift)
    }
    /// AND with one contiguous run of set bits, represented as quotient,
    /// truncation and zero extension. Other masks return None. Zero/all-ones
    /// masks and constant numerators fold before constructing symbolic terms.
    pub fn mask_contiguous(
        &mut self,
        numerator: &Linear,
        mask: impl Into<BigInt>,
    ) -> Result<Option<Linear>, RecurrenceError> {
        self.check(numerator)?;
        let bits = numerator.bits;
        let mask = Self::unsigned(mask.into(), bits);
        if mask.is_zero() {
            return self.constant(bits, 0).map(Some);
        }
        if mask == (BigInt::from(1) << bits) - 1 {
            return Ok(Some(numerator.clone()));
        }
        let low = mask.trailing_zeros().expect("nonzero mask") as u32;
        let high = mask.bits() as u32;
        if mask != (BigInt::from(1) << high) - (BigInt::from(1) << low) {
            return Ok(None);
        }
        if numerator.is_constant() {
            return self
                .constant(bits, numerator.constant.to_bigint() & mask)
                .map(Some);
        }
        let mut shifted = if low == 0 {
            numerator.clone()
        } else {
            self.unsigned_divide(numerator, BigInt::from(1) << low)?
                .expect("valid power-of-two divisor")
        };
        let width = high - low;
        if width < bits {
            let narrow = self.truncate(&shifted, width)?;
            // Preserve the reference's explicit extension of a masked form,
            // including a symbolic numerator whose truncation became constant.
            let term = self.intern(
                Term::Extended {
                    value: narrow,
                    signed: false,
                    bits,
                    plain: false,
                },
                bits,
            );
            shifted = self.linear(bits, BigInt::zero(), [(term, BigInt::from(1))])?;
        }
        self.scale(&shifted, BigInt::from(1) << low).map(Some)
    }

    /// Python LSR's exact signed stride quotient. This recognizes identical
    /// forms (including zero/zero as identity), constants, or proportional
    /// single-term strides. It does not infer a quotient for general sums.
    pub fn exact_signed_quotient(
        &self,
        left: &Linear,
        right: &Linear,
    ) -> Result<Option<BigInt>, RecurrenceError> {
        self.check(left)?;
        self.check(right)?;
        if left.bits != right.bits {
            return Err(RecurrenceError::WidthMismatch {
                left: left.bits,
                right: right.bits,
            });
        }
        if left == right {
            return Ok(Some(BigInt::from(1)));
        }
        let pair = if right.is_constant() {
            if !left.is_constant() {
                return Ok(None);
            }
            Some((left.constant.to_bigint(), right.constant.to_bigint()))
        } else if left.constant.is_zero()
            && right.constant.is_zero()
            && let ([(a, ac)], [(b, bc)]) = (left.terms.as_slice(), right.terms.as_slice())
            && a == b
        {
            Some((ac.to_bigint(), bc.to_bigint()))
        } else {
            None
        };
        Ok(pair.and_then(|(a, b)| (!b.is_zero() && (&a % &b).is_zero()).then(|| a / b)))
    }

    /// Keep low bits of the *whole* form; wider native terms retain identity.
    pub fn truncate(&mut self, value: &Linear, bits: u32) -> Result<Linear, RecurrenceError> {
        self.check(value)?;
        Self::width(bits)?;
        if bits > value.bits {
            return Err(RecurrenceError::InvalidExtension {
                from: value.bits,
                to: bits,
            });
        }
        self.linear(
            bits,
            value.constant.to_bigint(),
            value
                .terms
                .iter()
                .map(|(term, coefficient)| (*term, coefficient.to_bigint())),
        )
    }
    /// Exact extension without distributing through arithmetic or assuming
    /// no-wrap. Constants fold; a symbolic form is retained as one arena term.
    pub fn extend(
        &mut self,
        value: &Linear,
        signed: bool,
        bits: u32,
    ) -> Result<Linear, RecurrenceError> {
        self.extend_as(value, signed, bits, false)
    }
    /// The extension of a value itself (Python's `Extended(value, ...)`): `value` is the form
    /// of one opaque value.
    pub fn extend_plain(
        &mut self,
        value: &Linear,
        signed: bool,
        bits: u32,
    ) -> Result<Linear, RecurrenceError> {
        self.extend_as(value, signed, bits, true)
    }
    /// Python's `extend_linear` for a form that is no recurrence to open: one value of the
    /// form's own width that is no pointer extends itself, anything else as a whole.
    pub fn extend_linear(
        &mut self,
        value: &Linear,
        signed: bool,
        bits: u32,
    ) -> Result<Linear, RecurrenceError> {
        let mut plain = false;
        if value.constant.is_zero()
            && let [(term, coefficient)] = value.terms.as_slice()
            && coefficient.to_bigint() == BigInt::from(1)
            && let Term::Value(source) = self.term(*term)?
        {
            let ty = self.module.resolve_type(self.module.value_type(*source)?)?;
            plain = !matches!(ty, Type::Pointer { .. } | Type::TypedPointer { .. })
                && self.value_bits(*source)? == Some(value.bits);
        }
        self.extend_as(value, signed, bits, plain)
    }
    /// Whether a term is an extension of the given kind of form.
    pub fn extend_as(
        &mut self,
        value: &Linear,
        signed: bool,
        bits: u32,
        plain: bool,
    ) -> Result<Linear, RecurrenceError> {
        self.check(value)?;
        Self::width(bits)?;
        if bits < value.bits {
            return Err(RecurrenceError::InvalidExtension {
                from: value.bits,
                to: bits,
            });
        }
        if bits == value.bits {
            return Ok(value.clone());
        }
        if value.is_constant() {
            let mut constant = value.constant.to_bigint();
            if !signed && constant < BigInt::zero() {
                constant += BigInt::from(1) << value.bits;
            }
            return self.constant(bits, constant);
        }
        let term = self.intern(
            Term::Extended {
                value: value.clone(),
                signed,
                bits,
                plain,
            },
            bits,
        );
        self.linear(bits, BigInt::zero(), [(term, BigInt::from(1))])
    }
}
