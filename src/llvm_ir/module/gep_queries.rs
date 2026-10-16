//! GEP struct selectors shared by operand validation and layout analysis.
use super::{Constant, IntegerConstantFold, IrError, Module, Type, ValueId};
use num_bigint::BigInt;
use num_traits::ToPrimitive;

impl Module {
    /// Decode a scalar i32 or a uniform fixed vector of i32 struct selectors.
    /// Supported constant expressions fold before comparison. The result uses
    /// the unsigned i32 bit pattern; the caller checks the struct field bound.
    /// Undef, poison, symbolic, non-uniform, and scalable selectors are invalid.
    pub fn gep_struct_index(&self, value: ValueId) -> Result<usize, IrError> {
        let candidate = self.value(value)?;
        match &candidate.ty {
            Type::Integer(32) => self.scalar_struct_index(value),
            Type::Vector {
                count,
                scalable: false,
                element,
            } if *count > 0 && **element == Type::Integer(32) => match &candidate.constant {
                Some(Constant::ZeroInitializer) => Ok(0),
                Some(Constant::Aggregate(elements)) => {
                    let mut common = None;
                    for &slot in elements {
                        let member = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                        let field = self.scalar_struct_index(member)?;
                        if common.is_some_and(|previous| previous != field) {
                            return Err(IrError::InvalidGep);
                        }
                        common = Some(field);
                    }
                    common.ok_or(IrError::InvalidGep)
                }
                _ => Err(IrError::InvalidGep),
            },
            _ => Err(IrError::InvalidGep),
        }
    }

    fn scalar_struct_index(&self, value: ValueId) -> Result<usize, IrError> {
        if self.value(value)?.ty != Type::Integer(32) {
            return Err(IrError::InvalidGep);
        }
        let IntegerConstantFold::Value(integer) = self
            .fold_integer_constant(value)
            .map_err(|_| IrError::InvalidGep)?
        else {
            return Err(IrError::InvalidGep);
        };
        let mut number = integer.to_bigint();
        if number < BigInt::from(0_u8) {
            number += BigInt::from(1_u8) << 32;
        }
        number.to_usize().ok_or(IrError::InvalidGep)
    }
}
