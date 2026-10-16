//! Integer scalar/lane constant-expression folding without graph mutation.
use super::{
    Constant, ConstantPredicate, IcmpPredicate, IntegerValue, IrError, Module, Opcode, Type,
    ValueId, ValueKind,
};
use num_bigint::BigInt;
use num_traits::{ToPrimitive, Zero};
use std::collections::{HashMap, HashSet};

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

pub(super) struct IntegerFolder<'a> {
    module: &'a Module,
    memo: HashMap<FoldKey, IntegerConstantFold>,
}

fn width(module: &Module, key: FoldKey) -> Result<Option<u32>, IrError> {
    let ty = module
        .resolve_type(&module.value(key.value)?.ty)
        .map_err(|_| IrError::InvalidType)?;
    let ty = match (key.lane, ty) {
        (Some(lane), Type::Vector { count, element, .. }) if lane < *count => element.as_ref(),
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
    /// symbolic pointers, vectors, or unsupported expressions may be Unevaluated.
    pub fn fold_integer_constant(&self, root: ValueId) -> Result<IntegerConstantFold, IrError> {
        if width(
            self,
            FoldKey {
                value: root,
                lane: None,
            },
        )?
        .is_none()
        {
            return Err(IrError::TypeMismatch);
        }
        if self.value(root)?.kind != ValueKind::Constant {
            return Err(IrError::InvalidConstant);
        }
        IntegerFolder::new(self).fold(root)
    }

    /// Fold one integer vector lane without materializing or modifying the vector.
    /// `lane` must be in the fixed count or known minimum scalable group.
    /// Literal aggregates/splats, lane-wise integer arithmetic/comparisons,
    /// truncation, and equal-width integer lane bitcasts are supported.
    /// Unsupported expressions (including lane repacking) return Unevaluated.
    pub fn fold_integer_vector_lane(
        &self,
        root: ValueId,
        lane: u64,
    ) -> Result<IntegerConstantFold, IrError> {
        let candidate = self.value(root)?;
        if !matches!(&candidate.ty, Type::Vector { element, .. } if matches!(element.as_ref(), Type::Integer(_) | Type::Byte(_)))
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
            memo: HashMap::new(),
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
        let mut active = HashSet::new();
        while let Some((id, expanded)) = pending.pop() {
            if self.memo.contains_key(&id) {
                continue;
            }
            let node = self.module.value(id.value)?;
            let mut child_lane = id.lane;
            let children = match &node.constant {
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
                    let supported = match (id.lane, &node.ty, &self.module.value(source)?.ty) {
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
                            && matches!(ea.as_ref(), Type::Integer(_) | Type::Byte(_))
                            && matches!(eb.as_ref(), Type::Integer(_) | Type::Byte(_)) =>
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
            let folded = match (&node.constant, bits) {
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
        Ok(match (opcode, &source.constant, &self.memo[&input]) {
            (Opcode::Trunc | Opcode::BitCast, _, Value(integer)) => {
                value(bits, integer.to_bigint())
            }
            (Opcode::BitCast, Some(Constant::Floating(raw)), _)
                if *raw == 0
                    || self
                        .module
                        .resolve_type(&source.ty)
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
