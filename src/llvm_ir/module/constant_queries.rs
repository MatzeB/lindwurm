//! Non-mutating classification of constant arrays and literal aggregate folding.
use super::integer_folding::{IntegerConstantFold, IntegerFolder};
use super::{Constant, IrError, Module, Opcode, Type, ValueId, ValueKind};
use crate::hash::{HashMap, HashSet};

/// The LLVM constant form of a literal array, without changing its graph.
/// Unevaluated marks expressions whose constant folding is not performed here.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ArrayConstantForm {
    Elements,
    Data,
    Zero,
    Undef,
    Poison,
    Unevaluated,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum LiteralCategory {
    Zero,
    Undef,
    Poison,
    Integer,
    Floating,
    Data,
    Other,
    Unevaluated,
}

fn data_element(ty: &Type) -> bool {
    matches!(
        ty,
        Type::Integer(8 | 16 | 32 | 64)
            | Type::Byte(8 | 16 | 32 | 64)
            | Type::Half
            | Type::BFloat
            | Type::Float
            | Type::Double
    )
}

impl Module {
    /// Whether a constant reaches an instruction or global/function/symbol
    /// user through ordinary constant users. Dead constant chains and metadata
    /// uses alone do not count, following LLVM's Constant::isConstantUsed.
    /// Constant, function, global, and indirect-symbol roots are supported.
    /// This does not establish that executing those users is reachable.
    pub fn constant_is_used(&self, constant: ValueId) -> Result<bool, IrError> {
        if !matches!(
            self.value(constant)?.kind,
            ValueKind::Constant
                | ValueKind::Function(_)
                | ValueKind::Global(_)
                | ValueKind::IndirectSymbol(_)
        ) {
            return Err(IrError::InvalidConstant);
        }
        let mut seen = HashSet::default();
        let mut pending = vec![constant];
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            for &slot in self.value(value)?.uses() {
                let operand = self.operand(slot)?;
                if operand.value != Some(value) {
                    return Err(IrError::BrokenLink);
                }
                match operand.owner {
                    super::OperandOwner::Constant(user) => pending.push(user),
                    super::OperandOwner::Instruction(_)
                    | super::OperandOwner::Global(_)
                    | super::OperandOwner::Function(_)
                    | super::OperandOwner::IndirectSymbol(_) => return Ok(true),
                    super::OperandOwner::Metadata(_)
                    | super::OperandOwner::MetadataAsValue(_)
                    | super::OperandOwner::DebugRecord(_) => {}
                }
            }
        }
        Ok(false)
    }

    /// Classify an array's literal/aggregate form using current operand links.
    /// Empty/all-zero, all-undef, and all-poison aggregates are recognized
    /// recursively. Scalar integer/floating data arrays are distinguished from
    /// ordinary element arrays, following LLVM's constant construction rules.
    /// Supported scalar integer expressions are folded for classification;
    /// other expressions yield Unevaluated. Values, slots, interning, names,
    /// and use lists are unchanged. Non-array/non-constant roots
    /// and missing links have explicit errors. Shared subgraphs are memoized.
    pub fn array_constant_form(&self, value: ValueId) -> Result<ArrayConstantForm, IrError> {
        let root = self.value(value)?;
        let ty = self
            .resolve_type(&self.types[root.ty])
            .map_err(|_| IrError::InvalidType)?;
        if !matches!(ty, Type::Array { .. }) {
            return Err(IrError::TypeMismatch);
        }
        if root.kind != ValueKind::Constant {
            return Err(IrError::InvalidConstant);
        }
        let category = self.literal_category(value)?;
        Ok(match category {
            LiteralCategory::Zero => ArrayConstantForm::Zero,
            LiteralCategory::Undef => ArrayConstantForm::Undef,
            LiteralCategory::Poison => ArrayConstantForm::Poison,
            LiteralCategory::Data => ArrayConstantForm::Data,
            LiteralCategory::Other if matches!(root.constant, Some(Constant::Aggregate(_))) => {
                ArrayConstantForm::Elements
            }
            LiteralCategory::Unevaluated => ArrayConstantForm::Unevaluated,
            _ => return Err(IrError::InvalidConstant),
        })
    }

    /// LLVM null/positive-zero classification without changing the value graph.
    /// Recognizes all-zero aggregate/data/splat constants and supported integer
    /// expressions as their normalized LLVM constants. Undef, poison, negative
    /// floating zero and symbol addresses are not null values. None means an
    /// expression could not be evaluated; missing links and invalid roots error.
    pub fn constant_is_null_value(&self, value: ValueId) -> Result<Option<bool>, IrError> {
        let category = self.literal_category(value)?;
        Ok(match category {
            LiteralCategory::Zero => Some(true),
            LiteralCategory::Unevaluated => None,
            _ => Some(false),
        })
    }

    fn literal_category(&self, root: ValueId) -> Result<LiteralCategory, IrError> {
        use LiteralCategory::*;
        let mut folder = IntegerFolder::new(self);
        let mut pending = vec![(root, false)];
        let mut active = HashSet::default();
        let mut memo = HashMap::default();
        while let Some((id, expanded)) = pending.pop() {
            if memo.contains_key(&id) {
                continue;
            }
            let value = self.value(id)?;
            let children = match &value.constant {
                Some(Constant::Aggregate(slots)) => slots.as_slice(),
                Some(Constant::Splat(slot)) => std::slice::from_ref(slot),
                Some(Constant::Cast { opcode, operand }) if null_preserving_cast(*opcode) => {
                    std::slice::from_ref(operand)
                }
                Some(Constant::GetElementPtr { operands, .. }) => operands.as_slice(),
                _ => &[],
            };
            if !expanded {
                if !active.insert(id) {
                    return Err(IrError::InvalidConstant);
                }
                pending.push((id, true));
                for &slot in children.iter().rev() {
                    pending.push((self.operand(slot)?.value.ok_or(IrError::BrokenLink)?, false));
                }
                continue;
            }
            let child_categories = children
                .iter()
                .map(|&slot| {
                    let child = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                    memo.get(&child).copied().ok_or(IrError::InvalidConstant)
                })
                .collect::<Result<Vec<_>, _>>()?;
            let category = match &value.constant {
                Some(Constant::Integer(integer)) if integer.is_zero() => Zero,
                Some(Constant::Integer(_) | Constant::Bool(true)) => Integer,
                Some(
                    Constant::Floating(0)
                    | Constant::Bool(false)
                    | Constant::Null
                    | Constant::TokenNone
                    | Constant::ZeroInitializer,
                ) => Zero,
                Some(Constant::Floating(_)) => Floating,
                Some(Constant::Undef) => Undef,
                Some(Constant::Poison) => Poison,
                Some(Constant::ByteString(bytes)) => {
                    if bytes.iter().all(|&byte| byte == 0) {
                        Zero
                    } else {
                        Data
                    }
                }
                Some(Constant::Aggregate(_)) => {
                    if child_categories.iter().all(|&category| category == Zero) {
                        Zero
                    } else if child_categories.iter().all(|&category| category == Undef) {
                        Undef
                    } else if child_categories.iter().all(|&category| category == Poison) {
                        Poison
                    } else if child_categories.contains(&Unevaluated) {
                        Unevaluated
                    } else if matches!(self.resolve_type(&self.types[value.ty]).map_err(|_| IrError::InvalidType)?, Type::Array { element, .. } if self.resolve_type(&self.types[*element]).is_ok_and(data_element))
                        && child_categories
                            .iter()
                            .all(|category| matches!(category, Zero | Integer | Floating))
                    {
                        Data
                    } else {
                        Other
                    }
                }
                Some(Constant::Splat(_)) => match child_categories[0] {
                    Zero => Zero,
                    Undef => Undef,
                    Poison => Poison,
                    Unevaluated => Unevaluated,
                    _ => Other,
                },
                Some(Constant::Cast { opcode, .. })
                    if null_preserving_cast(*opcode) && child_categories[0] == Zero =>
                {
                    Zero
                }
                Some(Constant::GetElementPtr { .. })
                    if child_categories.iter().all(|&category| category == Zero) =>
                {
                    Zero
                }
                Some(Constant::BlockAddress(_)) => Other,
                Some(_)
                    if matches!(
                        self.resolve_type(&self.types[value.ty])
                            .map_err(|_| IrError::InvalidType)?,
                        Type::Integer(_) | Type::Byte(_)
                    ) =>
                {
                    match folder.fold(id)? {
                        IntegerConstantFold::Value(integer) if integer.is_zero() => Zero,
                        IntegerConstantFold::Value(_) => Integer,
                        IntegerConstantFold::Undef => Undef,
                        IntegerConstantFold::Poison => Poison,
                        IntegerConstantFold::Unevaluated => Unevaluated,
                    }
                }
                Some(_) => Unevaluated,
                None if matches!(
                    value.kind,
                    ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)
                ) =>
                {
                    Other
                }
                None => return Err(IrError::InvalidConstant),
            };
            active.remove(&id);
            memo.insert(id, category);
        }
        memo.get(&root).copied().ok_or(IrError::InvalidConstant)
    }
}

// These casts map an exactly all-zero input to positive zero/null. In contrast,
// address-space casts may map null to a different bit pattern on the target.
fn null_preserving_cast(opcode: Opcode) -> bool {
    matches!(
        opcode,
        Opcode::Trunc
            | Opcode::ZExt
            | Opcode::SExt
            | Opcode::FPTrunc
            | Opcode::FPExt
            | Opcode::FPToUI
            | Opcode::FPToSI
            | Opcode::UIToFP
            | Opcode::SIToFP
            | Opcode::BitCast
            | Opcode::IntToPtr
            | Opcode::PtrToInt
    )
}
