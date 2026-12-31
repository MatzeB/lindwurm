//! AArch64 machine descriptions. This module does not register a target.
pub mod features;
pub mod instructions;
pub mod registers;

impl instructions::Opcode {
    /// Each target has its own opcode space after the generic operations.
    pub fn id(self) -> crate::ir::OpId {
        crate::ir::OpId::from_index(crate::mir::generic::GENERIC_OP_COUNT + self.index())
    }
}

#[test]
fn local_opcode_space() {
    use instructions::*;
    assert_eq!(
        Opcode::from_index(0).unwrap().id().index(),
        crate::mir::generic::GENERIC_OP_COUNT
    );
}
