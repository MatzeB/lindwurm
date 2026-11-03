//! Memory: address operands, frame slots, static allocas, global addresses, loads and stores
//! (Python's `_isel_address_op`, `_alloca_slot`, `_isel_alloca`, `_isel_global_value`,
//! `_isel_load` and `_isel_store`).
use super::address::{AddressEnv, AddressMatch};
use super::{Result, Selected, Selector};
use crate::ir::{OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::{
    ClassConstraint, GenericOp, GenericProps, LlvmType, OperationProperties, Type,
    new_mi_operation,
};
use crate::x86::builder::{Address, Built, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, ConstantAddress, PropValue, Relocation};
use crate::x86::registers::*;
use num_traits::{ToPrimitive, Zero};

/// A frame slot selection made: named, ordered and entered in the function when it is finished.
#[derive(Clone, Debug)]
pub struct Slot {
    pub base_name: String,
    pub size: u64,
    pub alignment: u64,
    pub does_not_escape: bool,
    pub lifetime_scoped: bool,
    /// Where an incoming stack argument lies, from the stack pointer at entry.
    pub incoming_offset: Option<i64>,
    /// Where an outgoing stack argument goes, from the stack pointer at the call.
    pub outgoing_offset: Option<i64>,
}

/// The name a slot has until the function is finished.
fn provisional(index: usize) -> String {
    format!("\u{1}{index}")
}

impl Selector<'_> {
    pub fn env(&self) -> AddressEnv<'_> {
        AddressEnv {
            cx: self.cx,
            layout: &self.layout,
            data: self.data,
            protected: &self.protected,
            pool: self.source.constant_pool.as_deref(),
        }
    }

    pub fn match_address(&self, value: ValueId, bits: u32, fold_root: bool, segment: bool) -> Result<AddressMatch> {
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
        let count = matchers::operand_value(self.cx, self.cx.operation(alloca).operands()[0]);
        let GenericProps::Alloca(props) = matchers::generic(self.cx, alloca) else { return true };
        self.cx.operation(alloca).block != self.source.entry(self.cx)
            || matchers::int_constant(self.cx, count).is_none()
            || props.dynamic_size_lowered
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
        let count_value = matchers::int_constant(self.cx, count).ok_or("a static alloca counts a constant")?;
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
        let size = self.layout.alloc_size(&allocated).map_err(|e| e.to_string())?
            * elements.to_u64().ok_or("Alloca size exceeds the supported signed 32-bit frame size")?;
        let alignment = if props.align != 0 {
            props.align as u64
        } else {
            self.layout.abi_alignment(&allocated).map_err(|e| e.to_string())?
        };
        if alignment > 16 {
            return Err("Alloca alignment above 16 bytes requires stack realignment".into());
        }
        if size >= 1 << 31 {
            return Err("Alloca size exceeds the supported signed 32-bit frame size".into());
        }
        // A named definition keeps its name; a numbered one gets the default.
        let value = self.cx.value(result);
        let base_name = match (&value.name, value.numbered) {
            (Some(name), false) => name.clone(),
            _ => "stack".to_string(),
        };
        let scoped = self.has_scoped_lifetime(result, i128::from(size.max(0)));
        let slot = self.slots.len();
        self.slots.push(Slot {
            base_name,
            size: size.max(1),
            alignment,
            does_not_escape: scoped,
            lifetime_scoped: scoped,
            incoming_offset: None,
            outgoing_offset: None,
        });
        self.alloca_slots.insert(alloca, slot);
        Ok(slot)
    }

    /// A new frame slot for an argument passed on the stack.
    pub fn argument_slot(&mut self, incoming: Option<i64>, outgoing: Option<i64>) -> usize {
        self.slots.push(Slot {
            base_name: "stack".to_string(),
            size: 8,
            alignment: 8,
            does_not_escape: false,
            lifetime_scoped: false,
            incoming_offset: incoming,
            outgoing_offset: outgoing,
        });
        self.slots.len() - 1
    }

    /// An argument of `ty` loaded from its incoming stack slot at the entry.
    pub fn incoming_stack_value(&mut self, location: i64, ty: &LlvmType) -> Result<ValueId> {
        let slot = self.argument_slot(Some(8 + location), None);
        if *ty == LlvmType::X86Fp80 {
            // An extended value fills a 16-byte slot of its own alignment.
            self.slots[slot].size = 16;
            self.slots[slot].alignment = 16;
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
            LlvmType::Float => MOVSSrm,
            LlvmType::Double => MOVSDrm,
            LlvmType::Vector { .. } => {
                // A 16-byte slot of its own alignment.
                self.slots[slot].size = 16;
                self.slots[slot].alignment = 16;
                MOVUPSrm
            }
            LlvmType::X86Fp80 => return Err("stack arguments of this type are not selected yet".into()),
            _ => MOV64rm,
        };
        let entry = self.entry;
        let address = Address::constant(self.stack_address(slot, 0));
        let frame = self.frame_setup();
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
        let setup = self.cx.add_operation(entry, GenericOp::FrameSetup.id(), OperationProperties::default());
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
    pub fn address_input(&mut self, found: &AddressMatch, lea: bool) -> Result<(Address, Option<ValueId>)> {
        let mut base = found.base;
        let mut index = found.index;
        if !self.is_static_alloca(base) && found.scale == 0 && self.is_static_alloca(index) {
            std::mem::swap(&mut base, &mut index);
        }
        let mut constant = found.address.clone();
        let mut frame = None;
        if self.is_static_alloca(base) {
            if lea && found.segment.is_some() {
                return Err("a LEA computes the offset only".into());
            }
            let alloca = matchers::defining_op(self.cx, base.expect("a base")).expect("an alloca");
            let slot = self.alloca_slot(alloca)?;
            let offset = found.address.as_ref().map_or(0, |a| a.offset);
            constant = Some(self.stack_address(slot, offset));
            base = None;
            frame = Some(self.frame_setup());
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
            let Selected::Value(value) = self.select_alloca_value(alloca)? else { unreachable!() };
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

    /// A global's address: a RIP-relative LEA for a symbol the module defines, the GOT entry
    /// otherwise.
    pub(super) fn select_global(&mut self, operation: OperationId) -> Result<Selected> {
        let result = matchers::result_value(self.cx, operation);
        let name = matchers::global_symbol(self.cx, result).ok_or("a global without its symbol")?.to_string();
        let dso_local = super::address::defined_in_pool(self.source.constant_pool.as_deref(), &name)
            || self
            .data
            .and_then(|data| data.named_global(name.as_bytes()).and_then(|g| data.global_value_is_dso_local(g).ok()))
            .unwrap_or(false);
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
        let found = self.match_address(value, 64, true, false)?;
        if found.base == Some(value) || found.index == Some(value) {
            return Err("Address expression cannot be represented by a supported LEA".into());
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

    /// Select a load: the state and the value it makes (Python's `_isel_load`).
    pub fn select_load(&mut self, load: OperationId) -> Result<(ValueId, ValueId)> {
        let pointer = matchers::operand_value(self.cx, self.cx.operation(load).operands()[0]);
        let result = self.cx.operation(load).results().iter().copied().find(|&r| self.cx.value(r).ty != Type::State).expect("a loaded value");
        let source_type = matchers::value_type(self.cx, result);
        let GenericProps::Load(props) = matchers::generic(self.cx, load).clone() else {
            return Err("a load without its record".into());
        };
        let found = self.match_address(pointer, 64, false, true)?;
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
                if let Some(splat) = self.select_splat_load(load, &found)? {
                    return Ok(splat);
                }
                if source_type == LlvmType::Float { 32 } else { 64 }
            }
            LlvmType::Integer(bits) => props.memory_bits.map_or(*bits, |m| m as u32),
            LlvmType::Pointer { .. } => 64,
            _ => match &self.cx.value(result).ty {
                Type::Scalar { bits, .. } => *bits,
                _ => return Err("TODO: load non-integer type".into()),
            },
        };
        if props.ordering.is_some() && !matches!(source_type, LlvmType::Integer(_) | LlvmType::Pointer { .. }) {
            return Err("atomic loads of this type are not selected yet".into());
        }
        let opcode = match (&source_type, bits) {
            (LlvmType::Vector { .. }, _) => Self::vector_load_opcode(bits),
            (LlvmType::Float, _) => MOVSSrm,
            (LlvmType::Double, _) => MOVSDrm,
            (_, 64) => MOV64rm,
            (_, 32) => MOV32rm,
            (_, 16) => {
                if self.sign_extended_by_users(result) { MOVSX32rm16 } else { MOVZX32rm16 }
            }
            (_, 8) => {
                if self.sign_extended_by_users(result) { MOVSX32rm8 } else { MOVZX32rm8 }
            }
            (_, 1) => MOVZX32rm8,
            _ => return Err("TODO: Load other bit sizes".into()),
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

    /// Whether an `insert_element` reads the value (a candidate for the splat-load rule).
    fn has_splat_user(&self, value: ValueId) -> bool {
        self.cx.value(value).uses().iter().any(|&u| {
            matches!(self.cx.operand(u).owner, OperandOwner::Operation(user)
                if GenericOp::from_id(self.cx.opcode(user)) == Some(GenericOp::InsertElement))
        })
    }

    /// Whether more users of a narrow load sign-extend it than zero-extend it, as LLVM makes the
    /// load extending for all its users.
    fn sign_extended_by_users(&self, value: ValueId) -> bool {
        let mut signed = 0i32;
        for &use_ in self.cx.value(value).uses() {
            let OperandOwner::Operation(user) = self.cx.operand(use_).owner else { continue };
            let number = self.cx.operation(user).operands().iter().position(|&o| o == use_);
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
        if !props.volatile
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
        let immediate = if floating || vector { None } else { self.arithmetic_immediate(stored) };
        let block = self.parent(store);
        let state = self.state_input(store);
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
        (-(1i128 << 31) <= wrapped && wrapped < 1i128 << 31).then_some(wrapped)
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
        (constant <= (1i128 << size) - 1).then_some(constant)
    }

    /// `undef` and `poison` are zero; an integer constant is itself (`_match_immediate_simple`).
    pub fn immediate_simple(&self, value: ValueId) -> Option<i128> {
        if matchers::is_undef_or_poison(self.cx, value) {
            return Some(0);
        }
        matchers::int_constant(self.cx, value).map(|c| c.to_i128().unwrap_or(0))
    }

    // Naming the frame slots.

    /// Name the slots in the order the printer first reaches them, enter them in the function,
    /// and replace the provisional names in the addresses. A slot nothing refers to is dropped.
    pub(super) fn name_frame_slots(&mut self) {
        let mut order: Vec<usize> = Vec::new();
        let mut used = std::collections::BTreeSet::new();
        let blocks = self.function.blocks(self.cx).to_vec();
        for block in &blocks {
            for &operation in self.cx.block(*block).operations() {
                let Some(properties) = self.cx.operation(operation).properties::<OperationProperties>() else {
                    continue;
                };
                for value in &properties.machine {
                    let constant = match value {
                        PropValue::Mem(address) => address.address.as_ref(),
                        PropValue::Address(constant) => Some(constant),
                        _ => None,
                    };
                    if let Some(ConstantAddress { target: AddressTarget::FrameSlot(name), .. }) = constant
                        && let Some(index) = name.strip_prefix('\u{1}').and_then(|n| n.parse::<usize>().ok())
                        && used.insert(index)
                    {
                        order.push(index);
                    }
                }
            }
        }
        let mut names: std::collections::HashMap<String, String> = std::collections::HashMap::new();
        let mut taken: std::collections::HashSet<String> = std::collections::HashSet::new();
        for &index in &order {
            let slot = &self.slots[index];
            let mut name = slot.base_name.clone();
            let mut counter = 0;
            while taken.contains(&name) {
                name = format!("{}.{counter}", slot.base_name);
                counter += 1;
            }
            taken.insert(name.clone());
            names.insert(provisional(index), name.clone());
            let mut object = crate::mir::StackObject::new(name, slot.size, slot.alignment);
            object.does_not_escape = slot.does_not_escape;
            object.lifetime_scoped = slot.lifetime_scoped;
            object.incoming_offset = slot.incoming_offset;
            object.outgoing_offset = slot.outgoing_offset;
            self.function.stack_objects.push(object);
        }
        for block in blocks {
            let operations = self.cx.block(block).operations().to_vec();
            for operation in operations {
                let Some(properties) = self.cx.properties_mut::<OperationProperties>(operation) else { continue };
                for value in &mut properties.machine {
                    let constant = match value {
                        PropValue::Mem(address) => address.address.as_mut(),
                        PropValue::Address(constant) => Some(constant),
                        _ => None,
                    };
                    if let Some(ConstantAddress { target: AddressTarget::FrameSlot(name), .. }) = constant
                        && let Some(final_name) = names.get(name)
                    {
                        *name = final_name.clone();
                    }
                }
            }
        }
    }
}

#[allow(dead_code)]
fn unused(_: ClassConstraint, _: ValueProducer, _: &dyn Fn() -> Result<()>) {
    let _ = (new_mi_operation, num_bigint::BigInt::zero);
}
