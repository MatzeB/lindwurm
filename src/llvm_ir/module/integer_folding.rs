//! Integer scalar/lane constant-expression folding without graph mutation.
use super::{
    Constant, ConstantPredicate, IcmpPredicate, IntegerValue, IrError, Module, Opcode, OperandId,
    Type, ValueId, ValueKind,
};
use crate::hash::{HashMap, HashSet};
use num_bigint::BigInt;
use num_traits::{ToPrimitive, Zero};

/// A replacement/refinement following LLVM's constant construction rules.
/// Values use the module's signed, width-normalized IntegerValue convention
/// (including -1 for i1 true). Unevaluated preserves symbolic/unsupported forms.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum IntegerConstantFold {
    Value(IntegerValue),
    Undef,
    Poison,
    Unevaluated,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
struct FoldKey {
    value: ValueId,
    lane: Option<u64>,
}

enum ElementFold {
    Ready(IntegerConstantFold),
    Need(FoldKey),
}

#[derive(Clone, Copy)]
enum PoisonMaskForm {
    Scanning { next: u64, unknown: bool },
    All,
    Mixed,
    Unevaluated,
}

pub(super) struct IntegerFolder<'a> {
    module: &'a Module,
    memo: HashMap<FoldKey, IntegerConstantFold>,
    poison_masks: HashMap<ValueId, PoisonMaskForm>,
}

fn width(module: &Module, key: FoldKey) -> Result<Option<u32>, IrError> {
    let ty = module
        .resolve_type(module.value_type(key.value)?)
        .map_err(|_| IrError::InvalidType)?;
    let ty = match (key.lane, ty) {
        (Some(lane), Type::Vector { count, element, .. }) if lane < *count => {
            &module.types[*element]
        }
        (Some(_), _) => return Err(IrError::InvalidAggregateIndex),
        (None, ty) => ty,
    };
    Ok(match ty {
        Type::Integer(bits) | Type::Byte(bits) => Some(*bits),
        _ => None,
    })
}
fn value(bits: u32, raw: BigInt) -> IntegerConstantFold {
    IntegerConstantFold::Value(IntegerValue::from_bigint(
        &IntegerValue::normalize_bigint(raw, bits).expect("validated integer width"),
    ))
}
fn unsigned(integer: &IntegerValue, bits: u32) -> BigInt {
    let signed = integer.to_bigint();
    if signed < BigInt::zero() {
        signed + (BigInt::from(1_u8) << bits)
    } else {
        signed
    }
}

impl Module {
    /// Fold a scalar integer constant to a legal replacement, without editing IR.
    /// Arithmetic uses arbitrary precision and wraps at the declared width.
    /// Undef choices and literal no-wrap refinements follow LLVM's constant
    /// constructors: flagged literal overflow can fold to a wrapped value.
    /// This is constant folding, so the result may refine poison/undef behavior.
    /// The root must be a scalar integer constant. Integer results depending on
    /// symbolic pointers or unsupported expressions may be Unevaluated.
    /// Extractelement follows a folded index into supported vector expressions.
    pub fn fold_integer_constant(&self, root: ValueId) -> Result<IntegerConstantFold, IrError> {
        let Some(bits) = width(
            self,
            FoldKey {
                value: root,
                lane: None,
            },
        )?
        else {
            return Err(IrError::TypeMismatch);
        };
        let constant = self.value(root)?;
        if constant.kind != ValueKind::Constant {
            return Err(IrError::InvalidConstant);
        }
        // A literal needs no folder: analyses ask for the same few literals over and over.
        if let Some(Constant::Integer(integer)) = constant.constant() {
            return Ok(value(bits, integer.to_bigint()));
        }
        IntegerFolder::new(self).fold(root)
    }

    /// Fold one integer vector lane without materializing or modifying the vector.
    /// `lane` must be in the fixed count or known minimum scalable group.
    /// Literal aggregates/splats, lane-wise integer arithmetic/comparisons,
    /// truncation, insertelement/shufflevector, and integer lane bitcasts are supported.
    /// Unsupported expressions (including lane repacking) return Unevaluated.
    pub fn fold_integer_vector_lane(
        &self,
        root: ValueId,
        lane: u64,
    ) -> Result<IntegerConstantFold, IrError> {
        let candidate = self.value(root)?;
        if !matches!(self.types[candidate.ty], Type::Vector { element, .. } if matches!(self.types[element], Type::Integer(_) | Type::Byte(_)))
        {
            return Err(IrError::TypeMismatch);
        }
        width(
            self,
            FoldKey {
                value: root,
                lane: Some(lane),
            },
        )?;
        if candidate.kind != ValueKind::Constant {
            return Err(IrError::InvalidConstant);
        }
        IntegerFolder::new(self).fold_lane(root, lane)
    }
}

impl<'a> IntegerFolder<'a> {
    pub(super) fn new(module: &'a Module) -> Self {
        Self {
            module,
            memo: HashMap::default(),
            poison_masks: HashMap::default(),
        }
    }

    pub(super) fn fold(&mut self, root: ValueId) -> Result<IntegerConstantFold, IrError> {
        self.fold_key(FoldKey {
            value: root,
            lane: None,
        })
    }

    pub(super) fn fold_lane(
        &mut self,
        root: ValueId,
        lane: u64,
    ) -> Result<IntegerConstantFold, IrError> {
        self.fold_key(FoldKey {
            value: root,
            lane: Some(lane),
        })
    }

    fn fold_key(&mut self, root: FoldKey) -> Result<IntegerConstantFold, IrError> {
        let mut pending = vec![(root, false)];
        let mut active = HashSet::default();
        while let Some((id, expanded)) = pending.pop() {
            if self.memo.contains_key(&id) {
                continue;
            }
            let module = self.module;
            let node = module.value(id.value)?;
            if let Some(Constant::VectorOperation { opcode, operands }) = node.constant()
                && matches!(
                    (opcode, id.lane),
                    (Opcode::ExtractElement, None)
                        | (Opcode::InsertElement | Opcode::ShuffleVector, Some(_))
                )
            {
                if !expanded && !active.insert(id) {
                    return Err(IrError::InvalidConstant);
                }
                let next = if *opcode == Opcode::ShuffleVector {
                    self.shuffle_operation(id, operands)?
                } else {
                    self.element_operation(id, opcode, operands)?
                };
                match next {
                    ElementFold::Ready(folded) => {
                        self.memo.insert(id, folded);
                        active.remove(&id);
                    }
                    ElementFold::Need(input) => {
                        pending.push((id, true));
                        pending.push((input, false));
                    }
                }
                continue;
            }
            let mut child_lane = id.lane;
            let children = match node.constant() {
                Some(Constant::Aggregate(slots)) if id.lane.is_some() => {
                    child_lane = None;
                    let lane = usize::try_from(id.lane.unwrap())
                        .map_err(|_| IrError::InvalidAggregateIndex)?;
                    std::slice::from_ref(slots.get(lane).ok_or(IrError::InvalidAggregateIndex)?)
                }
                Some(Constant::Splat(slot)) if id.lane.is_some() => {
                    child_lane = None;
                    std::slice::from_ref(slot)
                }
                Some(
                    Constant::Binary { operands, .. }
                    | Constant::Compare {
                        predicate: ConstantPredicate::Integer(_),
                        operands,
                    },
                ) => operands.as_slice(),
                Some(Constant::Cast { opcode, operand }) => {
                    let source = self
                        .module
                        .operand(*operand)?
                        .value
                        .ok_or(IrError::BrokenLink)?;
                    // Lane repacking and vector pointer/FP casts need a broader
                    // evaluator; do not assume the same numeric lane maps across.
                    let types = &self.module.types;
                    let supported = match (
                        id.lane,
                        &types[node.ty],
                        &types[self.module.value(source)?.ty],
                    ) {
                        (None, _, _) => true,
                        (
                            Some(_),
                            Type::Vector {
                                count: a,
                                scalable: sa,
                                element: ea,
                            },
                            Type::Vector {
                                count: b,
                                scalable: sb,
                                element: eb,
                            },
                        ) if a == b
                            && sa == sb
                            && matches!(types[*ea], Type::Integer(_) | Type::Byte(_))
                            && matches!(types[*eb], Type::Integer(_) | Type::Byte(_)) =>
                        {
                            *opcode == Opcode::Trunc || *opcode == Opcode::BitCast && ea == eb
                        }
                        _ => false,
                    };
                    if supported {
                        std::slice::from_ref(operand)
                    } else {
                        &[]
                    }
                }
                _ => &[],
            };
            if !expanded {
                if !active.insert(id) {
                    return Err(IrError::InvalidConstant);
                }
                pending.push((id, true));
                for &slot in children.iter().rev() {
                    pending.push((
                        FoldKey {
                            value: self
                                .module
                                .operand(slot)?
                                .value
                                .ok_or(IrError::BrokenLink)?,
                            lane: child_lane,
                        },
                        false,
                    ));
                }
                continue;
            }
            let inputs = children
                .iter()
                .map(|&slot| {
                    Ok(FoldKey {
                        value: self
                            .module
                            .operand(slot)?
                            .value
                            .ok_or(IrError::BrokenLink)?,
                        lane: child_lane,
                    })
                })
                .collect::<Result<Vec<_>, _>>()?;
            let bits = width(self.module, id)?;
            use IntegerConstantFold::*;
            let folded = match (node.constant(), bits) {
                (Some(Constant::Poison), _) => Poison,
                (Some(Constant::Undef), _) => Undef,
                (Some(Constant::Integer(integer)), Some(bits)) => value(bits, integer.to_bigint()),
                (Some(Constant::Bool(boolean)), Some(bits)) => {
                    value(bits, BigInt::from(u8::from(*boolean)))
                }
                (Some(Constant::ZeroInitializer), Some(bits)) => value(bits, BigInt::zero()),
                (Some(Constant::Aggregate(_) | Constant::Splat(_)), Some(_))
                    if id.lane.is_some() =>
                {
                    self.memo[&inputs[0]].clone()
                }
                (Some(Constant::Binary { opcode, .. }), Some(bits)) => {
                    self.binary(opcode, bits, &inputs)?
                }
                (
                    Some(Constant::Compare {
                        predicate: ConstantPredicate::Integer(predicate),
                        ..
                    }),
                    Some(bits),
                ) => self.compare(*predicate, bits, &inputs)?,
                (Some(Constant::Cast { opcode, .. }), Some(bits)) if !inputs.is_empty() => {
                    self.cast(opcode, bits, inputs[0])?
                }
                _ => Unevaluated,
            };
            self.memo.insert(id, folded);
            active.remove(&id);
        }
        self.memo
            .get(&root)
            .cloned()
            .ok_or(IrError::InvalidConstant)
    }

    // These forms admit the same folded value in every runtime lane. An
    // insertion can make even the known minimum group look uniform while
    // leaving later runtime lanes different, so lane sampling is insufficient.
    pub(super) fn uniform_vector_expression(&self, root: ValueId) -> Result<bool, IrError> {
        let mut pending = vec![root];
        let mut seen = HashSet::default();
        while let Some(id) = pending.pop() {
            if !seen.insert(id) {
                continue;
            }
            let value = self.module.value(id)?;
            let Type::Vector {
                count, scalable, ..
            } = &self.module.types[value.ty]
            else {
                return Ok(false);
            };
            let slots = match value.constant() {
                Some(
                    Constant::ZeroInitializer
                    | Constant::Undef
                    | Constant::Poison
                    | Constant::Splat(_),
                ) => continue,
                // A validated scalable shuffle selects lane zero everywhere
                // or has a wholly undef/poison mask, even for nonuniform inputs.
                Some(Constant::VectorOperation {
                    opcode: Opcode::ShuffleVector,
                    ..
                }) if *scalable => continue,
                Some(Constant::Binary { operands, .. } | Constant::Compare { operands, .. }) => {
                    operands.as_slice()
                }
                Some(Constant::Cast {
                    opcode: Opcode::Trunc | Opcode::BitCast,
                    operand,
                }) => {
                    let source = self
                        .module
                        .operand(*operand)?
                        .value
                        .ok_or(IrError::BrokenLink)?;
                    if !matches!(self.module.value_type(source)?, Type::Vector { count: n, scalable: s, .. } if n == count && s == scalable)
                    {
                        return Ok(false);
                    }
                    std::slice::from_ref(operand)
                }
                _ => return Ok(false),
            };
            for &slot in slots {
                pending.push(
                    self.module
                        .operand(slot)?
                        .value
                        .ok_or(IrError::BrokenLink)?,
                );
            }
        }
        Ok(true)
    }

    fn follow(&self, key: FoldKey) -> ElementFold {
        match self.memo.get(&key) {
            Some(folded) => ElementFold::Ready(folded.clone()),
            None => ElementFold::Need(key),
        }
    }

    // Index folding may reveal a new lane dependency. Resuming the parent
    // frame resolves that dependency without recursing through expression DAGs.
    fn element_operation(
        &self,
        key: FoldKey,
        opcode: &Opcode,
        slots: &[OperandId],
    ) -> Result<ElementFold, IrError> {
        use IntegerConstantFold::*;
        let input = |slot| -> Result<ValueId, IrError> {
            self.module.operand(slot)?.value.ok_or(IrError::BrokenLink)
        };
        let (vector, element, index) = match (opcode, slots) {
            (Opcode::ExtractElement, [vector, index]) => (input(*vector)?, None, input(*index)?),
            (Opcode::InsertElement, [vector, element, index]) => {
                (input(*vector)?, Some(input(*element)?), input(*index)?)
            }
            _ => return Err(IrError::InvalidOperandCount),
        };
        let vector_value = self.module.value(vector)?;
        let Type::Vector {
            count, scalable, ..
        } = &self.module.types[vector_value.ty]
        else {
            return Err(IrError::TypeMismatch);
        };
        let ready = |value| Ok(ElementFold::Ready(value));
        if *opcode == Opcode::ExtractElement
            && matches!(vector_value.constant(), Some(Constant::Poison))
        {
            return ready(Poison);
        }
        let index = FoldKey {
            value: index,
            lane: None,
        };
        let Some(folded) = self.memo.get(&index) else {
            return Ok(ElementFold::Need(index));
        };
        if matches!(folded, Undef) {
            return ready(Poison);
        }
        // Its constructor refines insertion of zero into a zero vector back
        // to that vector, before testing a known/poison/oversized index. Undef
        // indices are handled above and produce poison first.
        if let Some(element) = element
            && matches!(vector_value.constant(), Some(Constant::ZeroInitializer))
        {
            let element = FoldKey {
                value: element,
                lane: None,
            };
            let Some(folded_element) = self.memo.get(&element) else {
                return Ok(ElementFold::Need(element));
            };
            if matches!(folded_element, Value(integer) if integer.to_bigint().is_zero()) {
                return Ok(self.follow(FoldKey {
                    value: vector,
                    lane: key.lane,
                }));
            }
        }
        // LLVM permits this undef refinement even for a poison or unknown index.
        if *opcode == Opcode::ExtractElement
            && matches!(vector_value.constant(), Some(Constant::Undef))
        {
            return ready(Undef);
        }
        let number = match folded {
            Poison => return ready(Poison),
            Unevaluated => return ready(Unevaluated),
            Value(integer) => unsigned(
                integer,
                width(self.module, index)?.ok_or(IrError::TypeMismatch)?,
            ),
            Undef => unreachable!(),
        };
        if number >= BigInt::from(*count) {
            // The runtime length of a scalable vector is unknown beyond its
            // minimum group, so an index here is not provably out of bounds.
            return ready(if *scalable { Unevaluated } else { Poison });
        }
        let lane = number.to_u64().ok_or(IrError::InvalidAggregateIndex)?;
        let selected = match element {
            Some(element) if key.lane == Some(lane) => FoldKey {
                value: element,
                lane: None,
            },
            Some(_) => FoldKey {
                value: vector,
                lane: key.lane,
            },
            None => FoldKey {
                value: vector,
                lane: Some(lane),
            },
        };
        Ok(self.follow(selected))
    }

    fn shuffle_operation(
        &mut self,
        key: FoldKey,
        slots: &[OperandId],
    ) -> Result<ElementFold, IrError> {
        use IntegerConstantFold::*;
        let [left, right, mask] = slots else {
            return Err(IrError::InvalidOperandCount);
        };
        let input = |slot| -> Result<ValueId, IrError> {
            self.module.operand(slot)?.value.ok_or(IrError::BrokenLink)
        };
        let (left, right, mask) = (input(*left)?, input(*right)?, input(*mask)?);
        let Type::Vector {
            count, scalable, ..
        } = *self.module.value_type(left)?
        else {
            return Err(IrError::TypeMismatch);
        };
        let mask_lane = FoldKey {
            value: mask,
            lane: key.lane,
        };
        let Some(selector) = self.memo.get(&mask_lane) else {
            return Ok(ElementFold::Need(mask_lane));
        };
        let selector = match selector {
            Undef | Poison if scalable => return Ok(ElementFold::Ready(Poison)),
            Undef | Poison => {
                if self.uniform_vector_expression(mask)? {
                    return Ok(ElementFold::Ready(Poison));
                }
                let Type::Vector { count, .. } = *self.module.value_type(mask)? else {
                    return Err(IrError::TypeMismatch);
                };
                return Ok(self.poison_mask_lane(mask, count));
            }
            Unevaluated => return Ok(ElementFold::Ready(Unevaluated)),
            Value(integer) => unsigned(integer, 32),
        };
        if scalable && !selector.is_zero() || selector >= BigInt::from(count) * 2_u8 {
            return Err(IrError::InvalidShuffleMask);
        }
        let selector = selector.to_u64().ok_or(IrError::InvalidShuffleMask)?;
        let (vector, lane) = if selector < count {
            (left, selector)
        } else {
            (right, selector - count)
        };
        Ok(self.follow(FoldKey {
            value: vector,
            lane: Some(lane),
        }))
    }

    // LLVM refines masked-off lanes to undef in a mixed fixed mask, while an
    // entirely masked-off shuffle becomes poison. Cache scan progress so a
    // demand for that classification visits each mask lane at most once.
    fn poison_mask_lane(&mut self, mask: ValueId, count: u64) -> ElementFold {
        use IntegerConstantFold::*;
        loop {
            let state = self
                .poison_masks
                .get(&mask)
                .copied()
                .unwrap_or(PoisonMaskForm::Scanning {
                    next: 0,
                    unknown: false,
                });
            let PoisonMaskForm::Scanning { next, unknown } = state else {
                return ElementFold::Ready(match state {
                    PoisonMaskForm::All => Poison,
                    PoisonMaskForm::Mixed => Undef,
                    PoisonMaskForm::Unevaluated => Unevaluated,
                    PoisonMaskForm::Scanning { .. } => unreachable!(),
                });
            };
            if next == count {
                self.poison_masks.insert(
                    mask,
                    if unknown {
                        PoisonMaskForm::Unevaluated
                    } else {
                        PoisonMaskForm::All
                    },
                );
                continue;
            }
            let key = FoldKey {
                value: mask,
                lane: Some(next),
            };
            let Some(lane) = self.memo.get(&key) else {
                self.poison_masks.insert(mask, state);
                return ElementFold::Need(key);
            };
            let state = match lane {
                Value(_) => PoisonMaskForm::Mixed,
                Undef | Poison => PoisonMaskForm::Scanning {
                    next: next + 1,
                    unknown,
                },
                Unevaluated => PoisonMaskForm::Scanning {
                    next: next + 1,
                    unknown: true,
                },
            };
            self.poison_masks.insert(mask, state);
        }
    }

    fn binary(
        &self,
        opcode: &Opcode,
        bits: u32,
        inputs: &[FoldKey],
    ) -> Result<IntegerConstantFold, IrError> {
        use IntegerConstantFold::*;
        let [left, right] = inputs else {
            return Err(IrError::InvalidOperandCount);
        };
        let lhs = &self.memo[left];
        let rhs = &self.memo[right];
        let numeric = |folded: &IntegerConstantFold| match folded {
            Value(integer) => Some(unsigned(integer, bits)),
            _ => None,
        };
        let a = numeric(lhs);
        let b = numeric(rhs);
        // LLVM simplifies identities before handling undef. No-wrap flags on
        // literal inputs are refined by its constant constructors, not retained
        // as a poison result; expressions in this graph keep their flags intact.
        if b.as_ref().is_some_and(BigInt::is_zero)
            && matches!(
                opcode,
                Opcode::Add | Opcode::Sub | Opcode::Shl | Opcode::Xor
            )
            || b.as_ref().is_some_and(|b| *b == BigInt::from(1_u8)) && *opcode == Opcode::Mul
        {
            return Ok(lhs.clone());
        }
        if a.as_ref().is_some_and(BigInt::is_zero) && matches!(opcode, Opcode::Add | Opcode::Xor)
            || a.as_ref().is_some_and(|a| *a == BigInt::from(1_u8)) && *opcode == Opcode::Mul
        {
            return Ok(rhs.clone());
        }
        if matches!(lhs, Poison) || matches!(rhs, Poison) {
            return Ok(Poison);
        }
        if matches!(lhs, Unevaluated) || matches!(rhs, Unevaluated) {
            return Ok(Unevaluated);
        }
        if matches!(lhs, Undef) || matches!(rhs, Undef) {
            return Ok(match opcode {
                Opcode::Xor if matches!((lhs, rhs), (Undef, Undef)) => value(bits, BigInt::zero()),
                Opcode::Add | Opcode::Sub | Opcode::Xor => Undef,
                Opcode::Mul if matches!((lhs, rhs), (Undef, Undef)) => Undef,
                Opcode::Mul
                    if a.as_ref()
                        .or(b.as_ref())
                        .is_some_and(|n| (n & BigInt::from(1_u8)) != BigInt::zero()) =>
                {
                    Undef
                }
                Opcode::Mul => value(bits, BigInt::zero()),
                Opcode::Shl if matches!(rhs, Undef) => Poison,
                Opcode::Shl => value(bits, BigInt::zero()),
                _ => Unevaluated,
            });
        }
        let (Some(a), Some(b)) = (a, b) else {
            return Ok(Unevaluated);
        };
        Ok(match opcode {
            Opcode::Add => value(bits, a + b),
            Opcode::Sub => value(bits, a - b),
            Opcode::Mul => value(bits, a * b),
            Opcode::Xor => value(bits, a ^ b),
            Opcode::Shl if b >= BigInt::from(bits) => Poison,
            Opcode::Shl => value(bits, a << b.to_usize().ok_or(IrError::InvalidConstant)?),
            _ => Unevaluated,
        })
    }

    fn compare(
        &self,
        predicate: IcmpPredicate,
        bits: u32,
        inputs: &[FoldKey],
    ) -> Result<IntegerConstantFold, IrError> {
        use IntegerConstantFold::*;
        let [left, right] = inputs else {
            return Err(IrError::InvalidOperandCount);
        };
        let lhs = &self.memo[left];
        let rhs = &self.memo[right];
        if matches!(lhs, Poison) || matches!(rhs, Poison) {
            return Ok(Poison);
        }
        if matches!(lhs, Unevaluated) || matches!(rhs, Unevaluated) {
            return Ok(Unevaluated);
        }
        let equal_result = matches!(
            predicate,
            IcmpPredicate::Eq
                | IcmpPredicate::Uge
                | IcmpPredicate::Ule
                | IcmpPredicate::Sge
                | IcmpPredicate::Sle
        );
        if matches!(lhs, Undef) || matches!(rhs, Undef) {
            return Ok(
                if matches!(predicate, IcmpPredicate::Eq | IcmpPredicate::Ne)
                    || matches!((lhs, rhs), (Undef, Undef))
                {
                    Undef
                } else {
                    value(bits, BigInt::from(u8::from(equal_result)))
                },
            );
        }
        let (Value(a), Value(b)) = (lhs, rhs) else {
            return Ok(Unevaluated);
        };
        let source_bits = width(self.module, *left)?.ok_or(IrError::TypeMismatch)?;
        let ua = unsigned(a, source_bits);
        let ub = unsigned(b, source_bits);
        let yes = match predicate {
            IcmpPredicate::Eq => a == b,
            IcmpPredicate::Ne => a != b,
            IcmpPredicate::Ugt => ua > ub,
            IcmpPredicate::Uge => ua >= ub,
            IcmpPredicate::Ult => ua < ub,
            IcmpPredicate::Ule => ua <= ub,
            IcmpPredicate::Sgt => a > b,
            IcmpPredicate::Sge => a >= b,
            IcmpPredicate::Slt => a < b,
            IcmpPredicate::Sle => a <= b,
        };
        Ok(value(bits, BigInt::from(u8::from(yes))))
    }

    fn cast(
        &self,
        opcode: &Opcode,
        bits: u32,
        input: FoldKey,
    ) -> Result<IntegerConstantFold, IrError> {
        use IntegerConstantFold::*;
        let source = self.module.value(input.value)?;
        match &self.memo[&input] {
            Poison => return Ok(Poison),
            Undef => return Ok(Undef),
            _ => {}
        }
        Ok(match (opcode, source.constant(), &self.memo[&input]) {
            (Opcode::Trunc | Opcode::BitCast, _, Value(integer)) => {
                value(bits, integer.to_bigint())
            }
            (Opcode::BitCast, Some(Constant::Floating(raw)), _)
                if *raw == 0
                    || self
                        .module
                        .resolve_type(&self.module.types[source.ty])
                        .map_err(|_| IrError::InvalidType)?
                        != &Type::PpcFp128 =>
            {
                value(bits, BigInt::from(*raw))
            }
            (Opcode::PtrToInt, Some(Constant::Null | Constant::ZeroInitializer), _) => {
                value(bits, BigInt::zero())
            }
            _ => Unevaluated,
        })
    }
}
