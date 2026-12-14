//! Arguments passed in memory: `byval` blocks and the `sret` pointer (Python's
//! `memory_arguments`, `sret_index`, `_copy_byval`).
use super::{Result, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::llvm_ir::{Attribute, AttributeKind};
use crate::x86::abi::Location;
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;

/// The one parameter of `nest`, those with the attribute, which carries the static-chain pointer.
fn nest_index(nest: impl IntoIterator<Item = bool>) -> Result<Option<usize>> {
    let mut positions = nest.into_iter().enumerate().filter(|&(_, nest)| nest);
    let first = positions.next();
    if positions.next().is_some() {
        return Err("Multiple nest parameters".into());
    }
    Ok(first.map(|(index, _)| index))
}

fn has_attribute(attributes: &[Attribute], kind: AttributeKind) -> bool {
    attributes.iter().any(|a| a.kind() == Some(kind))
}

/// The declaration of the function `name` in the module's data.
fn declaration<'a>(
    data: Option<&'a crate::llvm_ir::Module>,
    name: &[u8],
) -> Option<&'a crate::llvm_ir::Function> {
    let data = data?;
    match data.value(data.named_global(name)?).ok()?.kind {
        crate::llvm_ir::ValueKind::Function(id) => data.function(id).ok(),
        _ => None,
    }
}

/// The parameter of the declared function `name` that carries the static-chain pointer.
pub fn declared_nest_index(
    data: Option<&crate::llvm_ir::Module>,
    name: &[u8],
) -> Result<Option<usize>> {
    let Some(function) = declaration(data, name) else {
        return Ok(None);
    };
    nest_index((0..function.arguments().len()).map(|index| {
        has_attribute(
            function.argument_attributes(index).unwrap_or_default(),
            AttributeKind::Nest,
        )
    }))
}

/// Whether each argument of `call` has the attribute `kind`, by the attributes of the call or of
/// the declaration it names (Python's `call_argument_attributes`). An indirect call has only its
/// own.
fn call_arguments_with<'a>(
    cx: &crate::mir::Context,
    data: Option<&'a crate::llvm_ir::Module>,
    call: OperationId,
    view: &'a matchers::CallView<'_>,
    kind: AttributeKind,
) -> impl Iterator<Item = bool> + 'a {
    let declared = matchers::called_function(cx, call).and_then(|name| declaration(data, name));
    (0..matchers::call_arguments(cx, call).len()).map(move |index| {
        let own = view.argument_attributes.get(index);
        own.is_some_and(|own| {
            crate::x86::abi::data_names(own)
                .iter()
                .any(|(name, string)| !string && name == kind.as_str())
        }) || declared
            .and_then(|function| function.argument_attributes(index))
            .is_some_and(|attributes| has_attribute(attributes, kind))
    })
}

/// The argument of `call` that carries the static-chain pointer (Python's `nest_index`).
pub fn call_nest_index(
    cx: &crate::mir::Context,
    data: Option<&crate::llvm_ir::Module>,
    call: OperationId,
    view: &matchers::CallView<'_>,
) -> Result<Option<usize>> {
    nest_index(call_arguments_with(
        cx,
        data,
        call,
        view,
        AttributeKind::Nest,
    ))
}

/// The argument of `call` that carries an `sret` pointer (Python's `sret_index`).
pub fn call_sret_index(
    cx: &crate::mir::Context,
    data: Option<&crate::llvm_ir::Module>,
    call: OperationId,
    view: &matchers::CallView<'_>,
) -> Option<usize> {
    call_arguments_with(cx, data, call, view, AttributeKind::StructRet).position(|sret| sret)
}

/// What each parameter of the declared function `name` passes in memory (the size and alignment
/// of a `byval` block) and the parameter that carries the `sret` pointer.
// Python's tuple.
#[allow(clippy::type_complexity)]
pub fn declared_memory_arguments(
    data: Option<&crate::llvm_ir::Module>,
    layout: &crate::llvm_ir::DataLayout,
    name: &[u8],
    count: usize,
) -> Result<(Vec<Option<(i64, i64)>>, Option<usize>)> {
    let data = data.ok_or("no module data")?;
    let global = data.named_global(name).ok_or("no declaration")?;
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
        byval.push(memory_argument(data.types(), attributes, layout)?);
        if attributes
            .iter()
            .any(|a| a.kind().is_some_and(|k| k.as_str() == "sret"))
        {
            sret = Some(index);
        }
    }
    Ok((byval, sret))
}

/// The memory a `byval` argument with these attributes passes: the type's allocation size, at
/// least 8 bytes aligned, or more as its `align` attribute, else the type's ABI alignment, asks.
pub fn memory_argument(
    types: &crate::llvm_ir::TypeTable,
    attributes: &[Attribute],
    layout: &crate::llvm_ir::DataLayout,
) -> Result<Option<(i64, i64)>> {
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
        None => layout
            .abi_alignment(types, &types[*ty])
            .map_err(|e| e.to_string())?,
    };
    let size = layout
        .alloc_size(types, &types[*ty])
        .map_err(|e| e.to_string())?;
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
        None => layout
            .abi_alignment(&ty.types, ty.get())
            .map_err(|e| e.to_string())?,
    };
    let size = layout
        .alloc_size(&ty.types, ty.get())
        .map_err(|e| e.to_string())?;
    Ok(Some((size.max(1) as i64, align.max(8) as i64)))
}

/// The `byval` type and `align` of call-site attributes.
fn call_site_byval(
    attributes: &[crate::mir::DataValue],
) -> (Option<crate::mir::LlvmType>, Option<u64>) {
    use crate::mir::{DataValue, Type as MirType};
    let (mut byval, mut align) = (None, None);
    for attribute in attributes {
        let DataValue::Constructor(_, fields) = attribute else {
            continue;
        };
        let field = |name: &str| fields.iter().find(|(key, _)| key == name).map(|(_, v)| v);
        match field("name") {
            Some(DataValue::String(name)) if name == "byval" && byval.is_none() => {
                if let Some(DataValue::Type(MirType::Llvm(text))) = field("argument") {
                    byval = Some(crate::mir::LlvmType::from_mir_text(text));
                }
            }
            Some(DataValue::String(name)) if name == "align" && align.is_none() => {
                if let Some(DataValue::Number(n)) = field("argument") {
                    align = n.parse::<u64>().ok();
                }
            }
            _ => {}
        }
    }
    (byval, align)
}

/// Where a `byval` copy reads: the argument's pointer, or a frame slot (a tail call's
/// temporary copy).
#[derive(Clone, Copy)]
pub(super) enum ByvalSource {
    Value(ValueId),
    Slot(usize),
}

impl Selector<'_> {
    /// [`byval_source_alignment`] of the function being selected.
    pub(super) fn byval_source_alignment(
        &self,
        call: crate::ir::OperationId,
        index: usize,
    ) -> Result<u64> {
        byval_source_alignment(self.cx, self.data, &self.layout, call, index)
    }

    /// Copy the memory a `byval` argument points to into its block of the outgoing arguments, in
    /// the call's state chain, as LLVM's CreateCopyOfByValArgument does. Blocks of up to 32 bytes
    /// move in quadwords, longer ones in XMM registers first.
    /// `destination` replaces the outgoing block, for a tail call's temporary copy and the
    /// incoming block it fills. Also returns the first operation in the state chain, if any.
    #[allow(clippy::too_many_arguments)] // Python's parameters
    pub(super) fn copy_byval(
        &mut self,
        block: crate::ir::BlockId,
        mut state: ValueId,
        pointer: ByvalSource,
        location: &Location,
        area: Option<ValueId>,
        source_alignment: u64,
        destination: Option<usize>,
    ) -> Result<(ValueId, Option<OperationId>)> {
        let mut first = None;
        let Location::Block {
            offset,
            size,
            align,
        } = location
        else {
            return Err("not a byval block".into());
        };
        assert!(*align <= 16 || area.is_some() || destination.is_some());
        let source = match pointer {
            ByvalSource::Value(pointer) => ByvalSource::Value(
                self.select_value_now(pointer)?
                    .ok_or("cannot select the byval pointer")?,
            ),
            slot => slot,
        };
        // The block of the frame, or with a call area the pointer to it plus the offset.
        let (slot, area) = match (destination, area) {
            (Some(destination), _) => (Some(destination), None),
            (None, Some(area)) => (None, Some(area)),
            (None, None) => {
                let slot = self.argument_slot(None, Some(*offset));
                self.slots[slot].size = *size as u64;
                self.slots[slot].alignment = *align as u64;
                (Some(slot), None)
            }
        };
        let base = if area.is_some() { *offset } else { 0 };
        // The memcpy policy's widths, alignments, overlapping final chunks and store budget. Beyond
        // that budget, `rep movsq` copies the quadwords and ordinary moves copy the tail. The
        // outgoing block is private; overlapping tail chunks do not imply overlapping
        // source/destination ranges.
        let policy = crate::x86::call_rewrites::memory_lowering_policy(&self.policy);
        let size_bytes = *size as u64;
        let destination_alignment = *align as u64;
        let mut chunks = if size_bytes <= policy.max_bytes {
            crate::isel::lower_memops::plan_memory_accesses(
                size_bytes,
                source_alignment,
                destination_alignment,
                &policy,
                policy.max_copy_stores as u64,
            )
        } else {
            None
        };
        let mut done = 0i64;
        if chunks.is_none() {
            done = size & -8;
            if done != 0 {
                let source = match source {
                    ByvalSource::Value(source) => source,
                    ByvalSource::Slot(slot) => self.stack_pointer(slot)?,
                };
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
                first.get_or_insert(copy.op);
                state = copy.state().expect("a copy's state");
            }
            let gcd = |a: u64, b: u64| -> u64 {
                let (mut a, mut b) = (a, b);
                while b != 0 {
                    (a, b) = (b, a % b);
                }
                a
            };
            chunks = crate::isel::lower_memops::plan_memory_accesses(
                size_bytes - done as u64,
                gcd(source_alignment, done as u64),
                gcd(destination_alignment, done as u64),
                &policy,
                size_bytes,
            );
        }
        for (at, access) in chunks.expect("a plan within the byte count") {
            let at = done + at as i64;
            let (load, store) = match access.size() {
                32 => (VMOVUPSYrm, VMOVUPSYmr),
                16 => (MOVUPSrm, MOVUPSmr),
                8 => (MOV64rm, MOV64mr),
                4 => (MOV32rm, MOV32mr),
                2 => (MOVZX32rm16, MOV16mr),
                _ => (MOVZX32rm8, MOV8mr),
            };
            // A frame object's address stays symbolic (Python `_MemoryAccess.address`).
            let mut builder = MachineBuilder::new(load, block).state(self.input_of(state));
            let stack = match source {
                ByvalSource::Slot(slot) => Some(self.stack_address(slot, at)),
                ByvalSource::Value(source) => self.selected_stack_address(source, at),
            };
            builder = match stack {
                Some(stack) => builder
                    .address(
                        "src",
                        Address {
                            constant: Some(stack),
                            ..Address::default()
                        },
                    )
                    .frame_state(self.frame_setup()),
                None => builder.address(
                    "src",
                    Address {
                        constant: Some(crate::x86::operands::ConstantAddress::offset(at)),
                        base: Some(Input::Now(match source {
                            ByvalSource::Value(source) => source,
                            ByvalSource::Slot(_) => unreachable!("a slot has a stack address"),
                        })),
                        ..Address::default()
                    },
                ),
            };
            let loaded = self.build(builder)?;
            first.get_or_insert(loaded.op);
            state = loaded.state().expect("a load's state");
            let (address, frame) = self.block_destination(area, slot, base + at)?;
            let mut builder = MachineBuilder::new(store, block)
                .state(Input::Now(state))
                .reg("src", Input::Now(loaded.result("dst")))
                .address("dst", address);
            if let Some(frame) = frame {
                builder = builder.frame_state(frame);
            }
            let stored = self.build(builder)?;
            state = stored.state().expect("a store's state");
        }
        Ok((state, first))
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
        let slot = self.incoming_slot(offset, size, align);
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
        use crate::mir::LlvmType;
        let ty = &*ty.resolved();
        let (members, offsets): (Vec<LlvmType>, Vec<i64>) = match ty {
            LlvmType::Struct { fields, .. } => {
                let llvm = ty.to_llvm().ok_or("a struct the layout cannot size")?;
                let layout = self
                    .layout
                    .struct_layout(&llvm.types, llvm.get())
                    .map_err(|e| e.to_string())?;
                let offsets = layout.field_offsets.iter().map(|&o| o as i64);
                (fields.clone(), offsets.collect())
            }
            LlvmType::Array { count, element } => {
                let llvm = element.to_llvm().ok_or("a member the layout cannot size")?;
                let size = self
                    .layout
                    .alloc_size(&llvm.types, llvm.get())
                    .map_err(|e| e.to_string())? as i64;
                (
                    vec![(**element).clone(); *count as usize],
                    (0..*count as i64).map(|i| i * size).collect(),
                )
            }
            // A wide integer passes as the i64 parts of its store size.
            _ => {
                let members = crate::x86::abi::aggregate_members(ty)?;
                return Ok((0..).step_by(8).zip(members).collect());
            }
        };
        let mut leaves = Vec::new();
        for (offset, member) in offsets.into_iter().zip(members) {
            if matches!(
                &*member.resolved(),
                LlvmType::Struct { .. } | LlvmType::Array { .. }
            ) {
                let inner = self.memory_result_members(&member)?;
                leaves.extend(inner.into_iter().map(|(at, leaf)| (offset + at, leaf)));
            } else if member == LlvmType::Integer(128) {
                leaves.extend([0, 8].map(|at| (offset + at, LlvmType::Integer(64))));
            } else {
                leaves.push((offset, member));
            }
        }
        Ok(leaves)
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

/// Whether the argument `index` of `call` is `byval`, by the call's attributes or the
/// declaration's.
pub(crate) fn is_byval(
    cx: &crate::mir::Context,
    data: Option<&crate::llvm_ir::Module>,
    call: crate::ir::OperationId,
    index: usize,
) -> bool {
    if crate::isel::rewrite::matchers::call_view(cx, call)
        .and_then(|view| view.argument_attributes.get(index))
        .is_some_and(|attributes| call_site_byval(attributes).0.is_some())
    {
        return true;
    }
    crate::isel::rewrite::matchers::called_function(cx, call)
        .and_then(|name| declaration(data, name.as_bytes()))
        .and_then(|function| function.argument_attributes(index))
        .is_some_and(|attributes| has_attribute(attributes, AttributeKind::ByVal))
}

/// The alignment the source pointer of the `byval` argument `index` of `call` promises: its
/// `align`, else the ABI alignment of the type, from the call's attributes and then the
/// declaration's, as Python's `memory_arguments(call_argument_attributes(...))`. The ABI's
/// minimum of eight for the outgoing block does not strengthen it.
pub(crate) fn byval_source_alignment(
    cx: &crate::mir::Context,
    data: Option<&crate::llvm_ir::Module>,
    layout: &crate::llvm_ir::DataLayout,
    call: crate::ir::OperationId,
    index: usize,
) -> Result<u64> {
    let view =
        crate::isel::rewrite::matchers::call_view(cx, call).ok_or("a call without its record")?;
    let (mut byval, mut align) = view
        .argument_attributes
        .get(index)
        .map(|a| call_site_byval(a))
        .unwrap_or((None, None));
    let mut declared_type = None;
    if let Some(name) = crate::isel::rewrite::matchers::called_function(cx, call)
        && let Some(data) = data
        && let Some(global) = data.named_global(name.as_bytes())
        && let Ok(crate::llvm_ir::ValueKind::Function(id)) = data.value(global).map(|v| v.kind)
        && let Ok(function) = data.function(id)
    {
        for attribute in function.argument_attributes(index).unwrap_or(&[]) {
            match attribute {
                Attribute::Type { kind, ty } if *kind == AttributeKind::ByVal => {
                    declared_type.get_or_insert(*ty);
                }
                Attribute::Integer {
                    kind: AttributeKind::Alignment,
                    value,
                } => {
                    align.get_or_insert(*value);
                }
                _ => {}
            }
        }
    }
    if let Some(align) = align {
        return Ok(align);
    }
    let scratch;
    let (types, ty) = match byval.take() {
        Some(ty) => {
            scratch = ty
                .resolved()
                .to_llvm()
                .ok_or("a byval type the layout cannot size")?;
            (&scratch.types, scratch.get())
        }
        None => {
            let ty = declared_type.ok_or("byval without a type")?;
            let data = data.ok_or("byval without a type")?;
            (data.types(), data.ty(ty))
        }
    };
    layout.abi_alignment(types, ty).map_err(|e| e.to_string())
}
