//! The registers a function's features give it (Python's `x86/available_registers.py`).
//!
//! The register tables are LLVM's and list every register of the architecture. Some exist only
//! with a feature: R16 to R31 with APX's EGPR, the YMM registers with AVX, the ZMM registers, XMM16
//! to XMM31 and the mask registers with AVX-512, the tiles with AMX. An assembler takes their names
//! all the same, and the instruction raises SIGILL where it runs.
//!
//! [`missing_register_units`] gives their units for the MIR verifier and for the registers inline
//! assembly names (`select/inline_asm.rs`). For instance, without AVX-512 the units of XMM16 are
//! among them, and without AVX the upper half of YMM0, so that YMM0 is missing and XMM0 is not. A
//! clobber mask may name any register: a call clobbers them all, whatever the caller has.
use super::features::{FeatureAMXTILE, FeatureAVX, FeatureAVX512, FeatureEGPR, Features};
use super::registers::{
    CLS_TILE, CLS_VK64, CLS_VR128, CLS_VR128X, CLS_VR256, CLS_VR256X, CLS_VR512, R_R16, R_R31,
    Register, RegisterClass, RegisterUnits,
};

/// The units of the registers that `features` do not provide.
pub fn missing_register_units(features: &Features) -> RegisterUnits {
    let units = |class: RegisterClass| class.info().units;
    let mut missing = RegisterUnits::EMPTY;
    if !features.contains(FeatureEGPR) {
        for number in R_R16.0..=R_R31.0 {
            missing.insert(&Register(number).units());
        }
    }
    if !features.contains(FeatureAVX) {
        missing.insert(&units(CLS_VR256).without(&units(CLS_VR128)));
    }
    if !features.contains(FeatureAVX512) {
        let low = units(CLS_VR128).union(&units(CLS_VR256));
        let vectors = units(CLS_VR128X)
            .union(&units(CLS_VR256X))
            .union(&units(CLS_VR512));
        missing.insert(&units(CLS_VK64));
        missing.insert(&vectors.without(&low));
    }
    if !features.contains(FeatureAMXTILE) {
        missing.insert(&units(CLS_TILE));
    }
    missing
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Python's `test_value_in_a_register_the_target_lacks` (its cases) and
    /// `test_registers_every_target_has`.
    #[test]
    fn features_decide_which_registers_exist() {
        let features = |list: &[crate::x86::features::Feature]| {
            let mut features = Features::default();
            for &feature in list {
                features.insert(feature);
            }
            features
        };
        let none = features(&[]);
        let avx = features(&[FeatureAVX]);
        let avx512 = features(&[FeatureAVX, FeatureAVX512]);
        let egpr = features(&[FeatureEGPR]);
        let amx = features(&[FeatureAMXTILE]);
        let lacks = |name: &str, features: &Features| {
            let register = Register::by_name(name).unwrap_or_else(|| panic!("no register {name}"));
            register
                .units()
                .intersects(&missing_register_units(features))
        };
        for (name, without, enough) in [
            ("R16", &avx512, &egpr),
            ("R17", &avx512, &egpr),
            ("R31", &avx512, &egpr),
            ("YMM0", &none, &avx),
            ("XMM16", &avx, &avx512),
            ("XMM31", &egpr, &avx512),
            ("YMM16", &avx, &avx512),
            ("ZMM0", &avx, &avx512),
            ("ZMM31", &avx, &avx512),
            ("K0", &avx, &avx512),
            ("K7", &egpr, &avx512),
            ("TMM0", &avx512, &amx),
        ] {
            assert!(lacks(name, without), "{name}");
            assert!(!lacks(name, enough), "{name}");
        }
        for name in [
            "RAX", "R15", "R15D", "XMM0", "XMM15", "EFLAGS", "FP0", "ST0", "RIP",
        ] {
            assert!(!lacks(name, &none), "{name}");
        }
    }
}
