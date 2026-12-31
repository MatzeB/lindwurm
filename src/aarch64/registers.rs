//! TableGen register views. The numeric ids are local to AArch64.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Register(u16);
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct RegisterClass(u16);
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct SubRegIndex(u8);
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RegisterUnits(pub [u64; UNIT_LIMBS]);

impl RegisterUnits {
    pub fn overlaps(self, other: Self) -> bool {
        self.0.iter().zip(other.0).any(|(a, b)| a & b != 0)
    }
}

pub struct RegisterInfo {
    pub name: &'static str,
    pub asm_name: &'static str,
    pub units: RegisterUnits,
    pub sub_registers: &'static [(SubRegIndex, Register)],
    pub encoding: u16,
    pub dwarf: Option<u16>,
}

pub struct RegisterClassInfo {
    pub name: &'static str,
    pub units: RegisterUnits,
    pub size_bits: u16,
    pub alignment: u16,
    pub allocatable: bool,
    pub members: &'static [Register],
}

impl Register {
    pub fn index(self) -> usize {
        self.0 as usize
    }
    pub fn info(self) -> &'static RegisterInfo {
        &REGISTERS[self.index()]
    }
}

impl RegisterClass {
    pub fn info(self) -> &'static RegisterClassInfo {
        &CLASSES[self.0 as usize]
    }
}

impl SubRegIndex {
    pub fn name(self) -> &'static str {
        SUBREG_INDEX_NAMES[self.0 as usize]
    }
}

include!(concat!(env!("OUT_DIR"), "/aarch64_tables/registers.rs"));

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn views_and_zero_registers() {
        let overlaps = |a: Register, b: Register| a.info().units.overlaps(b.info().units);
        assert!(overlaps(R_X0, R_W0));
        assert!(overlaps(R_XZR, R_WZR) && overlaps(R_SP, R_WSP));
        assert!(!overlaps(R_XZR, R_SP));
        assert_eq!(R_XZR.info().encoding, R_SP.info().encoding);
        assert_eq!(R_FP.info().dwarf, Some(29));
        assert_eq!(R_LR.info().dwarf, Some(30));
        for v in [R_Q1, R_D1, R_S1, R_H1, R_B1] {
            assert!(overlaps(v, R_B1) && overlaps(v, R_Q1));
            assert!(!overlaps(v, R_Q2));
            assert_eq!(v.info().dwarf, Some(65));
        }
        assert_ne!(R_D1.info().units, R_Q1.info().units);
        assert_eq!(R_Q1.info().sub_registers, &[(dsub, R_D1)]);
        assert_eq!(R_X0.info().sub_registers[0], (sub_32, R_W0));
        assert_eq!(UNIT_LIMBS, 3);
    }
    #[test]
    fn class_members_in_allocation_order() {
        assert!(CLS_GPR64sp.info().members.contains(&R_SP));
        assert!(!CLS_GPR64.info().members.contains(&R_SP));
        assert!(CLS_GPR64.info().members.contains(&R_XZR));
        assert_eq!(&CLS_FPR64.info().members[24..], &D_REGISTERS[8..16]);
        assert_eq!(CLS_FPR128.info().members[8], R_Q16);
        for class in CLASSES {
            for reg in class.members {
                assert!(class.units.overlaps(reg.info().units));
            }
        }
    }
}
