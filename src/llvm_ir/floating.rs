//! Native APFloat encoding normalization, independent of source spelling.

/// Match APFloat's x87 import/export: unnormals become NaNs with their sign
/// and significand preserved; pseudo-denormals use the equivalent exponent 1.
pub(crate) fn canonical_x86_fp80_bits(bits: u128) -> u128 {
    let exponent = (bits >> 64) & 0x7fff;
    let integer_bit = bits & (1_u128 << 63) != 0;
    if exponent == 0 && integer_bit {
        bits | (1_u128 << 64)
    } else if exponent != 0 && !integer_bit {
        (bits & !((0x7fff_u128) << 64)) | (0x7fff_u128 << 64)
    } else {
        bits
    }
}
