//! Arguments passed in memory: `byval` blocks and the `sret` pointer (Python's
//! `memory_arguments`, `sret_index`, `_copy_byval`).
use super::{Result, Selected, Selector};
use crate::ir::ValueId;
use crate::llvm_ir::{Attribute, AttributeKind};
use crate::x86::abi::Location;
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;

// Python's selection looks only at `byval`, `align` and `sret` of a parameter (`returned` changes
// nothing there); these are refused until their lowering is checked against it.
const UNSUPPORTED: [&str; 8] = [
    "byref",
    "inreg",
    "nest",
    "swifterror",
    "swiftself",
    "swiftasync",
    "inalloca",
    "preallocated",
];

/// What each parameter of the declared function `name` passes in memory (the size and alignment
/// of a `byval` block) and the parameter that carries the `sret` pointer.
pub fn declared_memory_arguments(
    data: Option<&crate::llvm_ir::Module>,
    layout: &crate::llvm_ir::DataLayout,
    name: &str,
    count: usize,
) -> Result<(Vec<Option<(i64, i64)>>, Option<usize>)> {
    let data = data.ok_or("no module data")?;
    let global = data.named_global(name.as_bytes()).ok_or("no declaration")?;
    let crate::llvm_ir::ValueKind::Function(id) =
        data.value(global).map_err(|e| e.to_string())?.kind
    else {
        return Err("not a function".into());
    };
    let function = data.function(id).map_err(|e| e.to_string())?;
    let mut byval = Vec::new();
    let mut sret = None;
    for index in 0..count {
        let attributes = function.argument_attributes(index).unwrap_or(&[]);
        byval.push(memory_argument(attributes, layout)?);
        if attributes
            .iter()
            .any(|a| a.kind().is_some_and(|k| k.as_str() == "sret"))
        {
            sret = Some(index);
        }
    }
    if function
        .return_attributes()
        .iter()
        .any(|a| a.kind().is_some_and(|k| UNSUPPORTED.contains(&k.as_str())))
    {
        return Err("attributes of the result".into());
    }
    Ok((byval, sret))
}

/// The memory a `byval` argument with these attributes passes: the type's allocation size, at
/// least 8 bytes aligned, or more as its `align` attribute, else the type's ABI alignment, asks.
pub fn memory_argument(
    attributes: &[Attribute],
    layout: &crate::llvm_ir::DataLayout,
) -> Result<Option<(i64, i64)>> {
    for attribute in attributes {
        if let Some(kind) = attribute.kind()
            && UNSUPPORTED.contains(&kind.as_str())
        {
            return Err(format!("the attribute {}", kind.as_str()));
        }
    }
    let Some(Attribute::Type { ty, .. }) = attributes
        .iter()
        .find(|a| matches!(a, Attribute::Type { kind, .. } if *kind == AttributeKind::ByVal))
    else {
        return Ok(None);
    };
    let align = attributes.iter().find_map(|a| match a {
        Attribute::Integer {
            kind: AttributeKind::Alignment,
            value,
        } => Some(*value),
        _ => None,
    });
    let align = match align {
        Some(a) => a,
        None => layout.abi_alignment(ty).map_err(|e| e.to_string())?,
    };
    let size = layout.alloc_size(ty).map_err(|e| e.to_string())?;
    Ok(Some((size.max(1) as i64, align.max(8) as i64)))
}

/// The memory a `byval` argument written at a call passes (size, alignment), from the call's own
/// attributes, as [`memory_argument`] does from a declaration's: the type's allocation size, at
/// least 8 bytes aligned, or more as its `align` asks, else the type's ABI alignment.
pub fn call_site_memory_argument(
    attributes: &[crate::mir::DataValue],
    layout: &crate::llvm_ir::DataLayout,
) -> Result<Option<(i64, i64)>> {
    use crate::mir::{DataValue, Type as MirType};
    let field = |fields: &[(String, DataValue)], name: &str| {
        fields
            .iter()
            .find(|(key, _)| key == name)
            .map(|(_, v)| v.clone())
    };
    let (mut byval, mut align) = (None, None);
    for attribute in attributes {
        let DataValue::Constructor(_, fields) = attribute else {
            continue;
        };
        match field(fields, "name") {
            Some(DataValue::String(name)) if name == "byval" => {
                let Some(DataValue::Type(MirType::Llvm(text))) = field(fields, "argument") else {
                    return Err("byval without a type".into());
                };
                byval = Some(text);
            }
            Some(DataValue::String(name)) if name == "align" => {
                if let Some(DataValue::Number(n)) = field(fields, "argument") {
                    align = n.parse::<u64>().ok();
                }
            }
            _ => {}
        }
    }
    let Some(text) = byval else {
        return Ok(None);
    };
    let ty = crate::mir::LlvmType::from_mir_text(&text);
    let ty = ty
        .resolved()
        .to_llvm()
        .ok_or("a byval type the layout cannot size")?;
    let align = match align {
        Some(a) => a,
        None => layout.abi_alignment(&ty).map_err(|e| e.to_string())?,
    };
    let size = layout.alloc_size(&ty).map_err(|e| e.to_string())?;
    Ok(Some((size.max(1) as i64, align.max(8) as i64)))
}

impl Selector<'_> {
    /// Copy the memory a `byval` argument points to into its block of the outgoing arguments, in
    /// the call's state chain, as LLVM's CreateCopyOfByValArgument does. Blocks of up to 32 bytes
    /// move in quadwords, longer ones in XMM registers first.
    pub(super) fn copy_byval(
        &mut self,
        block: crate::ir::BlockId,
        mut state: ValueId,
        pointer: ValueId,
        location: &Location,
        area: Option<ValueId>,
    ) -> Result<ValueId> {
        let Location::Block {
            offset,
            size,
            align,
        } = location
        else {
            return Err("not a byval block".into());
        };
        let source = self
            .select_value_now(pointer)?
            .ok_or("cannot select the byval pointer")?;
        // The block of the frame, or with a call area the pointer to it plus the offset.
        let slot = match area {
            Some(_) => None,
            None => {
                let slot = self.argument_slot(None, Some(*offset));
                self.slots[slot].size = *size as u64;
                self.slots[slot].alignment = *align as u64;
                Some(slot)
            }
        };
        let base = if area.is_some() { *offset } else { 0 };
        let mut done = 0i64;
        if *size > 128 {
            // Beyond the longest run of moves (LLVM's MaxStoresPerMemcpy), `rep movsq` copies the
            // quadwords, and moves do the tail.
            done = size & -8;
            let (address, frame) = self.block_destination(area, slot, base)?;
            let mut lea = MachineBuilder::new(LEA64r, block).address("src", address);
            if let Some(frame) = frame {
                lea = lea.frame_state(frame);
            }
            let target = self.build(lea)?.result("dst");
            let copy = self.build(
                MachineBuilder::new(REP_MOVSQ_64, block)
                    .state(self.input_of(state))
                    .reg("rcx", Input::Empty)
                    .reg("rdi", Input::Now(target))
                    .reg("rsi", Input::Now(source)),
            )?;
            // The count is made after the instruction, as Python does.
            let count = self.int_constant(&num_bigint::BigInt::from(done / 8), 64)?;
            self.cx.set_operand(copy.empty[0], Some(count));
            state = copy.state().expect("a copy's state");
        }
        while done < *size {
            let left = size - done;
            let (width, load, store) = if left >= 16 && *size > 32 {
                (16, MOVUPSrm, MOVUPSmr)
            } else if left >= 8 {
                (8, MOV64rm, MOV64mr)
            } else if left >= 4 {
                (4, MOV32rm, MOV32mr)
            } else if left >= 2 {
                (2, MOVZX32rm16, MOV16mr)
            } else {
                (1, MOVZX32rm8, MOV8mr)
            };
            let loaded = self.build(
                MachineBuilder::new(load, block)
                    .state(self.input_of(state))
                    .address(
                        "src",
                        Address {
                            constant: Some(crate::x86::operands::ConstantAddress::offset(done)),
                            base: Some(Input::Now(source)),
                            ..Address::default()
                        },
                    ),
            )?;
            state = loaded.state().expect("a load's state");
            let (address, frame) = self.block_destination(area, slot, base + done)?;
            let mut builder = MachineBuilder::new(store, block)
                .state(Input::Now(state))
                .reg("src", Input::Now(loaded.result("dst")))
                .address("dst", address);
            if let Some(frame) = frame {
                builder = builder.frame_state(frame);
            }
            let stored = self.build(builder)?;
            state = stored.state().expect("a store's state");
            done += width;
        }
        Ok(state)
    }

    /// `offset` into the frame slot of an outgoing block, or into a call area. A frame slot needs
    /// the frame set up.
    fn block_destination(
        &mut self,
        area: Option<ValueId>,
        slot: Option<usize>,
        offset: i64,
    ) -> Result<(Address, Option<ValueId>)> {
        if let Some(pointer) = area {
            let address = Address {
                constant: Some(crate::x86::operands::ConstantAddress::offset(offset)),
                base: Some(Input::Now(pointer)),
                ..Address::default()
            };
            return Ok((address, None));
        }
        let frame = self.frame_setup();
        Ok((
            Address::constant(self.stack_address(slot.expect("a frame slot"), offset)),
            Some(frame),
        ))
    }

    /// The address of the incoming `byval` block at the entry: the value of the argument.
    pub(super) fn incoming_block_address(
        &mut self,
        offset: i64,
        size: i64,
        align: i64,
    ) -> Result<ValueId> {
        let slot = self.argument_slot(Some(8 + offset), None);
        self.slots[slot].size = size as u64;
        self.slots[slot].alignment = align as u64;
        let entry = self.entry;
        let frame = self.frame_setup();
        let address = Address::constant(self.stack_address(slot, 0));
        let built = self.build(
            MachineBuilder::new(LEA64r, entry)
                .address("src", address)
                .frame_state(frame),
        )?;
        Ok(built.result("dst"))
    }
}

impl Selector<'_> {
    /// The offset and type of each member of a result returned in memory.
    pub(super) fn memory_result_members(
        &self,
        ty: &crate::mir::LlvmType,
    ) -> Result<Vec<(i64, crate::mir::LlvmType)>> {
        let ty = &*ty.resolved();
        let members = crate::x86::abi::aggregate_members(ty)?;
        let offsets: Vec<i64> = if let crate::mir::LlvmType::Struct { .. } = ty {
            let llvm = ty.to_llvm().ok_or("a struct the layout cannot size")?;
            self.layout
                .struct_layout(&llvm)
                .map_err(|e| e.to_string())?
                .field_offsets
                .iter()
                .map(|&o| o as i64)
                .collect()
        } else {
            let size = match members.first() {
                Some(m) => self
                    .layout
                    .alloc_size(&m.to_llvm().ok_or("a member the layout cannot size")?)
                    .map_err(|e| e.to_string())? as i64,
                None => 0,
            };
            (0..members.len() as i64).map(|i| i * size).collect()
        };
        Ok(offsets.into_iter().zip(members).collect())
    }

    /// The load and the store of a member of a result in memory.
    pub(super) fn member_moves(ty: &crate::mir::LlvmType) -> Result<(Opcode, Opcode)> {
        use crate::mir::LlvmType;
        Ok(match ty {
            LlvmType::Float => (MOVSSrm, MOVSSmr),
            LlvmType::Double => (MOVSDrm, MOVSDmr),
            LlvmType::Vector { .. } => (MOVUPSrm, MOVUPSmr),
            LlvmType::X86Fp80 => (X87_LOAD80, X87_STORE80),
            LlvmType::Integer(8) => (MOVZX32rm8, MOV8mr),
            LlvmType::Integer(16) => (MOVZX32rm16, MOV16mr),
            LlvmType::Integer(32) => (MOV32rm, MOV32mr),
            LlvmType::Integer(64) | LlvmType::Pointer { .. } => (MOV64rm, MOV64mr),
            other => {
                return Err(format!(
                    "Unsupported member of a result in memory: {other:?}"
                ));
            }
        })
    }

    /// A load of a member of a result in memory: the state after it and the value.
    pub(super) fn member_load(
        &mut self,
        block: crate::ir::BlockId,
        state: Input,
        member: &crate::mir::LlvmType,
        address: Address,
        frame: Option<ValueId>,
    ) -> Result<(ValueId, ValueId)> {
        let mut builder = if *member == crate::mir::LlvmType::X86Fp80 {
            let builder = MachineBuilder::new(X87_LOAD80, block)
                .state(state)
                .address("mem", address);
            self.with_scratch(builder, false)
        } else {
            let (load, _) = Self::member_moves(member)?;
            MachineBuilder::new(load, block)
                .state(state)
                .address("src", address)
        };
        if let Some(frame) = frame {
            builder = builder.frame_state(frame);
        }
        let built = self.build(builder)?;
        Ok((built.state().expect("a load's state"), built.result("dst")))
    }

    /// A store of a member of a result in memory: the state after it.
    pub(super) fn member_store(
        &mut self,
        block: crate::ir::BlockId,
        state: Input,
        value: Input,
        member: &crate::mir::LlvmType,
        address: Address,
        frame: Option<ValueId>,
    ) -> Result<ValueId> {
        let mut builder = if *member == crate::mir::LlvmType::X86Fp80 {
            let builder = MachineBuilder::new(X87_STORE80, block)
                .state(state)
                .reg("src1", value)
                .address("mem", address);
            self.with_scratch(builder, false)
        } else {
            let (_, store) = Self::member_moves(member)?;
            MachineBuilder::new(store, block)
                .state(state)
                .reg("src", value)
                .address("dst", address)
        };
        if let Some(frame) = frame {
            builder = builder.frame_state(frame);
        }
        let built = self.build(builder)?;
        Ok(built.state().expect("a store's state"))
    }

    /// `lea` of a new frame slot in the entry block.
    pub(super) fn stack_pointer(&mut self, slot: usize) -> Result<ValueId> {
        let entry = self.entry;
        let frame = self.frame_setup();
        let address = Address::constant(self.stack_address(slot, 0));
        Ok(self
            .build(
                MachineBuilder::new(LEA64r, entry)
                    .address("src", address)
                    .frame_state(frame),
            )?
            .result("dst"))
    }
}

#[allow(dead_code)]
fn unused(_: Selected) {}
