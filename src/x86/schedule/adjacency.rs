//! Target-requested instruction pairs, ignoring state-only pseudo operations (Python
//! `scheduler/adjacency.py`), and x86 macro fusion (`x86/macro_fusion.py`): the CPU-tuned
//! CMP/TEST/ALU + Jcc policy. The schedulers own dependency, physical-register and pressure
//! checks; no IR edges change.

use crate::ir::{OperationId, Trait};
use crate::mir::{Context, Type};
use crate::x86::access::{owner_of, value_of_operand as value_of};
use crate::x86::extension::{memory_property, opcode_of, property};
use crate::x86::features::Features;
use crate::x86::gen_tables::features::{TuningBranchFusion, TuningMacroFusion};
use crate::x86::instructions::*;
use crate::x86::operands::{CondCode, PropValue, Relocation};
use crate::x86::registers::R_EFLAGS;

pub fn emits_instruction(cx: &Context, operation: OperationId) -> bool {
    !cx.has_trait(operation, &Trait::NoCode) && !cx.has_trait(operation, &Trait::Unscheduled)
}

/// Local data-dependent pairs in stable consumer/operand order.
pub fn requested_pairs(
    cx: &Context,
    operations: &[OperationId],
    policy: &dyn Fn(&Context, OperationId, OperationId) -> bool,
) -> Vec<(OperationId, OperationId)> {
    let mut result = Vec::new();
    let mut used: Vec<OperationId> = Vec::new();
    for &second in operations.iter().rev() {
        if used.contains(&second) || !emits_instruction(cx, second) {
            continue;
        }
        for &operand in cx.operation(second).operands() {
            let Some(first) = owner_of(cx, value_of(cx, operand)) else {
                continue;
            };
            if cx.operation(first).block == cx.operation(second).block
                && !used.contains(&first)
                && emits_instruction(cx, first)
                && policy(cx, first, second)
            {
                result.push((first, second));
                used.push(first);
                used.push(second);
                break;
            }
        }
    }
    result
}

pub fn adjacent(
    cx: &Context,
    operations: &[OperationId],
    first: OperationId,
    second: OperationId,
) -> bool {
    let start = operations.iter().position(|&o| o == first).expect("first");
    let end = operations
        .iter()
        .position(|&o| o == second)
        .expect("second");
    start < end
        && !operations[start + 1..end]
            .iter()
            .any(|&o| emits_instruction(cx, o))
}

/// Delay the producer past independent instructions, preserving SSA order. State joins depending
/// on the producer travel with it and emit no code. A real intermediate consumer makes adjacency
/// impossible, even if it only reads the producer's arithmetic result rather than its flags.
pub fn clustered_order(
    cx: &Context,
    operations: &[OperationId],
    first: OperationId,
    second: OperationId,
) -> Option<Vec<OperationId>> {
    let start = operations.iter().position(|&o| o == first).expect("first");
    let end = operations
        .iter()
        .position(|&o| o == second)
        .expect("second");
    if start >= end {
        return None;
    }
    let mut cluster = vec![first];
    let mut earlier = Vec::new();
    for &operation in &operations[start + 1..end] {
        let depends =
            cx.operation(operation).operands().iter().any(|&o| {
                owner_of(cx, value_of(cx, o)).is_some_and(|owner| cluster.contains(&owner))
            });
        if depends {
            if emits_instruction(cx, operation) {
                return None;
            }
            cluster.push(operation);
        } else {
            earlier.push(operation);
        }
    }
    let mut result = operations[..start].to_vec();
    result.extend(earlier);
    result.extend(cluster);
    result.extend_from_slice(&operations[end..]);
    Some(result)
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Kind {
    Test,
    Cmp,
    Inc,
}

fn kind_of(name: &str) -> Option<Kind> {
    const TABLE: [(&[&str], Kind, &[&str]); 5] = [
        (
            &["TEST"],
            Kind::Test,
            &["rr", "mr", "ri", "ri32", "i8", "i16", "i32"],
        ),
        (
            &["CMP"],
            Kind::Cmp,
            &["rr", "mr", "rm", "ri", "ri8", "ri32", "i8", "i16", "i32"],
        ),
        (
            &["AND"],
            Kind::Test,
            &["rr", "rm", "ri", "ri8", "ri32", "i8", "i16", "i32"],
        ),
        (
            &["ADD", "SUB"],
            Kind::Cmp,
            &["rr", "rm", "ri", "ri8", "ri32", "i8", "i16", "i32"],
        ),
        (&["INC", "DEC"], Kind::Inc, &["r", "r_alt"]),
    ];
    for (prefixes, kind, forms) in TABLE {
        for prefix in prefixes {
            if let Some(rest) = name.strip_prefix(prefix) {
                for bits in ["8", "16", "32", "64"] {
                    if let Some(form) = rest.strip_prefix(bits)
                        && forms.contains(&form)
                    {
                        return Some(kind);
                    }
                }
            }
        }
    }
    None
}

const EQUALITY_SIGNED: [CondCode; 6] = [
    CondCode::EQUAL,
    CondCode::NOT_EQUAL,
    CondCode::LESS,
    CondCode::LESS_EQUAL,
    CondCode::GREATER,
    CondCode::GREATER_EQUAL,
];
const UNSIGNED: [CondCode; 4] = [
    CondCode::BELOW,
    CondCode::BELOW_EQUAL,
    CondCode::ABOVE,
    CondCode::ABOVE_EQUAL,
];

pub struct MacroFusion {
    pub features: Features,
}

impl MacroFusion {
    pub fn enabled(&self) -> bool {
        self.features.contains(TuningBranchFusion) || self.features.contains(TuningMacroFusion)
    }

    pub fn should_schedule_adjacent(
        &self,
        cx: &Context,
        first: OperationId,
        second: OperationId,
    ) -> bool {
        if !self.enabled() {
            return false;
        }
        let Some(second_opcode) = opcode_of(cx, second) else {
            return false;
        };
        if !matches!(second_opcode.name(), "JCC_1" | "JCC_4") {
            return false;
        }
        let reads_flags = cx.operation(second).operands().iter().any(|&o| {
            let value = value_of(cx, o);
            owner_of(cx, value) == Some(first)
                && matches!(&cx.value(value).ty, Type::Register(f) if f.register == R_EFLAGS)
        });
        if !reads_flags {
            return false;
        }
        let Some(opcode) = opcode_of(cx, first) else {
            return false;
        };
        let Some(kind) = kind_of(opcode.name()) else {
            return false;
        };
        for spec in opcode.info().operands() {
            if let OperandSpec::Address { name, .. } = spec
                && let Some(address) = memory_property(cx, first, name)
                && let Some(constant) = &address.address
                && !matches!(
                    constant.relocation,
                    Relocation::Absolute | Relocation::StackAddress
                )
            {
                return false;
            }
        }
        let Some(PropValue::Cond(condition)) = property(cx, second, "cond") else {
            return false;
        };
        if self.features.contains(TuningBranchFusion) {
            return opcode.name().starts_with("CMP") || opcode.name().starts_with("TEST");
        }
        match kind {
            Kind::Test => true,
            Kind::Cmp => EQUALITY_SIGNED.contains(condition) || UNSIGNED.contains(condition),
            Kind::Inc => EQUALITY_SIGNED.contains(condition),
        }
    }
}
