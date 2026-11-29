//! Edit existing generic MIR operations (Python's `isel/rewrite_utils.py`): [`replace_pure`] and
//! [`replace_call`] retire an operation for its replacement, [`set_operand`],
//! [`append_operation`] and [`move_to_block`] edit operands and placement. Pure replacements
//! forward state; replacement calls own ordinary state inputs and results. New operations are
//! made by `isel::generic_build`, calls by `isel::calls::build_call`.
use super::matchers;
use crate::ir::{BlockId, OperationId, ValueId};
pub use crate::isel::calls::specialize_call;
use crate::mir::generic::{Fields, GenericProps, PropsKind};
use crate::mir::state::{input_state, optional_input_state};
use crate::mir::{Context, GenericOp, OperationProperties, Type, add_mi_operand};

pub use crate::isel::generic_build::Const;

/// An operand: a MIR value or the first data result of an operation.
#[derive(Clone, Debug)]
pub enum Arg {
    Value(ValueId),
    Op(OperationId),
}
impl From<ValueId> for Arg {
    fn from(value: ValueId) -> Self {
        Self::Value(value)
    }
}
impl From<OperationId> for Arg {
    fn from(op: OperationId) -> Self {
        Self::Op(op)
    }
}

/// Whether `op` carries a call record.
pub(crate) fn call_record(op: GenericOp) -> bool {
    matches!(
        op.info().props,
        PropsKind::Call | PropsKind::BuiltinCall | PropsKind::InlineAsmCall
    )
}

/// The MIR value of an argument.
pub fn as_value(context: &mut Context, _block: BlockId, arg: &Arg) -> ValueId {
    match arg {
        Arg::Value(value) => *value,
        Arg::Op(op) => matchers::result_value(context, *op),
    }
}

/// Hand the name of `old`, which `new` replaces, to `new` unless that has a name of its own
/// (Python `inherit_value_name`). A number is not a name: definitions are numbered anew whenever
/// the function is printed.
pub fn inherit_value_name(context: &mut Context, old: ValueId, new: ValueId) {
    let (name, numbered) = {
        let value = context.value(old);
        (value.name.clone(), value.numbered)
    };
    let Some(name) = name else {
        return;
    };
    if numbered {
        return;
    }
    let value = context.value(new);
    if value.name.is_some() && !value.numbered {
        return;
    }
    context.set_value_name(new, name);
}

/// Replace one data result and bypass any state on the old operation. The replacement takes the
/// name of the value it replaces unless it has one of its own, so that a dump still tells what
/// a value was.
pub fn replace_pure(context: &mut Context, operation: OperationId, replacement: &Arg) {
    let result = match replacement {
        Arg::Value(v) => *v,
        Arg::Op(op) => matchers::result_value(context, *op),
    };
    let state = optional_input_state(context, operation);
    for old in context.operation(operation).results().to_vec() {
        if context.value(old).ty == Type::State {
            context.replace_uses_with(old, state);
        } else {
            context.replace_uses_with(old, Some(result));
            inherit_value_name(context, old, result);
        }
    }
    context.invalidate_operation(operation);
}

/// Attach a real call to the old state position, including unused results.
pub fn replace_call(context: &mut Context, original: OperationId, call: OperationId) {
    let input = input_state(context, original);
    add_mi_operand(context, call, Some(input), None);
    let state = context.add_result(call, Type::State);
    let data = context.operation(call).results().first().copied();
    for old in context.operation(original).results().to_vec() {
        if context.value(old).ty == Type::State {
            context.replace_uses_with(old, Some(state));
        } else {
            context.replace_uses_with(old, data.filter(|&d| d != state));
        }
    }
    context.invalidate_operation(original);
}

/// Replace operand `index` of an operation.
pub fn set_operand(context: &mut Context, operation: OperationId, index: usize, operand: &Arg) {
    let block = context
        .operation(operation)
        .block
        .expect("a placed operation");
    let value = as_value(context, block, operand);
    let slot = context.operation(operation).operands()[index];
    context.set_operand(slot, Some(value));
}

/// Put `operation` at the end of its block, in front of the terminator (Python
/// `append_operation`).
pub fn append_operation(context: &mut Context, operation: OperationId) {
    let block = context
        .operation(operation)
        .block
        .expect("a placed operation");
    let rest: Vec<OperationId> = context
        .block(block)
        .operations()
        .iter()
        .copied()
        .filter(|&other| other != operation)
        .collect();
    let end = match rest.last() {
        Some(&last) if context.has_trait(last, &crate::ir::Trait::Terminator) => rest.len() - 1,
        _ => rest.len(),
    };
    context.move_operation(operation, block, end);
}

/// Move `operation` to `block`, to its end in front of the terminator; one that is there
/// already stays where it is (Python `move_operation`).
pub fn move_to_block(context: &mut Context, operation: OperationId, block: BlockId) {
    if context.operation(operation).block == Some(block) {
        return;
    }
    let end = context.block(block).operations().len();
    context.move_operation(operation, block, end);
    append_operation(context, operation);
}

/// Move `new` to just before `anchor`.
pub fn insert_before(context: &mut Context, anchor: OperationId, new: OperationId) {
    let block = context.operation(anchor).block.expect("a placed anchor");
    let mut index = context
        .block(block)
        .operations()
        .iter()
        .position(|&o| o == anchor)
        .expect("the anchor is in its block");
    if context.operation(new).block == Some(block)
        && let Some(old) = context
            .block(block)
            .operations()
            .iter()
            .position(|&o| o == new)
        && old < index
    {
        index -= 1;
    }
    context.move_operation(new, block, index);
}

/// Change fields of an operation's record.
pub fn update_fields(
    context: &mut Context,
    operation: OperationId,
    change: impl FnOnce(&mut Fields),
) -> Result<(), String> {
    let generic = matchers::generic(context, operation);
    let kind = generic.kind();
    let mut fields = Fields::default();
    for (name, value) in generic.to_attributes() {
        fields.0.insert(name.to_string(), value);
    }
    change(&mut fields);
    let rebuilt = GenericProps::from_attributes(kind, fields.0)?;
    context
        .properties_mut::<OperationProperties>(operation)
        .expect("MIR properties")
        .generic = rebuilt;
    Ok(())
}
