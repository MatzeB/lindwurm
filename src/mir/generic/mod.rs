//! The generic MIR dialect's opcodes. `GenericOp` and `GENERIC_INFO` are generated from
//! Python's isel/generic_ops.py and isel/generic_ext_ops.py (scripts/generate_generic_mir_tables.py).
//!
//! A MIR `Context` registers the generic opcodes first and in the generated order, so an
//! opcode's `OpId` is `GenericOp as usize`, and matching on `GenericOp` is exhaustive.
mod call_attributes;
pub use call_attributes::CallAttributePool;
mod props;
mod records;
mod symbols;
mod tables;
use crate::hash::HashMap;
use crate::ir::{OpId, OperationName, Trait};
pub use props::{
    Attributes, Bytes, FConst, Field, Fields, Flags, IConst, LlvmSource, LlvmType, Plain, Record,
};
pub use records::*;
use std::sync::OnceLock;
pub use symbols::*;
pub use tables::*;

/// Namespace of the generic dialect.
pub const NAMESPACE: &str = "generic";

impl GenericTrait {
    pub fn to_trait(self) -> Trait {
        match self {
            Self::Terminator => Trait::Terminator,
            Self::Keep => Trait::Keep,
            Self::Unscheduled => Trait::Unscheduled,
            Self::NoCode => Trait::NoCode,
            Self::Distinct => Trait::Distinct,
            Self::JumpTableDispatch => Trait::Custom("jump_table_dispatch".into()),
            Self::BlockAddressBranch => Trait::Custom("block_address_branch".into()),
            Self::MiOperation => Trait::Custom("MI_OPERATION".into()),
        }
    }
}
impl GenericOp {
    pub fn info(self) -> &'static GenericInfo {
        let info = &GENERIC_INFO[self as usize];
        debug_assert_eq!(info.op, self);
        info
    }
    pub fn spelling(self) -> &'static str {
        self.info().spelling
    }
    pub fn id(self) -> OpId {
        OpId::from_index(self as usize)
    }
    /// The generic opcode with this id, if it is one: ids below `GENERIC_OP_COUNT` in a MIR
    /// context.
    pub fn from_id(id: OpId) -> Option<Self> {
        GENERIC_INFO.get(id.index()).map(|info| info.op)
    }
    /// The opcode with a dialect spelling such as `add` (without the `g.` alias).
    pub fn from_spelling(spelling: &str) -> Option<Self> {
        static BY_SPELLING: OnceLock<HashMap<&'static str, GenericOp>> = OnceLock::new();
        BY_SPELLING
            .get_or_init(|| GENERIC_INFO.iter().map(|i| (i.spelling, i.op)).collect())
            .get(spelling)
            .copied()
    }
    pub fn has_trait(self, t: GenericTrait) -> bool {
        self.info().traits.contains(&t)
    }
    pub fn is_terminator(self) -> bool {
        self.has_trait(GenericTrait::Terminator)
    }
}
impl GenericInfo {
    /// The core-IR description registered for this opcode.
    pub fn operation_name(&self) -> OperationName {
        self.traits.iter().fold(
            OperationName::new(self.spelling).in_namespace(NAMESPACE),
            |name, t| name.with_trait(t.to_trait()),
        )
    }
}
/// Register all generic opcodes, which must be the first registrations of the context so
/// that ids and `GenericOp` discriminants agree.
pub fn register_generic_ops<T, B>(context: &mut crate::ir::Context<T, B>) {
    assert_eq!(
        context.registered_ops(),
        0,
        "generic opcodes must be registered first"
    );
    for info in &GENERIC_INFO {
        let id = context.register(info.operation_name());
        debug_assert_eq!(id, info.op.id());
    }
}

impl GenericProps {
    /// The argument count of a call-like record, `-1` while it is implied by the operands.
    pub fn num_arguments_mut(&mut self) -> Option<&mut i64> {
        match self {
            Self::Call(call) => Some(&mut call.num_arguments),
            Self::BuiltinCall(call) => Some(&mut call.num_arguments),
            Self::InlineAsmCall(call) => Some(&mut call.num_arguments),
            _ => None,
        }
    }
    pub fn num_arguments(&self) -> Option<i64> {
        match self {
            Self::Call(call) => Some(call.num_arguments),
            Self::BuiltinCall(call) => Some(call.num_arguments),
            Self::InlineAsmCall(call) => Some(call.num_arguments),
            _ => None,
        }
    }
    pub fn has_bundles(&self) -> bool {
        match self {
            Self::Call(call) => !call.bundles.is_empty(),
            Self::BuiltinCall(call) => !call.bundles.is_empty(),
            Self::InlineAsmCall(call) => !call.bundles.is_empty(),
            _ => false,
        }
    }
}
/// Calls that name their callee by an attribute rather than by an operand.
pub const SPECIAL_CALLS: [GenericOp; 4] = [
    GenericOp::BuiltinCall,
    GenericOp::InlineAsmCall,
    GenericOp::BuiltinCallBr,
    GenericOp::InlineAsmCallBr,
];

/// The record of `op` from fields by their names in the text format (Python's
/// `generic_properties()`); unknown fields are an error.
pub fn generic_properties(op: GenericOp, fields: Fields) -> Result<GenericProps, String> {
    GenericProps::from_attributes(op.info().props, fields.0)
}

/// The record of a piece of `source` of opcode `op`, with `changes` applied (Python's
/// `piece_properties()`): the semantic fields of `source` when it has the same opcode, else the
/// opcode's defaults. Alias facts describe the original access's bytes, so a memory piece
/// restates its own.
pub fn piece_properties(
    context: &crate::mir::Context,
    op: GenericOp,
    source: crate::ir::OperationId,
    mut changes: Fields,
) -> Result<GenericProps, String> {
    if context.opcode(source) == op.id() {
        let record = &context
            .operation(source)
            .properties::<crate::mir::OperationProperties>()
            .expect("MIR properties")
            .generic();
        let memory_access = matches!(record.kind(), PropsKind::Load | PropsKind::Store);
        for (name, value) in record.to_attributes() {
            if memory_access && matches!(name, "tbaa" | "alias_scopes" | "noalias_scopes") {
                continue;
            }
            changes.0.entry(name.to_string()).or_insert(value);
        }
    }
    generic_properties(op, changes)
}
