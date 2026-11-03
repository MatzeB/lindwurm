//! Small helpers of the allocator hooks (`hooks.rs`, `trap.rs`) that Python has in `mir/`:
//! `frame_setup()` and `arbitrary_value()`.
use crate::ir::{OperationId, Trait, ValueId};
use crate::mir::generic::{Arbitrary, GenericOp, GenericProps};
use crate::mir::state::arbitrary_state;
use crate::mir::{ClassConstraint, Context, MIFunction, OperationProperties, Type, add_mi_operand};
use crate::x86::registers::RegisterClass;

/// The frame-ready state: the result of the function's `frame_setup`, made in the entry block's
/// prefix of unscheduled operations if the function has none yet (Python `mir/mistack.py`
/// `frame_setup`). The stack accesses the allocator adds depend on it.
pub fn frame_setup(cx: &mut Context, function: &MIFunction) -> ValueId {
    let entry = function.entry(cx).expect("an entry block");
    let is_setup = |cx: &Context, op: OperationId| cx.opcode(op) == GenericOp::FrameSetup.id();
    // Selection puts it before the first scheduled operation; search the rest only on a miss.
    let found = cx
        .block(entry)
        .operations()
        .iter()
        .copied()
        .take_while(|&op| cx.has_trait(op, &Trait::Unscheduled))
        .find(|&op| is_setup(cx, op))
        .or_else(|| {
            function
                .blocks(cx)
                .iter()
                .flat_map(|&block| cx.block(block).operations().iter().copied())
                .find(|&op| is_setup(cx, op))
        });
    if let Some(setup) = found {
        return cx.operation(setup).results()[0];
    }
    // Some hand-written MIR has no ABI state parameter.
    let state = match cx.block(entry).arguments().iter().copied().find(|&a| cx.value(a).ty == Type::State) {
        Some(state) => state,
        None => arbitrary_state(cx, entry),
    };
    let setup = cx.add_operation(entry, GenericOp::FrameSetup.id(), OperationProperties::default());
    add_mi_operand(cx, setup, Some(state), Some(Type::State));
    let result = cx.add_result(setup, Type::State);
    let position = cx
        .block(entry)
        .operations()
        .iter()
        .position(|&op| op != setup && !cx.has_trait(op, &Trait::Unscheduled))
        .unwrap_or(cx.block(entry).operations().len() - 1);
    cx.move_operation(setup, entry, position);
    result
}

/// The function's `arbitrary` value of `register_class` (bits nobody may rely on), made at the
/// start of the entry block if it has none yet (Python `mir/arbitrary.py` `arbitrary_value`).
pub fn arbitrary_value(cx: &mut Context, function: &MIFunction, register_class: RegisterClass) -> ValueId {
    let entry = function.entry(cx).expect("an entry block");
    for &op in cx.block(entry).operations() {
        if cx.opcode(op) != GenericOp::Arbitrary.id() {
            continue;
        }
        let properties = cx.operation(op).properties::<OperationProperties>().expect("MIR properties");
        if matches!(&properties.generic, GenericProps::Arbitrary(a) if a.register_class == Some(register_class)) {
            return cx.operation(op).results()[0];
        }
    }
    let op = cx.add_operation(
        entry,
        GenericOp::Arbitrary.id(),
        OperationProperties::new(GenericProps::Arbitrary(Arbitrary { register_class: Some(register_class) })),
    );
    let value = cx.add_result(op, Type::Class(ClassConstraint::new(register_class)));
    cx.move_operation(op, entry, 0);
    value
}
