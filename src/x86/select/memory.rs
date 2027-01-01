//! Memory: address operands, frame slots, static allocas, global addresses, loads and stores
//! (Python's `_isel_address_op`, `_alloca_slot`, `_isel_alloca`, `_isel_global_value`,
//! `_isel_load` and `_isel_store`).
use super::address::{AddressEnv, AddressMatch};
use super::{Result, Selected, Selector};
use crate::hash::HashSet;
use crate::ir::{OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType, OperationProperties, Type};
use crate::x86::builder::{Address, Built, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, ConstantAddress, Relocation};
use num_traits::ToPrimitive;

/// LLVM's small code model leaves headroom for offsets within an object.
const SMALL_SYMBOL_OFFSET: i64 = 16 * 1024 * 1024;

/// A frame slot selection made: named, ordered and entered in the function when it is finished.
#[derive(Clone, Debug)]
pub struct Slot {
    pub base_name: crate::bytes::ByteString,
    pub size: u64,
    pub alignment: u64,
    pub does_not_escape: bool,
    pub lifetime_scoped: bool,
    /// Where an incoming stack argument lies, from the stack pointer at entry.
    pub incoming_offset: Option<i64>,
    /// Where an outgoing stack argument goes, from the stack pointer at the call.
    pub outgoing_offset: Option<i64>,
    /// The stack protector's slot (`StackObject::protector`).
    pub protector: bool,
}

/// The name a slot has until the function is finished.
fn provisional(index: usize) -> crate::bytes::ByteString {
    format!("\u{1}{index}").into()
}

impl Selector<'_> {
    pub fn env(&self) -> AddressEnv<'_> {
        AddressEnv {
            cx: self.cx,
            layout: &self.layout,
            data: self.data,
            protected: &self.protected,
            open_shared: None,
            pool: self.source.constant_pool.as_deref(),
        }
    }

    /// `match_address` for the address of `load`, which opens the shared sums
    /// `latency_address_folds` chose for it.
    pub fn match_load_address(
        &self,
        load: OperationId,
        value: ValueId,
        bits: u32,
        fold_root: bool,
        segment: bool,
    ) -> Result<AddressMatch> {
        AddressEnv {
            open_shared: self.latency_folds.get(&load),
            ..self.env()
        }
        .match_address(value, bits, fold_root, segment)
    }

    pub fn match_address(
        &self,
        value: ValueId,
        bits: u32,
        fold_root: bool,
        segment: bool,
    ) -> Result<AddressMatch> {
        self.env().match_address(value, bits, fold_root, segment)
    }

    /// Whether the source value is an alloca that stays at a fixed offset in the frame.
    pub fn is_static_alloca(&self, value: Option<ValueId>) -> bool {
        let Some(value) = value else { return false };
        if !matchers::matches(self.cx, value, &[GenericOp::Alloca]) {
            return false;
        }
        let alloca = matchers::defining_op(self.cx, value).expect("an alloca");
        !self.is_dynamic_alloca(alloca)
    }

    /// Whether the alloca moves the stack pointer: outside the entry block, of a size known only
    /// at run time, or aligned beyond the stack's 16 bytes (marked by `lower_dynamic_allocas`).
    pub fn is_dynamic_alloca(&self, alloca: OperationId) -> bool {
        crate::isel::dynamic_stack::is_dynamic_alloca(self.cx, self.source, alloca)
    }

    /// The frame slot of a static alloca.
    pub fn alloca_slot(&mut self, alloca: OperationId) -> Result<usize> {
        if let Some(&slot) = self.alloca_slots.get(&alloca) {
            return Ok(slot);
        }
        let GenericProps::Alloca(props) = matchers::generic(self.cx, alloca).clone() else {
            return Err("an alloca without its record".into());
        };
        if props.inalloca || props.swifterror {
            return Err("inalloca and swifterror allocations are not supported".into());
        }
        let result = matchers::result_value(self.cx, alloca);
        if matchers::pointer_address_space(self.cx, result) != Some(0) {
            return Err("Alloca in a nonzero address space is not supported".into());
        }
        let count = matchers::operand_value(self.cx, self.cx.operation(alloca).operands()[0]);
        let count_value =
            matchers::int_constant(self.cx, count).ok_or("a static alloca counts a constant")?;
        let LlvmType::Integer(count_bits) = matchers::value_type(self.cx, count) else {
            return Err("an alloca counts an integer".into());
        };
        // The constant is signed-normalized; alloca interprets its count as unsigned.
        let modulus = num_bigint::BigInt::from(1) << count_bits;
        let elements = ((count_value % &modulus) + &modulus) % &modulus;
        let Type::Llvm(allocated_text) = &props.allocated_type else {
            return Err("an alloca of a type that is not an LLVM type".into());
        };
        let allocated = LlvmType::from_mir_text(allocated_text)
            .to_llvm()
            .ok_or("an alloca of a type the layout cannot size")?;
        let size = self
            .layout
            .alloc_size(&allocated.types, allocated.get())
            .map_err(|e| e.to_string())?
            * elements
                .to_u64()
                .ok_or("Alloca size exceeds the supported signed 32-bit frame size")?;
        let alignment = if props.align != 0 {
            props.align as u64
        } else {
            self.layout
                .abi_alignment(&allocated.types, allocated.get())
                .map_err(|e| e.to_string())?
        };
        if alignment > 16 {
            return Err("Alloca alignment above 16 bytes requires stack realignment".into());
        }
        if size >= 1 << 31 {
            return Err("Alloca size exceeds the supported signed 32-bit frame size".into());
        }
        // A named definition keeps its name; a numbered one gets the default.
        let base_name = match self.cx.value_name(result) {
            Some((name, false)) => name.clone(),
            _ => "stack".into(),
        };
        let (scoped, does_not_escape) = self.scoped_lifetime(result, i128::from(size));
        let slot = self.slots.len();
        self.slots.push(Slot {
            base_name,
            size: size.max(1),
            alignment,
            does_not_escape,
            lifetime_scoped: scoped,
            incoming_offset: None,
            outgoing_offset: None,
            protector: false,
        });
        self.alloca_slots.insert(alloca, slot);
        Ok(slot)
    }

    /// A new frame slot for an argument passed on the stack.
    pub fn argument_slot(&mut self, incoming: Option<i64>, outgoing: Option<i64>) -> usize {
        self.slots.push(Slot {
            base_name: "stack".into(),
            size: 8,
            alignment: 8,
            does_not_escape: false,
            lifetime_scoped: false,
            incoming_offset: incoming,
            outgoing_offset: outgoing,
            protector: false,
        });
        self.slots.len() - 1
    }

    /// The incoming argument slot of `size` bytes at byte `location` of the caller's stack
    /// arguments, one slot for every access (Python `_incoming_slot`).
    pub fn incoming_slot(&mut self, location: i64, size: i64, align: i64) -> usize {
        if let Some(&slot) = self.incoming_slots.get(&(location, size)) {
            return slot;
        }
        let slot = self.argument_slot(Some(8 + location), None);
        self.slots[slot].size = size as u64;
        self.slots[slot].alignment = align as u64;
        self.incoming_slots.insert((location, size), slot);
        slot
    }

    /// Whether a `musttail` call may store to the incoming arguments, as one passing stack
    /// arguments does.
    pub fn forwards_stack_arguments(&self) -> bool {
        self.source.blocks(self.cx).iter().any(|&b| {
            self.cx.block(b).operations().iter().any(|&o| {
                self.cx.opcode(o) == GenericOp::Call.id()
                    && matchers::call_view(self.cx, o).is_some_and(|view| {
                        view.tail_kind == crate::mir::generic::TailCallKind::Musttail
                    })
            })
        })
    }

    /// The entry's value of an argument register no named argument takes.
    pub fn received_register(&mut self, name: &str) -> ValueId {
        if let Some(&value) = self.received_registers.get(name) {
            return value;
        }
        let register =
            crate::x86::registers::Register::by_text_name(name).expect("an argument register");
        let value = self.cx.add_argument(
            self.entry,
            Type::Register(crate::mir::FixedRegister {
                register,
                subregister: None,
                early_clobber: false,
            }),
        );
        self.received_registers.insert(name.to_string(), value);
        value
    }

    /// An argument of `ty` loaded from its incoming stack slot at the entry.
    pub fn incoming_stack_value(&mut self, location: i64, ty: &LlvmType) -> Result<ValueId> {
        let ty = match ty {
            // Passed as the scalar.
            LlvmType::Vector {
                count: 1, element, ..
            } => element,
            ty => ty,
        };
        let wide = matches!(ty, LlvmType::X86Fp80 | LlvmType::Vector { .. });
        let size = if wide { 16 } else { 8 };
        let slot = self.incoming_slot(location, size, size);
        if *ty == LlvmType::X86Fp80 {
            let entry = self.entry;
            let address = Address::constant(self.stack_address(slot, 0));
            let builder = MachineBuilder::new(X87_LOAD80, entry)
                .state(Input::Now(self.entry_state))
                .address("mem", address);
            let builder = self.with_scratch(builder, false);
            let built = self.build(builder)?;
            self.entry_state = built.state().expect("a load's state");
            return Ok(built.result("dst"));
        }
        let opcode = match ty {
            LlvmType::Float | LlvmType::Half | LlvmType::BFloat => MOVSSrm,
            LlvmType::Double => MOVSDrm,
            LlvmType::Vector { .. } => MOVUPSrm,
            LlvmType::X86Fp80 => {
                return Err("stack arguments of this type are not selected yet".into());
            }
            _ => MOV64rm,
        };
        let entry = self.entry;
        let address = Address::constant(self.stack_address(slot, 0));
        let frame = self.frame_setup();
        if self.policy.stack_argument_homes && !self.forwards_stack_arguments() {
            // Nothing writes the slot: only a musttail call passes stack arguments, and only a
            // memory argument's block has its address taken. So the load depends on the frame alone,
            // like a reload, and may run anywhere and again.
            let built = self.build(
                MachineBuilder::new(opcode, entry)
                    .state(Input::Now(frame))
                    .address("src", address)
                    .frame_state(frame),
            )?;
            return Ok(built.result("dst"));
        }
        let built = self.build(
            MachineBuilder::new(opcode, entry)
                .state(Input::Now(self.entry_state))
                .address("src", address)
                .frame_state(frame),
        )?;
        self.entry_state = built.state().expect("a load's state");
        Ok(built.result("dst"))
    }

    pub fn stack_address(&self, slot: usize, offset: i64) -> ConstantAddress {
        ConstantAddress {
            offset,
            relocation: Relocation::StackAddress,
            target: AddressTarget::FrameSlot(provisional(slot)),
        }
    }

    /// The frame-ready state: the function's `frame_setup`, made on first use in the entry
    /// prefix (Python's `frame_setup`).
    pub fn frame_setup(&mut self) -> ValueId {
        if let Some(value) = self.frame_setup {
            return value;
        }
        let entry = self.entry;
        let setup = self.cx.add_operation(
            entry,
            GenericOp::FrameSetup.id(),
            OperationProperties::default(),
        );
        crate::mir::add_mi_operand(self.cx, setup, Some(self.entry_state), Some(Type::State));
        let result = self.cx.add_result(setup, Type::State);
        // Before the first scheduled operation.
        let position = self
            .cx
            .block(entry)
            .operations()
            .iter()
            .position(|&op| op != setup && !self.cx.has_trait(op, &Trait::Unscheduled))
            .unwrap_or(self.cx.block(entry).operations().len() - 1);
        self.cx.move_operation(setup, entry, position);
        self.frame_setup = Some(result);
        result
    }

    /// The builder's address for a match: base and index wait for their selection; a static
    /// alloca base becomes a frame slot (Python's `_isel_address_op`).
    pub fn address_input(
        &mut self,
        found: &AddressMatch,
        lea: bool,
    ) -> Result<(Address, Option<ValueId>)> {
        let static_found;
        let found = if self.policy.static_relocation {
            static_found = self.static_indexed_address(found);
            &static_found
        } else {
            found
        };
        let mut base = found.base;
        let mut index = found.index;
        let mut constant = found.address.clone();
        let mut frame = None;
        if constant
            .as_ref()
            .is_none_or(|c| c.relocation == Relocation::Absolute && c.target == AddressTarget::None)
        {
            if lea && found.segment.is_some() && self.is_static_alloca(base) {
                return Err("a LEA computes the offset only".into());
            }
            let offset = constant.as_ref().map_or(0, |c| c.offset);
            let mut stack = self.isel_stack_address(base, offset, found.segment)?;
            if stack.is_none() && index.is_some() && found.scale == 0 {
                // Addition at scale one is commutative: the frame object must become the base,
                // since frame lowering supplies RSP or RBP.
                stack = self.isel_stack_address(index, offset, found.segment)?;
                if stack.is_some() {
                    std::mem::swap(&mut base, &mut index);
                }
            }
            if let Some(stack) = stack {
                constant = Some(stack);
                base = None;
                frame = Some(self.frame_setup());
            }
        }
        Ok((
            Address {
                constant,
                base: base.map(Input::Later),
                index: index.map(Input::Later),
                scale: found.scale,
                segment: found.segment,
            },
            frame,
        ))
    }

    /// A generic alloca or an already mapped frame-object address (Python `_isel_stack_address`).
    fn isel_stack_address(
        &mut self,
        value: Option<ValueId>,
        offset: i64,
        segment: Option<crate::x86::operands::Segment>,
    ) -> Result<Option<ConstantAddress>> {
        let Some(value) = value else {
            return Ok(None);
        };
        if self.is_static_alloca(Some(value)) {
            let alloca = matchers::defining_op(self.cx, value).expect("an alloca");
            let slot = self.alloca_slot(alloca)?;
            return Ok(Some(self.stack_address(slot, offset)));
        }
        if segment.is_some() {
            return Ok(None);
        }
        let selected = if self.is_selected(value) {
            Some(value)
        } else {
            self.value_map.get(&value).copied()
        };
        Ok(selected.and_then(|v| self.selected_stack_address(v, offset)))
    }

    /// A selected frame-object address plus an encodable displacement (Python
    /// `selected_stack_address`): the address of a LEA of a stack object alone. Incoming byval
    /// arguments and selected allocas have such LEAs when their generic users are selected;
    /// register-based LEAs, truncated addresses and segments do not qualify.
    pub fn selected_stack_address(&self, value: ValueId, offset: i64) -> Option<ConstantAddress> {
        let ValueProducer::Operation(operation) = self.cx.value(value).owner else {
            return None;
        };
        if crate::x86::extension_analysis::opcode_of(self.cx, operation) != Some(LEA64r) {
            return None;
        }
        let properties =
            crate::x86::extension_analysis::memory_property(self.cx, operation, "src")?;
        let address = properties.address.as_ref()?;
        let total = address.offset.checked_add(offset)?;
        if properties.base >= 0
            || properties.index >= 0
            || properties.segment.is_some()
            || address.relocation != Relocation::StackAddress
            || !matches!(address.target, AddressTarget::FrameSlot(_))
            || !(-(1i64 << 31)..1i64 << 31).contains(&total)
        {
            return None;
        }
        Some(ConstantAddress {
            offset: total,
            ..address.clone()
        })
    }

    /// Add the address operand `name` to `builder`.
    pub fn with_address(
        &mut self,
        builder: MachineBuilder,
        name: &str,
        found: &AddressMatch,
        lea: bool,
    ) -> Result<MachineBuilder> {
        let (address, frame) = self.address_input(found, lea)?;
        let mut builder = builder.address(name, address);
        if let Some(frame) = frame {
            builder = builder.frame_state(frame);
        }
        Ok(builder)
    }

    /// Finish a builder: make the instruction and set or enqueue the operands it left empty.
    pub fn build(&mut self, builder: MachineBuilder) -> Result<Built> {
        let built = builder.build(self.cx)?;
        self.resolve(&built)?;
        Ok(built)
    }

    // Allocas.

    pub(super) fn select_alloca_value(&mut self, alloca: OperationId) -> Result<Selected> {
        if self.is_dynamic_alloca(alloca) {
            return Err("dynamic allocas are not selected yet".into());
        }
        let slot = self.alloca_slot(alloca)?;
        let address = self.stack_address(slot, 0);
        let frame = self.frame_setup();
        let entry = self.entry;
        let lea = MachineBuilder::new(LEA64r, entry)
            .address("src", Address::constant(address))
            .frame_state(frame);
        let built = self.build(lea)?;
        Ok(Selected::Value(built.result("dst")))
    }

    pub(super) fn select_alloca_state(&mut self, alloca: OperationId) -> Result<Selected> {
        if let Some(state) = self.thread_stack_state(alloca)? {
            self.map_state(alloca, state);
            return Ok(state);
        }
        if self.is_dynamic_alloca(alloca) {
            return Err("dynamic allocas are not selected yet".into());
        }
        let result = matchers::result_value(self.cx, alloca);
        if !self.value_map.contains_key(&result) {
            let Selected::Value(value) = self.select_alloca_value(alloca)? else {
                unreachable!()
            };
            self.map_value(result, value);
        }
        self.builtin_state(alloca)
    }

    /// Pass the state before `instruction` on: for one in the state chain that needs no ordering.
    pub fn builtin_state(&mut self, instruction: OperationId) -> Result<Selected> {
        let input = self.state_input(instruction);
        let state = self.state_ref_value(input)?;
        self.map_state(instruction, state);
        Ok(state)
    }

    // Addresses of globals and pointer sums.

    /// Whether the global `value` named `name` is bound in this module (Python's
    /// `LLVMGlobalValue.dso_local`).
    fn global_dso_local(&self, value: ValueId, name: &[u8]) -> bool {
        super::address::defined_in_pool(self.source.constant_pool.as_deref(), name)
            || match self
                .data
                .and_then(|data| data.named_global(name).map(|g| (data, g)))
            {
                Some((data, global)) => data.global_value_is_dso_local(global).unwrap_or(false),
                None => matchers::global_declares_dso_local(self.cx, value),
            }
    }

    /// The small code model leaves room for a nonnegative offset from a
    /// link-time symbol in the sign-extended immediate of a 64-bit instruction.
    pub(super) fn match_symbol_immediate(&self, mut value: ValueId) -> Option<ConstantAddress> {
        use crate::llvm_ir::{CodeModel, ValueKind};
        if !self.policy.static_relocation {
            return None;
        }
        let mut offset = num_bigint::BigInt::from(0);
        while matchers::matches(self.cx, value, &[GenericOp::PtrAdd, GenericOp::Ptrtoint]) {
            if matchers::matches(self.cx, value, &[GenericOp::PtrAdd]) {
                offset +=
                    matchers::int_constant(self.cx, matchers::input_value(self.cx, value, 1))?;
            } else if self.gpr_bits(value).ok()? != 64 {
                return None;
            }
            value = matchers::input_value(self.cx, value, 0);
        }
        let offset = offset.to_i64()?;
        let name = matchers::global_symbol(self.cx, value)?;
        if !(0..SMALL_SYMBOL_OFFSET).contains(&offset) || !self.global_dso_local(value, name) {
            return None;
        }
        if let Some(data) = self.data
            && let Some(global) = data.named_global(name)
            && let ValueKind::Global(id) = data.value(global).ok()?.kind
        {
            let props = data.global(id).ok()?.properties();
            if props.thread_local.is_some()
                || !matches!(
                    props.code_model,
                    None | Some(CodeModel::Tiny | CodeModel::Small)
                )
            {
                return None;
            }
        }
        Some(ConstantAddress {
            offset,
            relocation: Relocation::Absolute,
            target: AddressTarget::Symbol(name.clone()),
        })
    }

    /// Stack arguments and memory results use the same store forms as a plain store.
    pub(super) fn store_source(
        &self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        value: Input,
    ) -> MachineBuilder {
        if opcode == MOV64mr
            && let Input::Later(source) = value
            && let Some(symbol) = self.match_symbol_immediate(source)
        {
            return MachineBuilder::new(MOV64mi32, block).symbol("src", symbol);
        }
        MachineBuilder::new(opcode, block).reg("src", value)
    }

    /// Move a locally bound symbol from a register into disp32 (Python's
    /// `_static_indexed_address`).
    fn static_indexed_address(&self, found: &AddressMatch) -> AddressMatch {
        let constant = found.address.as_ref();
        let (Some(mut base), Some(mut index)) = (found.base, found.index) else {
            return found.clone();
        };
        if found.segment.is_some() || constant.is_some_and(|c| c.target != AddressTarget::None) {
            return found.clone();
        }
        let offset = constant.map_or(0, |c| c.offset);
        if offset >= SMALL_SYMBOL_OFFSET {
            return found.clone();
        }
        if found.scale == 0 && matchers::global_symbol(self.cx, base).is_none() {
            std::mem::swap(&mut base, &mut index);
        }
        let Some(name) = matchers::global_symbol(self.cx, base) else {
            return found.clone();
        };
        if !self.global_dso_local(base, name) {
            return found.clone();
        }
        let displacement = ConstantAddress {
            offset,
            relocation: Relocation::Absolute,
            target: AddressTarget::Symbol(name.clone()),
        };
        if found.scale == 0 {
            // An unscaled register can be the base. This avoids requiring a SIB byte and keeps
            // the address eligible for Intel micro-fusion.
            return AddressMatch {
                address: Some(displacement),
                base: Some(index),
                index: None,
                scale: 0,
                segment: None,
            };
        }
        AddressMatch {
            address: Some(displacement),
            base: None,
            index: Some(index),
            scale: found.scale,
            segment: None,
        }
    }

    /// A positive small-model address with a zero-extending move (Python's
    /// `_isel_static_symbol`).
    fn static_symbol(
        &mut self,
        block: crate::ir::BlockId,
        symbol: crate::bytes::ByteString,
        offset: i64,
    ) -> Result<ValueId> {
        let immediate = ConstantAddress {
            offset,
            relocation: Relocation::Absolute,
            target: AddressTarget::Symbol(symbol),
        };
        let built = self.build(MachineBuilder::new(MOV32ri, block).symbol("src", immediate))?;
        Ok(built.result("dst"))
    }

    /// A global's address: a RIP-relative LEA for a symbol the module defines (an absolute move
    /// with static relocation), the GOT entry otherwise.
    pub(super) fn select_global(&mut self, operation: OperationId) -> Result<Selected> {
        let result = matchers::result_value(self.cx, operation);
        let name = matchers::global_symbol(self.cx, result)
            .ok_or("a global without its symbol")?
            .clone();
        let dso_local = self.global_dso_local(result, &name);
        let entry = self.entry;
        if !dso_local {
            // The load takes the arbitrary state: the entry never changes after the dynamic
            // linker filled it.
            let address = ConstantAddress {
                offset: 0,
                relocation: Relocation::GotPcRel,
                target: AddressTarget::Symbol(name),
            };
            let load = MachineBuilder::new(MOV64rm, entry)
                .state(Input::Empty)
                .address("src", Address::constant(address));
            let built = self.build(load)?;
            // Python makes the arbitrary state after the load that reads it.
            let arbitrary = self.arbitrary_state();
            self.cx.set_operand(built.empty[0], Some(arbitrary));
            return Ok(Selected::Value(built.result("dst")));
        }
        if self.policy.static_relocation {
            return Ok(Selected::Value(self.static_symbol(entry, name, 0)?));
        }
        let address = ConstantAddress {
            offset: 0,
            relocation: Relocation::RipRel,
            target: AddressTarget::Symbol(name),
        };
        let lea = MachineBuilder::new(LEA64r, entry).address("src", Address::constant(address));
        let built = self.build(lea)?;
        Ok(Selected::Value(built.result("dst")))
    }

    /// The address of a pointer sum as a LEA in the block of `operation`.
    pub(super) fn select_ptr_add(&mut self, operation: OperationId) -> Result<Selected> {
        if let Some(selected) = self.carry_arithmetic(operation, false)? {
            return Ok(selected);
        }
        if let Some(selected) = self.tls_add(operation)? {
            return Ok(selected);
        }
        let value = matchers::result_value(self.cx, operation);
        let block = self.parent(operation);
        let open = super::latency_folds::selected_displacement_base(
            self.cx,
            operation,
            &self.latency_folds,
        );
        let found = AddressEnv {
            open_shared: Some(&open),
            ..self.env()
        }
        .match_address(value, 64, true, false)?;
        if found.base == Some(value) || found.index == Some(value) {
            return Err("Address expression cannot be represented by a supported LEA".into());
        }
        if self.policy.static_relocation
            && found.base.is_none()
            && found.index.is_none()
            && let Some(constant) = &found.address
            && constant.relocation == Relocation::RipRel
            && let AddressTarget::Symbol(symbol) = &constant.target
            && (0..SMALL_SYMBOL_OFFSET).contains(&constant.offset)
        {
            let (symbol, offset) = (symbol.clone(), constant.offset);
            return Ok(Selected::Value(self.static_symbol(block, symbol, offset)?));
        }
        let lea = MachineBuilder::new(LEA64r, block);
        let lea = self.with_address(lea, "src", &found, true)?;
        let built = self.build(lea)?;
        Ok(Selected::Value(built.result("dst")))
    }

    // Loads and stores.

    fn memory_bits_of(&self, value: ValueId) -> Result<u32> {
        match matchers::value_type(self.cx, value) {
            LlvmType::Integer(bits) => Ok(bits),
            _ => match &self.cx.value(value).ty {
                Type::Scalar { bits, .. } => Ok(*bits),
                _ => Err("non-integer memory access".into()),
            },
        }
    }

    /// Select a load of its own: its state and its value (Python's `_isel_load`).
    ///
    /// An instruction may have folded the load before. Its only reader was a comparison, say, whose
    /// flags a branch takes, and another reader of the comparison, in another block or as the mask
    /// of an FP select, reads the operands again. Both instructions then read the memory, and what
    /// comes after the load comes after both, also where it is selected already. A load without a
    /// place among the effects needs none of that; it folds across blocks.
    pub fn select_load(&mut self, load: OperationId) -> Result<(ValueId, ValueId)> {
        let folded = self.state_map.get(&load).copied();
        let (state, value) = self.select_own_load(load)?;
        let Some(Selected::Value(folded)) = folded else {
            return Ok((state, value));
        };
        if self.is_independent_load(load) {
            return Ok((state, value));
        }
        let ValueProducer::Operation(owner) = self.cx.value(folded).owner else {
            panic!("AssertionError: a folded load's state is an instruction's");
        };
        assert!(
            !crate::x86::extension_analysis::opcode_of(self.cx, owner)
                .is_some_and(|opcode| opcode.info().has_trait(traits::MAY_STORE))
        );
        self.folded_again.push(owner);
        let readers = self.cx.value(folded).uses().to_vec();
        let block = self.parent(load);
        let both = crate::mir::state::join_states(self.cx, block, &[folded, state], None);
        for reader in readers {
            self.cx.set_operand(reader, Some(both));
        }
        self.map_state(load, Selected::Value(both));
        Ok((both, value))
    }

    /// Take the instructions of `folded_again` whose result nothing needs out of the state order,
    /// so that they go as dead code: a selection may try a comparison with the load folded and
    /// take another form in the end. The join of the states would keep them.
    pub(super) fn drop_unread_folds(&mut self) {
        for operation in std::mem::take(&mut self.folded_again) {
            if self.result_unread(operation) {
                let state = crate::mir::state::state_result(self.cx, operation);
                let before = crate::mir::state::input_state(self.cx, operation);
                self.cx.replace_uses_with(state, Some(before));
            }
        }
    }

    /// Whether the data results of `operation` reach no effect and no other block, directly or
    /// through operations without effects.
    fn result_unread(&self, operation: OperationId) -> bool {
        let mut pending = vec![operation];
        let mut seen = HashSet::from_iter([operation]);
        while let Some(current) = pending.pop() {
            for &result in self.cx.operation(current).results() {
                if self.cx.value(result).ty == Type::State {
                    continue;
                }
                for &use_ in self.cx.value(result).uses() {
                    let OperandOwner::Operation(reader) = self.cx.operand(use_).owner else {
                        return false;
                    };
                    if self.cx.has_trait(reader, &Trait::Terminator)
                        || crate::mir::state::reads_state(self.cx, reader)
                    {
                        return false;
                    }
                    if seen.insert(reader) {
                        pending.push(reader);
                    }
                }
            }
        }
        true
    }

    fn select_own_load(&mut self, load: OperationId) -> Result<(ValueId, ValueId)> {
        let pointer = matchers::operand_value(self.cx, self.cx.operation(load).operands()[0]);
        let result = self
            .cx
            .operation(load)
            .results()
            .iter()
            .copied()
            .find(|&r| self.cx.value(r).ty != Type::State)
            .expect("a loaded value");
        let source_type = matchers::value_type(self.cx, result);
        let GenericProps::Load(props) = matchers::generic(self.cx, load).clone() else {
            return Err("a load without its record".into());
        };
        let fold_root = self.fold_loop_exit_address(load, pointer);
        let found = self.match_load_address(load, pointer, 64, fold_root, true)?;
        if source_type == LlvmType::X86Fp80 {
            if props.ordering.is_some() {
                return Err("Atomic fp80 loads are not implemented".into());
            }
            return self.select_fp80_load(load, &found);
        }
        let bits = match &source_type {
            LlvmType::Vector { .. } => {
                if props.ordering.is_some() || props.elementwise {
                    return Err("Atomic vector loads are not implemented".into());
                }
                super::vectors::vector_bits(&source_type)?
            }
            LlvmType::X86Fp80 => return Err("fp80 loads are not selected yet".into()),
            LlvmType::Float | LlvmType::Double => {
                if props.ordering.is_some() {
                    return Err("Atomic floating-point loads are not implemented".into());
                }
                if source_type == LlvmType::Float {
                    32
                } else {
                    64
                }
            }
            LlvmType::Integer(bits) => props.memory_bits.map_or(*bits, |m| m as u32),
            LlvmType::Pointer { .. } => 64,
            _ => match &self.cx.value(result).ty {
                Type::Scalar { bits, .. } => *bits,
                _ => return Err("TODO: load non-integer type".into()),
            },
        };
        let splats = match &source_type {
            LlvmType::Float | LlvmType::Double => true,
            LlvmType::Integer(width) => props.extension.is_none() && bits == *width,
            _ => false,
        };
        if splats && let Some(splat) = self.select_splat_load(load, &found)? {
            return Ok(splat);
        }
        if props.ordering.is_some()
            && !matches!(source_type, LlvmType::Integer(_) | LlvmType::Pointer { .. })
        {
            return Err("atomic loads of this type are not selected yet".into());
        }
        let opcode = if let Some(kind) = props.extension {
            let (LlvmType::Integer(result_bits), Some(memory_bits)) =
                (&source_type, props.memory_bits)
            else {
                panic!("AssertionError: an extending load of an integer with its memory width");
            };
            crate::x86::legalize::extending_load_form(kind, memory_bits as u32, *result_bits)
                .ok_or_else(|| {
                    format!(
                        "Unsupported x86 extending load ({}, {memory_bits}, {result_bits})",
                        crate::mir::generic::Symbol::name(kind)
                    )
                })?
        } else {
            match (&source_type, bits) {
                (LlvmType::Vector { .. }, _) => Self::vector_load_opcode(bits),
                (LlvmType::Float, _) => MOVSSrm,
                (LlvmType::Double, _) => MOVSDrm,
                (_, 64) => MOV64rm,
                (_, 32) => MOV32rm,
                (_, 16) => {
                    if self.sign_extended_by_users(result) {
                        MOVSX32rm16
                    } else {
                        MOVZX32rm16
                    }
                }
                (_, 8) => {
                    if self.sign_extended_by_users(result) {
                        MOVSX32rm8
                    } else {
                        MOVZX32rm8
                    }
                }
                (_, 1) => MOVZX32rm8,
                _ => return Err("TODO: Load other bit sizes".into()),
            }
        };
        let block = self.parent(load);
        let state = self.state_input(load);
        let builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
        let builder = self.with_address(builder, "src", &found, false)?;
        let built = self.build(builder)?;
        let (new_state, value) = (built.state().expect("a load's state"), built.result("dst"));
        self.map_state(load, Selected::Value(new_state));
        self.map_value(result, value);
        Ok((new_state, value))
    }

    /// Whether more users of a narrow load sign-extend it than zero-extend it, as LLVM makes the
    /// load extending for all its users.
    fn sign_extended_by_users(&self, value: ValueId) -> bool {
        let mut signed = 0i32;
        for &use_ in self.cx.value(value).uses() {
            let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
                continue;
            };
            let number = self
                .cx
                .operation(user)
                .operands()
                .iter()
                .position(|&o| o == use_);
            match GenericOp::from_id(self.cx.opcode(user)) {
                Some(GenericOp::Sext) => signed += 1,
                Some(GenericOp::Ashr) if number == Some(0) => signed += 1,
                Some(GenericOp::Zext) => signed -= 1,
                Some(GenericOp::Lshr) if number == Some(0) => signed -= 1,
                _ => {}
            }
        }
        signed > 0
    }

    pub(super) fn select_load_state(&mut self, load: OperationId) -> Result<Selected> {
        Ok(Selected::Value(self.select_load(load)?.0))
    }

    pub(super) fn select_load_value(&mut self, load: OperationId) -> Result<Selected> {
        Ok(Selected::Value(self.select_load(load)?.1))
    }

    /// Select a store; the state it makes. Plain integer, pointer and floating-point stores of a
    /// register or an immediate.
    pub(super) fn select_store(&mut self, store: OperationId) -> Result<Selected> {
        if let Some(swapped) = self.select_bswap_store(store)? {
            return Ok(swapped);
        }
        if let Some(exchange) = self.select_seq_cst_store(store)? {
            return Ok(exchange);
        }
        if let Some(found) = self.match_read_modify_write(store)? {
            return self.select_read_modify_write(found);
        }
        let GenericProps::Store(props) = matchers::generic(self.cx, store).clone() else {
            return Err("a store without its record".into());
        };
        let operands = self.cx.operation(store).operands().to_vec();
        let stored = matchers::operand_value(self.cx, operands[0]);
        let pointer = matchers::operand_value(self.cx, operands[1]);
        if props.ordering.is_none()
            && !props.volatile
            && let Some(lane) = self.select_lane_store(store, stored, pointer)?
        {
            return Ok(lane);
        }
        let source_type = matchers::value_type(self.cx, stored);
        let found = self.match_address(pointer, 64, false, true)?;
        let floating = matches!(source_type, LlvmType::Float | LlvmType::Double);
        if matches!(source_type, LlvmType::X86Fp80) {
            if props.ordering.is_some() {
                return Err("Atomic fp80 stores are not implemented".into());
            }
            return self.select_fp80_store(store, stored, &found);
        }
        let vector = matches!(source_type, LlvmType::Vector { .. });
        if (floating || vector) && props.ordering.is_some() {
            return Err("Atomic floating-point/vector stores are not implemented".into());
        }
        let bits = match &source_type {
            LlvmType::Vector { .. } => super::vectors::vector_bits(&source_type)?,
            LlvmType::Float => 32,
            LlvmType::Double => 64,
            LlvmType::Pointer { .. } => 64,
            _ => self.memory_bits_of(stored)?,
        };
        // An integer narrower than its store size is stored zero-extended to it: an i1 is a byte
        // of 0 or 1.
        let odd = !floating && !vector && !matches!(bits, 8 | 16 | 32 | 64);
        let mut bits = bits;
        if odd {
            if bits > 16 {
                return Err(format!("TODO: Store i{bits}"));
            }
            bits = if bits < 8 { 8 } else { 16 };
        }
        let immediate = if floating || vector {
            None
        } else {
            self.arithmetic_immediate(stored)
        };
        let block = self.parent(store);
        let state = self.state_input(store);
        // Keep atomic stores in registers.
        if bits == 64
            && !floating
            && !vector
            && props.ordering.is_none()
            && let Some(symbol) = self.match_symbol_immediate(stored)
        {
            let builder = MachineBuilder::new(MOV64mi32, block)
                .state(Input::Later(state))
                .symbol("src", symbol);
            let builder = self.with_address(builder, "dst", &found, false)?;
            return Ok(Selected::Value(
                self.build(builder)?.state().expect("a store's state"),
            ));
        }
        if let Some(mut value) = immediate {
            if odd {
                value &= (1i128 << self.gpr_bits(stored)?) - 1;
            }
            if bits < 32 {
                // An immediate of the store's own width, not 32 bits of it.
                value &= (1i128 << bits) - 1;
            }
            let opcode = match bits {
                64 => MOV64mi32,
                32 => MOV32mi,
                16 => MOV16mi,
                _ => MOV8mi,
            };
            let builder = MachineBuilder::new(opcode, block)
                .state(Input::Later(state))
                .imm("src", value);
            let builder = self.with_address(builder, "dst", &found, false)?;
            let built = self.build(builder)?;
            return Ok(Selected::Value(built.state().expect("a store's state")));
        }
        let opcode = match (&source_type, bits) {
            (LlvmType::Vector { .. }, _) => Self::vector_store_opcode(bits),
            (LlvmType::Float, _) => MOVSSmr,
            (LlvmType::Double, _) => MOVSDmr,
            (_, 64) => MOV64mr,
            (_, 32) => MOV32mr,
            (_, 16) => MOV16mr,
            _ => MOV8mr,
        };
        let extended = if odd {
            let from = self.gpr_bits(stored)?;
            Some(self.extended(block, stored, from, 32, false)?)
        } else {
            None
        };
        let builder = MachineBuilder::new(opcode, block)
            .state(Input::Later(state))
            .reg("src", extended.map_or(Input::Later(stored), Input::Now));
        let builder = self.with_address(builder, "dst", &found, false)?;
        let built = self.build(builder)?;
        Ok(Selected::Value(built.state().expect("a store's state")))
    }

    /// A constant a 32-bit instruction takes as is (unsigned, in `size` bits) or a 64-bit one as
    /// a sign-extended 32-bit immediate (Python's `_match_arithmetic_immediate`).
    pub fn arithmetic_immediate(&self, value: ValueId) -> Option<i128> {
        if self.gpr_bits(value).ok()? <= 32 {
            return self.immediate(value, 32);
        }
        let constant = self.immediate_simple(value)?;
        let mut wrapped = constant & ((1i128 << 64) - 1);
        if wrapped >= 1i128 << 63 {
            wrapped -= 1i128 << 64;
        }
        (-(1i128 << 31)..1i128 << 31)
            .contains(&wrapped)
            .then_some(wrapped)
    }

    /// A constant that fits `size` bits, negative ones as their two's complement
    /// (`_match_immediate`).
    pub fn immediate(&self, value: ValueId, size: u32) -> Option<i128> {
        let mut constant = self.immediate_simple(value)?;
        if constant < 0 {
            if constant < -(1i128 << (size - 1)) {
                return None;
            }
            constant &= (1i128 << size) - 1;
        }
        (constant < (1i128 << size)).then_some(constant)
    }

    /// `undef` and `poison` are zero; an integer constant is itself (`_match_immediate_simple`).
    pub fn immediate_simple(&self, value: ValueId) -> Option<i128> {
        // Any value does for undef and poison, and for a freeze of one with its only reader in
        // its block: that read alone sees its bits.
        if matchers::is_undef_or_poison(self.cx, value) || self.frozen_undefined_once(value) {
            return Some(0);
        }
        matchers::int_constant(self.cx, value).map(|c| c.to_i128().unwrap_or(0))
    }

    /// A freeze of undef or poison with one reader, in its block: that read alone sees its bits,
    /// so they may be an immediate's (Python `_frozen_undefined_once`).
    fn frozen_undefined_once(&self, value: ValueId) -> bool {
        if !matchers::matches(self.cx, value, &[GenericOp::Freeze]) {
            return false;
        }
        let owner = matchers::defining_op(self.cx, value).expect("a freeze");
        let uses = self.cx.value(value).uses();
        matchers::is_undef_or_poison(self.cx, matchers::data_inputs(self.cx, owner)[0])
            && uses.len() == 1
            && reader_block(self.cx, uses[0]) == self.cx.operation(owner).block
    }

    // The frame slots.

    /// Enter the slots in the function under their provisional names, which the addresses use:
    /// the names are made when the function is first printed, in the order the printer first
    /// reaches the slots (`mir::finalize_frame_names`).
    pub(super) fn register_frame_slots(&mut self) {
        for (index, slot) in self.slots.iter().enumerate() {
            let mut object =
                crate::mir::StackObject::new(provisional(index), slot.size, slot.alignment);
            object.base_name = Some(slot.base_name.clone());
            object.does_not_escape = slot.does_not_escape;
            object.lifetime_scoped = slot.lifetime_scoped;
            object.incoming_offset = slot.incoming_offset;
            object.outgoing_offset = slot.outgoing_offset;
            object.protector = slot.protector;
            self.function.stack_objects.push(object);
        }
        self.function.slots_named = false;
    }
}

/// The block a use reads in: an operation's, or an edge's source.
pub(super) fn reader_block(
    cx: &crate::mir::Context,
    use_: crate::ir::OperandId,
) -> Option<crate::ir::BlockId> {
    match cx.operand(use_).owner {
        OperandOwner::Operation(owner) => cx.operation(owner).block,
        OperandOwner::Edge(edge) => Some(cx.edge(edge).source),
    }
}
