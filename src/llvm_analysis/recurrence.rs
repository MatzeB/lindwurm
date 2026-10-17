//! Shared modular expression algebra for recurrence analysis and LSR formulas.
//!
//! Forms are exact modulo their width. They carry neither no-wrap facts nor
//! termination proofs. The context borrows the module, preventing graph edits
//! during analysis. Consuming it into ExpressionData releases that borrow
//! while retaining owned terms for expansion.
use crate::llvm_ir::{
    DataLayout, IntegerValue, IrError, LayoutError, Module, Type, TypeQueryError, ValueId,
};
use num_bigint::BigInt;
use num_traits::Zero;
use std::collections::{BTreeMap, HashMap};
use std::sync::atomic::{AtomicU64, Ordering};
mod analysis;
pub use analysis::{Expression, LoopRecurrences};

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RecurrenceError {
    Ir(IrError),
    Layout(LayoutError),
    Type(TypeQueryError),
    InvalidWidth(u32),
    InvalidLoop(crate::llvm_ir::BlockId),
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

/// Interned terms needed by the first recurrence-algebra slice. Extensions
/// retain the *whole* source form and its width; extending a truncated value
/// must not accidentally recover the original wider value.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Term {
    Value(ValueId),
    Extended {
        value: Linear,
        signed: bool,
        bits: u32,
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
pub struct ExpressionData {
    owner: u64,
    terms: Vec<Term>,
    widths: Vec<u32>,
}
impl ExpressionData {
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
    interned: HashMap<Term, TermId>,
}
impl<'m> RecurrenceExpressions<'m> {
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
            },
            interned: HashMap::new(),
        }
    }
    /// Consume the context, releasing its module/layout borrows and moving the
    /// term arena without cloning it. Existing owned Linear roots stay valid.
    pub fn into_data(self) -> ExpressionData {
        self.data
    }
    pub fn term_count(&self) -> usize {
        self.data.term_count()
    }
    pub fn term(&self, id: TermId) -> Result<&Term, RecurrenceError> {
        self.data.term(id)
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
        if let Some(&id) = self.interned.get(&term) {
            return id;
        }
        let id = TermId {
            owner: self.data.owner,
            index: self.data.terms.len(),
        };
        self.interned.insert(term.clone(), id);
        self.data.terms.push(term);
        self.data.widths.push(bits);
        id
    }
    /// Scalar integer and pointer widths use native types and the supplied
    /// target layout. Other types are outside this expression domain.
    pub fn value_bits(&self, value: ValueId) -> Result<Option<u32>, RecurrenceError> {
        let ty = self.module.resolve_type(&self.module.value(value)?.ty)?;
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
    pub fn constant(&self, bits: u32, value: impl Into<BigInt>) -> Result<Linear, RecurrenceError> {
        self.linear(bits, value.into(), [])
    }
    /// Canonicalize coefficients in context order. Duplicate terms combine
    /// before wrapping; modulo-zero coefficients disappear. All links/widths
    /// are checked even for terms whose coefficients eventually vanish.
    /// Narrower terms require an explicit extension, never an implicit cast.
    pub fn linear(
        &self,
        bits: u32,
        constant: BigInt,
        terms: impl IntoIterator<Item = (TermId, BigInt)>,
    ) -> Result<Linear, RecurrenceError> {
        Self::width(bits)?;
        let mut combined = BTreeMap::<TermId, BigInt>::new();
        for (term, factor) in terms {
            self.term(term)?;
            let term_bits = self.data.widths[term.index];
            if bits > term_bits {
                return Err(RecurrenceError::InvalidExtension {
                    from: term_bits,
                    to: bits,
                });
            }
            *combined.entry(term).or_default() += factor;
        }
        let terms = combined
            .into_iter()
            .filter_map(|(term, coefficient)| {
                let coefficient = Self::normalized(coefficient, bits);
                (!coefficient.is_zero()).then_some((term, coefficient))
            })
            .collect();
        Ok(Linear {
            owner: self.data.owner,
            bits,
            constant: Self::normalized(constant, bits),
            terms,
        })
    }
    /// `left + factor * right`, with exactly matching modular widths.
    pub fn add(
        &self,
        left: &Linear,
        right: &Linear,
        factor: impl Into<BigInt>,
    ) -> Result<Linear, RecurrenceError> {
        self.check(left)?;
        self.check(right)?;
        if left.bits != right.bits {
            return Err(RecurrenceError::WidthMismatch {
                left: left.bits,
                right: right.bits,
            });
        }
        let factor = factor.into();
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
        &self,
        value: &Linear,
        factor: impl Into<BigInt>,
    ) -> Result<Linear, RecurrenceError> {
        self.check(value)?;
        let factor = factor.into();
        self.linear(
            value.bits,
            value.constant.to_bigint() * &factor,
            value
                .terms
                .iter()
                .map(|(term, coefficient)| (*term, coefficient.to_bigint() * &factor)),
        )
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
    pub fn truncate(&self, value: &Linear, bits: u32) -> Result<Linear, RecurrenceError> {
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
            },
            bits,
        );
        self.linear(bits, BigInt::zero(), [(term, BigInt::from(1))])
    }
}
