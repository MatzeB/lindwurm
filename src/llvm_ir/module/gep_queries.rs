//! GEP struct selectors shared by operand validation and layout analysis.
use super::integer_folding::IntegerFolder;
use super::{IntegerConstantFold, IrError, Module, Type, ValueId};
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
            } if *count > 0 && **element == Type::Integer(32) => {
                let mut folder = IntegerFolder::new(self);
                let common = struct_field(
                    folder
                        .fold_lane(value, 0)
                        .map_err(|_| IrError::InvalidGep)?,
                )?;
                // A compact uniform expression does not need to materialize or
                // visit every lane, even for a very large fixed vector.
                if folder
                    .uniform_vector_expression(value)
                    .map_err(|_| IrError::InvalidGep)?
                {
                    return Ok(common);
                }
                for lane in 1..*count {
                    let field = struct_field(
                        folder
                            .fold_lane(value, lane)
                            .map_err(|_| IrError::InvalidGep)?,
                    )?;
                    if common != field {
                        return Err(IrError::InvalidGep);
                    }
                }
                Ok(common)
            }
            _ => Err(IrError::InvalidGep),
        }
    }

    fn scalar_struct_index(&self, value: ValueId) -> Result<usize, IrError> {
        if self.value(value)?.ty != Type::Integer(32) {
            return Err(IrError::InvalidGep);
        }
        struct_field(
            self.fold_integer_constant(value)
                .map_err(|_| IrError::InvalidGep)?,
        )
    }
}

fn struct_field(folded: IntegerConstantFold) -> Result<usize, IrError> {
    let IntegerConstantFold::Value(integer) = folded else {
        return Err(IrError::InvalidGep);
    };
    let mut number = integer.to_bigint();
    if number < BigInt::from(0_u8) {
        number += BigInt::from(1_u8) << 32;
    }
    number.to_usize().ok_or(IrError::InvalidGep)
}
