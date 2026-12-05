//! `llvm.get.rounding` and `llvm.set.rounding` (Python `_isel_rounding.py`).
//!
//! The rounding mode lives in the x87 control word (bits 10 and 11) and in MXCSR (bits 13 and 14),
//! both read and written only through memory, so each form goes through a stack slot of its own and
//! threads the call's state like the stores they are.

use super::{Result, Selected, Selector};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{FixedRegister, LlvmType, OperationProperties, Type};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::instructions::{Constraint, OperandSpec};
use crate::x86::operands::ConstantAddress;
use crate::x86::registers::{Register, sub_8bit};
use num_bigint::BigInt;

/// FLT_ROUNDS by x87 rounding control, two bits per value of `(cw >> 9) & 6`.
const FLT_ROUNDS: i64 = 0x2d;
/// The x87 rounding control by FLT_ROUNDS, two bits each, at bit `2 * mode + 4` shifted to bit 10.
const ROUNDING_CONTROL: i64 = 0xc9;
const CONTROL_MASK: i64 = 0xc00;
/// MXCSR keeps the same two bits three places further up.
const MXCSR_SHIFT: i64 = 3;

/// The stateful accesses of one call: the state threads from the call's own state.
struct Access {
    anchor: OperationId,
    block: BlockId,
    state: Option<ValueId>,
}

enum Control {
    Constant(i64),
    Register(ValueId),
}

impl Selector<'_> {
    pub(super) fn select_rounding(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<(Selected, Option<ValueId>)> {
        let arguments = matchers::call_arguments(self.cx, call);
        let block = self.parent(call);
        let mut access = Access {
            anchor: call,
            block,
            state: None,
        };
        let mut result = None;
        if name == "llvm.get.rounding" {
            let returned = self
                .cx
                .operation(call)
                .results()
                .iter()
                .copied()
                .find(|&r| self.cx.value(r).ty != Type::State);
            let is_i32 =
                returned.is_some_and(|r| matchers::value_type(self.cx, r) == LlvmType::Integer(32));
            if !is_i32 || !arguments.is_empty() {
                return Err(format!("Invalid {name}"));
            }
            let slot = self.rounding_slot(2);
            let word = self.control_word(&mut access, slot)?;
            let shifted = self.alu_immediate(block, SHR32ri, word, 9)?;
            let index = self.alu_immediate(block, AND32ri, shifted, 6)?;
            let table = self.int_constant(&BigInt::from(FLT_ROUNDS), 32)?;
            let shifted_table = self.shift_by_cl(block, SHR32rCL, table, index)?;
            let mode = self.alu_immediate(block, AND32ri, shifted_table, 3)?;
            if let Some(returned) = returned {
                self.map_value(returned, mode);
            }
            result = Some(mode);
        } else if name == "llvm.set.rounding" {
            if arguments.len() != 1
                || matchers::value_type(self.cx, arguments[0]) != LlvmType::Integer(32)
            {
                return Err(format!("Invalid {name}"));
            }
            self.set_rounding(&mut access, block, arguments[0])?;
        } else {
            return Err(format!("Invalid {name}"));
        }
        let state = Selected::Value(access.state.expect("a rounding access threads the state"));
        self.map_state(call, state);
        Ok((state, result))
    }

    fn set_rounding(
        &mut self,
        access: &mut Access,
        block: BlockId,
        mode_value: ValueId,
    ) -> Result<()> {
        let control = if let Some(mode) = matchers::int_constant(self.cx, mode_value).cloned() {
            let mode = i64::try_from(&mode).ok().filter(|m| (0..=3).contains(m));
            let Some(mode) = mode else {
                return Err("llvm.set.rounding to an unknown mode".into());
            };
            Control::Constant((ROUNDING_CONTROL << (2 * mode + 4)) & CONTROL_MASK)
        } else {
            let mode = self
                .select_value_now(mode_value)?
                .ok_or("cannot select the rounding mode")?;
            let address = Address {
                constant: Some(ConstantAddress::offset(4)),
                index: Some(Input::Now(mode)),
                scale: 1,
                ..Address::default()
            };
            let count = self
                .build(MachineBuilder::new(LEA64_32r, block).address("src", address))?
                .result("dst");
            let table = self.int_constant(&BigInt::from(ROUNDING_CONTROL), 32)?;
            let shifted = self.shift_by_cl(block, SHL32rCL, table, count)?;
            Control::Register(self.alu_immediate(block, AND32ri, shifted, CONTROL_MASK)?)
        };
        let slot = self.rounding_slot(4);
        let word = self.control_word(access, slot)?;
        let cleared = self.alu_immediate(block, AND32ri, word, !CONTROL_MASK)?;
        let merged = self.merge_control(block, cleared, &control, 0)?;
        self.access_store(access, MOV16mr, slot, merged)?;
        self.access_address_op(access, FLDCW16m, "dst", slot)?;

        self.access_address_op(access, STMXCSR, "dst", slot)?;
        let status = self.access_load(access, MOV32rm, slot)?;
        let cleared = self.alu_immediate(block, AND32ri, status, !(CONTROL_MASK << MXCSR_SHIFT))?;
        let merged = self.merge_control(block, cleared, &control, MXCSR_SHIFT)?;
        self.access_store(access, MOV32mr, slot, merged)?;
        self.access_address_op(access, LDMXCSR, "src", slot)?;
        Ok(())
    }

    fn rounding_slot(&mut self, size: u64) -> usize {
        let slot = self.argument_slot(None, None);
        self.slots[slot].base_name = "rounding".to_string();
        self.slots[slot].size = size;
        self.slots[slot].alignment = size;
        slot
    }

    /// A builder for an access to the slot at offset 0, on the access's state.
    fn access_builder(&mut self, access: &Access, opcode: Opcode) -> MachineBuilder {
        let state = match access.state {
            Some(state) => Input::Now(state),
            None => Input::Later(self.state_input(access.anchor)),
        };
        MachineBuilder::new(opcode, access.block).state(state)
    }

    fn access_address_op(
        &mut self,
        access: &mut Access,
        opcode: Opcode,
        operand: &str,
        slot: usize,
    ) -> Result<()> {
        let frame = self.frame_setup();
        let address = Address::constant(self.stack_address(slot, 0));
        let builder = self
            .access_builder(access, opcode)
            .address(operand, address)
            .frame_state(frame);
        let built = self.build(builder)?;
        access.state = built.state();
        Ok(())
    }

    fn access_load(&mut self, access: &mut Access, opcode: Opcode, slot: usize) -> Result<ValueId> {
        let frame = self.frame_setup();
        let address = Address::constant(self.stack_address(slot, 0));
        let builder = self
            .access_builder(access, opcode)
            .address("src", address)
            .frame_state(frame);
        let built = self.build(builder)?;
        access.state = built.state();
        Ok(built.result("dst"))
    }

    fn access_store(
        &mut self,
        access: &mut Access,
        opcode: Opcode,
        slot: usize,
        value: ValueId,
    ) -> Result<()> {
        let frame = self.frame_setup();
        let address = Address::constant(self.stack_address(slot, 0));
        let builder = self
            .access_builder(access, opcode)
            .reg("src", Input::Now(value))
            .address("dst", address)
            .frame_state(frame);
        let built = self.build(builder)?;
        access.state = built.state();
        Ok(())
    }

    /// The x87 control word, zero-extended to 32 bits.
    fn control_word(&mut self, access: &mut Access, slot: usize) -> Result<ValueId> {
        self.access_address_op(access, FNSTCW16m, "dst", slot)?;
        self.access_load(access, MOVZX32rm16, slot)
    }

    /// `cleared` with the rounding control put in `shift` bits up.
    fn merge_control(
        &mut self,
        block: BlockId,
        cleared: ValueId,
        control: &Control,
        shift: i64,
    ) -> Result<ValueId> {
        match *control {
            Control::Constant(0) => Ok(cleared),
            Control::Constant(bits) => self.alu_immediate(block, OR32ri, cleared, bits << shift),
            Control::Register(register) => {
                let register = if shift != 0 {
                    self.alu_immediate(block, SHL32ri, register, shift)?
                } else {
                    register
                };
                let built = self.build(
                    MachineBuilder::new(OR32rr, block)
                        .reg("src1", Input::Now(cleared))
                        .reg("src2", Input::Now(register)),
                )?;
                Ok(built.result("dst"))
            }
        }
    }

    fn alu_immediate(
        &mut self,
        block: BlockId,
        opcode: Opcode,
        value: ValueId,
        immediate: i64,
    ) -> Result<ValueId> {
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .imm("src2", immediate.into())
                .reg("src1", Input::Now(value)),
        )?;
        Ok(built.result("dst"))
    }

    /// `value` shifted by `count`, which goes into CL.
    fn shift_by_cl(
        &mut self,
        block: BlockId,
        opcode: Opcode,
        value: ValueId,
        count: ValueId,
    ) -> Result<ValueId> {
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("cl", Input::Now(count))
                .reg("src1", Input::Now(value)),
        )?;
        let index = opcode
            .info()
            .operands()
            .iter()
            .find_map(|spec| match spec {
                OperandSpec::ReadRegister {
                    operand,
                    constraint: Constraint::Register(r),
                    ..
                } if *r == crate::x86::registers::R_CL => Some(usize::from(*operand)),
                _ => None,
            })
            .expect("a shift by CL reads CL");
        let rcx = Register::by_text_name("rcx").expect("rcx");
        let properties = self
            .cx
            .properties_mut::<OperationProperties>(built.op)
            .expect("MIR properties");
        properties.operand_constraints[index] = Some(Type::Register(FixedRegister {
            register: rcx,
            subregister: Some(sub_8bit),
            early_clobber: false,
        }));
        Ok(built.result("dst"))
    }
}
