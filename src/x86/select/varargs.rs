//! Variadic functions: the register save area, `va_start`, `va_copy` and `va_arg` (Python
//! `_setup_function_arguments`, `_isel_va_builtin` and `_isel_va_arg` of `x86/isel/__init__.py`).

use super::address::AddressMatch;
use super::{Result, Selected, Selector};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{FixedRegister, LlvmType, Type};
use crate::x86::abi::Location;
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::{CondCode, ConstantAddress};
use crate::x86::registers::Register;

const GR_PARAMETERS: [&str; 6] = ["rdi", "rsi", "rdx", "rcx", "r8", "r9"];
const FP_PARAMETERS: [&str; 8] = [
    "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "xmm6", "xmm7",
];

/// What `va_start` fills the `va_list` with.
#[derive(Clone, Copy, Debug)]
pub struct VarArgs {
    /// The slot where the entry block saves the argument registers.
    pub save_area: usize,
    /// The incoming stack arguments after the named ones.
    pub overflow_area: usize,
    pub gp_offset: i128,
    pub fp_offset: i128,
}

/// The stateful accesses of one intrinsic, threading the state from the call's own.
pub(super) struct MemoryAccess {
    anchor: OperationId,
    block: BlockId,
    pub state: Option<ValueId>,
}

impl Selector<'_> {
    /// Capture the argument registers of a variadic function that starts a `va_list`, in the
    /// save area the `va_list` points to.
    pub(super) fn setup_varargs(&mut self) -> Result<()> {
        let mut starts = false;
        for block in self.source.blocks(self.cx).to_vec() {
            for &operation in self.cx.block(block).operations() {
                if self.cx.opcode(operation) == crate::mir::GenericOp::BuiltinCall.id()
                    && matchers::callee_name(self.cx, operation)
                        .is_some_and(|n| n.starts_with("llvm.va_start"))
                {
                    starts = true;
                }
            }
        }
        if !starts {
            return Ok(());
        }
        if !self.variadic {
            return Err("va_start requires a variadic function".into());
        }
        let used: Vec<String> = self
            .convention
            .argument_locations
            .iter()
            .filter_map(|l| {
                if let Location::Register(name) = l {
                    Some(name.clone())
                } else {
                    None
                }
            })
            .collect();
        let register_values: std::collections::HashMap<String, ValueId> = used
            .iter()
            .cloned()
            .zip(self.arguments.iter().copied())
            .collect();
        let stack_end = super::calls::stack_end(&self.convention);
        let save_area = self.new_slot("varargs.registers", 176, 16, None);
        let overflow_area = self.new_slot("varargs.overflow", 0, 8, Some(8 + stack_end));
        let gp_offset = used
            .iter()
            .filter(|n| GR_PARAMETERS.contains(&n.as_str()))
            .count() as i128
            * 8;
        let fp_offset = 48
            + used
                .iter()
                .filter(|n| n.starts_with("xmm") || n.starts_with("ymm"))
                .count() as i128
                * 16;
        self.varargs = Some(VarArgs {
            save_area,
            overflow_area,
            gp_offset,
            fp_offset,
        });
        let registers: Vec<&str> = GR_PARAMETERS
            .iter()
            .chain(FP_PARAMETERS.iter())
            .copied()
            .collect();
        for (index, name) in registers.into_iter().enumerate() {
            let value = match register_values.get(name) {
                Some(&value) => value,
                None => {
                    let register = Register::by_text_name(name).expect("an argument register");
                    self.cx.add_argument(
                        self.entry,
                        Type::Register(FixedRegister {
                            register,
                            subregister: None,
                        }),
                    )
                }
            };
            let (opcode, offset) = if index < 6 {
                (MOV64mr, index as i64 * 8)
            } else {
                (MOVUPSmr, 48 + (index as i64 - 6) * 16)
            };
            let frame = self.frame_setup();
            let address = Address::constant(self.stack_address(save_area, offset));
            let entry = self.entry;
            let store = self.build(
                MachineBuilder::new(opcode, entry)
                    .state(Input::Now(self.entry_state))
                    .reg("src", Input::Now(value))
                    .address("dst", address)
                    .frame_state(frame),
            )?;
            self.entry_state = store.state().expect("a store's state");
        }
        Ok(())
    }

    fn new_slot(&mut self, name: &str, size: u64, alignment: u64, incoming: Option<i64>) -> usize {
        let slot = self.argument_slot(incoming, None);
        self.slots[slot].base_name = name.to_string();
        self.slots[slot].size = size;
        self.slots[slot].alignment = alignment;
        slot
    }

    fn access(&mut self, anchor: OperationId) -> MemoryAccess {
        let block = self.parent(anchor);
        MemoryAccess {
            anchor,
            block,
            state: None,
        }
    }

    /// The address `offset` bytes into the memory `pointer` points to.
    fn access_address(
        &mut self,
        pointer: ValueId,
        offset: i64,
    ) -> Result<(Address, Option<ValueId>)> {
        if self.is_selected(pointer) {
            if let Some(stack) = self.selected_stack_address(pointer, offset) {
                let address = Address {
                    constant: Some(stack),
                    ..Address::default()
                };
                return Ok((address, Some(self.frame_setup())));
            }
            let address = Address {
                constant: Some(ConstantAddress::offset(offset)),
                base: Some(Input::Now(pointer)),
                ..Address::default()
            };
            return Ok((address, None));
        }
        let found = AddressMatch {
            address: Some(ConstantAddress::offset(offset)),
            base: Some(pointer),
            index: None,
            scale: 0,
            segment: None,
        };
        self.address_input(&found, false)
    }

    fn access_begin(&mut self, access: &MemoryAccess, opcode: Opcode) -> MachineBuilder {
        let state = match access.state {
            Some(state) => Input::Now(state),
            None => Input::Later(self.state_input(access.anchor)),
        };
        MachineBuilder::new(opcode, access.block).state(state)
    }

    fn memory_load(
        &mut self,
        access: &mut MemoryAccess,
        opcode: Opcode,
        pointer: ValueId,
        offset: i64,
    ) -> Result<ValueId> {
        let (address, frame) = self.access_address(pointer, offset)?;
        let mut builder = self.access_begin(access, opcode).address("src", address);
        if let Some(frame) = frame {
            builder = builder.frame_state(frame);
        }
        let built = self.build(builder)?;
        access.state = built.state();
        Ok(built.result("dst"))
    }

    fn memory_store(
        &mut self,
        access: &mut MemoryAccess,
        opcode: Opcode,
        pointer: ValueId,
        offset: i64,
        value: ValueId,
    ) -> Result<()> {
        let (address, frame) = self.access_address(pointer, offset)?;
        let source = self.input_of(value);
        let mut builder = self
            .access_begin(access, opcode)
            .reg("src", source)
            .address("dst", address);
        if let Some(frame) = frame {
            builder = builder.frame_state(frame);
        }
        let built = self.build(builder)?;
        access.state = built.state();
        Ok(())
    }

    fn va_pointer(&self, value: ValueId) -> Result<()> {
        if matchers::pointer_address_space(self.cx, value) != Some(0) {
            return Err("SysV varargs require pointers in address space zero".into());
        }
        Ok(())
    }

    /// `llvm.va_start` and `llvm.va_copy`.
    pub(super) fn select_va_builtin(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<(Selected, Option<ValueId>)> {
        let copy = name.starts_with("llvm.va_copy");
        let stem = if copy {
            "llvm.va_copy"
        } else {
            "llvm.va_start"
        };
        let arguments = matchers::call_arguments(self.cx, call);
        let view = matchers::call_view(self.cx, call).ok_or("a call without its record")?;
        let Type::Llvm(text) = view.function_type else {
            return Err("a call without its function type".into());
        };
        let LlvmType::Function {
            result, variadic, ..
        } = LlvmType::from_mir_text(text)
        else {
            return Err("a call without its function type".into());
        };
        if (name != stem && name != format!("{stem}.p0"))
            || *result != LlvmType::Void
            || variadic
            || arguments.len() != if copy { 2 } else { 1 }
        {
            return Err(format!("Invalid vararg intrinsic {name}"));
        }
        for &argument in &arguments {
            self.va_pointer(argument)?;
        }
        let mut access = self.access(call);
        let destination = arguments[0];
        if copy {
            // Read the entire record before writing, including fp_offset and the two pointers.
            // The cursor copies must subsequently advance separately.
            let mut words = Vec::new();
            for offset in [0, 8, 16] {
                words.push(self.memory_load(&mut access, MOV64rm, arguments[1], offset)?);
            }
            for (offset, word) in [0i64, 8, 16].into_iter().zip(words) {
                self.memory_store(&mut access, MOV64mr, destination, offset, word)?;
            }
        } else {
            let info = self
                .varargs
                .ok_or("va_start requires a variadic function")?;
            let gp = self.int_constant(&num_bigint::BigInt::from(info.gp_offset), 32)?;
            self.memory_store(&mut access, MOV32mr, destination, 0, gp)?;
            let fp = self.int_constant(&num_bigint::BigInt::from(info.fp_offset), 32)?;
            self.memory_store(&mut access, MOV32mr, destination, 4, fp)?;
            let overflow = self.stack_pointer(info.overflow_area)?;
            self.memory_store(&mut access, MOV64mr, destination, 8, overflow)?;
            let save = self.stack_pointer(info.save_area)?;
            self.memory_store(&mut access, MOV64mr, destination, 16, save)?;
        }
        let state = Selected::Value(access.state.expect("the accesses made a state"));
        self.map_state(call, state);
        Ok((state, None))
    }

    /// `va_arg` of an integer up to 64 bits, a pointer, a float or a double: the state and value.
    fn select_va_arg(&mut self, instruction: OperationId) -> Result<(Selected, ValueId)> {
        let result_value = matchers::result_value(self.cx, instruction);
        if let (Some(&state), Some(&value)) = (
            self.state_map.get(&instruction),
            self.value_map.get(&result_value),
        ) {
            return Ok((state, value));
        }
        let pointer = matchers::data_inputs(self.cx, instruction)[0];
        self.va_pointer(pointer)?;
        let result_type = matchers::value_type(self.cx, result_value);
        if result_type == LlvmType::X86Fp80 {
            // An extended value takes a 16-byte aligned slot of the overflow area.
            let mut access = self.access(instruction);
            let overflow = self.memory_load(&mut access, MOV64rm, pointer, 8)?;
            let block = self.parent(instruction);
            let mut aligned = overflow;
            for (opcode, immediate) in [(ADD64ri32, 15), (AND64ri32, -16)] {
                let built = self.build(
                    MachineBuilder::new(opcode, block)
                        .imm("src2", immediate)
                        .reg("src1", Input::Now(aligned)),
                )?;
                aligned = built.result("dst");
            }
            let address = Address {
                constant: Some(ConstantAddress::offset(0)),
                base: Some(Input::Now(aligned)),
                ..Address::default()
            };
            let builder = self
                .access_begin(&access, X87_LOAD80)
                .address("mem", address);
            let builder = self.with_scratch(builder, false);
            let load = self.build(builder)?;
            access.state = load.state();
            let result = load.result("dst");
            let advance_address = Address {
                constant: Some(ConstantAddress::offset(16)),
                base: Some(Input::Now(aligned)),
                ..Address::default()
            };
            let next_overflow = self
                .build(MachineBuilder::new(LEA64r, block).address("src", advance_address))?
                .result("dst");
            self.memory_store(&mut access, MOV64mr, pointer, 8, next_overflow)?;
            self.map_value(result_value, result);
            let state = Selected::Value(access.state.expect("the accesses made a state"));
            self.map_state(instruction, state);
            return Ok((state, result));
        }
        let floating = matches!(result_type, LlvmType::Float | LlvmType::Double);
        let bits = match &result_type {
            LlvmType::Float => 32,
            LlvmType::Double => 64,
            LlvmType::Integer(bits) if (1..=64).contains(bits) => *bits,
            LlvmType::Pointer { .. } => 64,
            _ => {
                return Err(
                    "va_arg currently supports only integers up to 64 bits, pointers, float and double".into(),
                );
            }
        };
        let mut access = self.access(instruction);
        let cursor_offset = if floating { 4 } else { 0 };
        let gp = self.memory_load(&mut access, MOV32rm, pointer, cursor_offset)?;
        let overflow = self.memory_load(&mut access, MOV64rm, pointer, 8)?;
        let saved = self.memory_load(&mut access, MOV64rm, pointer, 16)?;
        let block = self.parent(instruction);

        let address = |this: &mut Self,
                       base: ValueId,
                       offset: i64,
                       index: Option<ValueId>|
         -> Result<ValueId> {
            let address = Address {
                constant: Some(ConstantAddress::offset(offset)),
                base: Some(Input::Now(base)),
                index: index.map(Input::Now),
                ..Address::default()
            };
            Ok(this
                .build(MachineBuilder::new(LEA64r, block).address("src", address))?
                .result("dst"))
        };
        let register_pointer = address(self, saved, 0, Some(gp))?;
        let next_gp = address(self, gp, if floating { 16 } else { 8 }, None)?;
        let next_overflow = address(self, overflow, 8, None)?;
        let compare = self.build(
            MachineBuilder::new(CMP32ri, block)
                .imm("src2", if floating { 176 } else { 48 })
                .reg("src1", Input::Now(gp)),
        )?;
        let flags = compare.result("eflags");
        let choose = |this: &mut Self,
                      opcode: Opcode,
                      otherwise: ValueId,
                      in_registers: ValueId|
         -> Result<ValueId> {
            let built = this.build(
                MachineBuilder::new(opcode, block)
                    .cond("cond", CondCode::BELOW)
                    .reg("eflags", Input::Now(flags))
                    .reg("src1", Input::Now(otherwise))
                    .reg("src2", Input::Now(in_registers)),
            )?;
            Ok(built.result("dst"))
        };
        let selected = choose(self, CMOV64rr, overflow, register_pointer)?;
        let new_gp = choose(self, CMOV32rr, gp, next_gp)?;
        let new_overflow = choose(self, CMOV64rr, next_overflow, overflow)?;
        let load = match (&result_type, bits) {
            (LlvmType::Float, _) => MOVSSrm,
            (LlvmType::Double, _) => MOVSDrm,
            (_, 33..) => MOV64rm,
            (_, 17..) => MOV32rm,
            (_, 9..) => MOVZX32rm16,
            _ => MOVZX32rm8,
        };
        let result = self.memory_load(&mut access, load, selected, 0)?;
        self.memory_store(&mut access, MOV32mr, pointer, cursor_offset, new_gp)?;
        self.memory_store(&mut access, MOV64mr, pointer, 8, new_overflow)?;
        self.map_value(result_value, result);
        let state = Selected::Value(access.state.expect("the accesses made a state"));
        self.map_state(instruction, state);
        Ok((state, result))
    }

    pub(super) fn select_va_arg_state(&mut self, instruction: OperationId) -> Result<Selected> {
        Ok(self.select_va_arg(instruction)?.0)
    }

    pub(super) fn select_va_arg_value(&mut self, instruction: OperationId) -> Result<Selected> {
        Ok(Selected::Value(self.select_va_arg(instruction)?.1))
    }
}
