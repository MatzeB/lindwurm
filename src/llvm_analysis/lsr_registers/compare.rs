//! Zero-preserving multiplication, distinct from modular coefficient division.
use super::*;

impl Registers<'_, '_> {
    /// Multiply while proving that equality/inequality with zero is preserved
    /// over the loop, including one extra iteration for post-increment reads.
    /// Odd factors are units modulo 2^bits and need no range assumptions.
    /// Even factors require the original expression's mathematical product to
    /// fit; checking only an already-truncated product is unsound.
    ///
    /// Callers rescaling a sum must prove the complete sum, including offsets;
    /// separate proofs for its registers do not prove the sum cannot wrap.
    pub fn scale_for_zero_compare(
        &mut self,
        value: &Register,
        factor: i64,
    ) -> Result<Option<Register>, RecurrenceError> {
        self.check(value)?;
        if factor == 0 || self.is_pointer(value)? {
            return Ok(None);
        }
        if factor & 1 == 0 {
            let Some(range) = self
                .analysis
                .expression_range(self.header, value, true, 1)?
            else {
                return Ok(None);
            };
            if !range.scale(factor).fits(value.start.bits(), true) {
                return Ok(None);
            }
        }
        self.multiply(value, factor)
    }
}
