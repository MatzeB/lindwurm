//! Backward liveness of private spill slots, after edge transfers and before reload folding.
//! Every unclassified access reads, including trap metadata. All CFG edges participate.

use super::filled_stores::SlotTransfer;
use super::frame_layout::Reference;
use crate::graph::dfs::postorder;
use crate::ir::{BlockId, IdMap, OperationId};
use crate::mir::{Context, MIFunction, Type};
use crate::x86::access::{block_of, value_of_operand};
use crate::x86::regalloc::hooks::SlotId;

#[derive(Default)]
struct Slot {
    excluded: bool,
    pending: Option<BlockId>,
    needs_flow: bool,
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

pub(super) enum Access {
    Transfer(SlotTransfer),
    Other(SlotId, Reference),
}

/// Keep the original order, but consult shapes only for operations that
/// survived filled-store removal. Constants agree with any register size.
pub(super) fn remove_dead_slot_stores(
    cx: &mut Context,
    function: &MIFunction,
    references: Vec<(OperationId, Access)>,
) -> usize {
    let mut info: Vec<_> = (0..function.stack_objects.len())
        .map(|_| Slot::default())
        .collect();
    let mut accesses = Vec::new();
    for (op, access) in references {
        let (id, writes) = match access {
            Access::Transfer(SlotTransfer {
                slot: id,
                bits,
                units,
                writes,
            }) => {
                if writes && !cx.operation_exists(op) {
                    continue;
                }
                let slot = &mut info[id.0];
                let (width, known) = *slot.shape.get_or_insert((bits, units));
                if width != bits || (known != 0 && units != 0 && known != units) {
                    slot.excluded = true;
                }
                (id, writes)
            }
            Access::Other(id, Reference::Access) => (id, false),
            Access::Other(id, _) => {
                info[id.0].excluded = true;
                continue;
            }
        };
        let slot = &mut info[id.0];
        let block = block_of(cx, op);
        // A read in the same block before the next store proves the
        // pending store live. Never discharge a store across a block edge.
        if let Some(previous) = slot.pending {
            slot.needs_flow |= writes || previous != block;
        }
        slot.pending = writes.then_some(block);
        accesses.push((op, block, id, writes));
    }
    if !info
        .iter()
        .any(|s| !s.excluded && (s.needs_flow || s.pending.is_some()))
    {
        return 0;
    }
    let mut events: IdMap<BlockId, Vec<Event>> = IdMap::default();
    let mut count = 0;

    for (operation, block, id, writes) in accesses {
        let slot = &mut info[id.0];
        if slot.excluded || (!slot.needs_flow && slot.pending.is_none()) {
            continue;
        }
        let bit = *slot.bit.get_or_insert_with(|| {
            count += 1usize;
            count - 1
        });
        events.get_or_default(block).push(Event {
            operation,
            bit,
            writes,
        });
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
    let mut live: smallvec::SmallVec<[u64; 1]> = smallvec::smallvec![0u64; words];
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
