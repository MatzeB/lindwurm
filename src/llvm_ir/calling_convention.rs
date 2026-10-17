//! LLVM calling convention identity, independent of textual aliases.
use std::fmt;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub struct CallingConvention(u16);

const KEYWORDS: &[(&str, u16)] = &[
    ("ccc", 0),
    ("fastcc", 8),
    ("coldcc", 9),
    ("ghccc", 10),
    ("anyregcc", 13),
    ("preserve_mostcc", 14),
    ("preserve_allcc", 15),
    ("swiftcc", 16),
    ("cxx_fast_tlscc", 17),
    ("tailcc", 18),
    ("cfguard_checkcc", 19),
    ("swifttailcc", 20),
    ("preserve_nonecc", 21),
    ("x86_stdcallcc", 64),
    ("x86_fastcallcc", 65),
    ("arm_apcscc", 66),
    ("arm_aapcscc", 67),
    ("arm_aapcs_vfpcc", 68),
    ("msp430_intrcc", 69),
    ("x86_thiscallcc", 70),
    ("ptx_kernel", 71),
    ("ptx_device", 72),
    ("spir_func", 75),
    ("spir_kernel", 76),
    ("intel_ocl_bicc", 77),
    ("x86_64_sysvcc", 78),
    ("win64cc", 79),
    ("x86_vectorcallcc", 80),
    ("hhvmcc", 81),
    ("hhvm_ccc", 82),
    ("x86_intrcc", 83),
    ("avr_intrcc", 84),
    ("avr_signalcc", 85),
    ("amdgpu_vs", 87),
    ("amdgpu_gs", 88),
    ("amdgpu_ps", 89),
    ("amdgpu_cs", 90),
    ("amdgpu_kernel", 91),
    ("x86_regcallcc", 92),
    ("amdgpu_hs", 93),
    ("amdgpu_ls", 95),
    ("amdgpu_es", 96),
    ("aarch64_vector_pcs", 97),
    ("aarch64_sve_vector_pcs", 98),
    ("amdgpu_gfx", 100),
    ("amdgpu_cs_chain", 104),
    ("amdgpu_cs_chain_preserve", 105),
    ("m68k_rtdcc", 106),
    ("graalcc", 107),
    ("riscv_vector_cc", 110),
];

impl CallingConvention {
    pub const C: Self = Self(0);

    pub fn from_number(number: u16) -> Option<Self> {
        (number <= 1023).then_some(Self(number))
    }

    pub fn number(self) -> u16 {
        self.0
    }

    pub fn from_keyword(keyword: &str) -> Option<Self> {
        if let Some(length) = keyword
            .strip_prefix("riscv_vls_cc(")
            .and_then(|value| value.strip_suffix(')'))
        {
            let length = length.parse::<u32>().ok()?;
            if !(32..=65536).contains(&length) || !length.is_power_of_two() {
                return None;
            }
            return Some(Self(112 + (length.trailing_zeros() - 5) as u16));
        }
        KEYWORDS
            .iter()
            .find(|(name, _)| *name == keyword)
            .map(|(_, number)| Self(*number))
    }
}

impl fmt::Display for CallingConvention {
    fn fmt(&self, out: &mut fmt::Formatter<'_>) -> fmt::Result {
        if (112..=123).contains(&self.0) {
            return write!(out, "riscv_vls_cc({})", 32_u32 << (self.0 - 112));
        }
        if let Some((name, _)) = KEYWORDS.iter().find(|(_, number)| *number == self.0) {
            out.write_str(name)
        } else {
            write!(out, "cc {}", self.0)
        }
    }
}
