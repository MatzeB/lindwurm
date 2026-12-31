//! Ordered operand and property descriptions for the instructions in aarch64/gen.
use super::registers::*;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Opcode(u16);

impl Opcode {
    pub fn from_index(index: usize) -> Option<Self> {
        (index < INSTRUCTION_COUNT).then_some(Self(index as u16))
    }
    pub fn index(self) -> usize {
        self.0 as usize
    }
    pub fn info(self) -> &'static InstructionInfo {
        &INSTRUCTIONS[self.index()]
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Constraint {
    Register(Register),
    Class(RegisterClass),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ImmediateKind {
    Integer,
    Low,
    Extend,
    Float,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OperandKind {
    ReadRegister {
        index: u8,
        constraint: Constraint,
    },
    WriteRegister {
        index: u8,
        constraint: Constraint,
        tied_to: Option<u8>,
        early_clobber: bool,
        omissible: bool,
    },
    ReadState(u8),
    WriteState(u8),
    Immediate {
        kind: ImmediateKind,
        bits: u8,
        step: u8,
        signed: bool,
        minimum: u8,
    },
    Page,
    Shift {
        width: u8,
        logical: bool,
    },
    Logical {
        width: u8,
    },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct OperandSpec {
    /// Implicit registers and state have no printed name.
    pub name: Option<&'static str>,
    pub kind: OperandKind,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PropertyKind {
    Integer,
    Boolean,
    PageReference,
    IntegerOrPage,
}
pub struct PropertyField {
    pub name: &'static str,
    pub kind: PropertyKind,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ControlFlow {
    None,
    Exit,
    Jump,
    Indirect,
    Conditional,
}

/// Python gives every generated opcode MI_OPERATION, plus TERMINATOR exactly
/// for non-None flow. There are no calls or implicit clobber masks in this
/// set. NZCV is a fixed register operand, including on flag-setting forms.
pub struct InstructionInfo {
    pub name: &'static str,
    pub asm: &'static str,
    pub flow: ControlFlow,
    pub may_load: bool,
    pub may_store: bool,
    pub side_effects: bool,
    pub pure: bool,
    pub schedule_class: u16,
    first: u16,
    count: u8,
    layout: u16,
}

impl InstructionInfo {
    pub fn operands(&self) -> &'static [OperandSpec] {
        let first = usize::from(self.first);
        &OPERANDS[first..first + usize::from(self.count)]
    }
    pub fn properties(&self) -> &'static [PropertyField] {
        PROPERTY_LAYOUTS[usize::from(self.layout)]
    }
}

include!(concat!(env!("OUT_DIR"), "/aarch64_tables/instructions.rs"));

#[cfg(test)]
mod tests {
    use super::*;
    use OperandKind::*;

    fn has(op: Opcode, kind: OperandKind) -> bool {
        op.info().operands().iter().any(|spec| spec.kind == kind)
    }

    #[test]
    fn control_flow_and_implicit_flags() {
        assert_eq!(B.info().flow, ControlFlow::Jump);
        assert_eq!(BR.info().flow, ControlFlow::Indirect);
        assert_eq!(RET.info().flow, ControlFlow::Exit);
        assert_eq!(Bcc.info().flow, ControlFlow::Conditional);
        assert!(has(
            Bcc,
            ReadRegister {
                index: 0,
                constraint: Constraint::Register(R_NZCV)
            }
        ));
        assert!(ADDSXri.info().operands().iter().any(|op| matches!(
            op.kind,
            WriteRegister {
                constraint: Constraint::Register(R_NZCV),
                ..
            }
        )));
        assert!(ADDXri.info().pure);
        assert!(has(
            ADDXri,
            Immediate {
                kind: ImmediateKind::Integer,
                bits: 1,
                step: 12,
                signed: false,
                minimum: 0
            }
        ));
        assert!(has(
            ADDXrs,
            Shift {
                width: 64,
                logical: false
            }
        ));
        assert!(has(ANDXri, Logical { width: 64 }));
        assert!(has(ADRP, Page));
    }

    #[test]
    fn transfers_writeback_and_barriers() {
        assert!(has(
            STPXpre,
            WriteRegister {
                index: 0,
                constraint: Constraint::Class(CLS_GPR64sp),
                tied_to: Some(2),
                early_clobber: true,
                omissible: false
            }
        ));
        assert!(STPXpre.info().may_store);
        assert!(has(LDRXui, ReadState(1)));
        assert!(has(
            LDRXui,
            Immediate {
                kind: ImmediateKind::Low,
                bits: 12,
                step: 8,
                signed: false,
                minimum: 0
            }
        ));
        assert!(LDRXui.info().may_load && !LDRXui.info().may_store);
        assert!(CASX.info().may_load && CASX.info().may_store);
        assert!(DMB.info().side_effects && has(DMB, WriteState(0)));
        assert!(PRFMui.info().side_effects);
    }

    #[test]
    fn floating_point_and_neon() {
        assert!(has(
            FMOVDi,
            Immediate {
                kind: ImmediateKind::Float,
                bits: 8,
                step: 1,
                signed: false,
                minimum: 0
            }
        ));
        assert_eq!(FMADDDrrr.info().operands().len(), 4);
        for (op, class) in [
            (UMOVvi8, CLS_FPR128),
            (UMOVvi8_D, CLS_FPR64),
            (ADDv16i8, CLS_FPR128),
        ] {
            assert!(has(
                op,
                ReadRegister {
                    index: 0,
                    constraint: Constraint::Class(class)
                }
            ));
        }
        assert_eq!(
            UMOVvi8_D.info().schedule_class,
            UMOVvi8.info().schedule_class
        );
        assert_eq!(UMOVvi8_D.info().asm, UMOVvi8.info().asm);
    }
}
