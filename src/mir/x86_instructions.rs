//! The x86 machine instructions as opcodes of a MIR context (`x86/gen_tables/instructions.rs`):
//! a fixed range of ids in every MIR context, the instruction table's order, with names and
//! traits read from static tables (`Opcode::op_id`).
use super::generic::{GENERIC_OP_COUNT, GenericTrait};
use super::x86_ops::{NAMESPACE, X86_OP_COUNT};
use crate::ir::{Context, OpId, OperationName, StaticOps, Trait};
use crate::x86::instructions::{DYNAMIC_CAPACITY, INSTRUCTION_COUNT, INSTRUCTIONS, Opcode, traits};
use std::borrow::Cow;
use std::sync::OnceLock;

/// The trait of a machine instruction for a trait bit of its table entry.
const TRAITS: [(u16, Trait); 10] = [
    (traits::TERMINATOR, Trait::Terminator),
    (
        traits::HAS_SIDE_EFFECTS,
        Trait::Custom(Cow::Borrowed("HAS_SIDEEFFECTS")),
    ),
    (traits::MAY_LOAD, Trait::Custom(Cow::Borrowed("MAY_LOAD"))),
    (traits::MAY_STORE, Trait::Custom(Cow::Borrowed("MAY_STORE"))),
    (traits::CLOBBERS, Trait::Clobbers),
    (traits::IS_CALL, Trait::Custom(Cow::Borrowed("IS_CALL"))),
    (traits::REMATERIALIZABLE, Trait::Rematerializable),
    (traits::AS_CHEAP_AS_MOVE, Trait::AsCheapAsMove),
    (
        traits::LOCK_PREFIX,
        Trait::Custom(Cow::Borrowed("LOCK_PREFIX")),
    ),
    (traits::NO_CODE, Trait::NoCode),
];

/// The first opcode id of the machine instructions in a MIR context: they follow the generic
/// opcodes and the x86 preparation ops, in the order of the instruction table.
pub const INSTRUCTION_BASE: usize = GENERIC_OP_COUNT + X86_OP_COUNT;

fn operation_name(info: &'static crate::x86::instructions::InstructionInfo) -> OperationName {
    let mut name = OperationName::new(info.name)
        .in_namespace(NAMESPACE)
        .with_trait(GenericTrait::MiOperation.to_trait());
    for (bit, t) in &TRAITS {
        if info.has_trait(*bit) {
            name = name.with_trait(t.clone());
        }
    }
    name
}

/// The name of the instruction at `index` of the range: one of the table, or one defined while
/// the program runs (`Opcode::define`).
fn name_at(index: usize) -> &'static OperationName {
    if index < INSTRUCTION_COUNT {
        // An empty OnceLock has nonzero bytes. Keep only a small directory in
        // .data and allocate slots for the groups of instructions actually used.
        const GROUP: usize = 64;
        type Names = [OnceLock<OperationName>; GROUP];
        static NAMES: [OnceLock<Box<Names>>; INSTRUCTION_COUNT.div_ceil(GROUP)] =
            [const { OnceLock::new() }; INSTRUCTION_COUNT.div_ceil(GROUP)];
        let names =
            NAMES[index / GROUP].get_or_init(|| Box::new([const { OnceLock::new() }; GROUP]));
        return names[index % GROUP].get_or_init(|| operation_name(&INSTRUCTIONS[index]));
    }
    static DEFINED_NAMES: [OnceLock<OperationName>; DYNAMIC_CAPACITY] =
        [const { OnceLock::new() }; DYNAMIC_CAPACITY];
    let opcode = Opcode::from_index(index).expect("an instruction defined before its use");
    DEFINED_NAMES[index - INSTRUCTION_COUNT].get_or_init(|| operation_name(opcode.info()))
}

static STATIC_OPS: StaticOps = StaticOps {
    namespace: NAMESPACE,
    len: INSTRUCTION_COUNT + DYNAMIC_CAPACITY,
    name: name_at,
    find: |name| Opcode::by_name(name).map(|opcode| usize::from(opcode.0)),
    dynamic_from: INSTRUCTION_COUNT,
};

/// Give the machine instructions their ids in a MIR context, after the x86 preparation ops.
pub fn install_x86_instructions<T, B, O>(context: &mut Context<T, B, O>) {
    assert_eq!(
        context.registered_ops(),
        INSTRUCTION_BASE,
        "the machine instructions follow the x86 preparation ops"
    );
    context.install_grouped_ops(&STATIC_OPS, |index| usize::from(INSTRUCTIONS[index].traits));
}

impl Opcode {
    /// The opcode id of the instruction in a MIR context.
    pub const fn op_id(self) -> OpId {
        OpId::from_index_const(INSTRUCTION_BASE + self.0 as usize)
    }
}

/// The opcode of a machine instruction in `context`: a constant, see [`Opcode::op_id`].
pub fn instruction_op<T, B, O>(context: &mut Context<T, B, O>, opcode: Opcode) -> OpId {
    debug_assert_eq!(context.static_ops_base(), Some(INSTRUCTION_BASE));
    opcode.op_id()
}

/// The machine instruction an opcode of `context` is, if it is one.
pub fn instruction_of<T, B, O>(context: &Context<T, B, O>, op: OpId) -> Option<Opcode> {
    if context.static_ops_base() != Some(INSTRUCTION_BASE) {
        return None;
    }
    let index = op.index().checked_sub(INSTRUCTION_BASE)?;
    Opcode::from_index(index)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::x86::instructions::*;

    #[test]
    fn instructions_have_constant_ids_with_their_traits() {
        let mut context = crate::mir::new_context();
        let load = instruction_op(&mut context, MOV32rm);
        assert_eq!(load, MOV32rm.op_id(), "a constant id");
        assert_eq!(
            context.registered_ops(),
            INSTRUCTION_BASE + INSTRUCTION_COUNT + DYNAMIC_CAPACITY
        );
        assert_eq!(context.op_name(load).name, "MOV32rm");
        assert!(
            context
                .op_name(load)
                .has_trait(&Trait::Custom("MAY_LOAD".into()))
        );
        let ret = instruction_op(&mut context, RET64);
        assert!(context.op_name(ret).has_trait(&Trait::Terminator));
        assert_eq!(instruction_of(&context, ret), Some(RET64));
        // The preparation ops of x86_ops are not machine instructions.
        let neg = crate::mir::x86_ops::X86Op::FloatNeg.id();
        assert_eq!(instruction_of(&context, neg), None);
    }
}
