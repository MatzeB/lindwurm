//! The x86 machine instructions as opcodes of a MIR context (`x86/gen_tables/instructions.rs`):
//! registered in a context on first use (`instruction_op`).
use super::generic::GenericTrait;
use super::x86_ops::NAMESPACE;
use crate::ir::{Context, OpId, OperationName, Trait};
use crate::x86::instructions::{Opcode, traits};

/// The trait of a machine instruction for a trait bit of its table entry.
const TRAITS: [(u16, fn() -> Trait); 10] = [
    (traits::TERMINATOR, || Trait::Terminator),
    (traits::HAS_SIDE_EFFECTS, || {
        Trait::Custom("HAS_SIDEEFFECTS".into())
    }),
    (traits::MAY_LOAD, || Trait::Custom("MAY_LOAD".into())),
    (traits::MAY_STORE, || Trait::Custom("MAY_STORE".into())),
    (traits::CLOBBERS, || Trait::Clobbers),
    (traits::IS_CALL, || Trait::Custom("IS_CALL".into())),
    (traits::REMATERIALIZABLE, || Trait::Rematerializable),
    (traits::AS_CHEAP_AS_MOVE, || Trait::AsCheapAsMove),
    (traits::LOCK_PREFIX, || Trait::Custom("LOCK_PREFIX".into())),
    (traits::NO_CODE, || Trait::NoCode),
];

/// The opcode of a machine instruction in `context`, registered on first use. Registering all
/// 18004 eagerly costs ~14 ms per context, which the many short-lived contexts of the tests and
/// tools should not pay; passes that look an instruction up repeatedly keep the id.
pub fn instruction_op<T, B>(context: &mut Context<T, B>, opcode: Opcode) -> OpId {
    let info = opcode.info();
    let mut name = OperationName::new(info.name)
        .in_namespace(NAMESPACE)
        .with_trait(GenericTrait::MiOperation.to_trait());
    for (bit, make) in &TRAITS {
        if info.has_trait(*bit) {
            name = name.with_trait(make());
        }
    }
    context.register(name)
}

/// The machine instruction an opcode of `context` is, if it is one.
pub fn instruction_of<T, B>(context: &Context<T, B>, op: OpId) -> Option<Opcode> {
    let name = context.op_name(op);
    if name.namespace.as_deref() != Some(NAMESPACE) {
        return None;
    }
    Opcode::by_name(&name.name)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::x86::instructions::*;

    #[test]
    fn instructions_register_on_use_with_their_traits() {
        let mut context = crate::mir::new_context();
        let load = instruction_op(&mut context, MOV32rm);
        assert_eq!(
            instruction_op(&mut context, MOV32rm),
            load,
            "registered once"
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
