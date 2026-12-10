//! Exact numeric floating construction without depending on assembly parsing.
use super::*;

impl Module {
    /// Intern an exactly represented mathematical integer as a floating literal.
    /// Half, bfloat, float, double, x87 and IEEE fp128 use their native encodings.
    /// Return None for inexact/overflowing values or the nonuniform PPC
    /// double-double format. Non-floating destination types are errors. No
    /// constant is created on None; zero always has the positive-zero encoding.
    pub fn add_exact_integer_float_constant(
        &mut self,
        ty: impl IntoTypeRef,
        value: impl Into<BigInt>,
    ) -> Result<Option<ValueId>, IrError> {
        let ty = self.prepare_type(ty)?;
        self.check_type_structure(&self.types[ty])?;
        let resolved = self.resolve_named_type(&self.types[ty])?;
        if resolved.floating_bit_width().is_none() {
            return Err(IrError::InvalidConstant);
        }
        let Some(bits) = super::super::floating::exact_integer_bits(resolved, &value.into()) else {
            return Ok(None);
        };
        self.add_constant_value(ty, Constant::Floating(bits))
            .map(Some)
    }
}
