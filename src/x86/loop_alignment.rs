//! Conservative byte bounds for small scalar loops at final block layout (Python
//! `x86/loop_alignment.py`).
//!
//! A partial encoding model, not an instruction-count estimate: unknown instructions decline the
//! stronger alignment. Bounds allow EVEX promotion after layout and the worst SIB/displacement
//! encoding; no selected instruction here gains a false-dependency breaker later.
use crate::ir::{BlockId, OperationId};
use crate::mir::{Context, OperationProperties};
use crate::x86::extension::opcode_of;
use crate::x86::instructions::traits;
use crate::x86::operands::{AddressTarget, PropValue};

/// REX + opcode + ModRM, including the two-byte sign-extension opcode.
const REGISTER_BOUNDS: &[(&str, (u32, u32))] = &[
    ("INC32r", (2, 3)),
    ("INC64r", (3, 3)),
    ("DEC32r", (2, 3)),
    ("DEC64r", (3, 3)),
    ("MOV32rr", (2, 3)),
    ("MOV64rr", (3, 3)),
    ("ADD32rr", (2, 3)),
    ("ADD64rr", (3, 3)),
    ("SUB32rr", (2, 3)),
    ("SUB64rr", (3, 3)),
    ("CMP32rr", (2, 3)),
    ("CMP64rr", (3, 3)),
];

/// Prefix + opcode + ModRM; memory adds a possible SIB and displacement.
const MEMORY_BOUNDS: &[(&str, (u32, u32))] = &[
    ("MOVSX64rm32", (3, 3)),
    ("MOVSX64rm8", (4, 4)),
    ("MOVSX64rm16", (4, 4)),
    ("MOV32rm", (2, 3)),
    ("MOV64rm", (3, 3)),
    ("VMOVSDrm", (4, 6)),
    ("VMOVSDrm_alt", (4, 6)),
    ("VMOVSDmr", (4, 6)),
    ("VMOVSSrm", (4, 6)),
    ("VMOVSSmr", (4, 6)),
    ("VFMADD231SDm", (5, 6)),
    ("VFMADD213SDm", (5, 6)),
    ("VFMADD132SDm", (5, 6)),
    ("VFMADD231SSm", (5, 6)),
    ("VFMADD213SSm", (5, 6)),
    ("VFMADD132SSm", (5, 6)),
];

fn bounds_of(table: &[(&str, (u32, u32))], name: &str) -> Option<(u32, u32)> {
    table.iter().find(|(n, _)| *n == name).map(|(_, b)| *b)
}

fn memory_extra(cx: &Context, operation: OperationId) -> Option<u32> {
    let machine = &cx
        .operation(operation)
        .properties::<OperationProperties>()?
        .machine;
    let addresses: Vec<_> = machine
        .iter()
        .filter_map(|v| match v {
            PropValue::Mem(address) => Some(address),
            _ => None,
        })
        .collect();
    let [address] = addresses[..] else {
        return None;
    };
    let mut extra = 1; // Worst-case SIB, even if this base needs none.
    match &address.address {
        None => extra += 1,
        Some(displacement) if !matches!(displacement.target, AddressTarget::None) => extra += 4,
        Some(displacement) => {
            extra += if (-128..=127).contains(&displacement.offset) {
                1
            } else {
                4
            }
        }
    }
    if address.base < 0 {
        extra = extra.max(5); // Absolute/relative disp32, possibly SIB.
    }
    if address.segment.is_some() {
        extra += 1;
    }
    Some(extra)
}

/// Bound one block with a short self back edge and a fall-through exit (Python
/// `small_loop_size`). Zero-code operations contribute nothing.
pub fn small_loop_size(cx: &Context, block: BlockId) -> Option<(u32, u32)> {
    let (mut lower, mut upper) = (0, 0);
    for &operation in cx.block(block).operations() {
        if cx.has_trait(operation, &crate::ir::Trait::NoCode) {
            continue;
        }
        let opcode = opcode_of(cx, operation)?;
        if opcode.info().has_trait(traits::NO_CODE) {
            continue;
        }
        let name = opcode.name();
        let bounds = if matches!(name, "JCC_1" | "JCC_2" | "JCC_4") {
            (2, 2)
        } else if let Some(bounds) = bounds_of(REGISTER_BOUNDS, name) {
            bounds
        } else if let Some(bounds) = bounds_of(MEMORY_BOUNDS, name) {
            (bounds.0, bounds.1 + memory_extra(cx, operation)?)
        } else {
            return None;
        };
        lower += bounds.0;
        upper += bounds.1;
    }
    Some((lower, upper))
}
