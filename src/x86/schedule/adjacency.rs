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

/// What `MacroFusion::rebase_read` changed, to undo it.
pub struct RebaseUndo {
    operation: OperationId,
    uses: Vec<usize>,
    register: crate::ir::ValueId,
    field: usize,
    address: crate::x86::operands::AddressProps,
}

impl RebaseUndo {
    pub fn undo(self, cx: &mut Context) {
        for &index in &self.uses {
            let operand = cx.operation(self.operation).operands()[index];
            cx.set_operand(operand, Some(self.register));
        }
        set_address(cx, self.operation, self.field, self.address);
    }
}

fn set_address(
    cx: &mut Context,
    operation: OperationId,
    field: usize,
    address: crate::x86::operands::AddressProps,
) {
    cx.properties_mut::<crate::mir::OperationProperties>(operation)
        .expect("MIR properties")
        .machine[field] = PropValue::Mem(address);
}

/// The one address operand of `operation`: its properties field and value.
fn single_address(
    cx: &Context,
    operation: OperationId,
) -> Option<(usize, crate::x86::operands::AddressProps)> {
    let machine = &cx
        .operation(operation)
        .properties::<crate::mir::OperationProperties>()?
        .machine;
    let mut found = None;
    for (field, value) in machine.iter().enumerate() {
        if let PropValue::Mem(address) = value {
            if found.is_some() {
                return None;
            }
            found = Some((field, address.clone()));
        }
    }
    found
}

/// The constant and the register of a 64-bit `lea` that only adds the two.
fn lea_step(cx: &Context, operation: OperationId) -> Option<(i64, crate::ir::ValueId)> {
    use crate::x86::instructions::AddressKind;
    use crate::x86::operands::AddressTarget;
    if opcode_of(cx, operation) != Some(LEA64r) {
        return None;
    }
    let (_, properties) = single_address(cx, operation)?;
    let address = properties.address.as_ref()?;
    if properties.kind != AddressKind::Plain
        || properties.segment.is_some()
        || properties.base < 0
        || properties.index >= 0
        || address.relocation != Relocation::Absolute
        || !matches!(address.target, AddressTarget::None)
    {
        return None;
    }
    let base = cx.operation(operation).operands()[properties.base as usize];
    Some((address.offset, value_of(cx, base)))
}

impl MacroFusion {
    /// Make the address of `first` read the result of `mover`, a `lea` of a register plus a
    /// constant, in place of that register, with the constant taken off the displacement; return
    /// the undo (Python `X86MacroFusion.rebase_read`).
    ///
    /// Only a plain base or index register is rebased, of an address with no symbol or relative
    /// to a stack object, never a value `first` also reads otherwise, and the displacement must
    /// stay a signed 32-bit one.
    pub fn rebase_read(
        &self,
        cx: &mut Context,
        first: OperationId,
        mover: OperationId,
    ) -> Option<RebaseUndo> {
        use crate::x86::instructions::AddressKind;
        use crate::x86::operands::{AddressTarget, ConstantAddress};
        let (step, register) = lea_step(cx, mover)?;
        let (field, properties) = single_address(cx, first)?;
        if properties.kind != AddressKind::Plain || properties.segment.is_some() {
            return None;
        }
        let address = properties.address.clone();
        if let Some(address) = &address
            && !(address.relocation == Relocation::StackAddress
                || (address.relocation == Relocation::Absolute
                    && matches!(address.target, AddressTarget::None)))
        {
            return None;
        }
        let uses: Vec<usize> = cx
            .operation(first)
            .operands()
            .iter()
            .enumerate()
            .filter(|&(_, &operand)| cx.operand(operand).value == Some(register))
            .map(|(index, _)| index)
            .collect();
        if uses.is_empty()
            || uses
                .iter()
                .any(|&index| index as i32 != properties.base && index as i32 != properties.index)
        {
            return None;
        }
        let mut delta: i64 = 0;
        if uses.contains(&(properties.base as usize)) && properties.base >= 0 {
            delta += step;
        }
        if properties.index >= 0 && uses.contains(&(properties.index as usize)) {
            delta += step << properties.scale;
        }
        let offset = address.as_ref().map_or(0, |a| a.offset) - delta;
        if !(-(1i64 << 31)..1i64 << 31).contains(&offset) {
            return None;
        }
        let result = cx.operation(mover).results()[0];
        let moved = match &address {
            Some(a) if a.relocation != Relocation::Absolute => {
                let mut a = a.clone();
                a.offset = offset;
                Some(a)
            }
            _ if offset != 0 => Some(ConstantAddress::offset(offset)),
            _ => None,
        };
        let mut rebased = properties.clone();
        rebased.address = moved;
        for &index in &uses {
            let operand = cx.operation(first).operands()[index];
            cx.set_operand(operand, Some(result));
        }
        set_address(cx, first, field, rebased);
        Some(RebaseUndo {
            operation: first,
            uses,
            register,
            field,
            address: properties,
        })
    }
}
