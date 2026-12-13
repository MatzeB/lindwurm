//! Whether a piece of MIR is certainly right, asked before it is checked (Python's
//! `mir/verify_quick.py`).
//!
//! Almost everything the verifier sees is right, and most of what checking it costs is the
//! preparation for saying what is wrong and where. `true` from a question here means that the check
//! of the same thing, in `verify.rs` or `verify_registers.rs`, would report nothing. `false` means
//! only that the check has to look, and it alone reports: messages and their order do not depend on
//! the questions, and rare forms may be left to the checks.
//!
//! Python asks about more: operations, edges, branches and dominance. Those checks need no question
//! here, for they make their texts only once something is wrong ([`crate::ir::LazyStr`]).
//!
//! A check added to one that has a question needs its part in the question as well;
//! `tests/compiler/verify_quick.rs` damages MIR and compares the errors with those of the checks
//! alone ([`MIFunction::verify_asking`]).
use super::verify_registers::RegisterValues;
use super::*;
use crate::ir::{Trait, ValueProducer};
use crate::x86::registers::RegisterUnits;

/// The order in which a walk over the blocks meets the operations.
pub(super) struct DefinitionOrder(Vec<bool>);

impl DefinitionOrder {
    pub(super) fn new(c: &Context) -> Self {
        DefinitionOrder(vec![false; c.operation_bound()])
    }

    /// Whether every operation of `block` follows those of the block it reads, so that none of them
    /// depends on itself. Asked once per block of a function whose links are right.
    pub(super) fn holds(&mut self, c: &Context, block: BlockId) -> bool {
        c.block(block).operations().iter().all(|&operation| {
            let reads = c.operation(operation).operands();
            let holds = reads.iter().all(|&id| {
                let Some(value) = c.operand(id).value else {
                    return false;
                };
                match c.value(value).owner {
                    ValueProducer::Operation(producer) => {
                        self.0[producer.index()] || c.operation(producer).block != Some(block)
                    }
                    _ => true,
                }
            });
            // One listed twice fails the check, too.
            !std::mem::replace(&mut self.0[operation.index()], true) && holds
        })
    }
}

/// The values live at a point of a block and the union of their units: as long as no two share a
/// unit, it says whether another one fits, and a value that dies only leaves its units.
pub(super) struct Occupied<'a> {
    values: &'a RegisterValues,
    units: RegisterUnits,
    /// Per value, the last walk that had it live.
    live: Vec<u32>,
    walk: u32,
}

impl<'a> Occupied<'a> {
    pub(super) fn new(values: &'a RegisterValues) -> Self {
        Occupied {
            values,
            units: RegisterUnits::EMPTY,
            live: vec![0; values.len()],
            walk: 0,
        }
    }

    /// Whether `value` shares no unit with the others live.
    fn insert(&mut self, value: u32) -> bool {
        let live = &mut self.live[value as usize];
        if *live == self.walk {
            return true;
        }
        let units = self.values.register(value).units();
        if self.units.intersects(&units) {
            return false;
        }
        *live = self.walk;
        self.units.insert(&units);
        true
    }

    fn remove(&mut self, value: u32) {
        self.live[value as usize] = 0;
        let units = self.values.register(value).units();
        self.units = self.units.without(&units);
    }

    /// Whether no two registers live at once in `block` overlap, and none is clobbered while live.
    /// An early clobber is left to the check.
    pub(super) fn lifetimes_hold(&mut self, c: &Context, block: BlockId, live_out: &[u32]) -> bool {
        self.walk += 1;
        self.units = RegisterUnits::EMPTY;
        if !live_out.iter().all(|&value| self.insert(value)) {
            return false;
        }
        for &operation in c.block(block).operations().iter().rev() {
            let results = c.operation(operation).results();
            for &result in results {
                let early = match &c.value(result).ty {
                    Type::Register(fixed) => fixed.early_clobber,
                    Type::Class(class) => class.early_clobber,
                    _ => continue,
                };
                if early {
                    return false;
                }
                if let Some(value) = self.values.find(result)
                    && !self.insert(value)
                {
                    return false;
                }
            }
            for &result in results {
                if let Some(value) = self.values.find(result) {
                    self.remove(value);
                }
            }
            if c.has_trait(operation, &Trait::Clobbers)
                && super::verify_registers::clobbered_units(c, operation).intersects(&self.units)
            {
                return false;
            }
            for &operand in c.operation(operation).operands() {
                if let Some(value) = c.operand(operand).value
                    && let Some(value) = self.values.find(value)
                    && !self.insert(value)
                {
                    return false;
                }
            }
        }
        true
    }
}
