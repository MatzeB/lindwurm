//! Backward liveness of private spill slots, after edge transfers and before reload folding.
//! Every unclassified access reads, including trap metadata. All CFG edges participate.

use super::filled_stores::{Transfer, register_units_of};
use super::frame_layout::Reference;
use crate::graph::dfs::postorder;
use crate::ir::{BlockId, IdMap, OperationId};
use crate::mir::{Context, MIFunction, Type};
use crate::x86::access::{block_of, operand_value, value_of_operand};
use crate::x86::regalloc::hooks::SlotId;

#[derive(Default)]
struct Slot {
    eligible: bool,
    shape: Option<(Option<u32>, usize)>,
    bit: Option<usize>,
}

struct Event {
    operation: OperationId,
    bit: usize,
    writes: bool,
}

impl Event {
    fn apply(&self, live: &mut [u64]) {
        let word = &mut live[self.bit / 64];
        let mask = 1u64 << (self.bit % 64);
        if self.writes {
            *word &= !mask;
        } else {
            *word |= mask;
        }
    }
}

/// Return the number of stores removed. Only a classified full store to
/// the referenced slot kills its previous contents.
pub(super) fn remove_dead_slot_stores(
    cx: &mut Context,
    function: &MIFunction,
    slots: impl Iterator<Item = SlotId>,
    classify: &impl Fn(&Context, OperationId) -> Option<Transfer>,
    references: Vec<(OperationId, SlotId, Reference)>,
) -> usize {
    let mut info: Vec<_> = (0..function.stack_objects.len())
        .map(|_| Slot::default())
        .collect();
    for slot in slots {
        info[slot.0].eligible = true;
    }
    let mut accesses = Vec::new();
    for (op, id, kind) in references {
        let slot = &mut info[id.0];
        if !slot.eligible {
            continue;
        }
        if kind != Reference::Access {
            slot.eligible = false;
            continue;
        }
        let (writes, bits, units) = match classify(cx, op) {
            Some(Transfer::SlotConstant { slot, bits, .. }) if slot == id => (true, bits, 0),
            Some(Transfer::SlotStore {
                slot,
                bits,
                operand,
            }) if slot == id => (
                true,
                bits,
                register_units_of(cx, operand_value(cx, op, operand)),
            ),
            Some(Transfer::SlotLoad { slot, bits, result }) if slot == id => (
                false,
                bits,
                register_units_of(cx, cx.operation(op).results()[result]),
            ),
            _ => {
                accesses.push((op, id, false));
                continue;
            }
        };
        accesses.push((op, id, writes));
        // Keep the first shape. Constants have no register and match any size.
        let (width, known) = *slot.shape.get_or_insert((bits, units));
        if width != bits || (known != 0 && units != 0 && known != units) {
            slot.eligible = false;
        }
    }
    let mut events: IdMap<BlockId, Vec<Event>> = IdMap::default();
    let mut count = 0;
    let mut stores = false;
    for (operation, id, writes) in accesses {
        let slot = &mut info[id.0];
        if !slot.eligible {
            continue;
        }
        let bit = *slot.bit.get_or_insert_with(|| {
            count += 1usize;
            count - 1
        });
        events.get_or_default(block_of(cx, operation)).push(Event {
            operation,
            bit,
            writes,
        });
        stores |= writes;
    }
    if !stores {
        return 0;
    }
    let order = postorder([function.entry(cx).expect("entry")], |b| {
        cx.successors_iter(b)
    });
    let words = count.div_ceil(64);
    let offsets: IdMap<_, _> = order
        .iter()
        .enumerate()
        .map(|(i, &b)| (b, i * words))
        .collect();
    let mut live_in = vec![0u64; words * order.len()];
    let mut live = vec![0u64; words];
    let live_out = |cx: &Context, b, live: &mut [u64], live_in: &[u64]| {
        live.fill(0);
        for succ in cx.successors_iter(b) {
            let start = offsets[&succ];
            for (word, &other) in live.iter_mut().zip(&live_in[start..start + words]) {
                *word |= other;
            }
        }
    };
    loop {
        let mut changed = false;
        for &block in &order {
            live_out(cx, block, &mut live, &live_in);
            if let Some(list) = events.get(&block) {
                for event in list.iter().rev() {
                    event.apply(&mut live);
                }
            }
            let start = offsets[&block];
            let entry = &mut live_in[start..start + words];
            if entry != live.as_slice() {
                entry.copy_from_slice(&live);
                changed = true;
            }
        }
        if !changed {
            break;
        }
    }
    let mut removed = 0;
    for block in order {
        let Some(list) = events.get(&block) else {
            continue;
        };
        live_out(cx, block, &mut live, &live_in);
        for event in list.iter().rev() {
            if event.writes && live[event.bit / 64] & (1u64 << (event.bit % 64)) == 0 {
                remove(cx, event.operation);
                removed += 1;
            }
            event.apply(&mut live);
        }
    }
    removed
}

fn remove(cx: &mut Context, operation: OperationId) {
    let state = cx
        .operation(operation)
        .operands()
        .iter()
        .map(|&operand| value_of_operand(cx, operand))
        .find(|&v| cx.value(v).ty == Type::State)
        .expect("store state");
    for result in cx.operation(operation).results().to_vec() {
        assert!(cx.value(result).ty == Type::State);
        cx.replace_uses_with(result, Some(state));
        cx.clear_value_name(result);
    }
    cx.invalidate_operation(operation);
}
