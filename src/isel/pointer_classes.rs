//! Pointers of a function that may point into the same object (Python's `isel/pointer_classes.py`).
//!
//! [`pointer_classes`] walks a function once and joins a pointer with what it is computed from: a
//! GEP, `ptr_add`, cast or `freeze` with its operand, a select with both of its values, a block
//! argument with what its edges pass. In
//!
//! ```text
//! %p = g.gep %a, 1
//! %q = g.select %c, %p, %b
//! ```
//!
//! `%a`, `%b`, `%p` and `%q` are one class. A global is the same object in each operation that names
//! it, also inside a constant expression. Null, undef and poison join nothing. Pointers of different
//! classes may still alias, such as two function arguments or a loaded pointer: this is for choices
//! between correct forms of an access, not a proof.
//!
//! [`PointerClasses::find`] is as good as constant, so that a query per memory intrinsic costs no
//! search, where `underlying_objects()` of `isel/simplify/value_tracking.rs` walks the definitions
//! each time and gives up after a few steps.
use super::constant_expr::{parse_constant_expr, split_type};
use super::rewrite::matchers;
use super::simplify::value_tracking::POINTER_PRESERVING;
use crate::bytes::ByteString;
use crate::hash::HashMap;
use crate::ir::{OperationId, ValueId};
use crate::mir::{Context, DataValue, GenericOp, LlvmType, MIFunction, Type};

/// What a pointer points into: a global, or whatever the value points to.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Object {
    Value(ValueId),
    Global(ByteString),
}

#[derive(Debug, Default)]
pub struct PointerClasses {
    parent: HashMap<Object, Object>,
}

impl PointerClasses {
    /// What stands for the class of `pointer`.
    pub fn find(&mut self, context: &Context, pointer: ValueId) -> Object {
        self.root(object(context, pointer))
    }

    fn root(&mut self, mut node: Object) -> Object {
        let mut root = node.clone();
        while let Some(above) = self.parent.get(&root) {
            root = above.clone();
        }
        while node != root {
            node = self.parent.insert(node, root.clone()).expect("a parent");
        }
        root
    }

    fn join(&mut self, context: &Context, a: ValueId, b: ValueId) {
        if joins_nothing(context, a) || joins_nothing(context, b) {
            return;
        }
        let (first, second) = (self.find(context, a), self.find(context, b));
        if first != second {
            self.parent.insert(first, second);
        }
    }
}

/// Whether `value` is a single pointer.
pub fn is_pointer(context: &Context, value: ValueId) -> bool {
    context.value(value).ty != Type::State
        && matches!(
            matchers::value_type(context, value),
            LlvmType::Pointer { .. }
        )
}

/// The classes of all pointers of `function`.
pub fn pointer_classes(context: &Context, function: &MIFunction) -> PointerClasses {
    let mut classes = PointerClasses::default();
    for &block in function.blocks(context) {
        for (number, &argument) in context.block(block).arguments().iter().enumerate() {
            if is_pointer(context, argument) {
                for &edge in context.block(block).incoming() {
                    let passed = context.edge(edge).operands()[number];
                    classes.join(context, argument, matchers::operand_value(context, passed));
                }
            }
        }
        for &operation in context.block(block).operations() {
            for source in sources(context, operation) {
                let result = context.operation(operation).results()[0];
                if is_pointer(context, source) && is_pointer(context, result) {
                    classes.join(context, result, source);
                }
            }
        }
    }
    classes
}

/// The operands whose object the result points into.
fn sources(context: &Context, operation: OperationId) -> Vec<ValueId> {
    let opcode = context.opcode(operation);
    let operand = |index: usize| {
        matchers::operand_value(context, context.operation(operation).operands()[index])
    };
    if [
        GenericOp::Gep,
        GenericOp::PtrAdd,
        GenericOp::Bitcast,
        GenericOp::AddrSpaceCast,
        GenericOp::Freeze,
    ]
    .iter()
    .any(|op| op.id() == opcode)
    {
        return vec![operand(0)];
    }
    if opcode == GenericOp::Select.id() {
        return vec![operand(1), operand(2)];
    }
    if opcode == GenericOp::BuiltinCall.id()
        && matchers::callee_name(context, operation)
            .is_some_and(|name| POINTER_PRESERVING.iter().any(|p| name.starts_with(p)))
    {
        let mut arguments = matchers::call_arguments(context, operation);
        arguments.truncate(1);
        return arguments;
    }
    Vec::new()
}

/// The global that a constant pointer points into.
fn constant_global(context: &Context, pointer: ValueId) -> Option<ByteString> {
    if let Some(name) = matchers::global_symbol(context, pointer) {
        return Some(name.clone());
    }
    if !matchers::matches(context, pointer, &[GenericOp::Constant]) {
        return None;
    }
    let source = matchers::source(context, pointer)?;
    let DataValue::String(text) = source.attributes.get("constant")? else {
        return None;
    };
    let mut text = text.to_str()?.to_string();
    loop {
        let (_, value) = split_type(&text)?;
        if let Some(name) = value.strip_prefix('@') {
            return Some(name.trim_matches('"').into());
        }
        let expression = parse_constant_expr(&text)?;
        if !matches!(expression.ty, LlvmType::Pointer { .. }) {
            return None;
        }
        let (ty, operand) = expression.operands.first()?;
        text = format!("{} {operand}", ty.mir_text());
    }
}

/// The global that a constant pointer points into, else `pointer`.
fn object(context: &Context, pointer: ValueId) -> Object {
    constant_global(context, pointer).map_or(Object::Value(pointer), Object::Global)
}

fn joins_nothing(context: &Context, pointer: ValueId) -> bool {
    let nothing = [GenericOp::Iconst, GenericOp::Undef, GenericOp::Poison];
    matchers::matches(context, pointer, &nothing)
        || matchers::matches(context, pointer, &[GenericOp::Constant])
            && constant_global(context, pointer).is_none()
}
