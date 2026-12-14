//! The operands of a module as 20-byte `Use` records (doc/llvm_ir_layout.md): the value used,
//! the links of its use list, the owner packed into 32 bits and the position in the owner.
//! Handles of operands are rows of the pool and stay valid until the operand is retired, so a
//! pass can hold them across edits that add or remove other operands of the same owner.

use super::{
    DebugRecordId, FunctionId, GlobalId, Index, IndirectSymbolId, InstructionId, Link,
    MetadataAsValueId, MetadataId, Operand, OperandOwner, ValueId,
};

/// A row of the pool. `owner` is [`DEAD`] for a retired operand.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct Use {
    value: Index,
    pub(super) next: Link,
    pub(super) prev: Link,
    owner: u32,
    index: Index,
}

/// The owner of a retired operand.
const DEAD: u32 = u32::MAX;
/// The value of an unfilled operand.
const NO_VALUE: Index = Index::MAX;
/// The owner's kind in the top bits, its row in the others.
const ROW_BITS: u32 = 29;
const ROW_MASK: u32 = (1 << ROW_BITS) - 1;

fn pack(owner: OperandOwner) -> u32 {
    let (tag, row) = match owner {
        OperandOwner::Instruction(id) => (0, id.slot()),
        OperandOwner::Global(id) => (1, id.slot()),
        OperandOwner::Function(id) => (2, id.slot()),
        OperandOwner::IndirectSymbol(id) => (3, id.slot()),
        OperandOwner::Constant(id) => (4, id.slot()),
        OperandOwner::Metadata(id) => (5, id.slot()),
        OperandOwner::MetadataAsValue(id) => (6, id.slot()),
        OperandOwner::DebugRecord(id) => (7, id.slot()),
    };
    let row = u32::try_from(row)
        .ok()
        .filter(|&row| row < ROW_MASK)
        .expect("an operand owner's row fits 29 bits");
    tag << ROW_BITS | row
}

fn unpack(module: u64, packed: u32) -> OperandOwner {
    let row = (packed & ROW_MASK) as usize;
    match packed >> ROW_BITS {
        0 => OperandOwner::Instruction(InstructionId::new(module, row)),
        1 => OperandOwner::Global(GlobalId::new(module, row)),
        2 => OperandOwner::Function(FunctionId::new(module, row)),
        3 => OperandOwner::IndirectSymbol(IndirectSymbolId::new(module, row)),
        4 => OperandOwner::Constant(ValueId::new(module, row)),
        5 => OperandOwner::Metadata(MetadataId::new(module, row)),
        6 => OperandOwner::MetadataAsValue(MetadataAsValueId::new(module, row)),
        _ => OperandOwner::DebugRecord(DebugRecordId::new(module, row)),
    }
}

fn index(position: usize) -> Index {
    Index::try_from(position).expect("an operand position fits 32 bits")
}

impl Use {
    fn new(operand: Operand) -> Self {
        Use {
            value: operand.value.map_or(NO_VALUE, |value| index(value.slot())),
            next: Link::NONE,
            prev: Link::NONE,
            owner: pack(operand.owner),
            index: index(operand.index),
        }
    }

    const RETIRED: Use = Use {
        value: NO_VALUE,
        next: Link::NONE,
        prev: Link::NONE,
        owner: DEAD,
        index: 0,
    };

    pub(super) fn is_live(&self) -> bool {
        self.owner != DEAD
    }

    fn operand(&self, module: u64) -> Option<Operand> {
        self.is_live().then(|| Operand {
            owner: unpack(module, self.owner),
            index: self.index as usize,
            value: (self.value != NO_VALUE).then(|| ValueId::new(module, self.value as usize)),
        })
    }
}

/// The operands of a module, by row.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct UsePool {
    module: u64,
    rows: Vec<Use>,
}

impl UsePool {
    pub(super) fn new(module: u64) -> Self {
        UsePool {
            module,
            rows: Vec::new(),
        }
    }

    pub(crate) fn len(&self) -> usize {
        self.rows.len()
    }

    pub(super) fn reserve(&mut self, additional: usize) {
        self.rows.reserve(additional);
    }

    pub(super) fn shrink(&mut self) {
        super::shrink_table(&mut self.rows);
    }

    /// The operand of row `slot`; `None` past the end or for a retired operand.
    pub(crate) fn get(&self, slot: usize) -> Option<Operand> {
        self.rows.get(slot)?.operand(self.module)
    }

    /// Every row, `None` for the retired ones.
    pub(crate) fn iter(
        &self,
    ) -> impl DoubleEndedIterator<Item = Option<Operand>> + ExactSizeIterator + '_ {
        self.rows.iter().map(|row| row.operand(self.module))
    }

    /// Append a row, unlinked.
    pub(crate) fn push(&mut self, operand: Option<Operand>) {
        self.rows.push(operand.map_or(Use::RETIRED, Use::new));
    }

    pub(crate) fn truncate(&mut self, len: usize) {
        self.rows.truncate(len);
    }

    /// Replace row `slot`. A live row keeps its use-list links, which the caller restores or
    /// replaces through the list operations; a retired or revived row starts unlinked.
    pub(crate) fn set(&mut self, slot: usize, operand: Option<Operand>) {
        let row = &mut self.rows[slot];
        match operand {
            Some(operand) if row.is_live() => {
                let (next, prev) = (row.next, row.prev);
                *row = Use::new(operand);
                row.next = next;
                row.prev = prev;
            }
            Some(operand) => *row = Use::new(operand),
            None => *row = Use::RETIRED,
        }
    }

    /// The live row `slot`, for its value.
    fn live_mut(&mut self, slot: usize) -> &mut Use {
        let row = &mut self.rows[slot];
        assert!(row.is_live(), "a retired operand has no fields");
        row
    }

    pub(crate) fn set_value(&mut self, slot: usize, value: Option<ValueId>) {
        self.live_mut(slot).value = value.map_or(NO_VALUE, |value| index(value.slot()));
    }

    pub(crate) fn set_index(&mut self, slot: usize, position: usize) {
        self.live_mut(slot).index = index(position);
    }

    /// For tests that break a module on purpose.
    #[cfg(test)]
    pub(crate) fn set_owner(&mut self, slot: usize, owner: OperandOwner) {
        self.live_mut(slot).owner = pack(owner);
    }

    /// The links of the live row `slot`.
    pub(super) fn row(&self, slot: usize) -> Option<&Use> {
        self.rows.get(slot).filter(|row| row.is_live())
    }

    pub(super) fn row_mut(&mut self, slot: usize) -> Option<&mut Use> {
        self.rows.get_mut(slot).filter(|row| row.is_live())
    }
}
