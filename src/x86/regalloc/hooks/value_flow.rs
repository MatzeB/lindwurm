//! Target descriptions for the independent value-flow check (Python x86/mutate.py).
use super::*;
use crate::bytes::ByteString;
use crate::x86::gen_tables::folds::{FoldSource, VALUE_FLOW_FOLDS};

/// Constant pool reads include the width. An incoming argument may be read narrow.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct ConstantRead(ConstantAddress, i16);

#[derive(Clone, Debug)]
pub enum OperandSource {
    Register(usize),
    Slot(SlotId, Option<u32>),
    Constant(ConstantRead),
    Missing,
}

pub fn value_bits(cx: &Context, value: ValueId) -> Option<u32> {
    subregister_bits(subregister_of(&cx.value(value).ty)?)
}

pub fn recreated_constants(cx: &Context, operation: OperationId) -> Option<Opcode> {
    let opcode = opcode_of(cx, operation)?;
    if opcode != MOV32ri {
        return super::super::evex::evex_constant_origin(opcode);
    }
    let src = immediate_number(cx, operation, "src")?;
    [MOV32r0, MOV32r1, MOV32r_1]
        .into_iter()
        .find(|&op| flag_clobbering_constant(op) == Some(src))
}

pub fn constant_read(cx: &Context, function: &MIFunction, op: OperationId) -> Option<ConstantRead> {
    if let Some((address, bits, _)) = pool_read(cx, op) {
        return Some(ConstantRead(address, bits));
    }
    argument_read(cx, function, op).map(|(address, _, _)| ConstantRead(address, 0))
}

fn constant_key(
    cx: &Context,
    function: &MIFunction,
    op: OperationId,
    field: &str,
    bits: i16,
) -> Option<ConstantRead> {
    let p = memory_property(cx, op, field)?;
    if p.base != -1 || p.index != -1 {
        return None;
    }
    let a = p.address.as_ref()?;
    if a.relocation == Relocation::RipRel {
        return Some(ConstantRead(a.clone(), bits));
    }
    if a.relocation == Relocation::StackAddress
        && a.offset == 0
        && let AddressTarget::FrameSlot(name) = &a.target
        && function
            .stack_objects
            .iter()
            .any(|s| s.name == *name && s.incoming_offset.is_some())
    {
        return Some(ConstantRead(a.clone(), 0));
    }
    None
}

/// One row for every legal reading of the old operation, including reties
/// followed by reload folding. Slot identities come from the MIR alone.
pub fn replacement_operands(
    cx: &Context,
    function: &MIFunction,
    slots: &HashMap<ByteString, SlotId>,
    old: Opcode,
    op: OperationId,
) -> Vec<Vec<OperandSource>> {
    use OperandSource::{Constant, Missing, Register, Slot};
    let Some(memory) = opcode_of(cx, op) else {
        return vec![];
    };
    if old == memory
        && matches!(memory, INLINEASM | INLINEASM_BR)
        && let Some(PropValue::Asm(asm)) = property(cx, op, "asm")
    {
        let mut mapping: Vec<_> = (0..cx.operation(op).operands().len())
            .map(Register)
            .collect();
        for entry in &asm.entries {
            if let Some(a) = &entry.address
                && entry.index >= 0
            {
                let slot = a.address.as_ref().and_then(|c| match &c.target {
                    AddressTarget::FrameSlot(name) => slots.get(name),
                    _ => None,
                });
                mapping[entry.index as usize] =
                    slot.map_or(Missing, |&s| Slot(s, Some(entry.bits)));
            }
        }
        return vec![mapping];
    }
    if KEEPING.contains(&memory) {
        if !KEEPING.contains(&old) {
            return vec![];
        }
        let mut mapping: Vec<_> = (0..cx.operation(op).operands().len())
            .map(Register)
            .collect();
        if let Some(PropValue::TrapSlots(folded)) = cx
            .properties::<OperationProperties>(op)
            .and_then(|p| p.fields().first())
        {
            for (index, name) in folded {
                mapping[*index] = slots.get(name).map_or(Missing, |&s| Slot(s, None));
            }
        }
        return vec![mapping];
    }
    let specs = memory.info().operands();
    let Some((field, bits)) = specs.iter().find_map(|s| match *s {
        OperandSpec::Address { name, bits, .. } => Some((name, bits)),
        _ => None,
    }) else {
        return vec![];
    };
    let read = if let Some(s) = spill_slot(cx, op, field, slots) {
        Slot(s, (bits > 0).then_some(bits as u32))
    } else if let Some(key) = constant_key(cx, function, op, field, bits) {
        Constant(key)
    } else {
        return vec![];
    };
    if lea_addition(old) == Some(memory) {
        let kept = specs
            .iter()
            .find_map(|s| match *s {
                OperandSpec::ReadRegister { operand, .. } => Some(Register(operand.into())),
                _ => None,
            })
            .expect("LEA addition register");
        return vec![vec![read.clone(), kept.clone()], vec![kept, read]];
    }
    if self_test_fold(old) == Some(memory) {
        return if immediate_number(cx, op, "src2") == Some(0) {
            vec![vec![read.clone(), read]]
        } else {
            vec![]
        };
    }
    // Preserve the generated order, including the first mapping used in reports.
    type Forms = HashMap<(Opcode, Opcode), Vec<(bool, &'static [FoldSource])>>;
    static TABLE: OnceLock<Forms> = OnceLock::new();
    let rows = TABLE.get_or_init(|| {
        let mut rows = Forms::default();
        for &(from, to, invert, sources) in VALUE_FLOW_FOLDS {
            rows.entry((from, to)).or_default().push((invert, sources));
        }
        rows
    });
    rows.get(&(old, memory))
        .into_iter()
        .flatten()
        .filter(|(invert, _)| !invert || can_invert_ccode_uses(cx, eflags_result(cx, op)))
        .map(|(_, sources)| {
            sources
                .iter()
                .map(|s| match s {
                    FoldSource::Register(i) => Register(*i),
                    FoldSource::Memory => read.clone(),
                    FoldSource::Missing => Missing,
                })
                // A replacement reads extra operands in their original order,
                // starting after the memory form's own operands.
                .chain((declared_operands(memory)..cx.operation(op).operands().len()).map(Register))
                .collect()
        })
        .collect()
}
