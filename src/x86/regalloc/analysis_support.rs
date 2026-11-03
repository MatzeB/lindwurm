//! Small support for `nextuse`, `flow` and `loop_invariants`.
//!
//! - `maps_equal`: Python's dict `==` (order-insensitive) for `OrderedMap`.
//! - `bounded_weight(frequencies, block)`: `BlockFrequencyInfo.bounded_weight` with the default
//!   maximum `DEFAULT_MAX_FREQUENCY`.
//! - `liveness_step_backward(cx, operation, live)`: `regalloc/liveness.py` (empty `exclude`).
//! - `RegisterPressure`, `PressurePeak`, `compute_register_pressure(cx, function, banks, only)`:
//!   `analysis/register_pressure.py`. Per-block peaks are indexed by the position of the bank in
//!   `banks` (the Rust `PressureBank` has no name).

use super::ordered::OrderedMap;
use crate::graph::block_frequency::BlockFrequencyInfo;
use crate::ir::{BlockId, OperationId, Trait};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction};
use crate::x86::access::value_of_operand;
use crate::x86::schedule::pressure::{LiveValues, PressureBank, compute_liveness, instruction_pressure};
use std::collections::{HashMap, HashSet};
use std::hash::Hash;

pub const DEFAULT_MAX_FREQUENCY: f64 = 1_000_000.0;

/// Dict equality: the same keys with equal values, whatever the order.
pub fn maps_equal<K: Copy + Eq + Hash, V: PartialEq>(a: &OrderedMap<K, V>, b: &OrderedMap<K, V>) -> bool {
    a.len() == b.len() && a.iter().all(|(k, v)| b.get(k) == Some(v))
}

/// `min(frequency(node), DEFAULT_MAX_FREQUENCY)`.
pub fn bounded_weight(frequencies: &BlockFrequencyInfo<BlockId>, node: BlockId) -> f64 {
    let frequency = frequencies.frequency(node);
    if DEFAULT_MAX_FREQUENCY < frequency { DEFAULT_MAX_FREQUENCY } else { frequency }
}

/// What is live before `operation` given what is live after it.
pub fn liveness_step_backward(cx: &Context, operation: OperationId, live: &mut LiveValues) {
    for &result in cx.operation(operation).results() {
        live.remove(result);
    }
    for &operand in cx.operation(operation).operands() {
        let value = value_of_operand(cx, operand);
        if !is_arbitrary(cx, value) {
            live.insert(value);
        }
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct PressurePeak {
    pub count: i64,
    /// None denotes the block-exit boundary (including an empty block).
    pub operation: Option<OperationId>,
    pub operation_index: Option<usize>,
}

pub struct RegisterPressure {
    pub banks: Vec<PressureBank>,
    /// Per block, the peak of each bank (indexed like `banks`).
    pub blocks: HashMap<BlockId, Vec<PressurePeak>>,
    pub maximum: Vec<i64>,
}

/// Per-bank maxima in each block (only those in `only`, if given) and across them.
pub fn compute_register_pressure(
    cx: &Context,
    function: &MIFunction,
    banks: &[PressureBank],
    only: Option<&HashSet<BlockId>>,
) -> RegisterPressure {
    let liveness = compute_liveness(cx, function);
    let mut blocks = HashMap::new();
    let mut maximum = vec![0i64; banks.len()];
    for &block in function.blocks(cx) {
        if only.is_some_and(|only| !only.contains(&block)) {
            continue;
        }
        let mut live = liveness[&block].live_out.clone();
        let mut peaks: Vec<PressurePeak> = banks
            .iter()
            .map(|bank| PressurePeak {
                count: live.iter().filter(|&v| bank.domain(Some(&cx.value(v).ty)) != 0).count() as i64,
                ..Default::default()
            })
            .collect();
        let operations = cx.block(block).operations();
        for index in (0..operations.len()).rev() {
            let operation = operations[index];
            if !cx.has_trait(operation, &Trait::Unscheduled) {
                for (bank, peak) in banks.iter().zip(peaks.iter_mut()) {
                    let count = instruction_pressure(cx, bank, operation, &live.order);
                    if count >= peak.count {
                        *peak = PressurePeak { count, operation: Some(operation), operation_index: Some(index) };
                    }
                }
            }
            liveness_step_backward(cx, operation, &mut live);
        }
        for (max, peak) in maximum.iter_mut().zip(&peaks) {
            if peak.count > *max {
                *max = peak.count;
            }
        }
        blocks.insert(block, peaks);
    }
    RegisterPressure { banks: banks.to_vec(), blocks, maximum }
}
