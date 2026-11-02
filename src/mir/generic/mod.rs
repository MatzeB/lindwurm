//! The generic MIR dialect's opcodes. `GenericOp` and `GENERIC_INFO` are generated from
//! Python's isel/generic_ops.py (scripts/generate_generic_mir_tables.py).
//!
//! A MIR `Context` registers the generic opcodes first and in the generated order, so an
//! opcode's `OpId` is `GenericOp as usize`, and matching on `GenericOp` is exhaustive.
mod tables;
use crate::ir::{OpId, OperationName, Trait};
use std::collections::HashMap;
use std::sync::OnceLock;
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
