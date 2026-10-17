//! LLVM calling convention identity, independent of textual aliases.

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub struct CallingConvention(u16);

impl CallingConvention {
    pub const C: Self = Self(0);

    pub fn from_number(number: u16) -> Option<Self> {
        (number <= 1023).then_some(Self(number))
    }

    pub fn number(self) -> u16 {
        self.0
    }

    /// RISC-V fixed vector lengths 32 through 65536, in powers of two.
    pub fn from_riscv_vector_length(length: u32) -> Option<Self> {
        if !(32..=65536).contains(&length) || !length.is_power_of_two() {
            return None;
        }
        Some(Self(112 + (length.trailing_zeros() - 5) as u16))
    }

    pub fn riscv_vector_length(self) -> Option<u32> {
        (112..=123)
            .contains(&self.0)
            .then(|| 32_u32 << (self.0 - 112))
    }
}
